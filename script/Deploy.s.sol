// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {UpgradeGate} from "../src/UpgradeGate.sol";
import {VaultV1} from "../src/VaultV1.sol";
import {VaultV2} from "../src/VaultV2.sol";

contract Deploy is Script {
    function run() external {
        uint256 adminPrivateKey = uint256(
            vm.envBytes32("ADMIN_PRIVATE_KEY")
        );

        address[3] memory reviewers = [
            vm.envAddress("REVIEWER1"),
            vm.envAddress("REVIEWER2"),
            vm.envAddress("REVIEWER3")
        ];

        address vaultOwner = vm.envAddress("VAULT_OWNER");

        vm.startBroadcast(adminPrivateKey);

        UpgradeGate gate = new UpgradeGate(reviewers);

        VaultV1 implementationV1 = new VaultV1();
        VaultV2 implementationV2 = new VaultV2();

        gate.configureProxy(
            address(implementationV1),
            abi.encodeCall(VaultV1.initialize, (vaultOwner))
        );

        vm.stopBroadcast();

        console2.log("Deployment completed successfully.");
        console2.log("Admin:", gate.admin());
        console2.log("Vault owner:", vaultOwner);

        console2.log("Reviewer 1:", reviewers[0]);
        console2.log("Reviewer 2:", reviewers[1]);
        console2.log("Reviewer 3:", reviewers[2]);

        console2.log("UpgradeGate:", address(gate));
        console2.log("Proxy:", gate.proxy());
        console2.log("ProxyAdmin:", gate.proxyAdmin());

        console2.log("VaultV1:", address(implementationV1));
        console2.log("VaultV2:", address(implementationV2));

        console2.log("Initial version:", gate.upgradeVersion());
    }
}