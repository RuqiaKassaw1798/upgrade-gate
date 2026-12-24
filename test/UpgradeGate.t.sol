
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";

import {UpgradeGate} from "../src/UpgradeGate.sol";
import {UpgradeGateProxy} from "../src/UpgradeGateProxy.sol";
import {VaultV1} from "../src/VaultV1.sol";
import {VaultV2} from "../src/VaultV2.sol";

import {ProxyAdmin} from "@openzeppelin/contracts/proxy/transparent/ProxyAdmin.sol";

import {
    ITransparentUpgradeableProxy
} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";

// ------------------------------------------------------------
// Existing alternative implementation
// ------------------------------------------------------------

contract VaultV2Alternative is VaultV1 {
    uint256 public alternativeValue;

    bool private _alternativeInitialized;

    function initializeAlternative(uint256 initialValue) external {
        require(!_alternativeInitialized);

        _alternativeInitialized = true;
        alternativeValue = initialValue;
    }
}

// ------------------------------------------------------------
// Test-only admin contract for the reentrancy attack
// ------------------------------------------------------------

contract ReentrantAdmin {
    UpgradeGate public gate;

    uint256 public proposalId;

    function deployGate(address[3] memory reviewers_) external {
        gate = new UpgradeGate(reviewers_);
    }

    function gateAddress() external view returns (address) {
        return address(gate);
    }

    function configureProxy(
        address implementation,
        bytes calldata initializationData
    ) external {
        gate.configureProxy(implementation, initializationData);
    }

    function proposeUpgrade(
        address implementation,
        bytes calldata initializationData
    ) external returns (uint256) {
        return gate.proposeUpgrade(implementation, initializationData);
    }

    function executeUpgrade(uint256 id) external {
        proposalId = id;
        gate.executeUpgrade(id);
    }

    // This function deliberately calls the gate as its admin address.
    // During an upgrade, the reentrancy guard should reject this callback.
    function attemptReentry()
        external
        returns (bool success, bytes memory returnData)
    {
        return address(gate).call(
            abi.encodeCall(
                UpgradeGate.executeUpgrade,
                (proposalId)
            )
        );
    }
}

// ------------------------------------------------------------
// Malicious implementation
// ------------------------------------------------------------

contract ReentrantVaultV2 is VaultV1 {
    address public adminController;

    bool public reentryBlocked;

    bytes4 public reentryError;

    function initializeAttack(address controller) external {
        adminController = controller;

        (bool success, bytes memory result) =
            ReentrantAdmin(controller).attemptReentry();

        reentryBlocked = !success;

        if (result.length >= 4) {
            bytes4 selector;

            assembly {
                selector := mload(add(result, 32))
            }

            reentryError = selector;
        }
    }
}

// ------------------------------------------------------------
// Main test contract
// ------------------------------------------------------------

