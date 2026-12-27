
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {console2} from "forge-std/console2.sol";

import {UpgradeGate} from "../src/UpgradeGate.sol";
import {UpgradeGateProxy} from "../src/UpgradeGateProxy.sol";
import {VaultV1} from "../src/VaultV1.sol";
import {VaultV2} from "../src/VaultV2.sol";
import {VaultV3} from "../src/VaultV3.sol";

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

        gate = new UpgradeGate(reviewerList);

        implementationV1 = new VaultV1();
        implementationV2 = new VaultV2();

        gate.configureProxy(
            address(implementationV1),
            abi.encodeCall(VaultV1.initialize, (vaultOwner))
        );
    }

    function testCompleteUpgradeDemonstration() public {
        console2.log("=== UpgradeGate Demonstration ===");

        address proxyAddress = gate.proxy();

        assertTrue(proxyAddress != address(0));
        assertEq(gate.upgradeVersion(), 1);

        UpgradeGateProxy proxy = UpgradeGateProxy(
            payable(proxyAddress)
        );

        assertEq(
            proxy.upgradeGateImplementation(),
            address(implementationV1)
        );

        console2.log("Step 1: VaultV1 proxy deployed.");
        console2.log("Proxy address:", proxyAddress);
        console2.log("Initial version:", gate.upgradeVersion());

        VaultV1 vault = VaultV1(proxyAddress);

        vm.prank(vaultOwner);
        vault.setValue(12345);

        assertEq(vault.value(), 12345);

        console2.log("Step 2: Stored value in VaultV1:", vault.value());

        uint256 proposalId = gate.proposeUpgrade(
            address(implementationV2),
            abi.encodeCall(VaultV2.initializeV2, (777))
        );

        console2.log("Step 3: VaultV2 proposed.");
        console2.log("Proposal ID:", proposalId);

        vm.prank(reviewer1);
        gate.approveUpgrade(proposalId);

        console2.log("Step 4: First reviewer approved.");

        vm.expectRevert(UpgradeGate.InsufficientApprovals.selector);
        gate.executeUpgrade(proposalId);

        assertEq(
            proxy.upgradeGateImplementation(),
            address(implementationV1)
        );
        assertEq(gate.upgradeVersion(), 1);

        console2.log("Execution rejected: only one approval.");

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

        console2.log("V2 upgrade successfully executed.");

        VaultV2 upgradedVault = VaultV2(proxyAddress);

        assertEq(upgradedVault.value(), 12345);
        assertEq(upgradedVault.owner(), vaultOwner);
        assertEq(upgradedVault.featureValue(), 777);

        console2.log("Step 6: V1 storage preserved.");
        console2.log("Preserved value:", upgradedVault.value());
        console2.log("Preserved owner:", upgradedVault.owner());
        console2.log("V2 feature value:", upgradedVault.featureValue());

        console2.log("=== V1 to V2 completed ===");
    }

    function testCompleteV2ToV3Upgrade() public {
        console2.log("=== V2 to V3 Upgrade Demonstration ===");

        address proxyAddress = gate.proxy();

        uint256 proposalV2 = gate.proposeUpgrade(
            address(implementationV2),
            abi.encodeCall(VaultV2.initializeV2, (777))
        );

        vm.prank(reviewer1);
        gate.approveUpgrade(proposalV2);

        vm.prank(reviewer2);
        gate.approveUpgrade(proposalV2);

        gate.executeUpgrade(proposalV2);

        VaultV2 vaultV2 = VaultV2(proxyAddress);

        vm.prank(vaultOwner);
        vaultV2.setValue(12345);

        vm.prank(vaultOwner);
        vaultV2.setFeatureValue(777);

        VaultV3 implementationV3 = new VaultV3();

        uint256 proposalV3 = gate.proposeUpgrade(
            address(implementationV3),
            abi.encodeCall(VaultV3.initializeV3, (999))
        );

        console2.log("Step 1: VaultV3 proposed.");
        console2.log("V3 proposal ID:", proposalV3);

        vm.prank(reviewer1);
        gate.approveUpgrade(proposalV3);

        console2.log("Step 2: First reviewer approved.");

        vm.expectRevert(UpgradeGate.InsufficientApprovals.selector);
        gate.executeUpgrade(proposalV3);

        assertEq(
            UpgradeGateProxy(payable(proxyAddress))
                .upgradeGateImplementation(),
            address(implementationV2)
        );

        assertEq(gate.upgradeVersion(), 2);

        console2.log("Execution rejected: only one approval.");

        vm.prank(reviewer2);
        gate.approveUpgrade(proposalV3);

        console2.log("Step 3: Second reviewer approved.");

        gate.executeUpgrade(proposalV3);

        VaultV3 upgradedVault = VaultV3(proxyAddress);

        assertEq(
            UpgradeGateProxy(payable(proxyAddress))
                .upgradeGateImplementation(),
            address(implementationV3)
        );

        assertEq(gate.upgradeVersion(), 3);
        assertTrue(gate.isProposalExecuted(proposalV3));

        assertEq(upgradedVault.owner(), vaultOwner);
        assertEq(upgradedVault.value(), 12345);
        assertEq(upgradedVault.featureValue(), 777);
        assertEq(upgradedVault.v3FeatureValue(), 999);

        console2.log("Step 4: V3 upgrade successfully executed.");
        console2.log("Final version:", gate.upgradeVersion());
        console2.log("Preserved V1 value:", upgradedVault.value());
        console2.log("Preserved owner:", upgradedVault.owner());
        console2.log("Preserved V2 feature:", upgradedVault.featureValue());
        console2.log("New V3 feature:", upgradedVault.v3FeatureValue());

        console2.log("=== V2 to V3 completed successfully ===");
    }
}
