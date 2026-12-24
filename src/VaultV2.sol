// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {VaultV1} from "./VaultV1.sol";

contract VaultV2 is VaultV1 {
    uint256 public featureValue;

    bool private _v2Initialized;

    error V2AlreadyInitialized();

    function initializeV2(uint256 initialFeatureValue) external {
        if (_v2Initialized) {
            revert V2AlreadyInitialized();
        }

        _v2Initialized = true;
        featureValue = initialFeatureValue;
    }

    function setFeatureValue(uint256 newFeatureValue) external onlyOwner {
        featureValue = newFeatureValue;
    }
}
