
"use client";

import { useState } from "react";
import {
  WagmiProvider,
  createConfig,
  http,
} from "wagmi";
import { metaMask } from "wagmi/connectors";
import {
  QueryClient,
  QueryClientProvider,
} from "@tanstack/react-query";

import { CHAIN, RPC_URL } from "./contracts";

const config = createConfig({
  chains: [CHAIN],
  connectors: [metaMask()],
  transports: {
    31337: http(RPC_URL, { batch: true }),
    11155111: http(RPC_URL, { batch: true }),
  },
  ssr: true,
});

export function Providers({
  children,
}: {
  children: React.ReactNode;
}) {
  const [queryClient] = useState(
    () => new QueryClient(),
  );

  return (
    <WagmiProvider config={config}>
      <QueryClientProvider client={queryClient}>
        {children}
      </QueryClientProvider>
    </WagmiProvider>
  );
}