contract UpgradeGateTest is Test {
    UpgradeGate internal gate;

    VaultV1 internal initialImplementation;
    VaultV2 internal implementationV2;
    VaultV2Alternative internal alternativeImplementation;

    address internal admin;
    address internal reviewer1;
    address internal reviewer2;
    address internal reviewer3;
    address internal vaultOwner;

    function setUp() public {
        admin = makeAddr("admin");
        reviewer1 = makeAddr("reviewer1");
        reviewer2 = makeAddr("reviewer2");
        reviewer3 = makeAddr("reviewer3");
        vaultOwner = makeAddr("vaultOwner");

        address[3] memory reviewerList = [
            reviewer1,
            reviewer2,
            reviewer3
        ];

        vm.prank(admin);
        gate = new UpgradeGate(reviewerList);

        initialImplementation = new VaultV1();
        implementationV2 = new VaultV2();
        alternativeImplementation = new VaultV2Alternative();

        vm.prank(admin);
        gate.configureProxy(
            address(initialImplementation),
            abi.encodeCall(VaultV1.initialize, (vaultOwner))
        );
    }

    function _proposeV2() internal returns (uint256) {
        vm.prank(admin);

        return gate.proposeUpgrade(
            address(implementationV2),
            abi.encodeCall(VaultV2.initializeV2, (777))
        );
    }

    function _proposeAlternative() internal returns (uint256) {
        vm.prank(admin);

        return gate.proposeUpgrade(
            address(alternativeImplementation),
            abi.encodeCall(
                VaultV2Alternative.initializeAlternative,
                (999)
            )
        );
    }

    function _approve(
        uint256 proposalId,
        address firstReviewer,
        address secondReviewer
    ) internal {
        vm.prank(firstReviewer);
        gate.approveUpgrade(proposalId);

        vm.prank(secondReviewer);
        gate.approveUpgrade(proposalId);
    }

    function _vaultV1() internal view returns (VaultV1) {
        return VaultV1(gate.proxy());
    }

    function _proxy() internal view returns (UpgradeGateProxy) {
        return UpgradeGateProxy(payable(gate.proxy()));
    }

    // ------------------------------------------------------------
    // Initial deployment
    // ------------------------------------------------------------

    function testInitialProxyConfiguration() public view {
        assertTrue(gate.proxy() != address(0));
        assertTrue(gate.proxyAdmin() != address(0));

        assertEq(gate.upgradeVersion(), 1);

        assertEq(
            _proxy().upgradeGateImplementation(),
            address(initialImplementation)
        );

        assertEq(
            ProxyAdmin(gate.proxyAdmin()).owner(),
            address(gate)
        );

        assertEq(_vaultV1().owner(), vaultOwner);
    }

    function testProxyCannotBeConfiguredTwice() public {
        vm.prank(admin);

        vm.expectRevert(
            UpgradeGate.ProxyAlreadyConfigured.selector
        );

        gate.configureProxy(
            address(initialImplementation),
            abi.encodeCall(VaultV1.initialize, (vaultOwner))
        );
    }

    function testOnlyAdminCanConfigureProxy() public {
        vm.prank(reviewer1);

        vm.expectRevert(UpgradeGate.OnlyAdmin.selector);

        gate.configureProxy(
            address(initialImplementation),
            abi.encodeCall(VaultV1.initialize, (vaultOwner))
        );
    }

    // ------------------------------------------------------------
    // Successful upgrade
    // ------------------------------------------------------------

    function testApprovedUpgradeChangesImplementation() public {
        uint256 proposalId = _proposeV2();

        _approve(proposalId, reviewer1, reviewer2);

        vm.prank(admin);
        gate.executeUpgrade(proposalId);

        assertEq(
            _proxy().upgradeGateImplementation(),
            address(implementationV2)
        );

        assertEq(gate.upgradeVersion(), 2);
        assertTrue(gate.isProposalExecuted(proposalId));

        VaultV2 upgradedVault = VaultV2(gate.proxy());

        assertEq(upgradedVault.owner(), vaultOwner);
        assertEq(upgradedVault.featureValue(), 777);
    }

    function testUpgradePreservesExistingStorage() public {
        VaultV1 vault = _vaultV1();

        vm.prank(vaultOwner);
        vault.setValue(12345);

        uint256 proposalId = _proposeV2();

        _approve(proposalId, reviewer1, reviewer2);

        vm.prank(admin);
        gate.executeUpgrade(proposalId);

        VaultV2 upgradedVault = VaultV2(gate.proxy());

        assertEq(upgradedVault.value(), 12345);
        assertEq(upgradedVault.owner(), vaultOwner);
        assertEq(upgradedVault.featureValue(), 777);
    }

    function testOnlyVaultOwnerCanModifyVaultValue() public {
        VaultV1 vault = _vaultV1();

        vm.prank(reviewer1);
        vm.expectRevert(VaultV1.NotOwner.selector);

        vault.setValue(100);
    }

    // ------------------------------------------------------------
    // Approval and rejection
    // ------------------------------------------------------------

    function testCannotExecuteWithOneApproval() public {
        uint256 proposalId = _proposeV2();

        vm.prank(reviewer1);
        gate.approveUpgrade(proposalId);

        vm.prank(admin);

        vm.expectRevert(
            UpgradeGate.InsufficientApprovals.selector
        );

        gate.executeUpgrade(proposalId);
    }

    function testTwoApprovalsAreRequired() public {
        uint256 proposalId = _proposeV2();

        _approve(proposalId, reviewer1, reviewer2);

        vm.prank(admin);
        gate.executeUpgrade(proposalId);

        assertTrue(gate.isProposalExecuted(proposalId));
    }

    function testReviewerCannotVoteTwice() public {
        uint256 proposalId = _proposeV2();

        vm.prank(reviewer1);
        gate.approveUpgrade(proposalId);

        vm.prank(reviewer1);

        vm.expectRevert(UpgradeGate.AlreadyVoted.selector);

        gate.approveUpgrade(proposalId);
    }

    function testApprovalIsBoundToExplicitProposalId() public {
        uint256 firstProposal = _proposeV2();
        uint256 secondProposal = _proposeAlternative();

        vm.prank(reviewer1);
        gate.approveUpgrade(secondProposal);

        assertEq(
            uint256(gate.votes(secondProposal, reviewer1)),
            uint256(UpgradeGate.Vote.Approved)
        );

        assertEq(
            uint256(gate.votes(firstProposal, reviewer1)),
            uint256(UpgradeGate.Vote.None)
        );
    }

    function testTwoRejectionsMakeProposalTerminal() public {
        uint256 proposalId = _proposeV2();

        vm.prank(reviewer1);
        gate.rejectUpgrade(proposalId);

        vm.prank(reviewer2);
        gate.rejectUpgrade(proposalId);

        vm.prank(reviewer3);

        vm.expectRevert(UpgradeGate.AlreadyRejected.selector);

        gate.approveUpgrade(proposalId);
    }

    // ------------------------------------------------------------
    // Latest-approved-proposal policy
    // ------------------------------------------------------------

    function testNewPendingProposalDoesNotInvalidateOlderApproval()
        public
    {
        uint256 firstProposal = _proposeV2();

        _approve(firstProposal, reviewer1, reviewer2);

        _proposeAlternative();

        vm.prank(admin);
        gate.executeUpgrade(firstProposal);

        assertEq(gate.upgradeVersion(), 2);
        assertTrue(gate.isProposalExecuted(firstProposal));
    }

    function testNewerApprovedProposalSupersedesOlderProposal()
        public
    {
        uint256 firstProposal = _proposeV2();

        _approve(firstProposal, reviewer1, reviewer2);

        uint256 secondProposal = _proposeAlternative();

        _approve(secondProposal, reviewer1, reviewer2);

        assertEq(gate.latestApprovedProposalId(), secondProposal);

        vm.prank(admin);

        vm.expectRevert(
            UpgradeGate.ProposalSuperseded.selector
        );

        gate.executeUpgrade(firstProposal);
    }

    function testCancelledNewerApprovalDoesNotReviveOlderProposal()
        public
    {
        uint256 firstProposal = _proposeV2();

        _approve(firstProposal, reviewer1, reviewer2);

        uint256 secondProposal = _proposeAlternative();

        _approve(secondProposal, reviewer1, reviewer2);

        vm.prank(reviewer1);
        gate.cancelUpgrade(secondProposal);

        vm.prank(reviewer2);
        gate.cancelUpgrade(secondProposal);

        vm.prank(admin);

        vm.expectRevert(
            UpgradeGate.ProposalSuperseded.selector
        );

        gate.executeUpgrade(firstProposal);
    }

    // ------------------------------------------------------------
    // Cancellation
    // ------------------------------------------------------------

    function testOneCancellationVoteIsNotEnough() public {
        uint256 proposalId = _proposeV2();

        vm.prank(reviewer1);
        gate.cancelUpgrade(proposalId);

        vm.prank(reviewer2);
        gate.approveUpgrade(proposalId);

        vm.prank(reviewer3);
        gate.approveUpgrade(proposalId);

        assertEq(gate.latestApprovedProposalId(), proposalId);
    }

    function testTwoCancellationVotesCancelProposal() public {
        uint256 proposalId = _proposeV2();

        vm.prank(reviewer1);
        gate.cancelUpgrade(proposalId);

        vm.prank(reviewer2);
        gate.cancelUpgrade(proposalId);

        vm.prank(admin);

        vm.expectRevert(UpgradeGate.AlreadyCancelled.selector);

        gate.executeUpgrade(proposalId);
    }

    function testReviewerCannotCancelTwice() public {
        uint256 proposalId = _proposeV2();

        vm.prank(reviewer1);
        gate.cancelUpgrade(proposalId);

        vm.prank(reviewer1);

        vm.expectRevert(
            UpgradeGate.AlreadyCancellationVoted.selector
        );

        gate.cancelUpgrade(proposalId);
    }

    // ------------------------------------------------------------
    // Version and stale proposal protection
    // ------------------------------------------------------------

    function testProposalBasedOnOldVersionBecomesStale() public {
        uint256 firstProposal = _proposeV2();
        uint256 secondProposal = _proposeAlternative();

        _approve(firstProposal, reviewer1, reviewer2);

        vm.prank(admin);
        gate.executeUpgrade(firstProposal);

        assertEq(gate.upgradeVersion(), 2);

        vm.prank(reviewer1);

        vm.expectRevert(UpgradeGate.StaleProposal.selector);

        gate.approveUpgrade(secondProposal);
    }

    // ------------------------------------------------------------
    // Atomic rollback
    // ------------------------------------------------------------

    function testInitializerRevertRollsBackEntireUpgrade() public {
        bytes memory invalidInitData = hex"deadbeef";

        vm.prank(admin);

        uint256 proposalId = gate.proposeUpgrade(
            address(implementationV2),
            invalidInitData
        );

        _approve(proposalId, reviewer1, reviewer2);

        vm.prank(admin);
        vm.expectRevert();

        gate.executeUpgrade(proposalId);

        assertEq(
            _proxy().upgradeGateImplementation(),
            address(initialImplementation)
        );

        assertEq(gate.upgradeVersion(), 1);
        assertFalse(gate.isProposalExecuted(proposalId));
    }

    // ------------------------------------------------------------
    // ProxyAdmin access control
    // ------------------------------------------------------------

    function testProxyAdminIsOwnedByGate() public view {
        assertEq(
            ProxyAdmin(gate.proxyAdmin()).owner(),
            address(gate)
        );
    }

    function testOutsiderCannotUpgradeThroughProxyAdmin() public {
        uint256 proposalId = _proposeV2();

        _approve(proposalId, reviewer1, reviewer2);

        address deployedProxyAdmin = gate.proxyAdmin();
        address deployedProxy = gate.proxy();

        vm.prank(reviewer3);
        vm.expectRevert();

        ProxyAdmin(deployedProxyAdmin).upgradeAndCall(
            ITransparentUpgradeableProxy(deployedProxy),
            address(implementationV2),
            abi.encodeCall(VaultV2.initializeV2, (777))
        );
    }

    // ------------------------------------------------------------
    // Reentrancy protection
    // ------------------------------------------------------------

    function testMaliciousInitializerCannotReenterUpgradeGate()
        public
    {
        // Deploy a separate gate whose admin is a contract.
        ReentrantAdmin controller = new ReentrantAdmin();

        address[3] memory reviewerList = [
            reviewer1,
            reviewer2,
            reviewer3
        ];

        controller.deployGate(reviewerList);

        UpgradeGate controlledGate =
            UpgradeGate(controller.gateAddress());

        // Deploy initial and malicious implementations.
        VaultV1 initialVault = new VaultV1();
        ReentrantVaultV2 maliciousVault = new ReentrantVaultV2();

        // Configure the proxy through the contract admin.
        controller.configureProxy(
            address(initialVault),
            abi.encodeCall(VaultV1.initialize, (vaultOwner))
        );

        // Propose an implementation whose initializer attempts reentry.
        uint256 proposalId = controller.proposeUpgrade(
            address(maliciousVault),
            abi.encodeCall(
                ReentrantVaultV2.initializeAttack,
                (address(controller))
            )
        );

        // Obtain the required two reviewer approvals.
        vm.prank(reviewer1);
        controlledGate.approveUpgrade(proposalId);

        vm.prank(reviewer2);
        controlledGate.approveUpgrade(proposalId);

        // Execute through the contract admin.
        controller.executeUpgrade(proposalId);

        // Inspect the upgraded proxy.
        ReentrantVaultV2 upgradedVault =
            ReentrantVaultV2(controlledGate.proxy());

        // The callback must have been rejected.
        assertTrue(upgradedVault.reentryBlocked());

        assertEq(
            bytes32(upgradedVault.reentryError()),
            bytes32(UpgradeGate.ReentrantCall.selector)
        );

        // The legitimate upgrade must still have completed.
        assertEq(
            UpgradeGateProxy(payable(controlledGate.proxy()))
                .upgradeGateImplementation(),
            address(maliciousVault)
        );

        assertEq(controlledGate.upgradeVersion(), 2);
        assertTrue(controlledGate.isProposalExecuted(proposalId));
    }
}
