// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ProxyAdmin} from "@openzeppelin/contracts/proxy/transparent/ProxyAdmin.sol";

import {ITransparentUpgradeableProxy} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";

import {UpgradeGateProxy} from "./UpgradeGateProxy.sol";

contract UpgradeGate {
    uint256 public constant REQUIRED_APPROVALS = 2;
    uint256 public constant REQUIRED_REJECTIONS = 2;
    uint256 public constant REQUIRED_CANCELLATIONS = 2;

    address public immutable admin;

    address[3] public reviewers;

    address public proxy;
    address public proxyAdmin;

    uint256 public upgradeVersion;
    uint256 public nextProposalId;
    uint256 public latestApprovedProposalId;

    // Reentrancy lock.
    bool private _entered;

    enum Vote {
        None,
        Approved,
        Rejected
    }

    struct Proposal {
        address implementation;
        bytes32 implementationCodeHash;
        bytes32 initDataHash;
        uint256 baseVersion;
        uint8 approvalCount;
        uint8 rejectionCount;
        uint8 cancellationCount;
        bool executed;
        bool rejected;
        bool cancelled;
    }

    mapping(uint256 => Proposal) public proposals;

    mapping(uint256 => mapping(address => Vote)) public votes;

    mapping(uint256 => mapping(address => bool)) public cancellationVotes;

    mapping(uint256 => bytes) public proposalInitData;

    error OnlyAdmin();
    error NotReviewer();

    error InvalidReviewer();
    error DuplicateReviewer();

    error ProxyAlreadyConfigured();
    error ProxyNotConfigured();

    error InvalidImplementation();
    error EmptyInitializationData();

    error ProposalNotFound();
    error AlreadyExecuted();
    error AlreadyRejected();
    error AlreadyCancelled();

    error AlreadyVoted();
    error AlreadyCancellationVoted();

    error ProposalAlreadyApproved();
    error InsufficientApprovals();

    error ProposalSuperseded();
    error StaleProposal();

    error ReentrantCall();

    event ProxyConfigured(
        address indexed proxy, address indexed proxyAdmin, address indexed initialImplementation, uint256 initialVersion
    );

    event UpgradeProposed(
        uint256 indexed proposalId,
        address indexed implementation,
        bytes32 implementationCodeHash,
        bytes32 initDataHash,
        uint256 baseVersion
    );

    event VoteCast(uint256 indexed proposalId, address indexed reviewer, Vote vote);

    event ProposalApproved(uint256 indexed proposalId);

    event ProposalRejected(uint256 indexed proposalId);

    event CancellationVoteCast(uint256 indexed proposalId, address indexed reviewer);

    event ProposalCancelled(uint256 indexed proposalId);

    event UpgradeExecuted(uint256 indexed proposalId, address indexed implementation, uint256 newVersion);

    // ------------------------------------------------------------
    // Modifiers
    // ------------------------------------------------------------

    modifier onlyAdmin() {
        if (msg.sender != admin) {
            revert OnlyAdmin();
        }

        _;
    }

    modifier onlyReviewer() {
        if (!_isReviewer(msg.sender)) {
            revert NotReviewer();
        }

        _;
    }

    modifier nonReentrant() {
        if (_entered) {
            revert ReentrantCall();
        }

        _entered = true;

        _;

        _entered = false;
    }

    // ------------------------------------------------------------
    // Constructor
    // ------------------------------------------------------------

    constructor(address[3] memory reviewers_) {
        admin = msg.sender;

        for (uint256 i = 0; i < 3; i++) {
            _validateReviewer(reviewers_[i]);

            for (uint256 j = 0; j < i; j++) {
                if (reviewers_[i] == reviewers_[j]) {
                    revert DuplicateReviewer();
                }
            }

            reviewers[i] = reviewers_[i];
        }
    }

    // ------------------------------------------------------------
    // Internal reviewer validation
    // ------------------------------------------------------------

    function _validateReviewer(address reviewer) internal view {
        if (reviewer == address(0) || reviewer == admin) {
            revert InvalidReviewer();
        }
    }

    function _isReviewer(address account) internal view returns (bool) {
        for (uint256 i = 0; i < 3; i++) {
            if (reviewers[i] == account) {
                return true;
            }
        }

        return false;
    }

    // An EIP-7702 account holds 23 bytes: 0xef0100 + a target address.
    // Its key holder can change the target later, so reject it.
    function _isDelegatedAccount(address account) internal view returns (bool) {
        bytes memory code = account.code;

        return code.length == 23 && code[0] == 0xef && code[1] == 0x01 && code[2] == 0x00;
    }

    // ------------------------------------------------------------
    // Initial proxy configuration
    // ------------------------------------------------------------

    function configureProxy(address initialImplementation, bytes calldata initialData) external onlyAdmin nonReentrant {
        if (proxy != address(0)) {
            revert ProxyAlreadyConfigured();
        }

        if (
            initialImplementation == address(0) || initialImplementation.code.length == 0
                || _isDelegatedAccount(initialImplementation)
        ) {
            revert InvalidImplementation();
        }

        if (initialData.length == 0) {
            revert EmptyInitializationData();
        }

        UpgradeGateProxy deployedProxy = new UpgradeGateProxy(initialImplementation, address(this), initialData);

        address deployedProxyAdmin = deployedProxy.upgradeGateProxyAdmin();

        if (ProxyAdmin(deployedProxyAdmin).owner() != address(this)) {
            revert OnlyAdmin();
        }

        proxy = address(deployedProxy);
        proxyAdmin = deployedProxyAdmin;

        // The initial implementation is selected by the admin.
        // Subsequent implementations require reviewer approval.
        upgradeVersion = 1;

        // This event must follow deployment because the proxy
        // and ProxyAdmin addresses are only known after deployment.
        // The reentrancy lock protects this external-call boundary.
        emit ProxyConfigured(proxy, proxyAdmin, initialImplementation, upgradeVersion);
    }

    // ------------------------------------------------------------
    // Proposal creation
    // ------------------------------------------------------------

    function proposeUpgrade(address implementation, bytes calldata initData)
        external
        onlyAdmin
        nonReentrant
        returns (uint256 proposalId)
    {
        if (proxy == address(0)) {
            revert ProxyNotConfigured();
        }

        if (implementation == address(0) || implementation.code.length == 0 || _isDelegatedAccount(implementation)) {
            revert InvalidImplementation();
        }

        if (initData.length == 0) {
            revert EmptyInitializationData();
        }

        proposalId = ++nextProposalId;

        bytes32 codeHash = implementation.codehash;
        bytes32 dataHash = keccak256(initData);

        proposals[proposalId] = Proposal({
            implementation: implementation,
            implementationCodeHash: codeHash,
            initDataHash: dataHash,
            baseVersion: upgradeVersion,
            approvalCount: 0,
            rejectionCount: 0,
            cancellationCount: 0,
            executed: false,
            rejected: false,
            cancelled: false
        });

        proposalInitData[proposalId] = initData;

        emit UpgradeProposed(proposalId, implementation, codeHash, dataHash, upgradeVersion);
    }

    // ------------------------------------------------------------
    // Reviewer approval
    // ------------------------------------------------------------

    function approveUpgrade(uint256 proposalId) external onlyReviewer nonReentrant {
        Proposal storage proposal = _getProposal(proposalId);

        _requireReviewable(proposalId, proposal);

        if (proposal.approvalCount >= REQUIRED_APPROVALS) {
            revert ProposalAlreadyApproved();
        }

        if (votes[proposalId][msg.sender] != Vote.None) {
            revert AlreadyVoted();
        }

        _checkProposalIntegrity(proposalId, proposal);

        votes[proposalId][msg.sender] = Vote.Approved;
        proposal.approvalCount++;

        emit VoteCast(proposalId, msg.sender, Vote.Approved);

        if (proposal.approvalCount >= REQUIRED_APPROVALS) {
            // This pointer only moves forward.
            if (proposalId > latestApprovedProposalId) {
                latestApprovedProposalId = proposalId;
            }

            emit ProposalApproved(proposalId);
        }
    }

    // ------------------------------------------------------------
    // Reviewer rejection
    // ------------------------------------------------------------

    function rejectUpgrade(uint256 proposalId) external onlyReviewer nonReentrant {
        Proposal storage proposal = _getProposal(proposalId);

        _requireReviewable(proposalId, proposal);

        if (proposal.approvalCount >= REQUIRED_APPROVALS) {
            revert ProposalAlreadyApproved();
        }

        if (votes[proposalId][msg.sender] != Vote.None) {
            revert AlreadyVoted();
        }

        _checkProposalIntegrity(proposalId, proposal);

        votes[proposalId][msg.sender] = Vote.Rejected;
        proposal.rejectionCount++;

        emit VoteCast(proposalId, msg.sender, Vote.Rejected);

        if (proposal.rejectionCount >= REQUIRED_REJECTIONS) {
            proposal.rejected = true;

            emit ProposalRejected(proposalId);
        }
    }

    // ------------------------------------------------------------
    // Reviewer cancellation
    // ------------------------------------------------------------

    function cancelUpgrade(uint256 proposalId) external onlyReviewer nonReentrant {
        Proposal storage proposal = _getProposal(proposalId);

        _requireReviewable(proposalId, proposal);

        if (cancellationVotes[proposalId][msg.sender]) {
            revert AlreadyCancellationVoted();
        }

        cancellationVotes[proposalId][msg.sender] = true;
        proposal.cancellationCount++;

        emit CancellationVoteCast(proposalId, msg.sender);

        if (proposal.cancellationCount >= REQUIRED_CANCELLATIONS) {
            proposal.cancelled = true;

            // Never move latestApprovedProposalId backwards.
            // A cancelled newer proposal does not revive an older one.
            emit ProposalCancelled(proposalId);
        }
    }

    // ------------------------------------------------------------
    // Atomic proxy execution
    // ------------------------------------------------------------

    function executeUpgrade(uint256 proposalId) external onlyAdmin nonReentrant {
        if (proxy == address(0)) {
            revert ProxyNotConfigured();
        }

        Proposal storage proposal = _getProposal(proposalId);

        if (proposal.executed) {
            revert AlreadyExecuted();
        }

        if (proposal.cancelled) {
            revert AlreadyCancelled();
        }

        if (proposal.rejected) {
            revert AlreadyRejected();
        }

        if (proposal.approvalCount < REQUIRED_APPROVALS) {
            revert InsufficientApprovals();
        }

        if (proposalId != latestApprovedProposalId) {
            revert ProposalSuperseded();
        }

        if (proposal.baseVersion != upgradeVersion) {
            revert StaleProposal();
        }

        _checkProposalIntegrity(proposalId, proposal);

        // Effects first.
        proposal.executed = true;
        upgradeVersion++;

        // Emit before the external call.
        // If the external call reverts, this event and all state
        // changes are rolled back by the EVM.
        emit UpgradeExecuted(proposalId, proposal.implementation, upgradeVersion);

        // The gate owns ProxyAdmin.
        // Initialization data is fixed at proposal creation.
        ProxyAdmin(proxyAdmin)
            .upgradeAndCall(ITransparentUpgradeableProxy(proxy), proposal.implementation, proposalInitData[proposalId]);
    }

    // ------------------------------------------------------------
    // Internal proposal validation
    // ------------------------------------------------------------

    function _getProposal(uint256 proposalId) internal view returns (Proposal storage proposal) {
        proposal = proposals[proposalId];

        if (proposal.implementation == address(0)) {
            revert ProposalNotFound();
        }
    }

    function _requireReviewable(uint256 proposalId, Proposal storage proposal) internal view {
        if (proposal.executed) {
            revert AlreadyExecuted();
        }

        if (proposal.cancelled) {
            revert AlreadyCancelled();
        }

        if (proposal.rejected) {
            revert AlreadyRejected();
        }

        if (proposal.baseVersion != upgradeVersion) {
            revert StaleProposal();
        }

        if (latestApprovedProposalId != 0 && proposalId < latestApprovedProposalId) {
            revert ProposalSuperseded();
        }
    }

    function _checkProposalIntegrity(uint256 proposalId, Proposal storage proposal) internal view {
        if (proposal.implementation.codehash != proposal.implementationCodeHash) {
            revert InvalidImplementation();
        }

        if (keccak256(proposalInitData[proposalId]) != proposal.initDataHash) {
            revert EmptyInitializationData();
        }
    }

    // ------------------------------------------------------------
    // Read-only helper
    // ------------------------------------------------------------

    function isProposalExecuted(uint256 proposalId) external view returns (bool) {
        return proposals[proposalId].executed;
    }
}