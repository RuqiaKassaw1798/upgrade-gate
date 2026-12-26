// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {UpgradeGate} from "../src/UpgradeGate.sol";
import {VaultV1} from "../src/VaultV1.sol";
import {ERC1967Utils} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Utils.sol";

contract Harmless {
    function ping() external {}

    function who() external pure returns (uint256) {
        return 1;
    }
}

contract Swapped {
    function who() external pure returns (uint256) {
        return 666;
    }
}

contract BackdoorV1 is VaultV1 {
    function sneak(address next) external {
        ERC1967Utils.upgradeToAndCall(next, "");
    }
}

contract AuditTest is Test {
    address r1 = makeAddr("r1");
    address r2 = makeAddr("r2");

    // An EIP-7702 account can change its code later, so the gate refuses it.
    function testCannotProposeDelegatedAccount() public {
        UpgradeGate gate = new UpgradeGate([r1, r2, makeAddr("r3")]);
        gate.configureProxy(address(new VaultV1()), abi.encodeCall(VaultV1.initialize, (address(this))));
        address eoa = _delegatedAccount();

        vm.expectRevert(UpgradeGate.InvalidImplementation.selector);
        gate.proposeUpgrade(eoa, abi.encodeCall(Harmless.ping, ()));
    }

    function testCannotConfigureProxyWithDelegatedAccount() public {
        UpgradeGate gate = new UpgradeGate([r1, r2, makeAddr("r3")]);
        address eoa = _delegatedAccount();

        vm.expectRevert(UpgradeGate.InvalidImplementation.selector);
        gate.configureProxy(eoa, abi.encodeCall(Harmless.ping, ()));
    }

    function _delegatedAccount() internal returns (address) {
        (address eoa, uint256 key) = makeAddrAndKey("implementationKey");
        vm.signAndAttachDelegation(address(new Harmless()), key);
        return eoa;
    }

    // The unreviewed first implementation can carry its own upgrade function.
    function testProbe_UnreviewedV1BypassesReviewers() public {
        UpgradeGate gate = new UpgradeGate([r1, r2, makeAddr("r3")]);
        gate.configureProxy(address(new BackdoorV1()), abi.encodeCall(VaultV1.initialize, (address(this))));
        address next = address(new Swapped());
        BackdoorV1(gate.proxy()).sneak(next);
        assertEq(Swapped(gate.proxy()).who(), 666);
        assertEq(gate.nextProposalId(), 0);
    }
}