// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {UpgradeGate} from "../src/UpgradeGate.sol";
import {VaultV3} from "../src/VaultV3.sol";

contract ProposeV3 is Script {
    address constant GATE =
        0xa2e8792775De0EE93346D5f609E40E09AF5C8ca9;

    function run() external {
        uint256 adminPrivateKey =
            uint256(vm.envBytes32("ADMIN_PRIVATE_KEY"));

        UpgradeGate gate = UpgradeGate(GATE);

        bytes memory initData =
            abi.encodeCall(VaultV3.initializeV3, (uint256(999)));

        vm.startBroadcast(adminPrivateKey);

        uint256 proposalId = gate.proposeUpgrade(
            0xe93034a96177007624709c3FCA6ee924288296D2,
            initData
        );

        vm.stopBroadcast();

        console2.log("V3 proposal submitted.");
        console2.log("Proposal ID:", proposalId);
        console2.log("Implementation:", address(0xe93034a96177007624709c3FCA6ee924288296D2));
        console2.log("Initialization value:", uint256(999));
    }
}
