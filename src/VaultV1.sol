// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract VaultV1 {
    address public owner;
    uint256 public value;

    bool private _initialized;

    error AlreadyInitialized();
    error InvalidOwner();
    error NotOwner();

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        // Locks initialization on the implementation contract.
        // Proxy storage remains uninitialized until initialize() is
        // called through the proxy during deployment.
        _initialized = true;
    }

    modifier onlyOwner() {
        if (msg.sender != owner) {
            revert NotOwner();
        }
        _;
    }

    function initialize(address initialOwner) external {
        if (_initialized) {
            revert AlreadyInitialized();
        }

        if (initialOwner == address(0)) {
            revert InvalidOwner();
        }

        _initialized = true;
        owner = initialOwner;
    }

    function setValue(uint256 newValue) external onlyOwner {
        value = newValue;
    }
}
