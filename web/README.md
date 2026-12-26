# UpgradeGate

**UpgradeGate is a smart contract upgrade authorization system that requires approval from at least two of three designated reviewers before an upgradeable contract can install a new implementation.**

Each approval is bound to the exact proposed implementation, its runtime code hash, and its initialization data. If the proposal changes, the previous approvals cannot authorize the changed proposal.

UpgradeGate is an educational MVP demonstrating controlled smart contract upgrades using Solidity, Foundry, OpenZeppelin, Next.js, Wagmi, Viem, and MetaMask.

**Repository:** https://github.com/RuqiaKassaw1798/upgrade-gate

## Features

- **2-of-3 reviewer approval:** Three designated reviewer addresses are configured, and at least two must approve a proposal.
- **Implementation integrity:** Proposals record the implementation address and runtime code hash.
- **Initialization data integrity:** Approval is bound to the initialization calldata hash.
- **Explicit proposal voting:** Reviewers approve or reject a specific proposal ID.
- **Proposal cancellation:** Two reviewers can permanently cancel a proposal.
- **Proposal versioning:** Proposals are associated with the upgrade version at which they were created.
- **Superseded proposal protection:** A newer approved proposal invalidates older approved proposals.
- **Controlled execution:** Only the administrator can execute a proposal after the approval threshold is reached.
- **ProxyAdmin ownership:** UpgradeGate owns the OpenZeppelin ProxyAdmin contract.
- **Audit events:** Proposal creation, reviewer decisions, cancellations, and upgrade execution are recorded on-chain.
- **MetaMask integration:** The frontend supports wallet connection and Sepolia transactions.
- **Storage validation:** A script checks that the V2 implementation preserves the expected V1 storage layout.

## Architecture

UpgradeGate uses an OpenZeppelin Transparent Upgradeable Proxy architecture.

```text
                    Administrator
                          |
                          v
                     UpgradeGate
                          |
             +------------+------------+
             |                         |
             v                         v
       Proposal logic             ProxyAdmin
             |                         |
             |                    Owns Proxy
             |                         |
             +-------------------------+
                                       |
                                       v
                              Transparent Proxy
                                       |
                              +--------+--------+
                              |                 |
                              v                 v
                           VaultV1           VaultV2
```

### Main components

| Component | Responsibility |
|---|---|
| `UpgradeGate.sol` | Manages proposals, reviewer decisions, authorization, and execution. |
| `UpgradeGateProxy.sol` | Transparent upgradeable proxy with implementation and admin inspection functions. |
| `VaultV1.sol` | Initial implementation of the example vault. |
| `VaultV2.sol` | Updated implementation with an additional feature value. |
| `Deploy.s.sol` | Deploys the contracts and configures the initial proxy. |
| `web/` | Next.js dashboard for administrators and reviewers. |

### Roles

**Administrator**
- Proposes new implementations.
- Executes proposals after sufficient reviewer approval.
- Cannot approve or reject proposals unless separately configured as a reviewer, which the constructor prevents for the configured administrator.

**Reviewers**
- Three addresses are configured during deployment.
- Each reviewer can approve or reject a proposal.
- Any two reviewers can cancel an eligible proposal.
- The administrator cannot replace reviewer decisions.

**Vault owner**
- Controls the example vault's application-level functionality.
- Is separate from the UpgradeGate administrator and ProxyAdmin owner.

## Upgrade workflow

1. The administrator submits a proposal containing the implementation address and initialization calldata.
2. UpgradeGate records the implementation code hash, initialization data hash, and current upgrade version.
3. Reviewers inspect the proposal and independently approve or reject its proposal ID.
4. Two approvals make the proposal eligible for execution.
5. The administrator executes the approved proposal.
6. UpgradeGate verifies the proposal state, version, implementation code hash, and initialization data integrity.
7. ProxyAdmin installs the implementation and executes its initialization call.
8. The upgrade version increments after successful execution.

The upgrade and initialization are performed in one transaction.

### Proposal lifecycle

| Status | Meaning |
|---|---|
| Pending | Waiting for reviewer decisions. |
| Approved | Has reached the required approval threshold. |
| Rejected | Has reached the rejection threshold. |
| Cancelled | Has received the required cancellation votes. |
| Executed | The upgrade was successfully executed. |
| Stale | The proposal targets an earlier upgrade version. |
| Superseded | A newer proposal has reached the approval threshold. |

