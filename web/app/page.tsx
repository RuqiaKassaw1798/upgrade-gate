
"use client";

import {
  useCallback,
  useEffect,
  useMemo,
  useState,
  useSyncExternalStore,
} from "react";

import {
  BaseError,
  ContractFunctionRevertedError,
  decodeFunctionData,
  encodeFunctionData,
  type Abi,
  type Address,
  type Hash,
  isAddress,
  parseAbi,
} from "viem";

import {
  useAccount,
  useConnect,
  useDisconnect,
  usePublicClient,
  useSwitchChain,
  useWriteContract,
} from "wagmi";

import {
  CHAIN,
  GATE_ADDRESS,
  PROXY_ADDRESS,
  VAULT_V2_ADDRESS,
  VAULT_V3_ADDRESS,
} from "./contracts";

import gateAbiJson from "./abi/UpgradeGate.json";
import vaultV1AbiJson from "./abi/VaultV1.json";
import vaultV2AbiJson from "./abi/VaultV2.json";
import vaultV3AbiJson from "./abi/VaultV3.json";

const gateAbi = gateAbiJson as Abi;
const vaultV1Abi = vaultV1AbiJson as Abi;
const vaultV2Abi = vaultV2AbiJson as Abi;
const vaultV3Abi = vaultV3AbiJson as Abi;

const REQUIRED_APPROVALS = 2;

const proxyAbi = parseAbi([
  "function upgradeGateImplementation() view returns (address)",
]);

const simulationAbi = [
  ...gateAbi,
  ...vaultV2Abi.filter((item) => item.type === "error"),
  ...vaultV3Abi.filter((item) => item.type === "error"),
] as Abi;



function describeError(err: unknown): string {
  const isRejected = (cause: unknown): boolean =>
    cause instanceof Error &&
    (
      cause.name === "UserRejectedRequestError" ||
      cause.name === "UserDeniedSignatureError" ||
      /user (rejected|denied)/i.test(cause.message)
    );

  if (err instanceof BaseError) {
    const rejected = err.walk(isRejected);

    if (rejected) {
      return "You cancelled the transaction in MetaMask. No changes were made.";
    }

    const revert = err.walk(
      (cause) => cause instanceof ContractFunctionRevertedError,
    );

    if (revert instanceof ContractFunctionRevertedError) {
      const name = revert.data?.errorName;

      if (name) return `The contract refused: ${name}`;
    }

    return err.shortMessage;
  }

  if (isRejected(err)) {
    return "You cancelled the transaction in MetaMask. No changes were made.";
  }

  return err instanceof Error
    ? err.message
    : "The transaction failed.";
}


function describeCall(data: `0x${string}`): string {
  try {
    const { functionName, args } = decodeFunctionData({
      abi: vaultV3Abi,
      data,
    });

    return `${functionName}(${(args ?? []).map(String).join(", ")})`;
  } catch {
    try {
      const { functionName, args } = decodeFunctionData({
        abi: vaultV2Abi,
        data,
      });

      return `${functionName}(${(args ?? []).map(String).join(", ")})`;
    } catch {
      return "Unknown function: inspect the raw data";
    }
  }
}

const emptySubscribe = () => () => {};

function useIsMounted() {
  return useSyncExternalStore(
    emptySubscribe,
    () => true,
    () => false,
  );
}

type ProposalStatus =
  | "Pending"
  | "Approved"
  | "Rejected"
  | "Cancelled"
  | "Executed"
  | "Stale"
  | "Superseded";

type Proposal = {
  id: number;
  implementation: Address;
  implementationCodeHash: string;
  initDataHash: string;
  baseVersion: number;
  approvalCount: number;
  rejectionCount: number;
  cancellationCount: number;
  executed: boolean;
  rejected: boolean;
  cancelled: boolean;
  votes: number[];
  cancellationVotes: boolean[];
  status: ProposalStatus;
  callData: `0x${string}`;
};

type DashboardData = {
  admin: Address | null;
  proxy: Address | null;
  proxyAdmin: Address | null;
  reviewers: Address[];
  version: number;
  latestApprovedProposalId: number;
  vaultOwner: Address | null;
  vaultValue: string | null;
  featureValue: string | null;
  v3FeatureValue: string | null;
};

const EMPTY_DASHBOARD: DashboardData = {
  admin: null,
  proxy: null,
  proxyAdmin: null,
  reviewers: [],
  version: 0,
  latestApprovedProposalId: 0,
  vaultOwner: null,
  vaultValue: null,
  featureValue: null,
  v3FeatureValue: null,
};

function shortAddress(address?: string | null) {
  if (!address) return "Not available";
  return `${address.slice(0, 6)}...${address.slice(-4)}`;
}

