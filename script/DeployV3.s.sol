
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {VaultV3} from "../src/VaultV3.sol";

contract DeployV3 is Script {
    function run() external returns (VaultV3 implementation) {
        uint256 adminPrivateKey =
            uint256(vm.envBytes32("ADMIN_PRIVATE_KEY"));

        vm.startBroadcast(adminPrivateKey);

        implementation = new VaultV3();

        vm.stopBroadcast();

        console2.log("VaultV3 deployed successfully.");
        console2.log("Deployer:", vm.addr(adminPrivateKey));
        console2.log("VaultV3 implementation:", address(implementation));
    }
}
