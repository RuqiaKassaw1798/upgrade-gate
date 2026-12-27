# UpgradeGate

**A reviewer-approved smart contract upgrade authorization system.**

[**Live Demo: https://upgrade-gate-six.vercel.app**](https://upgrade-gate-six.vercel.app)

> **Project status:** Educational security prototype deployed on Ethereum Sepolia. Not production-ready and not independently audited.

## Live Demo

**Try UpgradeGate:** [https://upgrade-gate-six.vercel.app](https://upgrade-gate-six.vercel.app)

The frontend is deployed on Vercel and connects to the UpgradeGate contracts on Ethereum Sepolia.

- **Network:** Ethereum Sepolia
- **Chain ID:** `11155111`
- **Demo:** Connect MetaMask to inspect proposals, reviewer approvals, contract versions and upgrade status.

> This is an educational prototype. Use Sepolia test ETH only. Do not use real assets.

## Overview

UpgradeGate requires approval from at least two of three reviewer keys before an upgradeable contract can change its implementation through the gate. Every approval is tied to one proposal, which fixes the implementation address, its bytecode hash and its initialization data.

Upgradeable smart contracts let developers replace implementation logic while keeping the contract's state. A poorly reviewed upgrade can introduce serious security risks.

UpgradeGate adds an authorization layer between the administrator and the proxy's upgrade mechanism. The administrator proposes an implementation but cannot execute it without reviewer approval.

## Key Features

- 2-of-3 reviewer approval, with explicit proposal IDs.
- Implementation address, bytecode hash and initialization data binding.
- Two-reviewer rejection and cancellation.
- Latest-approved-proposal policy and upgrade version tracking.
- Reentrancy protection, atomic execution and an event-based audit trail.
- V1 → V2 → V3 upgrade demonstration.
- Storage layout checking script.
- Next.js frontend with MetaMask, running on Sepolia.

## Architecture

UpgradeGate uses OpenZeppelin's Transparent Upgradeable Proxy.

```text
Administrator ──propose / execute──> UpgradeGate <──approve / reject / cancel── Reviewers
                                         │
                                         │ owns
                                         v
                                     ProxyAdmin
                                         │ upgrades
                                         v
                                  Transparent Proxy ──delegatecall──> V1 / V2 / V3
```

| Component | Role |
|---|---|
| `UpgradeGate` | Manages proposals, reviewer decisions, versions and execution |
| `UpgradeGateProxy` | Transparent proxy with read-only admin and implementation accessors |
| `ProxyAdmin` | Performs upgrades; owned by UpgradeGate |
| `VaultV1` | Stores an owner and a value |
| `VaultV2` | Adds `featureValue` |
| `VaultV3` | Adds `v3FeatureValue` |

## Upgrade Process

1. The administrator proposes a new implementation.
2. UpgradeGate records the address, bytecode hash, initialization data and current version.
3. Reviewers inspect the proposal and approve or reject its ID.
4. Two approvals make it eligible.
5. The administrator executes it.
6. UpgradeGate upgrades the proxy through ProxyAdmin. Existing storage stays in the proxy.

## Proposal Lifecycle

| State | Meaning |
|---|---|
| Pending | Waiting for reviewer decisions |
| Approved | Received two approvals |
| Rejected | Received two rejections |
| Cancelled | Received two cancellation votes |
| Superseded | A newer proposal has been approved |
| Stale | Created against an earlier upgrade version |
| Executed | Upgrade completed |

A newer proposal does not invalidate an older one just by being created. Once the newer one gets its second approval, the older one is superseded. Cancelling the newer one later does not revive it.

Any two reviewers can cancel an eligible proposal before execution. An approved proposal can be cancelled but not rejected.

## Security Design

1. **Reviewer authorization:** Only the three configured addresses can approve, reject or cancel.
2. **Implementation binding:** Approvals cannot be reused for a different implementation or payload.
3. **Explicit proposal IDs:** A reviewer cannot accidentally vote on a newer proposal.
4. **Version tracking:** Proposals made against an older version cannot execute.
5. **Atomic execution:** If the upgrade or initialization reverts, every state change is rolled back.
6. **EIP-7702 rejection:** Delegated accounts are refused as implementations, because their key holder can change the code later.
7. **Proxy administration:** The administrator and vault owner cannot upgrade through ProxyAdmin directly.

## Security Limitations

**Approved implementations are fully trusted.** They run through `delegatecall` and can write to proxy storage, including the ERC1967 implementation slot. A malicious implementation could upgrade the proxy by itself, without a proposal or approvals. UpgradeGate therefore does **not** guarantee that every implementation change passes through the gate.

- The first implementation is chosen by the administrator without reviewer approval.
- Two dishonest or compromised reviewers can approve a malicious implementation.
- Administrator and reviewer keys cannot be replaced.
- Approvals do not expire.
- Storage compatibility is checked separately, not enforced on-chain.
- A matching bytecode hash does not prove that code is safe or that its behavior cannot change.
- No independent security audit.

**Do not use this to secure production assets.**

## Sepolia Deployment

Chain ID: `11155111`

RPC: `https://ethereum-sepolia-rpc.publicnode.com`

| Contract | Address |
|---|---|
| UpgradeGate | `0xa2e8792775De0EE93346D5f609E40E09AF5C8ca9` |
| Proxy | `0x25D5c2f9bC43c82D9Bb3fc459ae7a9fBf4C2c769` |
| ProxyAdmin | `0x829110DB9Bb0a3654234E5f4723F9BB7388dc168` |
| VaultV1 | `0xE7038670f2Cbaf83537d3ebc44a87Edf5875E5be` |
| VaultV2 | `0xbc46F6deE2dBc3c056c9C814056Ded00E0Fe1970` |
| VaultV3 | `0xe93034a96177007624709c3FCA6ee924288296D2` |

### Public Roles

| Role | Public Address |
|---|---|
| Administrator | `0x6509a02a09afBEA76Fb1c515BEc09BF9b1b9f1DC` |
| Reviewer 1 | `0x83aC61A61Fb467ACf70a5EC3a7Ca83B3e26255e0` |
| Reviewer 2 | `0x7dCf945F3De4f7F33d10D3B4f640359BCdB6fbf1` |
| Reviewer 3 | `0x10dEcaEe74c2904E0e0a9E314c12F7b3112270ea` |

Never publish private keys or recovery phrases.

## Requirements

- Linux, or Windows with WSL
- Git, Foundry, Node.js and npm, Bash, jq
- MetaMask with Sepolia enabled

## Installation

```bash
git clone --recursive https://github.com/RuqiaKassaw1798/upgrade-gate.git
cd upgrade-gate
forge build
```

If the libraries are missing, run:

```bash
git submodule update --init --recursive
```

## Frontend

The dashboard shows roles, deployment details, proposals, call data and feature values. It also lets authorized users propose, approve, reject, cancel and execute upgrades.

Create `web/.env.local` with these public values:

```env
NEXT_PUBLIC_NETWORK=sepolia
NEXT_PUBLIC_RPC_URL=https://ethereum-sepolia-rpc.publicnode.com
NEXT_PUBLIC_GATE_ADDRESS=0xa2e8792775De0EE93346D5f609E40E09AF5C8ca9
NEXT_PUBLIC_PROXY_ADDRESS=0x25D5c2f9bC43c82D9Bb3fc459ae7a9fBf4C2c769
NEXT_PUBLIC_VAULT_V2_ADDRESS=0xbc46F6deE2dBc3c056c9C814056Ded00E0Fe1970
NEXT_PUBLIC_VAULT_V3_ADDRESS=0xe93034a96177007624709c3FCA6ee924288296D2
```

Then:

```bash
cd web
npm install
npm run dev
```

Open `http://localhost:3000`.

Never put a private key in this file.

## Tests

```bash
forge test -vv
forge fmt --check
make check
```

`make check` compiles, checks V1 → V2 storage and runs all tests.

Latest recorded result: **41 passed, 0 failed, 0 skipped.**

## Storage Layout Validation

```bash
./scripts/check-storage-layout.sh VaultV1 VaultV2
./scripts/check-storage-layout.sh VaultV2 VaultV3
./scripts/check-storage-layout.sh VaultV1 VaultV2Bad
```

Expected results:

- V1 → V2: PASS
- V2 → V3: PASS
- V1 → VaultV2Bad: FAIL (intentionally incompatible)

This is a basic check, not a complete validator for every Solidity storage structure.

## Demonstration

Run the local demonstration tests:

```bash
forge test --match-path test/Demo.t.sol -vv
```

The two tests show V1 → V2 and V2 → V3. Each confirms that one approval is not enough, two approvals allow execution, earlier data is preserved and the new feature is initialized.

The V3 feature value is `999`.

### Live Sepolia Demonstration

The V3 proposal has already been created on Sepolia. If it is still pending, the demonstration can follow this sequence:

1. Connect the administrator and show the current version.
2. Inspect the existing V3 proposal.
3. Approve with Reviewer 1, then Reviewer 2.
4. Switch to the administrator and execute.
5. Refresh and confirm version 3 and V3 value `999`.

If the proposal has already been executed, show the dashboard at version 3 and the Etherscan transaction history instead.

Each transaction needs Sepolia test ETH.

## Project Structure

```text
upgrade-gate/
├── src/       UpgradeGate, UpgradeGateProxy, VaultV1, VaultV2, VaultV3, VaultV2Bad
├── test/      UpgradeGate, UpgradeGateSecurity, Audit, Probe, Demo
├── script/    Deploy, DeployV3, ProposeV3
├── scripts/   check-storage-layout.sh
├── web/app/   page.tsx, contracts.ts, providers.tsx, abi/
├── foundry.toml
├── Makefile
└── README.md
```

## Future Improvements

- Key rotation and approval expiry.
- Stronger protection against implementation-level bypasses.
- Automated storage validation for every upgrade.
- Independent security audit.

## License

MIT. See [LICENSE](LICENSE).
