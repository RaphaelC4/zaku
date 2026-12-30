// Wallet + Zama SDK setup for BSC testnet.
//
// The SDK owns FHE: encryption runs as WASM in the browser (web() relayer),
// decryption goes through the hosted testnet relayer with an EIP-712 permit
// signed by the wallet on first use. Plain chain reads/writes go through viem.

import { MemoryStorage, ZamaSDK } from "@zama-fhe/sdk";
import { createConfig } from "@zama-fhe/sdk/viem";
import { web } from "@zama-fhe/sdk/web";
import { bscTestnet } from "@zama-fhe/sdk/chains";
import {
  createPublicClient,
  createWalletClient,
  custom,
  http,
  type PublicClient,
  type WalletClient,
} from "viem";
import { bscTestnet as viemBscTestnet } from "viem/chains";

export const RPC_URL = "https://bsc-testnet-rpc.publicnode.com";
// Fallbacks for anonymous reads: one unreachable RPC must not leave the
// status strip on placeholders for the whole session.
export const RPC_URLS = [
  RPC_URL,
  "https://bsc-testnet.bnbchain.org",
  "https://bsc-testnet-dataseed.bnbchain.org",
];
export const CHAIN_ID = 97;

interface Eip1193Provider {
  request(args: { method: string; params?: unknown }): Promise<unknown>;
  on?(event: string, handler: (...args: unknown[]) => void): void;
}

declare global {
  interface Window {
    ethereum?: Eip1193Provider;
  }
}

export interface Session {
  account: `0x${string}`;
  sdk: ZamaSDK;
  walletClient: WalletClient;
  publicClient: PublicClient;
}

function getProvider(): Eip1193Provider {
  const eth = window.ethereum;
  if (!eth) throw new Error("No wallet found — install MetaMask or a BSC-compatible wallet.");
  return eth;
}

async function ensureChain(provider: Eip1193Provider): Promise<void> {
  try {
    await provider.request({ method: "wallet_switchEthereumChain", params: [{ chainId: "0x61" }] });
  } catch (err) {
    const code = (err as { code?: number }).code;
    if (code === 4902) {
      await provider.request({
        method: "wallet_addEthereumChain",
        params: [
          {
            chainId: "0x61",
            chainName: "BNB Smart Chain Testnet",
            nativeCurrency: { name: "Test BNB", symbol: "tBNB", decimals: 18 },
            rpcUrls: [RPC_URL],
            blockExplorerUrls: ["https://testnet.bscscan.com"],
          },
        ],
      });
      return;
    }
    throw err;
  }
}

export async function connect(): Promise<Session> {
  const provider = getProvider();
  const accounts = (await provider.request({ method: "eth_requestAccounts" })) as `0x${string}`[];
  const account = accounts[0];
  if (!account) throw new Error("Wallet returned no account.");

  await ensureChain(provider);

  const publicClient = createPublicClient({
    chain: viemBscTestnet,
    transport: http(RPC_URL),
  });

  const walletClient = createWalletClient({
    account,
    chain: viemBscTestnet,
    transport: custom(provider),
  });

  // One SDK instance for the whole session: it caches transport keys, permits
  // and decrypted values across calls.
  const sdk = new ZamaSDK(
    createConfig({
      chains: [bscTestnet],
      publicClient,
      walletClient,
      relayers: { [bscTestnet.id]: web() },
      storage: new MemoryStorage(),
    }),
  );

  // A wallet account switch invalidates the session — simplest correct move.
  provider.on?.("accountsChanged", () => window.location.reload());

  return { account, sdk, walletClient, publicClient };
}