A newer proposal does not invalidate an older proposal merely by being created. It becomes superseding only after receiving the required approvals.

## Technology stack

**Smart contracts**
- Solidity `^0.8.24`
- Foundry
- OpenZeppelin Contracts

**Frontend**
- Next.js
- React
- TypeScript
- Wagmi
- Viem
- MetaMask

**Networks**
- Anvil for local development
- Sepolia for the deployed demonstration

## Project structure

```text
upgrade-gate/
├── src/
│   ├── UpgradeGate.sol
│   ├── UpgradeGateProxy.sol
│   ├── VaultV1.sol
│   ├── VaultV2.sol
│   └── VaultV2Bad.sol    # deliberately incompatible, for storage tests
├── script/
│   └── Deploy.s.sol
├── test/
│   ├── Audit.t.sol
│   ├── Demo.t.sol
│   ├── Probe.t.sol
│   ├── UpgradeGate.t.sol
│   └── UpgradeGateSecurity.t.sol
├── scripts/
│   └── check-storage-layout.sh
├── web/
│   ├── app/
│   │   ├── abi/
│   │   ├── contracts.ts
│   │   ├── page.tsx
│   │   └── providers.tsx
│   └── package.json
├── foundry.toml
└── README.md
```

## Getting started

### Requirements

- Git
- Foundry
- Node.js and npm
- Bash
- jq
- MetaMask for frontend wallet interaction

### 1. Clone the repository

```bash
git clone --recursive https://github.com/RuqiaKassaw1798/upgrade-gate.git
cd upgrade-gate
```

### 2. Install Solidity dependencies

```bash
forge install
```

If dependencies are already included in the repository, this step may not be necessary.

### 3. Build the contracts

```bash
forge build
```

### 4. Run the tests

```bash
forge test -vv
```

### 5. Validate storage layout

```bash
bash scripts/check-storage-layout.sh VaultV1 VaultV2
```

The script checks whether the V2 implementation preserves the expected top-level storage layout of V1.

### 6. Run the complete checks

```bash
make check
```

### OpenZeppelin upgrade validation

```bash
forge clean && forge build
npx @openzeppelin/upgrades-core@1.48.0 validate out/build-info --contract VaultV2 --reference VaultV1
```

This is a separate manual check. UpgradeGate does not enforce it on-chain.

### Terminal demonstration

```bash
forge test --match-path test/Demo.t.sol -vv
```

## Local development with Anvil

### 1. Start a fresh local node

```bash
anvil
```

### 2. Deploy the contracts

In a second terminal, from the project root, use the keys and addresses that Anvil prints:

```bash
export ADMIN_PRIVATE_KEY=<account 0 private key>
export VAULT_OWNER=<account 0 address>
export REVIEWER1=<account 1 address>
export REVIEWER2=<account 2 address>
export REVIEWER3=<account 3 address>
forge script script/Deploy.s.sol:Deploy --rpc-url http://127.0.0.1:8545 --broadcast
```

Anvil's keys are public. Never use them on Sepolia or any real network.

### 3. Start the frontend

The frontend uses Anvil unless `NEXT_PUBLIC_NETWORK` is `sepolia`. If `web/.env.local` is set up for Sepolia, rename it while using Anvil.

```bash
cd web
npm install
npm run dev
```

Open `http://localhost:3000` and connect MetaMask to the Anvil network (RPC `http://127.0.0.1:8545`, chain ID `31337`).

The built-in local addresses match the first deployment on a fresh node. If yours differ, update `web/app/contracts.ts`.

## Sepolia deployment

The demonstration contracts are deployed on the Sepolia testnet.

### Deployed contracts

| Contract | Address |
|---|---|
| UpgradeGate | `0xa2e8792775De0EE93346D5f609E40E09AF5C8ca9` |
| Transparent Proxy | `0x25D5c2f9bC43c82D9Bb3fc459ae7a9fBf4C2c769` |
| ProxyAdmin | `0x829110DB9Bb0a3654234E5f4723F9BB7388dc168` |
| VaultV1 | `0xE7038670f2Cbaf83537d3ebc44a87Edf5875E5be` |
| VaultV2 | `0xbc46F6deE2dBc3c056c9C814056Ded00E0Fe1970` |

### Etherscan links

