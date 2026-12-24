// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {VaultV1} from "./VaultV1.sol";

import {ERC1967Utils} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Utils.sol";

contract VaultV2 is VaultV1 {
    uint256 public featureValue;

    bool private _v2Initialized;

    error V2AlreadyInitialized();
    error NotProxyAdmin();
    error V2NotInitialized();

    modifier onlyProxyAdmin() {
        if (msg.sender != ERC1967Utils.getAdmin()) {
            revert NotProxyAdmin();
        }
        _;
    }

    modifier onlyV2Initialized() {
        if (!_v2Initialized) {
            revert V2NotInitialized();
        }
        _;
    }

    function initializeV2(uint256 initialFeatureValue) external onlyProxyAdmin {
        if (_v2Initialized) {
            revert V2AlreadyInitialized();
        }

        _v2Initialized = true;
        featureValue = initialFeatureValue;
    }

    function setFeatureValue(uint256 newFeatureValue) external onlyV2Initialized onlyOwner {
        featureValue = newFeatureValue;
    }
}