function getProposalStatus(
  proposal: Omit<Proposal, "status" | "callData">,
  currentVersion: number,
  latestApprovedProposalId: number,
): ProposalStatus {
  if (proposal.executed) return "Executed";
  if (proposal.rejected) return "Rejected";
  if (proposal.cancelled) return "Cancelled";

  if (proposal.baseVersion !== currentVersion) {
    return "Stale";
  }

  if (latestApprovedProposalId > proposal.id) {
    return "Superseded";
  }

  if (
    proposal.approvalCount >= REQUIRED_APPROVALS &&
    latestApprovedProposalId === proposal.id
  ) {
    return "Approved";
  }

  return "Pending";
}

function statusClass(status: ProposalStatus) {
  switch (status) {
    case "Approved":
      return "status-approved";
    case "Executed":
      return "status-executed";
    case "Rejected":
      return "status-rejected";
    case "Cancelled":
      return "status-cancelled";
    case "Stale":
    case "Superseded":
      return "status-warning";
    default:
      return "status-pending";
  }
}

function getProposalField(
  raw: unknown,
  fieldName: string,
  index: number,
): unknown {
  if (Array.isArray(raw)) {
    return raw[index];
  }

  if (raw !== null && typeof raw === "object") {
    const record = raw as Record<string, unknown>;

    if (record[fieldName] !== undefined) {
      return record[fieldName];
    }

    if (record[String(index)] !== undefined) {
      return record[String(index)];
    }
  }

  throw new Error(
    `Could not decode proposal field "${fieldName}". Check that the frontend ABI matches the deployed UpgradeGate contract.`,
  );
}

function normalizeProposal(
  raw: unknown,
  id: number,
  reviewerVotes: readonly unknown[],
  cancellationVotes: readonly unknown[],
): Omit<Proposal, "status" | "callData"> {
  const implementation = getProposalField(raw, "implementation", 0);
  const implementationCodeHash = getProposalField(
    raw,
    "implementationCodeHash",
    1,
  );
  const initDataHash = getProposalField(raw, "initDataHash", 2);
  const baseVersion = Number(getProposalField(raw, "baseVersion", 3));
  const approvalCount = Number(getProposalField(raw, "approvalCount", 4));
  const rejectionCount = Number(getProposalField(raw, "rejectionCount", 5));
  const cancellationCount = Number(
    getProposalField(raw, "cancellationCount", 6),
  );
  const executed = getProposalField(raw, "executed", 7);
  const rejected = getProposalField(raw, "rejected", 8);
  const cancelled = getProposalField(raw, "cancelled", 9);

  if (typeof implementation !== "string" || !isAddress(implementation)) {
    throw new Error(`Invalid implementation address in proposal #${id}.`);
  }

  if (
    typeof implementationCodeHash !== "string" ||
    typeof initDataHash !== "string"
  ) {
    throw new Error(
      `Invalid hash data in proposal #${id}. Check the deployed contract ABI.`,
    );
  }

  if (
    !Number.isSafeInteger(baseVersion) ||
    !Number.isSafeInteger(approvalCount) ||
    !Number.isSafeInteger(rejectionCount) ||
    !Number.isSafeInteger(cancellationCount)
  ) {
    throw new Error(
      `Invalid numeric data in proposal #${id}. Check that the frontend ABI matches the deployed contract.`,
    );
  }

  if (
    typeof executed !== "boolean" ||
    typeof rejected !== "boolean" ||
    typeof cancelled !== "boolean"
  ) {
    throw new Error(`Invalid proposal status data for proposal #${id}.`);
  }

  return {
    id,
    implementation: implementation as Address,
    implementationCodeHash,
    initDataHash,
    baseVersion,
    approvalCount,
    rejectionCount,
    cancellationCount,
    executed,
    rejected,
    cancelled,
    votes: reviewerVotes.map(Number),
    cancellationVotes: cancellationVotes.map(Boolean),
  };
}

