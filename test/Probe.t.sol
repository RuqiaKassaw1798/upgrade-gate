// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {UpgradeGate} from "../src/UpgradeGate.sol";
import {VaultV1} from "../src/VaultV1.sol";
import {VaultV2} from "../src/VaultV2.sol";

contract ProbeTest is Test {
    function testProbe_StrangerCannotInitializeV1Implementation() public {
        VaultV1 implementation = new VaultV1();
        address stranger = makeAddr("stranger");

        vm.expectRevert(VaultV1.AlreadyInitialized.selector);
        vm.prank(stranger);
        implementation.initialize(stranger);
    }

    function testProbe_StrangerCannotInitializeSkippedV2() public {
        address admin = makeAddr("admin");
        address r1 = makeAddr("r1");
        address r2 = makeAddr("r2");
        address r3 = makeAddr("r3");
        address vaultOwner = makeAddr("vaultOwner");
        address stranger = makeAddr("stranger");

        vm.prank(admin);
        UpgradeGate gate = new UpgradeGate([r1, r2, r3]);

        VaultV1 implementationV1 = new VaultV1();
        VaultV2 implementationV2 = new VaultV2();

        vm.prank(admin);
        gate.configureProxy(address(implementationV1), abi.encodeCall(VaultV1.initialize, (vaultOwner)));

        vm.prank(admin);
        uint256 proposalId = gate.proposeUpgrade(address(implementationV2), abi.encodeWithSignature("value()"));

        vm.prank(r1);
        gate.approveUpgrade(proposalId);

        vm.prank(r2);
        gate.approveUpgrade(proposalId);

        vm.prank(admin);
        gate.executeUpgrade(proposalId);

        // Retrieve the proxy address before setting the prank.
        address proxyAddress = gate.proxy();

        vm.expectRevert(VaultV2.NotProxyAdmin.selector);
        vm.prank(stranger);
        VaultV2(proxyAddress).initializeV2(666);

        assertEq(VaultV2(proxyAddress).featureValue(), 0);

        vm.expectRevert(VaultV2.V2NotInitialized.selector);
        vm.prank(stranger);
        VaultV2(proxyAddress).setFeatureValue(666);
    }
}
