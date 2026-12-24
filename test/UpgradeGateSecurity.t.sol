// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";

import {UpgradeGate} from "../src/UpgradeGate.sol";
import {UpgradeGateProxy} from "../src/UpgradeGateProxy.sol";
import {VaultV1} from "../src/VaultV1.sol";
import {VaultV2} from "../src/VaultV2.sol";

import {ProxyAdmin} from "@openzeppelin/contracts/proxy/transparent/ProxyAdmin.sol";

import {ITransparentUpgradeableProxy} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

contract UpgradeGateSecurityTest is Test {
    UpgradeGate internal gate;

    VaultV1 internal implementationV1;
    VaultV2 internal implementationV2;

    address internal admin;
    address internal reviewer1;
    address internal reviewer2;
    address internal reviewer3;
    address internal vaultOwner;
    address internal outsider;

    function setUp() public {
        admin = makeAddr("admin");
        reviewer1 = makeAddr("reviewer1");
        reviewer2 = makeAddr("reviewer2");
        reviewer3 = makeAddr("reviewer3");
        vaultOwner = makeAddr("vaultOwner");
        outsider = makeAddr("outsider");

        address[3] memory reviewers = [reviewer1, reviewer2, reviewer3];

        vm.prank(admin);
        gate = new UpgradeGate(reviewers);

        implementationV1 = new VaultV1();
        implementationV2 = new VaultV2();

        vm.prank(admin);
        gate.configureProxy(address(implementationV1), abi.encodeCall(VaultV1.initialize, (vaultOwner)));
    }

    function _proposeV2() internal returns (uint256 proposalId) {
        vm.prank(admin);
        proposalId = gate.proposeUpgrade(address(implementationV2), abi.encodeCall(VaultV2.initializeV2, (777)));
    }

    function _approve(uint256 proposalId) internal {
        vm.prank(reviewer1);
        gate.approveUpgrade(proposalId);

        vm.prank(reviewer2);
        gate.approveUpgrade(proposalId);
    }

    // ------------------------------------------------------------
    // Reviewer constructor validation
    // ------------------------------------------------------------

    function testRejectsZeroAddressReviewer() public {
        address[3] memory reviewers = [reviewer1, address(0), reviewer3];

        vm.prank(admin);
        vm.expectRevert(UpgradeGate.InvalidReviewer.selector);

        new UpgradeGate(reviewers);
    }

    function testRejectsAdminAsReviewer() public {
        address[3] memory reviewers = [reviewer1, admin, reviewer3];

        vm.prank(admin);
        vm.expectRevert(UpgradeGate.InvalidReviewer.selector);

        new UpgradeGate(reviewers);
    }

    function testRejectsDuplicateReviewers() public {
        address[3] memory reviewers = [reviewer1, reviewer1, reviewer3];

        vm.prank(admin);
        vm.expectRevert(UpgradeGate.DuplicateReviewer.selector);

        new UpgradeGate(reviewers);
    }

    // ------------------------------------------------------------
    // Admin access control
    // ------------------------------------------------------------

    function testOutsiderCannotProposeUpgrade() public {
        vm.prank(outsider);
        vm.expectRevert(UpgradeGate.OnlyAdmin.selector);

        gate.proposeUpgrade(address(implementationV2), abi.encodeCall(VaultV2.initializeV2, (777)));
    }

    function testOutsiderCannotExecuteUpgrade() public {
        uint256 proposalId = _proposeV2();

        _approve(proposalId);

        vm.prank(outsider);
        vm.expectRevert(UpgradeGate.OnlyAdmin.selector);

        gate.executeUpgrade(proposalId);
    }

    // ------------------------------------------------------------
    // Reviewer access control
    // ------------------------------------------------------------

    function testOutsiderCannotApproveUpgrade() public {
        uint256 proposalId = _proposeV2();

        vm.prank(outsider);
        vm.expectRevert(UpgradeGate.NotReviewer.selector);

        gate.approveUpgrade(proposalId);
    }

    function testOutsiderCannotRejectUpgrade() public {
        uint256 proposalId = _proposeV2();

        vm.prank(outsider);
        vm.expectRevert(UpgradeGate.NotReviewer.selector);

        gate.rejectUpgrade(proposalId);
    }

    // ------------------------------------------------------------
    // Direct ProxyAdmin upgrade protection
    // ------------------------------------------------------------

    function testAdminCannotDirectlyUpgradeProxy() public {
        address deployedProxyAdmin = gate.proxyAdmin();
        address deployedProxy = gate.proxy();

        vm.prank(admin);

        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, admin));

        ProxyAdmin(deployedProxyAdmin)
            .upgradeAndCall(
                ITransparentUpgradeableProxy(deployedProxy),
                address(implementationV2),
                abi.encodeCall(VaultV2.initializeV2, (777))
            );
    }

    function testVaultOwnerCannotDirectlyUpgradeProxy() public {
        address deployedProxyAdmin = gate.proxyAdmin();
        address deployedProxy = gate.proxy();

        vm.prank(vaultOwner);

        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, vaultOwner));

        ProxyAdmin(deployedProxyAdmin)
            .upgradeAndCall(
                ITransparentUpgradeableProxy(deployedProxy),
                address(implementationV2),
                abi.encodeCall(VaultV2.initializeV2, (777))
            );
    }

    // ------------------------------------------------------------
    // Implementation integrity
    // ------------------------------------------------------------

    function testChangedImplementationCodeCannotBeExecuted() public {
        uint256 proposalId = _proposeV2();

        _approve(proposalId);

        // Replace the implementation's runtime bytecode.
        // Foundry's etch cheatcode is used only for this test.
        vm.etch(address(implementationV2), hex"60006000fd");

        vm.prank(admin);
        vm.expectRevert(UpgradeGate.InvalidImplementation.selector);

        gate.executeUpgrade(proposalId);

        // The failed execution must not change the proxy.
        assertEq(UpgradeGateProxy(payable(gate.proxy())).upgradeGateImplementation(), address(implementationV1));

        assertEq(gate.upgradeVersion(), 1);
        assertFalse(gate.isProposalExecuted(proposalId));
    }

    // ------------------------------------------------------------
    // Execution lifecycle
    // ------------------------------------------------------------

    function testProposalCannotExecuteTwice() public {
        uint256 proposalId = _proposeV2();

        _approve(proposalId);

        vm.prank(admin);
        gate.executeUpgrade(proposalId);

        assertTrue(gate.isProposalExecuted(proposalId));

        vm.prank(admin);
        vm.expectRevert(UpgradeGate.AlreadyExecuted.selector);

        gate.executeUpgrade(proposalId);

        assertEq(gate.upgradeVersion(), 2);
    }
}
