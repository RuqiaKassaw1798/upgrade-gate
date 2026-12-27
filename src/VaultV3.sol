// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {VaultV2} from "./VaultV2.sol";

contract VaultV3 is VaultV2 {
    uint256 public v3FeatureValue;
    bool private _v3Initialized;

    error V3AlreadyInitialized();
    error V3NotInitialized();

    modifier onlyV3Initialized() {
        if (!_v3Initialized) revert V3NotInitialized();
        _;
    }

    function initializeV3(uint256 initialV3FeatureValue)
        external
        onlyProxyAdmin
    {
        if (_v3Initialized) revert V3AlreadyInitialized();

        _v3Initialized = true;
        v3FeatureValue = initialV3FeatureValue;
    }

    function setV3FeatureValue(uint256 newV3FeatureValue)
        external
        onlyV3Initialized
        onlyOwner
    {
        v3FeatureValue = newV3FeatureValue;
    }
}