- [UpgradeGate](https://sepolia.etherscan.io/address/0xa2e8792775De0EE93346D5f609E40E09AF5C8ca9)
- [Transparent Proxy](https://sepolia.etherscan.io/address/0x25D5c2f9bC43c82D9Bb3fc459ae7a9fBf4C2c769)
- [ProxyAdmin](https://sepolia.etherscan.io/address/0x829110DB9Bb0a3654234E5f4723F9BB7388dc168)
- [VaultV1](https://sepolia.etherscan.io/address/0xE7038670f2Cbaf83537d3ebc44a87Edf5875E5be)
- [VaultV2](https://sepolia.etherscan.io/address/0xbc46F6deE2dBc3c056c9C814056Ded00E0Fe1970)

### Frontend configuration

Create `web/.env.local`:

```dotenv
NEXT_PUBLIC_NETWORK=sepolia
NEXT_PUBLIC_RPC_URL=https://ethereum-sepolia-rpc.publicnode.com
NEXT_PUBLIC_GATE_ADDRESS=0xa2e8792775De0EE93346D5f609E40E09AF5C8ca9
NEXT_PUBLIC_PROXY_ADDRESS=0x25D5c2f9bC43c82D9Bb3fc459ae7a9fBf4C2c769
NEXT_PUBLIC_VAULT_V2_ADDRESS=0xbc46F6deE2dBc3c056c9C814056Ded00E0Fe1970
```

Install dependencies and start the frontend:

```bash
cd web
npm install
npm run dev
```

The dashboard will be available at:

```text
http://localhost:3000
```

For a public demonstration, deploy the `web/` application to a hosting provider such as Vercel and configure the same environment variables in its project settings.

**Important:** The contract addresses above refer to the Sepolia deployment. The frontend must use the matching Sepolia configuration.

## Running the demonstration

These steps need a deployment that is still on VaultV1. After upgrading, deploy a fresh set of contracts to repeat them.

The main demonstration follows this sequence:

1. Connect MetaMask using the administrator account.
2. Confirm that MetaMask is connected to Sepolia.
3. Enter an initial V2 feature value.
4. Submit an upgrade proposal.
5. Switch to the first designated reviewer and approve the proposal.
6. Switch to a second designated reviewer and approve the same proposal.
7. Return to the administrator account.
8. Execute the approved proposal.
9. Confirm that the proxy now uses VaultV2.
10. Verify that the upgrade version is `2` and the V2 feature value matches the proposed initialization value.

Each transaction requires wallet confirmation and Sepolia test ETH.

## Security considerations and limitations

UpgradeGate demonstrates an upgrade authorization workflow. It does not guarantee that an implementation is safe.

Important limitations include:

- **Reviewer collusion or compromise:** The approval threshold does not protect against two compromised or colluding reviewer keys.
- **Trusted initial implementation:** The initial implementation is installed during deployment without the later reviewer approval workflow. It must be trusted.
- **Implementation trust:** An approved implementation executes through `delegatecall` and can access the proxy's storage. Malicious implementation code may modify the ERC1967 implementation slot directly and bypass the intended approval process.
- **Storage compatibility:** UpgradeGate does not independently prove that a new implementation preserves storage compatibility.
- **Initialization risks:** Malicious or incorrect initialization calldata can compromise application state.
- **Code hash limitations:** A matching runtime code hash is not a complete proof of behavioral equivalence or implementation safety.
- **Governance configuration:** The system depends on the security of the administrator and reviewer keys.

The implementation includes a check for the recognized EIP-7702 delegation designator format, but this is a limited mitigation and does not establish general code safety.

The system should therefore be treated as an educational MVP and demonstration, not a production-ready security product.

## Testing coverage

The Foundry tests cover:

- Reviewer configuration validation.
- Administrator and reviewer access control.
- Approval and rejection thresholds.
- Proposal cancellation.
- Proposal supersession and version checks.
- Implementation code hash integrity.
- Initialization and upgrade execution.
- ProxyAdmin ownership.
- Direct upgrade protection through ProxyAdmin.
- Reentrancy and execution lifecycle behavior.
- Security limitations involving implementation behavior.

Run the tests with:

```bash
forge test -vv
```

The suite has 40 tests.

## Project status

UpgradeGate is an educational MVP deployed on Ethereum Sepolia. It can also run locally on Anvil. It is not a production-ready security product.

## License

This project is licensed under the MIT License.