export default function Home() {
  const mounted = useIsMounted();

  const { address, isConnected, chainId } = useAccount();

  const { connectors, connect, isPending: isConnecting } = useConnect();

  const { disconnect } = useDisconnect();
  const { switchChainAsync } = useSwitchChain();

  const publicClient = usePublicClient({
    chainId: CHAIN.id,
  });

  const { writeContractAsync } = useWriteContract();

  const [dashboard, setDashboard] = useState<DashboardData>(EMPTY_DASHBOARD);

  const [proposals, setProposals] = useState<Proposal[]>([]);
  const [loading, setLoading] = useState(true);
  const [featureValueInput, setFeatureValueInput] = useState("42");
  const [selectedProposalId, setSelectedProposalId] = useState("");
  const [busyAction, setBusyAction] = useState<string | null>(null);
  const [feedback, setFeedback] = useState("");
  const [readError, setReadError] = useState("");
  const [txError, setTxError] = useState("");
  const [transactionHash, setTransactionHash] = useState<Hash | null>(null);

  const isCorrectNetwork = chainId === CHAIN.id;

  const metaMaskConnector =
    connectors.find(
      (connector) =>
        connector.id === "io.metamask" ||
        connector.name.toLowerCase().includes("metamask"),
    ) ??
    connectors.find((connector) => connector.id === "injected");

  const isAdmin = Boolean(
    address &&
    dashboard.admin &&
    address.toLowerCase() === dashboard.admin.toLowerCase(),
  );

  const reviewerIndex = useMemo(() => {
    if (!address) return -1;

    return dashboard.reviewers.findIndex(
      (reviewer) => reviewer.toLowerCase() === address.toLowerCase(),
    );
  }, [address, dashboard.reviewers]);

  const isReviewer = reviewerIndex !== -1;

  const refreshData = useCallback(async () => {
    if (!publicClient) return;

    try {
      const [
        admin,
        proxy,
        proxyAdmin,
        version,
        latestApprovedProposalId,
        nextProposalId,
        reviewer0,
        reviewer1,
        reviewer2,
      ] = await Promise.all([
        publicClient.readContract({
          address: GATE_ADDRESS,
          abi: gateAbi,
          functionName: "admin",
        }),
        publicClient.readContract({
          address: GATE_ADDRESS,
          abi: gateAbi,
          functionName: "proxy",
        }),
        publicClient.readContract({
          address: GATE_ADDRESS,
          abi: gateAbi,
          functionName: "proxyAdmin",
        }),
        publicClient.readContract({
          address: GATE_ADDRESS,
          abi: gateAbi,
          functionName: "upgradeVersion",
        }),
        publicClient.readContract({
          address: GATE_ADDRESS,
          abi: gateAbi,
          functionName: "latestApprovedProposalId",
        }),
        publicClient.readContract({
          address: GATE_ADDRESS,
          abi: gateAbi,
          functionName: "nextProposalId",
        }),
        publicClient.readContract({
          address: GATE_ADDRESS,
          abi: gateAbi,
          functionName: "reviewers",
          args: [0n],
        }),
        publicClient.readContract({
          address: GATE_ADDRESS,
          abi: gateAbi,
          functionName: "reviewers",
          args: [1n],
        }),
        publicClient.readContract({
          address: GATE_ADDRESS,
          abi: gateAbi,
          functionName: "reviewers",
          args: [2n],
        }),
      ]);

      const currentVersion = Number(version);
      const latestId = Number(latestApprovedProposalId);

      const reviewers = [reviewer0, reviewer1, reviewer2] as Address[];

      const [vaultOwnerResult, vaultValueResult] = await Promise.all([
        publicClient.readContract({
          address: PROXY_ADDRESS,
          abi: vaultV1Abi,
          functionName: "owner",
        }),
        publicClient.readContract({
          address: PROXY_ADDRESS,
          abi: vaultV1Abi,
          functionName: "value",
        }),
      ]);

      const implementation = await publicClient.readContract({
        address: PROXY_ADDRESS,
        abi: proxyAbi,
        functionName: "upgradeGateImplementation",
      });

         let featureValue: string | null = null;
      let v3FeatureValue: string | null = null;

      const isV2 =
        implementation.toLowerCase() === VAULT_V2_ADDRESS.toLowerCase();

      const isV3 =
        implementation.toLowerCase() === VAULT_V3_ADDRESS.toLowerCase();

      if (isV2 || isV3) {
        const result = await publicClient.readContract({
          address: PROXY_ADDRESS,
          abi: vaultV2Abi,
          functionName: "featureValue",
        });

        featureValue = (result as bigint).toString();
      }

      if (isV3) {
        const result = await publicClient.readContract({
          address: PROXY_ADDRESS,
          abi: vaultV3Abi,
          functionName: "v3FeatureValue",
        });

        v3FeatureValue = (result as bigint).toString();
      }

      const latestProposalId = Number(nextProposalId);

      if (!Number.isSafeInteger(latestProposalId) || latestProposalId < 0) {
        throw new Error(
          "The contract returned an invalid proposal ID counter.",
        );
      }

      const proposalIds = Array.from(
        { length: latestProposalId },
        (_, index) => index + 1,
      );

      const loadedProposals = await Promise.all(
        proposalIds.map(async (id) => {
          const [raw, reviewerVotes, cancellationVotes] = await Promise.all([
            publicClient.readContract({
              address: GATE_ADDRESS,
              abi: gateAbi,
              functionName: "proposals",
              args: [BigInt(id)],
            }),
            Promise.all(
              reviewers.map((reviewer) =>
                publicClient.readContract({
                  address: GATE_ADDRESS,
                  abi: gateAbi,
                  functionName: "votes",
                  args: [BigInt(id), reviewer],
                }),
              ),
            ),
            Promise.all(
              reviewers.map((reviewer) =>
                publicClient.readContract({
                  address: GATE_ADDRESS,
                  abi: gateAbi,
                  functionName: "cancellationVotes",
                  args: [BigInt(id), reviewer],
                }),
              ),
            ),
          ]);

          const callData = (await publicClient.readContract({
            address: GATE_ADDRESS,
            abi: gateAbi,
            functionName: "proposalInitData",
            args: [BigInt(id)],
          })) as `0x${string}`;

          const normalized = normalizeProposal(
            raw,
            id,
            reviewerVotes,
            cancellationVotes,
          );

          return {
            ...normalized,
            callData,
            status: getProposalStatus(normalized, currentVersion, latestId),
          } satisfies Proposal;
        }),
      );

      setDashboard({
        admin: admin as Address,
        proxy: proxy as Address,
        proxyAdmin: proxyAdmin as Address,
        reviewers,
        version: currentVersion,
        latestApprovedProposalId: latestId,
        vaultOwner: vaultOwnerResult as Address,
        vaultValue: (vaultValueResult as bigint).toString(),
        featureValue,
        v3FeatureValue,
      });

      setProposals(loadedProposals.reverse());
      setReadError("");
    } catch (err) {
      console.error("Dashboard refresh failed:", err);

      setReadError(
        err instanceof Error
          ? err.message
          : "Could not read contract data. Check the RPC connection and the contract addresses.",
      );
    } finally {
      setLoading(false);
    }
  }, [publicClient]);

  useEffect(() => {
    if (!mounted) return;

    const initialTimer = window.setTimeout(() => {
      void refreshData();
    }, 0);

    const interval = window.setInterval(() => {
      void refreshData();
    }, 5000);

    return () => {
      window.clearTimeout(initialTimer);
      window.clearInterval(interval);
    };
  }, [mounted, refreshData]);

  async function ensureCorrectNetwork() {
    if (chainId === CHAIN.id) return;

    if (!switchChainAsync) {
      throw new Error(`Switch MetaMask to ${CHAIN.name}.`);
    }

    await switchChainAsync({
      chainId: CHAIN.id,
    });
  }

  async function performTransaction(
    actionName: string,
    transaction: () => Promise<Hash>,
  ) {
    setBusyAction(actionName);
    setTxError("");
    setFeedback("");
    setTransactionHash(null);

    try {
      await ensureCorrectNetwork();

      const hash = await transaction();

      setTransactionHash(hash);
      setFeedback("Transaction submitted. Waiting for confirmation...");

      if (!publicClient) {
        throw new Error("The local RPC client is unavailable.");
      }

      const receipt = await publicClient.waitForTransactionReceipt({
        hash,
      });

      if (receipt.status !== "success") {
        throw new Error(
          `Reverted after submission (the state may have changed). Hash: ${hash}`,
        );
      }

      setFeedback("Transaction confirmed successfully.");

      await refreshData();
      
    } catch (err) {
      const message = describeError(err);
    
      const wasRejected =
        message ===
        "You cancelled the transaction in MetaMask. No changes were made.";
    
      if (wasRejected) {
        setFeedback(message);
        setTxError("");
      } else {
        console.error(`${actionName} failed:`, err);
        setTxError(message);
      }
    }
    finally {
      setBusyAction(null);
    }
  }

  async function sendToGate(functionName: string, args: readonly unknown[]) {
    if (!publicClient) {
      throw new Error("The local RPC client is unavailable.");
    }

    const { request } = await publicClient.simulateContract({
      account: address,
      address: GATE_ADDRESS,
      abi: simulationAbi,
      functionName,
      args,
    });

    return writeContractAsync(request);
  }

  async function handleProposeUpgrade() {
    let featureValue: bigint;

    try {
      if (featureValueInput.trim() === "") {
        throw new Error("Feature value is required.");
      }

      featureValue = BigInt(featureValueInput);

      if (featureValue < 0n) {
        throw new Error("Feature value cannot be negative.");
      }
    } catch {
      setTxError(
        "Enter a valid non-negative integer for the V2 feature value.",
      );
      return;
    }

    const initData = encodeFunctionData({
      abi: vaultV2Abi,
      functionName: "initializeV2",
      args: [featureValue],
    });

    await performTransaction("Propose upgrade", () =>
      sendToGate("proposeUpgrade", [VAULT_V2_ADDRESS, initData]),
    );
  }

  async function handleProposeV3Upgrade() {
    const v3FeatureValue = 999n;

    const initData = encodeFunctionData({
      abi: vaultV3Abi,
      functionName: "initializeV3",
      args: [v3FeatureValue],
    });

    await performTransaction("Propose V3 upgrade", () =>
      sendToGate("proposeUpgrade", [VAULT_V3_ADDRESS, initData]),
    );
  }

  async function handleApprove(id: number) {
    await performTransaction(`Approve proposal #${id}`, () =>
      sendToGate("approveUpgrade", [BigInt(id)]),
    );
  }

  async function handleReject(id: number) {
    await performTransaction(`Reject proposal #${id}`, () =>
      sendToGate("rejectUpgrade", [BigInt(id)]),
    );
  }

  async function handleCancel(id: number) {
    await performTransaction(`Cancel proposal #${id}`, () =>
      sendToGate("cancelUpgrade", [BigInt(id)]),
    );
  }

  async function handleExecute(id: number) {
    await performTransaction(`Execute proposal #${id}`, () =>
      sendToGate("executeUpgrade", [BigInt(id)]),
    );
  }

  function getMyVote(proposal: Proposal) {
    if (reviewerIndex < 0) return "Not a reviewer";

    const vote = proposal.votes[reviewerIndex];

    if (vote === 1) return "Approved";
    if (vote === 2) return "Rejected";

    return "Not voted";
  }

  function getMyCancellationVote(proposal: Proposal) {
    if (reviewerIndex < 0) return false;

    return proposal.cancellationVotes[reviewerIndex] ?? false;
  }

  function canReview(proposal: Proposal) {
    return (
      isReviewer &&
      proposal.status === "Pending" &&
      proposal.votes[reviewerIndex] === 0
    );
  }

  function canCancel(proposal: Proposal) {
    return (
      isReviewer &&
      (proposal.status === "Pending" || proposal.status === "Approved") &&
      !getMyCancellationVote(proposal)
    );
  }

  function canExecute(proposal: Proposal) {
    return (
      isAdmin &&
      proposal.status === "Approved" &&
      proposal.approvalCount >= REQUIRED_APPROVALS
    );
  }

  const selectedProposal = proposals.find(
    (proposal) => proposal.id === Number(selectedProposalId),
  );

  return (
    <main className="app-shell">
      <header className="topbar">
        <div className="brand">
          <div className="brand-mark">UG</div>
          <div>
            <div className="brand-name">UpgradeGate</div>
            <div className="brand-subtitle">
              Upgrade authorization dashboard
            </div>
          </div>
        </div>

        <div className="wallet-area">
          {!mounted ? (
            <span className="wallet-address">Loading wallet...</span>
          ) : isConnected ? (
            <>
              <span className="wallet-address">{shortAddress(address)}</span>

              <button className="button-secondary" onClick={() => disconnect()}>
                Disconnect
              </button>
            </>
          ) : (
            <button
              className="button-primary"
              disabled={isConnecting || !metaMaskConnector}
              onClick={() => {
                if (metaMaskConnector) {
                  connect({ connector: metaMaskConnector });
                }
              }}
            >
              {isConnecting ? "Connecting..." : "Connect MetaMask"}
            </button>
          )}
        </div>
      </header>

      <section className="hero">
        <div>
          <p className="eyebrow">SMART CONTRACT GOVERNANCE</p>
          <h1>Controlled contract upgrades.</h1>

          <p className="hero-description">
            UpgradeGate requires approval from at least two of three designated
            reviewers before an implementation can be installed.
          </p>
        </div>

        <div className="network-card">
          <div className="network-card-label">NETWORK</div>

          <div className="network-card-value">
            <span
              className={`network-dot ${
                mounted && isCorrectNetwork ? "network-dot-active" : ""
              }`}
            />

            {mounted && isCorrectNetwork
              ? CHAIN.name
              : mounted && isConnected
                ? "Wrong network"
                : "Not connected"}
          </div>

          <div className="network-card-detail">
            Chain ID: {mounted ? (chainId ?? "Not connected") : "—"}
          </div>

          {mounted && isConnected && !isCorrectNetwork && (
            <button
              className="button-secondary network-switch"
              onClick={() =>
                switchChainAsync({
                  chainId: CHAIN.id,
                })
              }
            >
              Switch to {CHAIN.name}
            </button>
          )}
        </div>
      </section>

      {mounted && !isConnected && (
        <div className="notice">
          Connect MetaMask to propose upgrades or participate as a reviewer.
        </div>
      )}

      {mounted && isConnected && !isCorrectNetwork && (
        <div className="notice notice-warning">
          Your wallet is connected to the wrong network. Switch to {CHAIN.name}{" "}
          (chain ID {CHAIN.id}) before submitting transactions.
        </div>
      )}

      {readError && (
        <div className="notice notice-error">
          <strong>Dashboard read error:</strong> {readError}
          <button className="notice-dismiss" onClick={() => setReadError("")}>
            Dismiss
          </button>
        </div>
      )}

      {txError && (
        <div className="notice notice-error">
          <strong>Transaction error:</strong> {txError}
          <button className="notice-dismiss" onClick={() => setTxError("")}>
            Dismiss
          </button>
        </div>
      )}

      {feedback && (
        <div className="transaction-feedback">
          <div>{feedback}</div>

          {transactionHash && (
            <div className="transaction-hash">
              Transaction: {shortAddress(transactionHash)}
            </div>
          )}
        </div>
      )}

      <section className="stats-grid">
        <div className="stat-card">
          <div className="stat-label">Upgrade version</div>
          <div className="stat-value">
            {loading ? "..." : dashboard.version}
          </div>
          <div className="stat-caption">Current proxy version</div>
        </div>

        <div className="stat-card">
          <div className="stat-label">Review threshold</div>
          <div className="stat-value">2 / 3</div>
          <div className="stat-caption">Required reviewer approvals</div>
        </div>

        <div className="stat-card">
          <div className="stat-label">Proposals</div>
          <div className="stat-value">{proposals.length}</div>
          <div className="stat-caption">Recorded proposals</div>
        </div>

        <div className="stat-card">
          <div className="stat-label">Your role</div>
          <div className="stat-value role-value">
            {!mounted || loading
              ? "..."
              : isAdmin
                ? "Admin"
                : isReviewer
                  ? `Reviewer ${reviewerIndex + 1}`
                  : "Observer"}
          </div>
          <div className="stat-caption">
            {mounted && address
              ? shortAddress(address)
              : "Wallet not connected"}
          </div>
        </div>
      </section>

      <section className="content-grid">
        <div className="panel">
          <div className="panel-header">
            <div>
              <p className="eyebrow">CONTRACT INFORMATION</p>
              <h2>Deployment overview</h2>
            </div>

            <button
              className="button-secondary"
              onClick={() => void refreshData()}
            >
              Refresh
            </button>
          </div>

          <div className="detail-list">
            <div className="detail-row">
              <span>UpgradeGate</span>
              <code>{shortAddress(GATE_ADDRESS)}</code>
            </div>

            <div className="detail-row">
              <span>Proxy</span>
              <code>{shortAddress(dashboard.proxy)}</code>
            </div>

            <div className="detail-row">
              <span>ProxyAdmin</span>
              <code>{shortAddress(dashboard.proxyAdmin)}</code>
            </div>

            <div className="detail-row">
              <span>Administrator</span>
              <code>{shortAddress(dashboard.admin)}</code>
            </div>

            <div className="detail-row">
              <span>Vault owner</span>
              <code>{shortAddress(dashboard.vaultOwner)}</code>
            </div>

            <div className="detail-row">
              <span>Vault value</span>
              <strong>{dashboard.vaultValue ?? "—"}</strong>
            </div>

            <div className="detail-row">
              <span>V2 feature value</span>
              <strong>{dashboard.featureValue ?? "Not installed yet"}</strong>
            </div>

            <div className="detail-row">
              <span>V3 feature value</span>
              <strong>{dashboard.v3FeatureValue ?? "Not installed yet"}</strong>
            </div>
          </div>
        </div>

        <div className="panel">
          <div className="panel-header">
            <div>
              <p className="eyebrow">REVIEW COMMITTEE</p>
              <h2>Designated reviewers</h2>
            </div>

            <span className="reviewer-count">3 reviewers</span>
          </div>

          <div className="reviewer-list">
            {dashboard.reviewers.map((reviewer, index) => (
              <div className="reviewer-row" key={reviewer}>
                <div className="reviewer-number">{index + 1}</div>

                <div className="reviewer-info">
                  <strong>Reviewer {index + 1}</strong>
                  <code>{shortAddress(reviewer)}</code>
                </div>

                {mounted &&
                  address &&
                  reviewer.toLowerCase() === address.toLowerCase() && (
                    <span className="you-label">You</span>
                  )}
              </div>
            ))}
          </div>

          <p className="panel-footnote">
            Any two reviewers must approve the same proposal before the
            administrator can execute it.
          </p>
        </div>
      </section>

      {mounted && isAdmin && (
        <section className="panel proposal-form-panel">
          <div className="panel-header">
            <div>
              <p className="eyebrow">ADMINISTRATOR ACTION</p>
              <h2>Propose an upgrade</h2>
              <p className="panel-description">
                Submit a new implementation for reviewer approval.
              </p>
            </div>

            <span className="role-label">Administrator</span>
          </div>

          {dashboard.v3FeatureValue !== null ? (
            <div className="form-help">
              V3 is already installed. Its initializer can only run once.
            </div>
          ) : dashboard.featureValue !== null ? (
            <>
              <div className="form-grid">
                <label className="form-field">
                  <span>Implementation (VaultV3)</span>
                  <input
                    className="field-input"
                    value={VAULT_V3_ADDRESS}
                    readOnly
                  />
                </label>

                <label className="form-field">
                  <span>V3 initial feature value</span>
                  <input
                    className="field-input"
                    value="999"
                    readOnly
                  />
                </label>
              </div>

              <div className="form-help">
                This proposal initializes the V3 feature with value 999.
                Reviewers approve the exact implementation and initialization
                data before the administrator can execute it.
              </div>

              <button
                className="button-primary"
                disabled={
                  !isConnected || !isCorrectNetwork || busyAction !== null
                }
                onClick={() => void handleProposeV3Upgrade()}
              >
                {busyAction === "Propose V3 upgrade"
                  ? "Submitting..."
                  : "Submit V3 proposal"}
              </button>
            </>
          ) : (
            <>
              <div className="form-grid">
                <label className="form-field">
                  <span>Implementation (VaultV2)</span>
                  <input
                    className="field-input"
                    value={VAULT_V2_ADDRESS}
                    readOnly
                  />
                </label>

                <label className="form-field">
                  <span>V2 initial feature value</span>
                  <input
                    className="field-input"
                    type="number"
                    min="0"
                    step="1"
                    value={featureValueInput}
                    onChange={(event) =>
                      setFeatureValueInput(event.target.value)
                    }
                  />
                </label>
              </div>

              <div className="form-help">
                The feature value is encoded into the proposal initialization
                calldata. Reviewers approve the implementation address and its
                associated initialization data.
              </div>

              <button
                className="button-primary"
                disabled={
                  !isConnected || !isCorrectNetwork || busyAction !== null
                }
                onClick={() => void handleProposeUpgrade()}
              >
                {busyAction === "Propose upgrade"
                  ? "Submitting..."
                  : "Submit upgrade proposal"}
              </button>
            </>
          )}
        </section>
      )}

      <section className="panel">
        <div className="panel-header">
          <div>
            <p className="eyebrow">PROPOSAL MANAGEMENT</p>
            <h2>Upgrade proposals</h2>
            <p className="panel-description">
              Review proposal status, approvals and available actions.
            </p>
          </div>

          <button
            className="button-secondary"
            onClick={() => void refreshData()}
          >
            Refresh proposals
          </button>
        </div>

        {loading ? (
          <div className="empty-state">Loading proposals...</div>
        ) : proposals.length === 0 ? (
          <div className="empty-state">
            <h3>No proposals yet</h3>
            <p>
              An administrator can submit the first implementation proposal.
            </p>
          </div>
        ) : (
          <div className="proposal-list">
            {proposals.map((proposal) => (
              <article className="proposal-card" key={proposal.id}>
                <div className="proposal-topline">
                  <div>
                    <div className="proposal-id">Proposal #{proposal.id}</div>

                    <div className="proposal-implementation">
                      {shortAddress(proposal.implementation)}
                    </div>
                  </div>

                  <span
                    className={`status-badge ${statusClass(proposal.status)}`}
                  >
                    {proposal.status}
                  </span>
                </div>

                <div className="proposal-metrics">
                  <div className="proposal-metric">
                    <span>Approvals</span>
                    <strong>{proposal.approvalCount} / 2</strong>
                  </div>

                  <div className="proposal-metric">
                    <span>Rejections</span>
                    <strong>{proposal.rejectionCount} / 2</strong>
                  </div>

                  <div className="proposal-metric">
                    <span>Cancellation votes</span>
                    <strong>{proposal.cancellationCount} / 2</strong>
                  </div>

                  <div className="proposal-metric">
                    <span>Base version</span>
                    <strong>{proposal.baseVersion}</strong>
                  </div>
                </div>

                <div className="proposal-hashes">
                  <div>
                    <span>Implementation code hash</span>
                    <code>{shortAddress(proposal.implementationCodeHash)}</code>
                  </div>

                  <div>
                    <span>Initialization data hash</span>
                    <code>{shortAddress(proposal.initDataHash)}</code>
                  </div>
                </div>

                <div className="proposal-hashes">
                  <div>
                    <span>Full implementation address</span>
                    <code>{proposal.implementation}</code>
                  </div>

                  <div>
                      <span>Call that will run</span>
                        <code>
                           {[
      VAULT_V2_ADDRESS.toLowerCase(),
      VAULT_V3_ADDRESS.toLowerCase(),
    ].includes(proposal.implementation.toLowerCase())
      ? describeCall(proposal.callData)
      : "Not decoded: unknown implementation"}
  </code>
</div>

                  <div>
                    <span>Raw call data</span>
                    <code style={{ wordBreak: "break-all" }}>
                      {proposal.callData}
                    </code>
                  </div>
                </div>

                {![
  VAULT_V2_ADDRESS.toLowerCase(),
  VAULT_V3_ADDRESS.toLowerCase(),
].includes(proposal.implementation.toLowerCase()) && (
  <div className="proposal-note">
    Warning: this is not a recognized implementation address. Review its
    code and raw call data before voting.
  </div>
)}

                <div className="proposal-reviewers">
                  <strong>Reviewer decisions</strong>

                  {dashboard.reviewers.map((reviewer, index) => (
                    <div className="proposal-reviewer-row" key={reviewer}>
                      <span>Reviewer {index + 1}</span>

                      <span>
                        {proposal.votes[index] === 1
                          ? "Approved"
                          : proposal.votes[index] === 2
                            ? "Rejected"
                            : "Not voted"}
                      </span>

                      <span>
                        {proposal.cancellationVotes[index]
                          ? "Cancellation voted"
                          : "No cancellation vote"}
                      </span>
                    </div>
                  ))}
                </div>

                {mounted && isReviewer && (
                  <div className="my-vote">
                    Your vote: <strong>{getMyVote(proposal)}</strong>
                  </div>
                )}

                <div className="proposal-actions">
                  {mounted && canReview(proposal) && (
                    <>
                      <button
                        className="button-primary"
                        disabled={busyAction !== null || !isCorrectNetwork}
                        onClick={() => void handleApprove(proposal.id)}
                      >
                        Approve
                      </button>

                      {proposal.approvalCount < REQUIRED_APPROVALS && (
                        <button
                          className="button-danger"
                          disabled={busyAction !== null || !isCorrectNetwork}
                          onClick={() => void handleReject(proposal.id)}
                        >
                          Reject
                        </button>
                      )}
                    </>
                  )}

                  {mounted && canCancel(proposal) && (
                    <button
                      className="button-danger"
                      disabled={busyAction !== null || !isCorrectNetwork}
                      onClick={() => void handleCancel(proposal.id)}
                    >
                      Vote to cancel
                    </button>
                  )}

                  {mounted && canExecute(proposal) && (
                    <button
                      className="button-primary"
                      disabled={busyAction !== null || !isCorrectNetwork}
                      onClick={() => void handleExecute(proposal.id)}
                    >
                      Execute upgrade
                    </button>
                  )}
                </div>

                {mounted && isReviewer && (
                  <div className="proposal-note">
                    Your cancellation vote:{" "}
                    {getMyCancellationVote(proposal)
                      ? "Submitted"
                      : "Not submitted"}
                  </div>
                )}

                {proposal.status === "Approved" && !isAdmin && (
                  <div className="proposal-note">
                    This proposal has enough approvals. Only the administrator
                    can execute it.
                  </div>
                )}

                {(proposal.status === "Stale" ||
                  proposal.status === "Superseded") && (
                  <div className="proposal-note">
                    This proposal can no longer be executed. A fresh proposal
                    and new approvals are required.
                  </div>
                )}
              </article>
            ))}
          </div>
        )}
      </section>

      <section className="panel">
        <div className="panel-header">
          <div>
            <p className="eyebrow">PROPOSAL INSPECTOR</p>
            <h2>Inspect a proposal</h2>
          </div>
        </div>

        <div className="form-grid">
          <label className="form-field">
            <span>Proposal ID</span>

            <select
              className="field-input"
              value={selectedProposalId}
              onChange={(event) => setSelectedProposalId(event.target.value)}
            >
              <option value="">Select a proposal</option>

              {proposals.map((proposal) => (
                <option key={proposal.id} value={proposal.id}>
                  Proposal #{proposal.id}
                </option>
              ))}
            </select>
          </label>
        </div>

        {selectedProposal && (
          <div className="inspector-details">
            <div className="detail-row">
              <span>Status</span>
              <strong>{selectedProposal.status}</strong>
            </div>

            <div className="detail-row">
              <span>Implementation</span>
              <code>{selectedProposal.implementation}</code>
            </div>

            <div className="detail-row">
              <span>Approval count</span>
              <strong>{selectedProposal.approvalCount}</strong>
            </div>

            <div className="detail-row">
              <span>Rejection count</span>
              <strong>{selectedProposal.rejectionCount}</strong>
            </div>

            <div className="detail-row">
              <span>Cancellation count</span>
              <strong>{selectedProposal.cancellationCount}</strong>
            </div>

            <div className="detail-row">
              <span>Created against version</span>
              <strong>{selectedProposal.baseVersion}</strong>
            </div>

            <div className="detail-row">
              <span>Initialization data hash</span>
              <code style={{ wordBreak: "break-all" }}>
                {selectedProposal.initDataHash}
              </code>
            </div>

            {dashboard.reviewers.map((reviewer, index) => (
              <div className="detail-row" key={reviewer}>
                <span>Reviewer {index + 1} cancellation vote</span>
                <strong>
                  {selectedProposal.cancellationVotes[index] ? "Yes" : "No"}
                </strong>
              </div>
            ))}
          </div>
        )}
      </section>

      <footer className="footer">
        <div className="footer-brand">UpgradeGate</div>

        <p>
          Educational MVP running on {CHAIN.name}. This interface is a
          demonstration, not a production security product.
        </p>

        <p>
          Approved implementations are trusted code. The gate does not guarantee
          that approved code cannot bypass the intended upgrade process.
        </p>
      </footer>
    </main>
  );
}
