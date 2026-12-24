# UpgradeGate

**An upgrade authorization system for upgradeable smart contracts, requiring reviewer approval before an implementation can be changed.**

UpgradeGate is a Solidity smart contract system that adds an upgrade-specific review process to upgradeable contracts. Before an existing proxy can use a new implementation, at least two of three designated reviewer addresses must approve the exact proposed implementation.

Each approval is bound to the implementation address, its deployed bytecode hash, and the initialization data. If the proposed implementation or initialization data changes, the proposal cannot be executed using the previous approvals.

The project is built with Solidity, Foundry, and OpenZeppelin Contracts.

---

## Table of Contents

- [Problem](#problem)
- [How UpgradeGate Works](#how-upgradegate-works)
- [Architecture](#architecture)
- [Roles and Permissions](#roles-and-permissions)
- [Proposal Lifecycle](#proposal-lifecycle)
- [Approval and Cancellation Rules](#approval-and-cancellation-rules)
- [Security Features](#security-features)
- [Security Assumptions and Limitations](#security-assumptions-and-limitations)
- [Technology Stack](#technology-stack)
- [Project Structure](#project-structure)
- [Requirements](#requirements)
- [Installation](#installation)
- [Running the Project](#running-the-project)
- [Running the Demonstration](#running-the-demonstration)
- [Storage Layout Validation](#storage-layout-validation)
- [Testing](#testing)
- [Development Status](#development-status)
- [License](#license)

---

## Problem

Upgradeable smart contracts allow developers to replace implementation code while retaining the contract's address and stored state.

However, upgrade authority creates a significant trust assumption: whoever controls the upgrade mechanism may be able to change the code used by the contract.

A compromised or misused upgrade authority could introduce unintended or malicious behavior.

UpgradeGate addresses this problem by requiring a separate review process before an implementation upgrade can be executed.

It is designed to make upgrade authorization more deliberate, reviewable, and auditable.

## How UpgradeGate Works

UpgradeGate uses three designated reviewer addresses and a two-out-of-three approval threshold.

The process is:

1. The admin proposes a new implementation.
2. UpgradeGate records the implementation address and its deployed bytecode hash.
3. UpgradeGate records the initialization data and its hash.
4. Reviewers inspect the proposed upgrade independently.
5. At least two of the three reviewers must approve the proposal.
6. The admin can execute the upgrade only after the required approvals are obtained.
7. UpgradeGate performs the proxy upgrade through its controlled `ProxyAdmin`.

A proposal must still be valid when executed. It cannot be executed if it has been rejected, cancelled, superseded, already executed, or made stale by a previous upgrade.

**Important:** Reviewer approval means the required reviewer addresses approved the recorded proposal. It does not prove that the implementation is secure or free from vulnerabilities.

## Architecture

UpgradeGate uses the OpenZeppelin Transparent Proxy architecture.

A proxy is a permanent front door; the code behind it can be replaced.

The proxy holds the contract's state and delegates function execution to its current implementation.

UpgradeGate deploys and controls the proxy's `ProxyAdmin`. The `ProxyAdmin` owner is the UpgradeGate contract, not the admin's externally owned account.

This means the admin cannot simply call the `ProxyAdmin` to bypass the approval process.

### Main components

| Component | Responsibility |
|---|---|
| `UpgradeGate` | Manages proposals, reviewer approvals, cancellations, and authorized upgrades. |
| `UpgradeGateProxy` | Extends the OpenZeppelin transparent proxy and exposes read-only proxy information. |
| `VaultV1` | Initial implementation used to demonstrate proxy deployment and storage. |
| `VaultV2` | New implementation used to demonstrate an approved upgrade and storage preservation. |
| `ProxyAdmin` | Performs the implementation upgrade and is owned by UpgradeGate. |

### Upgrade flow

```text
                 Admin
                   |
                   | Proposes implementation
                   v
              UpgradeGate
                   |
                   | Records proposal
                   | implementation address
                   | bytecode hash
                   | initialization data hash
                   v
             Three Reviewers
                   |
             2 of 3 approvals
                   |
                   v
              UpgradeGate
                   |
                   | Authorized upgrade
                   v
               ProxyAdmin
                   |
                   v
             Transparent Proxy
                   |
                   | Uses new implementation
                   v
               VaultV2
```

The proxy address and its stored state remain in place while the implementation changes.

## Roles and Permissions

### Admin

The admin:

- Deploys and configures the initial proxy.
- Proposes new implementations.
- Executes approved upgrades.

The admin cannot approve or reject proposals unless separately designated as a reviewer, which the constructor explicitly prevents.

The admin cannot directly control the `ProxyAdmin` to bypass UpgradeGate.

### Reviewers

There are three designated reviewer addresses.

Reviewers can:

- Approve proposals.
- Reject proposals.
- Vote to cancel proposals.

Two approvals are required for a proposal to become approved.

Two rejection votes make a proposal rejected.

Two cancellation votes permanently cancel a proposal.

The three reviewer addresses must be nonzero, unique, and different from the admin address.

The contract verifies addresses and votes. It cannot prove that the addresses belong to three different people or organizations.

### ProxyAdmin

The `ProxyAdmin` is owned by UpgradeGate.

It is responsible for performing the actual implementation change through OpenZeppelin's transparent proxy upgrade mechanism.

## Proposal Lifecycle

Each proposal records:

- Proposal ID.
- Proposed implementation address.
- Implementation bytecode hash.
- Initialization data hash.
- Base upgrade version.
- Approval count.
- Rejection count.
- Cancellation count.
- Execution and terminal-state information.

### Latest-approved-proposal policy

UpgradeGate tracks the latest approved proposal.

A newer proposal does not automatically invalidate an older proposal merely because it was created.

For example:

- Proposal V2 is approved but not executed.
- The admin creates proposal V3.
- While V3 is pending, V2 remains eligible for execution.
- If V3 is rejected or cancelled before approval, V2 remains eligible.
- If V3 reaches the approval threshold, V2 is superseded immediately.
- If V3 is later cancelled, V2 does not become valid again.

The admin must create a new proposal and obtain fresh approvals if the latest approved proposal is cancelled.

This policy avoids invalidating an approved proposal simply because another proposal was submitted, while ensuring that a newer approved proposal takes precedence.

### Version tracking

Every proposal records the upgrade version that was current when it was created.

The initial proxy configuration starts at version 1.

After a successful upgrade, the version increments.

A proposal based on an older version cannot be approved or executed after another upgrade has changed the current version.

This prevents an outdated proposal from being executed against a newer implementation state.

## Approval and Cancellation Rules

| Action | Requirement |
|---|---|
| Approve proposal | One vote per reviewer per proposal |
| Approve successfully | Two approvals |
| Reject proposal | Two rejection votes |
| Cancel proposal | Two cancellation votes |
| Execute upgrade | Admin, two approvals, and all proposal validity checks |

### Rejection

Two rejection votes make a proposal terminally rejected.

A rejected proposal cannot be executed or cancelled.

A new attempt requires a new proposal.

### Cancellation

Any two designated reviewers can cancel an eligible proposal.

Cancellation is permanent.

A reviewer cannot cast more than one cancellation vote for the same proposal.

Cancellation votes are tracked separately from approval and rejection votes. A reviewer who has already approved or rejected a proposal may still participate in its cancellation process.

An executed, rejected, cancelled, or superseded proposal cannot be cancelled.

## Security Features

### 1. Two-out-of-three reviewer approval

A proposal requires at least two reviewer approvals before execution.

### 2. Implementation-bound approvals

Each proposal records the implementation address and its deployed bytecode hash.

If the implementation's code hash no longer matches the recorded hash, the proposal cannot be executed.

This prevents approvals for one implementation from being reused for different deployed code at the same address.

### 3. Initialization-data binding

The proposal stores the initialization data and its hash.

This binds reviewer approval to the initialization operation that will be performed during the upgrade.

### 4. Explicit proposal IDs

Reviewers must approve, reject, and cancel using an explicit proposal ID.

This avoids ambiguity that could arise if a reviewer intended to vote on one proposal but a newer proposal became active before the transaction was processed.

### 5. Version-based stale proposal protection

Each proposal records its base upgrade version.

After an upgrade succeeds, proposals created against the previous version become stale and cannot be approved or executed.

### 6. Controlled ProxyAdmin ownership

The `ProxyAdmin` is owned by UpgradeGate.

The admin and vault owner cannot directly use the `ProxyAdmin` to bypass the review process.

### 7. Reentrancy protection

Sensitive functions use a reentrancy guard.

During upgrade execution, the proposal is marked executed and the version is incremented before the external upgrade call.

If the upgrade or initialization call reverts, the entire transaction reverts, including the state changes and emitted events.

### 8. Event-based audit trail

UpgradeGate emits events for important operations, including:

- Initial proxy configuration.
- Upgrade proposals.
- Reviewer votes.
- Proposal approvals.
- Proposal rejections.
- Cancellation votes.
- Proposal cancellations.
- Successful upgrade execution.

These events provide an on-chain record of the upgrade authorization process.

## Security Assumptions and Limitations

UpgradeGate is an authorization mechanism, not an automated smart contract security auditor.

Its guarantees depend on the security of its implementation, the proxy architecture, and the operational security of its controlling keys.

### Reviewer collusion or key compromise

If two reviewer keys are compromised or controlled by colluding parties, they can satisfy the approval threshold.

The two-out-of-three rule reduces dependence on a single reviewer but does not eliminate collusion or key-compromise risks.

### Admin key loss

Only the admin can create new proposals and execute upgrades.

If the admin key is lost, new proposals cannot be created and approved upgrades cannot be executed.

### Reviewer key loss

If enough reviewer keys are lost, the required approval or cancellation thresholds may become impossible to reach.

This can prevent future upgrades or cancellations.

### Initial implementation trust

The initial implementation is selected by the admin during proxy configuration.

The initial implementation does not go through the subsequent two-out-of-three proposal approval process.

The initial deployment therefore remains an important trust assumption.

### Upgrade implementation safety

Reviewer approval does not establish that the proposed implementation is safe.

Reviewers should inspect implementation code, initialization logic, access control, external calls, and storage compatibility before approving.

### Storage layout compatibility

UpgradeGate does not automatically enforce storage layout compatibility.

Storage layout must be checked separately before an upgrade is approved and executed.

The repository includes both a basic storage-layout comparison script and an OpenZeppelin upgrade validation workflow.

### Initialization safety

Initialization functions can introduce security risks if they are incorrectly designed.

Reviewers should inspect initialization logic and verify that the intended initialization data is correct.

### No automatic recovery mechanism

UpgradeGate does not provide automatic reviewer replacement, admin recovery, or emergency key rotation.

Loss of required authorization keys can prevent future upgrades.

### Not audited

This project is an educational and experimental prototype.

It has not undergone a professional independent security audit and should not be treated as production-ready financial infrastructure.

## Technology Stack

- Solidity `^0.8.24`
- Foundry
- OpenZeppelin Contracts `v5.7.0`
- OpenZeppelin Contracts Upgradeable `v5.7.0`
- OpenZeppelin Upgrades Core for storage-layout validation

## Project Structure

```text
upgrade-gate/
│
├── src/
│   ├── UpgradeGate.sol
│   ├── UpgradeGateProxy.sol
│   ├── VaultV1.sol
│   ├── VaultV2.sol
│   └── VaultV2Bad.sol
│
├── test/
│   ├── UpgradeGate.t.sol
│   ├── UpgradeGateSecurity.t.sol
│   ├── Probe.t.sol
│   └── Demo.t.sol
│
├── scripts/
│   └── check-storage-layout.sh
│
├── lib/
│   ├── forge-std/
│   ├── openzeppelin-contracts/
│   └── openzeppelin-contracts-upgradeable/
│
├── foundry.toml
├── Makefile
└── README.md
```

`VaultV2Bad.sol` is an intentionally incompatible implementation used to test the storage-layout validation workflow. It is not intended to be deployed.

## Requirements

Install the following tools:

- Git
- Foundry
- Node.js and npm (for OpenZeppelin Upgrades Core validation)

Check your installations:

```bash
git --version
forge --version
node --version
npm --version
```

## Installation

Clone the repository:

```bash
git clone <YOUR_REPOSITORY_URL>
cd upgrade-gate
```

Install the pinned OpenZeppelin dependencies:

```bash
forge install OpenZeppelin/openzeppelin-contracts@v5.7.0
forge install OpenZeppelin/openzeppelin-contracts-upgradeable@v5.7.0
```

Install Foundry's standard library if it is not already present:

```bash
forge install foundry-rs/forge-std
```

Build the project:

```bash
forge build
```

The repository uses the following dependency remappings in `foundry.toml`:

```toml
[profile.default]
src = "src"
out = "out"
libs = ["lib"]

remappings = [
    "@openzeppelin/contracts/=lib/openzeppelin-contracts/contracts/",
    "@openzeppelin/contracts-upgradeable/=lib/openzeppelin-contracts-upgradeable/contracts/",
]

build_info = true
extra_output = ["storageLayout"]
```

## Running the Project

### Build

```bash
forge build
```

### Run all tests

```bash
forge test -vv
```

### Run the demonstration test

```bash
forge test --match-path test/Demo.t.sol -vv
```

### Run the storage-layout check

```bash
./scripts/check-storage-layout.sh VaultV1 VaultV2
```

### Run the complete project check

```bash
make check
```

The `make check` target runs:

1. Solidity compilation.
2. Storage-layout compatibility check.
3. Foundry test suite.

## Running the Demonstration

UpgradeGate includes a runnable local demonstration in `test/Demo.t.sol`.

The demonstration walks through the complete upgrade lifecycle:

1. Deploy and configure a proxy using `VaultV1`.
2. Store a value in the proxy.
3. Have the admin propose `VaultV2`.
4. Attempt execution with one reviewer approval and verify that it is rejected.
5. Obtain a second reviewer approval and execute the upgrade.
6. Verify that the proxy now uses `VaultV2`, the existing vault data is preserved, and the new V2 feature is initialized.

Run it from the project root:

```bash
forge test --match-path test/Demo.t.sol -vv
```

### Demonstration result

The demonstration has been run successfully.

Verified behavior includes:

- Initial proxy deployment.
- Initial upgrade version of 1.
- Storage of the value `12345`.
- Rejection of execution with only one reviewer approval.
- Successful execution after the second approval.
- Upgrade version increment from 1 to 2.
- Preservation of the stored value and vault owner.
- Initialization of the V2 feature with the value `777`.

The demonstration runs locally using Foundry. It does not require a public testnet or real funds.

## Storage Layout Validation

Upgradeable contracts must preserve storage compatibility between implementation versions.

If storage variables are reordered, removed, or changed incompatibly, existing proxy storage may be interpreted incorrectly after an upgrade.

This repository includes two validation approaches.

### 1. Basic storage-layout comparison

Run:

```bash
./scripts/check-storage-layout.sh VaultV1 VaultV2
```

Expected successful output:

```text
PASS: VaultV2 keeps the storage layout of VaultV1
```

The repository also includes `VaultV2Bad.sol`, an intentionally incompatible implementation used to test the checker.

Run:

```bash
./scripts/check-storage-layout.sh VaultV1 VaultV2Bad
```

The expected result is a failure because the test implementation changes the order of existing storage variables.

The script performs a basic comparison of storage entries. It is not a complete replacement for OpenZeppelin's upgrade validation and may not cover every complex storage structure or inheritance pattern.

### 2. OpenZeppelin upgrade validation

The project also uses OpenZeppelin Upgrades Core for more comprehensive validation.

First, rebuild with build information and storage layout enabled:

```bash
forge clean
forge build
```

Then run:

```bash
npx @openzeppelin/upgrades-core validate out/build-info --contract VaultV2 --reference VaultV1
```

A successful validation reports that `VaultV2` is compatible with `VaultV1`.

**Important:** Storage-layout validation is a separate development-time check. UpgradeGate does not automatically run or enforce this validation when reviewers approve or execute a proposal.

Reviewers and developers must perform the validation before authorizing an upgrade.

## Testing

The Foundry tests cover the main functionality and security properties of UpgradeGate.

Test coverage includes:

- Initial proxy configuration.
- Prevention of repeated proxy configuration.
- Admin access restrictions.
- Reviewer validation.
- Approval threshold enforcement.
- Duplicate vote prevention.
- Proposal rejection.
- Proposal cancellation.
- Latest-approved-proposal behavior.
- Stale proposal protection.
- Explicit proposal ID handling.
- Implementation code hash validation.
- ProxyAdmin ownership.
- Prevention of direct unauthorized upgrades.
- Storage preservation.
- Upgrade initialization.
- Atomic rollback when initialization fails.
- Reentrancy protection.
- The complete local upgrade demonstration.

Run the complete suite:

```bash
forge test -vv
```

Run a specific test file:

```bash
forge test --match-path test/UpgradeGate.t.sol -vv
```

```bash
forge test --match-path test/UpgradeGateSecurity.t.sol -vv
```

```bash
forge test --match-path test/Probe.t.sol -vv
```

```bash
forge test --match-path test/Demo.t.sol -vv
```

## Development Status

UpgradeGate is an educational smart contract prototype.

Implemented functionality includes:

- Transparent proxy deployment.
- UpgradeGate-controlled ProxyAdmin ownership.
- Three designated reviewer addresses.
- Two-out-of-three approval threshold.
- Proposal-specific approval and rejection.
- Proposal cancellation by two reviewers.
- Implementation and initialization-data binding.
- Latest-approved-proposal tracking.
- Upgrade version tracking.
- Reentrancy protection.
- Upgrade execution through ProxyAdmin.
- Event-based audit trail.
- Foundry unit and security tests.
- Local end-to-end demonstration.
- Storage-layout validation scripts and OpenZeppelin validation.

The project is not independently audited and is not presented as production-ready.

## License

The source files use the MIT SPDX license identifier.

See the repository's `LICENSE` file for the applicable license terms.