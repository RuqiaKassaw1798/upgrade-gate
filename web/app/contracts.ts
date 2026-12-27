
import type { Address } from "viem";
import { foundry, sepolia } from "wagmi/chains";

const useSepolia = process.env.NEXT_PUBLIC_NETWORK === "sepolia";

export const CHAIN = useSepolia ? sepolia : foundry;

export const RPC_URL =
  process.env.NEXT_PUBLIC_RPC_URL ??
  (useSepolia
    ? "https://ethereum-sepolia-rpc.publicnode.com"
    : "http://127.0.0.1:8545");

function required(
  name: string,
  value: string | undefined,
  local: string,
): Address {
  if (value) return value as Address;
  if (!useSepolia) return local as Address;

  throw new Error(`Missing ${name} in web/.env.local`);
}

export const GATE_ADDRESS = required(
  "NEXT_PUBLIC_GATE_ADDRESS",
  process.env.NEXT_PUBLIC_GATE_ADDRESS,
  "0x5FbDB2315678afecb367f032d93F642f64180aa9",
);

export const PROXY_ADDRESS = required(
  "NEXT_PUBLIC_PROXY_ADDRESS",
  process.env.NEXT_PUBLIC_PROXY_ADDRESS,
  "0xa16E02E87b7454126E5E10d957A927A7F5B5d2be",
);

export const VAULT_V2_ADDRESS = required(
  "NEXT_PUBLIC_VAULT_V2_ADDRESS",
  process.env.NEXT_PUBLIC_VAULT_V2_ADDRESS,
  "0x9fE46736679d2D9a65F0992F2272dE9f3c7fa6e0",
);

export const VAULT_V3_ADDRESS = required(
    "NEXT_PUBLIC_VAULT_V3_ADDRESS",
    process.env.NEXT_PUBLIC_VAULT_V3_ADDRESS,
    "0x0000000000000000000000000000000000000000",
);