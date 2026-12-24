
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {console2} from "forge-std/console2.sol";

import {UpgradeGate} from "../src/UpgradeGate.sol";
import {UpgradeGateProxy} from "../src/UpgradeGateProxy.sol";
import {VaultV1} from "../src/VaultV1.sol";
import {VaultV2} from "../src/VaultV2.sol";

contract DemoTest is Test {
    UpgradeGate internal gate;

    VaultV1 internal implementationV1;
    VaultV2 internal implementationV2;

    address internal reviewer1;
    address internal reviewer2;
    address internal reviewer3;
    address internal vaultOwner;

    function setUp() public {
        reviewer1 = makeAddr("reviewer1");
        reviewer2 = makeAddr("reviewer2");
        reviewer3 = makeAddr("reviewer3");
        vaultOwner = makeAddr("vaultOwner");

        address[3] memory reviewerList = [
            reviewer1,
            reviewer2,
            reviewer3
        ];

        // Deploy the UpgradeGate. This test contract is its admin.
        gate = new UpgradeGate(reviewerList);

        // Deploy both implementation contracts.
        implementationV1 = new VaultV1();
        implementationV2 = new VaultV2();

        // Configure the initial proxy using VaultV1.
        gate.configureProxy(
            address(implementationV1),
            abi.encodeCall(VaultV1.initialize, (vaultOwner))
        );
    }

    function testCompleteUpgradeDemonstration() public {
        console2.log("=== UpgradeGate Demonstration ===");

        // ----------------------------------------------------
        // Step 1: Verify the initial proxy configuration.
        // ----------------------------------------------------

        address proxyAddress = gate.proxy();

        assertTrue(proxyAddress != address(0));
        assertEq(gate.upgradeVersion(), 1);

        UpgradeGateProxy proxy = UpgradeGateProxy(payable(proxyAddress));

        assertEq(
            proxy.upgradeGateImplementation(),
            address(implementationV1)
        );

        console2.log("Step 1: VaultV1 proxy deployed.");
        console2.log("Proxy address:", proxyAddress);
        console2.log("Initial version:", gate.upgradeVersion());

        // ----------------------------------------------------
        // Step 2: Store data using VaultV1.
        // ----------------------------------------------------

        VaultV1 vault = VaultV1(proxyAddress);

        vm.prank(vaultOwner);
        vault.setValue(12345);

        assertEq(vault.value(), 12345);

        console2.log("Step 2: Stored value in VaultV1:", vault.value());

        // ----------------------------------------------------
        // Step 3: Admin proposes VaultV2.
        // ----------------------------------------------------

        uint256 proposalId = gate.proposeUpgrade(
            address(implementationV2),
            abi.encodeCall(VaultV2.initializeV2, (777))
        );

        console2.log("Step 3: VaultV2 proposed.");
        console2.log("Proposal ID:", proposalId);

        // ----------------------------------------------------
        // Step 4: One reviewer approves.
        // Execution must fail because two approvals are required.
        // ----------------------------------------------------

        vm.prank(reviewer1);
        gate.approveUpgrade(proposalId);

        console2.log("Step 4: First reviewer approved.");

        vm.expectRevert(UpgradeGate.InsufficientApprovals.selector);
        gate.executeUpgrade(proposalId);

        // Confirm that the failed attempt did not change the proxy.
        assertEq(
            proxy.upgradeGateImplementation(),
            address(implementationV1)
        );

        assertEq(gate.upgradeVersion(), 1);

        console2.log("Execution correctly rejected: only one approval.");

        // ----------------------------------------------------
        // Step 5: A second reviewer approves and admin executes.
        // ----------------------------------------------------

        vm.prank(reviewer2);
        gate.approveUpgrade(proposalId);

        console2.log("Step 5: Second reviewer approved.");

        gate.executeUpgrade(proposalId);

        assertEq(
            proxy.upgradeGateImplementation(),
            address(implementationV2)
        );

        assertEq(gate.upgradeVersion(), 2);
        assertTrue(gate.isProposalExecuted(proposalId));

        console2.log("Upgrade successfully executed.");
        console2.log("New version:", gate.upgradeVersion());

        // ----------------------------------------------------
        // Step 6: Verify storage preservation and V2 features.
        // ----------------------------------------------------

        VaultV2 upgradedVault = VaultV2(proxyAddress);

        // The value stored under V1 must survive the upgrade.
        assertEq(upgradedVault.value(), 12345);

        // The original vault owner must also be preserved.
        assertEq(upgradedVault.owner(), vaultOwner);

        // The V2 initialization must have completed.
        assertEq(upgradedVault.featureValue(), 777);

        console2.log("Step 6: Storage preservation verified.");
        console2.log("Preserved value:", upgradedVault.value());
        console2.log("Preserved owner:", upgradedVault.owner());
        console2.log("V2 feature value:", upgradedVault.featureValue());

        console2.log("=== Demonstration completed successfully ===");
    }
}
