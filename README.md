# UpgradeGate

**A reviewer-approved smart contract upgrade authorization system.**

UpgradeGate is a Solidity smart contract upgrade authorization system that requires approval from multiple reviewers before an upgradeable contract can change its implementation.

It uses a 2-of-3 reviewer approval model. Every approval is bound to the exact proposed implementation, its bytecode hash, and its initialization data.

> **Project status:** Educational security prototype. Not production-ready and not independently audited.

## Table of Contents

- [Overview](#overview)
- [Key Features](#key-features)
- [Architecture](#architecture)
- [Upgrade Authorization Process](#upgrade-authorization-process)
- [Proposal Lifecycle](#proposal-lifecycle)
- [Security Design](#security-design)
- [Security Limitations](#security-limitations)
- [Project Structure](#project-structure)
- [Requirements](#requirements)
- [Installation](#installation)
- [Running Tests](#running-tests)
- [Storage Layout Validation](#storage-layout-validation)
- [OpenZeppelin Upgrade Validation](#openzeppelin-upgrade-validation)
- [Demonstration](#demonstration)
- [Known Limitations](#known-limitations)
- [Future Improvements](#future-improvements)
- [License](#license)

## Overview

Upgradeable smart contracts allow developers to replace implementation logic while preserving the contract's existing state.

However, an unauthorized or poorly reviewed implementation upgrade can introduce serious security risks.

UpgradeGate addresses this problem by introducing a separate authorization layer between the administrator and the proxy's upgrade mechanism.

The administrator proposes an implementation, but cannot execute it without approval from at least two of the three configured reviewer keys.

The system records proposals, approvals, rejections, cancellations, and successful upgrades through on-chain events.

**Core principle:** An administrator may propose an upgrade, but reviewers must approve the exact proposed implementation before the upgrade can be executed through the gate.

## Key Features

- Three separately configured reviewer keys.
- 2-of-3 approval threshold.
- Implementation address and bytecode hash binding.
- Initialization data hash binding.
- Explicit proposal IDs to prevent proposal substitution.
- Proposal-specific approval and rejection tracking.
- Two-reviewer rejection threshold.
- Two-reviewer cancellation mechanism.
- Latest-approved-proposal policy.
- Stale proposal protection using upgrade version tracking.
- Reentrancy protection around sensitive operations.
- Atomic upgrade execution.
- Event-based audit trail.
- Storage layout validation tooling.

## Architecture

UpgradeGate uses OpenZeppelin's Transparent Upgradeable Proxy architecture.

```text
                 Administrator
                       |
                       v
                  UpgradeGate
                       |
             +---------+---------+
             |                   |
             v                   v
       Proposal System      Reviewer System
             |                   |
             |              2-of-3 Approval
             |                   |
             +---------+---------+
                       |
                       v
                  ProxyAdmin
                       |
                       v
              Transparent Proxy
                       |
                       v
               Implementation
```

### Main components

**UpgradeGate**

The authorization contract. It manages proposals, reviewer decisions, version tracking, and execution authorization.

**UpgradeGateProxy**

A TransparentUpgradeableProxy-based proxy that exposes read-only accessors for its actual ProxyAdmin and implementation addresses.

**ProxyAdmin**

The OpenZeppelin administrative contract responsible for performing authorized implementation upgrades. Its owner is UpgradeGate rather than an externally owned account.

**VaultV1 and VaultV2**

Example implementations used to demonstrate upgrades and storage preservation.

## Upgrade Authorization Process

1. The administrator proposes a new implementation.
2. UpgradeGate records the implementation address, bytecode hash, initialization data hash, and base version.
3. Reviewers inspect the proposed implementation.
4. Reviewers approve or reject the proposal using its explicit proposal ID.
5. Two approvals make the proposal eligible for execution.
6. The administrator executes the approved proposal.
7. UpgradeGate performs the upgrade through ProxyAdmin.
8. The proxy begins executing the new implementation while retaining its existing storage.

Approvals are bound to a specific proposal. Changing the proposed implementation or initialization data cannot reuse approvals from an earlier proposal.

## Proposal Lifecycle

UpgradeGate supports the following proposal outcomes:

| State | Meaning |
|---|---|
| Pending | Waiting for reviewer decisions |
| Approved | Received two approvals |
| Rejected | Received two rejection votes |
| Cancelled | Received two cancellation votes |
| Expired | Superseded by a newer approved proposal |
| Executed | Upgrade successfully completed |

### Latest-approved-proposal policy

A newer proposal does not immediately invalidate an older proposal.

An older approved proposal remains executable while a newer proposal is still pending or rejected.

However, when a newer proposal receives its second approval, the older approved proposal becomes expired.

If the newer proposal is subsequently cancelled, the older expired proposal does not become valid again. The administrator must create a new proposal and obtain fresh approvals.

### Cancellation

Any two reviewers can permanently cancel an eligible proposal before execution.

Cancellation is proposal-specific. A reviewer cannot cast multiple cancellation votes for the same proposal.

An approved proposal can be cancelled, but it cannot be rejected after reaching the approval threshold.

## Security Design

### 1. Reviewer authorization

Only the three configured reviewer addresses can approve, reject, or cancel proposals.

Two approvals are required before execution.

### 2. Implementation binding

Each proposal records:

- Implementation address.
- Implementation bytecode hash.
- Initialization data hash.

This prevents approvals from being reused for a different implementation or initialization payload.

### 3. Explicit proposal IDs

Reviewer functions require an explicit proposal ID.

This prevents a reviewer from accidentally approving whichever proposal happens to be active when their transaction executes.

### 4. Version tracking

Each proposal records the upgrade version on which it was based.

After a successful upgrade, the version increments. Proposals based on an older version become stale and cannot execute.

### 5. Atomic execution

The gate updates its execution state before calling the external upgrade mechanism.

If the upgrade or initialization call reverts, the entire transaction reverts, including the state changes and emitted events.

### 6. Proxy administration

The ProxyAdmin owner is UpgradeGate.

The administrator and vault owner cannot directly execute upgrades through ProxyAdmin.

## Security Limitations

**Approved implementations are fully trusted.**

UpgradeGate controls implementation changes through the ProxyAdmin authorization route. However, implementation code executes through `delegatecall` and can modify proxy storage, including the ERC1967 implementation slot.

Consequently, a malicious or compromised approved implementation could include its own upgrade mechanism and replace the proxy's implementation without creating a new proposal or obtaining additional reviewer approvals.

This means UpgradeGate does not guarantee that every implementation change passes through its approval process.

Reviewers must inspect proposed implementations for unauthorized upgrade mechanisms before approving them.

Other important limitations:

- The administrator and reviewer keys cannot currently be replaced.
- Reviewer approvals do not expire.
- The initial implementation is selected by the administrator without reviewer approval.
- Storage compatibility validation is performed separately and is not enforced by UpgradeGate.
- Two compromised or dishonest reviewers can approve a malicious implementation.
- The system does not prove that approved code is safe.
- The project has not undergone an independent security audit.

**This project demonstrates an upgrade authorization model. It should not be used to secure production assets.**

## Project Structure

```text
upgrade-gate/
├── src/
│   ├── UpgradeGate.sol
│   ├── UpgradeGateProxy.sol
│   ├── VaultV1.sol
│   ├── VaultV2.sol
│   └── VaultV2Bad.sol
├── test/
│   ├── Probe.t.sol
│   ├── UpgradeGate.t.sol
│   ├── UpgradeGateSecurity.t.sol
│   └── Demo.t.sol
├── scripts/
│   └── check-storage-layout.sh
├── .github/
│   └── workflows/
│       └── test.yml
├── lib/
├── foundry.toml
├── Makefile
└── README.md
```

## Requirements

- Linux or Windows with WSL.
- Git.
- Foundry (Forge).
- Solidity compiler compatible with `^0.8.24`.
- Node.js and npm (for OpenZeppelin validation).
- Bash.
- jq.
- unzip and zip (for archive management).

## Installation

Clone the repository:

```bash
git clone --recursive https://github.com/RuqiaKassaw1798/upgrade-gate.git
cd upgrade-gate
```

If submodules were not initialized during cloning:

```bash
git submodule update --init --recursive
```

Install the OpenZeppelin dependencies if setting up the project from scratch:

```bash
forge install OpenZeppelin/openzeppelin-contracts@v5.7.0
forge install OpenZeppelin/openzeppelin-contracts-upgradeable@v5.7.0
```

Install Foundry if it is not already installed:

```bash
curl -L https://foundry.paradigm.xyz | bash
foundryup
```

Build the project:

```bash
forge build
```

## Running Tests

Run the complete test suite:

```bash
forge test -vv
```

Run the demonstration test separately:

```bash
forge test --match-path test/Demo.t.sol -vv
```

Check formatting:

```bash
forge fmt --check
```

The project Makefile provides a combined verification command:

```bash
make check
```

This runs:

1. Solidity compilation.
2. Storage layout compatibility checking.
3. The complete Foundry test suite.

## Storage Layout Validation

Upgradeable contracts must preserve storage compatibility between implementation versions.

The project includes a storage layout checking script:

```bash
./scripts/check-storage-layout.sh VaultV1 VaultV2
```

Expected result:

```text
PASS: VaultV2 keeps the storage layout of VaultV1
```

The intentionally incompatible `VaultV2Bad` implementation can be used to demonstrate detection of a storage layout change:

```bash
./scripts/check-storage-layout.sh VaultV1 VaultV2Bad
```

Expected result:

```text
FAIL: VaultV2Bad changes the storage layout of VaultV1
```

The checker is a basic compatibility check. It is not a complete validator for every possible Solidity storage structure.

## OpenZeppelin Upgrade Validation

The project also uses OpenZeppelin's upgrade validation tooling.

Build with storage layout output:

```bash
forge clean
forge build
```

Run the pinned validator:

```bash
npx @openzeppelin/upgrades-core@1.48.0 validate out/build-info --contract VaultV2 --reference VaultV1
```

Expected result:

```text
SUCCESS
```

This validation is performed separately from the on-chain authorization mechanism.

## Demonstration

The demonstration test walks through a complete upgrade:

1. Deploy VaultV1 behind the proxy.
2. Store a value in VaultV1.
3. Propose VaultV2.
4. Obtain the first reviewer approval.
5. Verify that execution fails with only one approval.
6. Obtain the second reviewer approval.
7. Execute the upgrade.
8. Verify that the original stored value and owner are preserved.
9. Verify that the V2 feature is initialized.

Run:

```bash
forge test --match-path test/Demo.t.sol -vv
```

## Known Limitations

UpgradeGate is an educational prototype, not a production governance system.

It does not currently provide:

- Reviewer or administrator key rotation.
- Approval expiration or time locks.
- Automatic storage layout enforcement.
- Protection against malicious behavior inside approved implementation code.
- Independent security audit assurance.
- Automated deployment scripts.

## Future Improvements

Possible future work includes:

- Reviewer and administrator key rotation.
- Time-based approval expiration.
- Stronger protection against implementation-level upgrade bypasses.
- Automated storage layout validation in CI.
- Deployment and verification scripts.
- Independent security auditing.

## License

This project is intended to be released under the MIT License.

See the `LICENSE` file in the repository.

---

**Repository:** https://github.com/RuqiaKassaw1798/upgrade-gate

**Project:** UpgradeGate

**Status:** Educational security prototype