// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {TransparentUpgradeableProxy} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";
import {ERC1967Utils} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Utils.sol";

contract UpgradeGateProxy is TransparentUpgradeableProxy {
    constructor(
        address implementation,
        address initialOwner,
        bytes memory initializationData
    )
        payable
        TransparentUpgradeableProxy(
            implementation,
            initialOwner,
            initializationData
        )
    {}

    function upgradeGateProxyAdmin() external view returns (address) {
        return ERC1967Utils.getAdmin();
    }

    function upgradeGateImplementation() external view returns (address) {
        return ERC1967Utils.getImplementation();
    }
}