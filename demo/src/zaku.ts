// ZakuPool contract bindings: ABI, address, and the operations the demo
// performs (seal, match, open, read, reveal) plus the observer's failed
// public-decryption attempt. v2 consent-to-open: a match decrypts nothing
// until BOTH makers call reveal(). v5 settlement escrow: the fill is held
// by the pool and only moves on release / refund / arbiter ruling.
// v8 targeted RFQ: a quote may name the one counterparty allowed to match
// it (zero address = open).

import { createPublicClient, http, type PublicClient } from "viem";
import { bscTestnet as viemBscTestnet } from "viem/chains";

import { RPC_URLS, type Session } from "./chain";

export const ZERO_ADDRESS = "0x0000000000000000000000000000000000000000";

// BSC testnet production pool v10: same contract code, arbiter is a
// Safe 2-of-3 multisig (no single-EOA resolver). Env may override for
// future deployments, but stale v8/v9 env values are superseded and ignored.
const SUPERSEDED_POOLS = new Set([
  "0x0e299430799aAD8B39595B20040aD7841b99310a",
  "0xe73e7a5e3cf3fedf55cb52454889b63bcfe43bd2",
].map((a) => a.toLowerCase()));
const envPool = (import.meta.env.VITE_ZAKU_ADDRESS as string | undefined)?.trim();
export const ZAKU_ADDRESS = (envPool && !SUPERSEDED_POOLS.has(envPool.toLowerCase())
  ? envPool
  : "0xa34be7e7b6f5c52346887f2fa5cbb9f996f23849") as `0x${string}`;

export const isDeployed = ZAKU_ADDRESS.toLowerCase() !== ZERO_ADDRESS;

// BSC testnet settlement stack (docs.zama.org/protocol/addresses)
export const USDC_ADDRESS = "0xF468c93b4F9c5Fc72698d0674B7C5c61ceD124DC" as const;
export const CUSDC_ADDRESS = "0xbD875FBC6048461f703691793049Da082CeF9e78" as const;

export const ZAKU_ABI = [
  {
    type: "function",
    name: "submitQuote",
    stateMutability: "nonpayable",
    inputs: [
      { name: "side", type: "bytes32" },
      { name: "price", type: "bytes32" },
      { name: "size", type: "bytes32" },
      { name: "inputProof", type: "bytes" },
      { name: "expiry", type: "uint64" },
      { name: "counterparty", type: "address" },
    ],
    outputs: [{ name: "quoteId", type: "uint256" }],
  },
  {
    type: "function",
    name: "submitQuoteFor",
    stateMutability: "nonpayable",
    inputs: [
      { name: "maker", type: "address" },
      { name: "side", type: "bytes32" },
      { name: "price", type: "bytes32" },
      { name: "size", type: "bytes32" },
      { name: "inputProof", type: "bytes" },
      { name: "expiry", type: "uint64" },
      { name: "counterparty", type: "address" },
      { name: "mandate", type: "bytes" },
    ],
    outputs: [{ name: "quoteId", type: "uint256" }],
  },
  {
    type: "function",
    name: "cancelQuote",
    stateMutability: "nonpayable",
    inputs: [{ name: "quoteId", type: "uint256" }],
    outputs: [],
  },
  {
    type: "function",
    name: "matchQuotes",
    stateMutability: "nonpayable",
    inputs: [
      { name: "quoteIdA", type: "uint256" },
      { name: "quoteIdB", type: "uint256" },
    ],
    outputs: [{ name: "matchId", type: "uint256" }],
  },
  {
    type: "function",
    name: "batchCross",
    stateMutability: "nonpayable",
    inputs: [{ name: "quoteIds", type: "uint256[]" }],
    outputs: [],
  },
  {
    type: "function",
    name: "reveal",
    stateMutability: "nonpayable",
    inputs: [{ name: "matchId", type: "uint256" }],
    outputs: [],
  },
  {
    type: "function",
    name: "revealed",
    stateMutability: "view",
    inputs: [
      { name: "matchId", type: "uint256" },
      { name: "maker", type: "address" },
    ],
    outputs: [{ name: "", type: "bool" }],
  },
  {
    type: "function",
    name: "confirmSettlement",
    stateMutability: "nonpayable",
    inputs: [{ name: "matchId", type: "uint256" }],
    outputs: [],
  },
  {
    type: "function",
    name: "settlementConfirmed",
    stateMutability: "view",
    inputs: [
      { name: "matchId", type: "uint256" },
      { name: "party", type: "address" },
    ],
    outputs: [{ name: "", type: "bool" }],
  },
  {
    type: "function",
    name: "settlementComplete",
    stateMutability: "view",
    inputs: [{ name: "matchId", type: "uint256" }],
    outputs: [{ name: "", type: "bool" }],
  },
  // --- v6 settlement escrow ---------------------------------------------------
  // The crypto side of a match is HELD by the pool: lockSettlement PULLS
  // the fill atomically (confidentialTransferFrom) and posts the bond,
  // then it moves again only on release (both attestations, spending the
  // per-match receipt), a timeout refund, a dispute + arbiter ruling, or
  // a void (bond slashed). Each match has its own escrow (v7: no global
  // serial slot — a dispute on one match cannot freeze another).
  {
    type: "function",
    name: "lockSettlement",
    stateMutability: "payable",
    inputs: [{ name: "matchId", type: "uint256" }],
    outputs: [],
  },
  {
    type: "function",
    name: "releaseSettlement",
    stateMutability: "nonpayable",
    inputs: [{ name: "matchId", type: "uint256" }],
    outputs: [],
  },
  {
    type: "function",
    name: "refundSettlement",
    stateMutability: "nonpayable",
    inputs: [{ name: "matchId", type: "uint256" }],
    outputs: [],
  },
  {
    type: "function",
    name: "disputeSettlement",
    stateMutability: "nonpayable",
    inputs: [{ name: "matchId", type: "uint256" }],
    outputs: [],
  },
  {
    type: "function",
    name: "arbitrate",
    stateMutability: "nonpayable",
    inputs: [
      { name: "matchId", type: "uint256" },
      { name: "releaseToCounterparty", type: "bool" },
    ],
    outputs: [],
  },
  {
    type: "function",
    name: "voidEscrow",
    stateMutability: "nonpayable",
    inputs: [{ name: "matchId", type: "uint256" }],
    outputs: [],
  },
  {
    type: "function",
    name: "escrows",
    stateMutability: "view",
    inputs: [{ name: "matchId", type: "uint256" }],
    outputs: [
      { name: "locker", type: "address" },
      { name: "lockedAt", type: "uint64" },
      { name: "bond", type: "uint256" },
      { name: "state", type: "uint8" },
      { name: "receipt", type: "bytes32" },
    ],
  },
  {
    type: "function",
    name: "ARBITER",
    stateMutability: "view",
    inputs: [],
    outputs: [{ name: "", type: "address" }],
  },
  {
    type: "function",
    name: "SETTLE_WINDOW",
    stateMutability: "view",
    inputs: [],
    outputs: [{ name: "", type: "uint64" }],
  },
  {
    type: "function",
    name: "LOCK_BOND",
    stateMutability: "view",
    inputs: [],
    outputs: [{ name: "", type: "uint256" }],
  },
  {
    type: "function",
    name: "quoteCount",
    stateMutability: "view",
    inputs: [],
    outputs: [{ name: "", type: "uint256" }],
  },
  {
    type: "function",
    name: "matchCount",
    stateMutability: "view",
    inputs: [],
    outputs: [{ name: "", type: "uint256" }],
  },
  {
    type: "function",
    name: "getQuote",
    stateMutability: "view",
    inputs: [{ name: "quoteId", type: "uint256" }],
    outputs: [
      { name: "maker", type: "address" },
      { name: "expiry", type: "uint64" },
      { name: "active", type: "bool" },
      { name: "side", type: "bytes32" },
      { name: "price", type: "bytes32" },
      { name: "remaining", type: "bytes32" },
    ],
  },
  {
    type: "function",
    name: "quoteCounterparty",
    stateMutability: "view",
    inputs: [{ name: "quoteId", type: "uint256" }],
    outputs: [{ name: "", type: "address" }],
  },
  {
    type: "function",
    name: "getMatch",
    stateMutability: "view",
    inputs: [{ name: "matchId", type: "uint256" }],
    outputs: [
      { name: "quoteA", type: "uint256" },
      { name: "quoteB", type: "uint256" },
      { name: "matched", type: "bytes32" },
      { name: "fillPrice", type: "bytes32" },
      { name: "fillSize", type: "bytes32" },
    ],
  },
  {
    type: "event",
    name: "QuoteSubmittedFor",
    inputs: [
      { name: "quoteId", type: "uint256", indexed: true },
      { name: "maker", type: "address", indexed: true },
      { name: "agent", type: "address", indexed: true },
      { name: "expiry", type: "uint64", indexed: false },
    ],
    anonymous: false,
  },
  {
    type: "event",
    name: "RevealRequested",
    inputs: [
      { name: "matchId", type: "uint256", indexed: true },
      { name: "maker", type: "address", indexed: true },
    ],
    anonymous: false,
  },
  {
    type: "event",
    name: "MatchOpened",
    inputs: [{ name: "matchId", type: "uint256", indexed: true }],
    anonymous: false,
  },
] as const;

// --- settlement ABIs ---------------------------------------------------------

// Plain USDC mock: open mint (testnet), used to source the shield.
export const USDC_ABI = [
  {
    type: "function",
    name: "mint",
    stateMutability: "nonpayable",
    inputs: [
      { name: "to", type: "address" },
      { name: "amount", type: "uint256" },
    ],
    outputs: [],
  },
  {
    type: "function",
    name: "approve",
    stateMutability: "nonpayable",
    inputs: [
      { name: "spender", type: "address" },
      { name: "amount", type: "uint256" },
    ],
    outputs: [{ name: "", type: "bool" }],
  },
] as const;

// Confidential USDC wrapper: shield into encrypted balances, then move a
// ciphertext amount. NOTE: confidentialTransfer returns a handle (the
// resulting balance ciphertext), NOT a bool.
export const CUSDC_ABI = [
  {
    type: "function",
    name: "wrap",
    stateMutability: "nonpayable",
    inputs: [
      { name: "to", type: "address" },
      { name: "amount", type: "uint256" },
    ],
    outputs: [],
  },
  {
    type: "function",
    name: "confidentialTransfer",
    stateMutability: "nonpayable",
    inputs: [
      { name: "to", type: "address" },
      { name: "encryptedAmount", type: "bytes32" },
    ],
    outputs: [{ name: "", type: "bytes32" }],
  },
  // v6: lockSettlement PULLS the fill via confidentialTransferFrom, which
  // requires the seller to have approved the pool as operator once.
  {
    type: "function",
    name: "setOperator",
    stateMutability: "nonpayable",
    inputs: [
      { name: "operator", type: "address" },
      { name: "until", type: "uint48" },
    ],
    outputs: [],
  },
  {
    type: "function",
    name: "isOperator",
    stateMutability: "view",
    inputs: [
      { name: "holder", type: "address" },
      { name: "spender", type: "address" },
    ],
    outputs: [{ name: "", type: "bool" }],
  },
] as const;

// --- read shapes ------------------------------------------------------------

export interface QuoteRow {
  id: number;
  maker: `0x${string}`;
  expiry: bigint;
  active: boolean;
  /** v8 targeted RFQ: named counterparty (zero address = open to anyone). */
  counterparty: `0x${string}`;
  side: `0x${string}`;
  price: `0x${string}`;
  remaining: `0x${string}`;
}

export interface MatchRow {
  id: number;
  quoteA: number;
  quoteB: number;
  matched: `0x${string}`;
  fillPrice: `0x${string}`;
  fillSize: `0x${string}`;
}

/**
 * v6 escrow row (`escrows(matchId)` getter). `state` is the EscrowState
 * enum as a number: 0 None · 1 Locked · 2 Disputed · 3 Released ·
 * 4 Refunded · 5 Voided. Terminal states (3-5) never reopen.
 * `receipt` is the handle of what the lock's pull ACTUALLY moved (zero
 * handle when the locker could not cover the fill) — the amount both
 * makers can read before any money changes hands.
 */
export interface EscrowRow {
  matchId: number;
  locker: `0x${string}`;
  lockedAt: bigint;
  bond: bigint;
  state: number;
  receipt: `0x${string}`;
}

export const EscrowState = {
  None: 0,
  Locked: 1,
  Disputed: 2,
  Released: 3,
  Refunded: 4,
  Voided: 5,
} as const;

/** Human labels for the tape chips — the enum names, plain-English. */
export const ESCROW_LABEL: Record<number, string> = {
  0: "no escrow",
  1: "locked in escrow",
  2: "disputed",
  3: "released",
  4: "refunded",
  5: "voided",
};

/** Deployment parameters the demo surfaces (arbiter, window, bond). */
export interface PoolConfig {
  arbiter: `0x${string}`;
  settleWindow: bigint;
  lockBond: bigint;
}

/**
 * Immutable constructor params of the known v10 deployment, verified
 * on-chain (ARBITER / SETTLE_WINDOW / LOCK_BOND reads). The status strip
 * seeds from these so it never sits on "—" when a visitor's network
 * cannot reach any public RPC; readPoolConfigAnon still verifies against
 * the chain in the background and overwrites if it ever disagrees.
 * Only applies when the configured pool IS the v10 deployment — an env
 * override to another pool gets no seed and must read from chain.
 */
export const KNOWN_POOL_CONFIG: PoolConfig | null =
  ZAKU_ADDRESS.toLowerCase() === "0xa34be7e7b6f5c52346887f2fa5cbb9f996f23849"
    ? {
        arbiter: "0x2ad5694482031ed4f291045a058cece439f1e69c", // Safe 2-of-3
        settleWindow: 60n,
        lockBond: 500000000000000n,
      }
    : null;

// --- operations -------------------------------------------------------------

/**
 * Encrypt the three quote terms in-browser and submit them as one sealed
 * quote. `counterparty` is the optional named target (zero = open).
 */
export async function sealQuote(
  session: Session,
  side: "BUY" | "SELL",
  rateScaled: bigint,
  sizeScaled: bigint,
  ttlSeconds: number,
  counterparty: `0x${string}`,
): Promise<`0x${string}`> {
  const { encryptedValues, inputProof } = await session.sdk.encrypt({
    values: [
      { value: side === "BUY", type: "ebool" },
      { value: rateScaled, type: "euint64" },
      { value: sizeScaled, type: "euint64" },
    ],
    contractAddress: ZAKU_ADDRESS,
    userAddress: session.account,
  });

  const expiry = BigInt(Math.floor(Date.now() / 1000) + ttlSeconds);

  return session.walletClient.writeContract({
    address: ZAKU_ADDRESS,
    abi: ZAKU_ABI,
    functionName: "submitQuote",
    args: [
      encryptedValues[0]!,
      encryptedValues[1]!,
      encryptedValues[2]!,
      inputProof,
      expiry,
      counterparty,
    ],
    account: session.account,
    chain: session.walletClient.chain,
  });
}

/**
 * A signed mandate: everything the agent needs to relay the maker's quote.
 * All fields are public-by-design (handles, proof and signature all end up
 * on-chain) — persisted only so the bundle survives the wallet-switch
 * reload between the maker signing and the agent relaying.
 */
export interface MandateBundle {
  maker: `0x${string}`;
  agent: `0x${string}`;
  sideKind: "BUY" | "SELL";
  side: `0x${string}`;
  price: `0x${string}`;
  size: `0x${string}`;
  /** v8 targeted RFQ: named counterparty signed into the mandate (zero = open). */
  counterparty: `0x${string}`;
  inputProof: `0x${string}`;
  /** unix seconds as a decimal string (JSON-safe) */
  expiry: string;
  mandate: `0x${string}`;
}

/**
 * Maker path: encrypt the terms bound to the AGENT's address (the input
 * proof verifies against msg.sender, so only that agent can relay it),
 * then sign the EIP-712 QuoteMandate over the exact handles + expiry +
 * named counterparty. The agent can relay this quote byte-for-byte — and
 * nothing else.
 */
export async function signMandate(
  session: Session,
  agent: `0x${string}`,
  side: "BUY" | "SELL",
  rateScaled: bigint,
  sizeScaled: bigint,
  ttlSeconds: number,
  counterparty: `0x${string}`,
): Promise<MandateBundle> {
  const { encryptedValues, inputProof } = await session.sdk.encrypt({
    values: [
      { value: side === "BUY", type: "ebool" },
      { value: rateScaled, type: "euint64" },
      { value: sizeScaled, type: "euint64" },
    ],
    contractAddress: ZAKU_ADDRESS,
    userAddress: agent,
  });

  const expiry = BigInt(Math.floor(Date.now() / 1000) + ttlSeconds);
  const sideHandle = encryptedValues[0] as `0x${string}`;
  const priceHandle = encryptedValues[1] as `0x${string}`;
  const sizeHandle = encryptedValues[2] as `0x${string}`;

  const mandate = await session.walletClient.signTypedData({
    account: session.account,
    domain: { name: "Zaku", version: "1", chainId: 97, verifyingContract: ZAKU_ADDRESS },
    types: {
      QuoteMandate: [
        { name: "maker", type: "address" },
        { name: "counterparty", type: "address" },
        { name: "side", type: "bytes32" },
        { name: "price", type: "bytes32" },
        { name: "size", type: "bytes32" },
        { name: "expiry", type: "uint64" },
      ],
    },
    primaryType: "QuoteMandate",
    message: {
      maker: session.account,
      counterparty,
      side: sideHandle,
      price: priceHandle,
      size: sizeHandle,
      expiry,
    },
  });

  return {
    maker: session.account,
    agent,
    sideKind: side,
    side: sideHandle,
    price: priceHandle,
    size: sizeHandle,
    counterparty,
    inputProof: inputProof as `0x${string}`,
    expiry: expiry.toString(),
    mandate,
  };
}

/** Agent path: publish the maker's signed quote. Reverts unless the
 *  connected wallet IS the bound agent and the mandate is intact. */
export async function relayMandate(session: Session, m: MandateBundle): Promise<`0x${string}`> {
  return session.walletClient.writeContract({
    address: ZAKU_ADDRESS,
    abi: ZAKU_ABI,
    functionName: "submitQuoteFor",
    args: [
      m.maker,
      m.side,
      m.price,
      m.size,
      m.inputProof,
      BigInt(m.expiry),
      m.counterparty,
      m.mandate,
    ],
    account: session.account,
    chain: session.walletClient.chain,
  });
}

/** Permissionless match — computes the verdict on ciphertext. */
export async function runMatch(session: Session, idA: number, idB: number): Promise<`0x${string}`> {
  return session.walletClient.writeContract({
    address: ZAKU_ADDRESS,
    abi: ZAKU_ABI,
    functionName: "matchQuotes",
    args: [BigInt(idA), BigInt(idB)],
    account: session.account,
    chain: session.walletClient.chain,
  });
}

/** Keep in sync with ZakuPool.MAX_BATCH — the contract enforces it on-chain. */
export const BATCH_MAX = 6;

/**
 * One-tx batch: every cross-maker pair among `ids` (2..BATCH_MAX quotes)
 * becomes a match in a single transaction, filled against a running
 * remaining held in memory (no over-fill across pairs). All-or-nothing —
 * dup/inactive/expired IDs revert before any pair exists. Same consent
 * flow as a single match: both makers open each match individually.
 */
export async function runBatch(session: Session, ids: number[]): Promise<`0x${string}`> {
  return session.walletClient.writeContract({
    address: ZAKU_ADDRESS,
    abi: ZAKU_ABI,
    functionName: "batchCross",
    args: [ids.map((n) => BigInt(n))],
    account: session.account,
    chain: session.walletClient.chain,
  });
}

export async function cancelQuote(session: Session, id: number): Promise<`0x${string}`> {
  return session.walletClient.writeContract({
    address: ZAKU_ADDRESS,
    abi: ZAKU_ABI,
    functionName: "cancelQuote",
    args: [BigInt(id)],
    account: session.account,
    chain: session.walletClient.chain,
  });
}

/**
 * Consent-to-open: a maker records intent to open a match. The first call
 * changes nothing observable about the fill; only when BOTH makers have
 * called this does the contract grant the pair the verdict + fill.
 */
export async function openMatch(session: Session, matchId: number): Promise<`0x${string}`> {
  return session.walletClient.writeContract({
    address: ZAKU_ADDRESS,
    abi: ZAKU_ABI,
    functionName: "reveal",
    args: [BigInt(matchId)],
    account: session.account,
    chain: session.walletClient.chain,
  });
}

/** Public consent flag: has this maker requested to open this match? */
export async function hasRevealed(session: Session, matchId: number, who: `0x${string}`): Promise<boolean> {
  return session.publicClient.readContract({
    address: ZAKU_ADDRESS,
    abi: ZAKU_ABI,
    functionName: "revealed",
    args: [BigInt(matchId), who],
  });
}

/**
 * Settlement attestation: this maker records that the off-chain NGN leg
 * settled. Only works once the match is OPEN (both reveals); when both
 * sides confirm, the contract emits SettlementCompleted. Attests — the
 * contract cannot see bank transfers, it never enforces.
 */
export async function runConfirmSettlement(session: Session, matchId: number): Promise<`0x${string}`> {
  return session.walletClient.writeContract({
    address: ZAKU_ADDRESS,
    abi: ZAKU_ABI,
    functionName: "confirmSettlement",
    args: [BigInt(matchId)],
    account: session.account,
    chain: session.walletClient.chain,
  });
}

/** Public attestation flag: has this party confirmed settlement? */
export async function hasConfirmedSettlement(session: Session, matchId: number, who: `0x${string}`): Promise<boolean> {
  return session.publicClient.readContract({
    address: ZAKU_ADDRESS,
    abi: ZAKU_ABI,
    functionName: "settlementConfirmed",
    args: [BigInt(matchId), who],
  });
}

export async function readQuote(session: Session, id: number): Promise<QuoteRow> {
  const r = (await session.publicClient.readContract({
    address: ZAKU_ADDRESS,
    abi: ZAKU_ABI,
    functionName: "getQuote",
    args: [BigInt(id)],
  })) as readonly [`0x${string}`, bigint, boolean, `0x${string}`, `0x${string}`, `0x${string}`];
  const counterparty = (await session.publicClient.readContract({
    address: ZAKU_ADDRESS,
    abi: ZAKU_ABI,
    functionName: "quoteCounterparty",
    args: [BigInt(id)],
  })) as `0x${string}`;

  return {
    id,
    maker: r[0],
    expiry: r[1],
    active: r[2],
    counterparty,
    side: r[3],
    price: r[4],
    remaining: r[5],
  };
}

export async function readMatch(session: Session, id: number): Promise<MatchRow> {
  const r = (await session.publicClient.readContract({
    address: ZAKU_ADDRESS,
    abi: ZAKU_ABI,
    functionName: "getMatch",
    args: [BigInt(id)],
  })) as readonly [bigint, bigint, `0x${string}`, `0x${string}`, `0x${string}`];

  return { id, quoteA: Number(r[0]), quoteB: Number(r[1]), matched: r[2], fillPrice: r[3], fillSize: r[4] };
}

export async function countQuotes(session: Session): Promise<number> {
  return Number(
    await session.publicClient.readContract({
      address: ZAKU_ADDRESS,
      abi: ZAKU_ABI,
      functionName: "quoteCount",
    }),
  );
}

export async function countMatches(session: Session): Promise<number> {
  return Number(
    await session.publicClient.readContract({
      address: ZAKU_ADDRESS,
      abi: ZAKU_ABI,
      functionName: "matchCount",
    }),
  );
}

export interface FillReveal {
  matched: boolean;
  fillPrice: bigint;
  fillSize: bigint;
}

/**
 * User-decrypt the match verdict + fill as the connected wallet.
 * First call prompts an EIP-712 permit signature (explicit user action).
 * Only works AFTER both makers called reveal() — the contract granted the
 * ACL then; before that the relayer denies even the pair. Reverts if the
 * wallet is not one of the two counterparties — which is exactly the
 * access-control demo.
 */
export async function revealFill(session: Session, m: MatchRow): Promise<FillReveal> {
  const decrypted = await session.sdk.decryption.decryptValues([
    { encryptedValue: m.matched, contractAddress: ZAKU_ADDRESS },
    { encryptedValue: m.fillPrice, contractAddress: ZAKU_ADDRESS },
    { encryptedValue: m.fillSize, contractAddress: ZAKU_ADDRESS },
  ]);

  const rawMatched = decrypted[m.matched];
  const rawPrice = decrypted[m.fillPrice];
  const rawSize = decrypted[m.fillSize];

  if (rawPrice === undefined || rawSize === undefined || rawMatched === undefined) {
    throw new Error("relayer returned no cleartext for these handles");
  }

  return {
    matched: rawMatched === true || rawMatched === 1n || rawMatched === "1",
    fillPrice: BigInt(rawPrice as bigint),
    fillSize: BigInt(rawSize as bigint),
  };
}

/**
 * User-decrypt the escrow receipt as a maker: the amount the lock's pull
 * ACTUALLY moved into the pool (both makers are ACL-allowed on it at lock
 * time). The buyer checks this against the revealed fill BEFORE paying
 * naira; a receipt below the fill is a short lock — dispute, do not pay.
 */
export async function revealReceipt(session: Session, receipt: `0x${string}`): Promise<bigint> {
  const decrypted = await session.sdk.decryption.decryptValues([
    { encryptedValue: receipt, contractAddress: ZAKU_ADDRESS },
  ]);
  const raw = decrypted[receipt];
  if (raw === undefined) {
    throw new Error("relayer returned no cleartext for the escrow receipt");
  }
  return BigInt(raw as bigint);
}

/**
 * Wait for a tx to be mined AND succeed. viem's `waitForTransactionReceipt`
 * resolves on reverted txs too, so every success narration must go through
 * this: a revert throws here and lands in the caller's error log instead of
 * being read out as a confirmed action. (The 2026-12-22 E2E caught exactly
 * that — a reverted confirmSettlement was narrated "settlement confirmed"
 * while the on-chain flag stayed false.)
 */
export async function waitOk(session: Session, hash: `0x${string}`): Promise<void> {
  const r = await session.publicClient.waitForTransactionReceipt({ hash });
  if (r.status !== "success") {
    throw new Error(`transaction reverted on-chain — the chain rejected it (tx ${hash.slice(0, 10)}…)`);
  }
}

/**
 * Fixed demo shield denomination: 100,000 USDC (6 decimals). The shield
 * step mints/approves/wraps THIS CONSTANT regardless of the trade, so
 * the plaintext token amounts on-chain never reveal the fill size (the
 * earlier demo passed fillSize here — a size leak). The pool pulls only
 * the encrypted fill from the resulting balance.
 */
export const SETTLE_SHIELD = 100_000_000_000n;

/**
 * Settlement shield (seller-side, v6 lock step 0 — three txs):
 *   mint + approve + wrap  → seller holds a fixed encrypted balance
 * The fill itself moves inside `lockSettlement` (the pool pulls it);
 * no plaintext fill amount appears anywhere.
 */
export async function shieldForSettlement(session: Session): Promise<void> {
  const amount = SETTLE_SHIELD;
  const approveTx = await session.walletClient.writeContract({
    address: USDC_ADDRESS,
    abi: USDC_ABI,
    functionName: "mint",
    args: [session.account, amount],
    account: session.account,
    chain: session.walletClient.chain,
  });
  await waitOk(session, approveTx);

  const approveTx2 = await session.walletClient.writeContract({
    address: USDC_ADDRESS,
    abi: USDC_ABI,
    functionName: "approve",
    args: [CUSDC_ADDRESS, amount],
    account: session.account,
    chain: session.walletClient.chain,
  });
  await waitOk(session, approveTx2);

  const wrapTx = await session.walletClient.writeContract({
    address: CUSDC_ADDRESS,
    abi: CUSDC_ABI,
    functionName: "wrap",
    args: [session.account, amount],
    account: session.account,
    chain: session.walletClient.chain,
  });
  await waitOk(session, wrapTx);
}

/**
 * v6 seller-side approval: `lockSettlement` pulls the fill with
 * `confidentialTransferFrom`, which requires the caller to be the
 * seller's token operator. Gated on `isOperator` so repeat locks skip
 * the tx entirely. Returns the tx hash, or null when already approved.
 */
export async function ensureOperator(session: Session): Promise<`0x${string}` | null> {
  const already = (await session.publicClient.readContract({
    address: CUSDC_ADDRESS,
    abi: CUSDC_ABI,
    functionName: "isOperator",
    args: [session.account, ZAKU_ADDRESS],
  })) as boolean;
  if (already) return null;

  const tx = await session.walletClient.writeContract({
    address: CUSDC_ADDRESS,
    abi: CUSDC_ABI,
    functionName: "setOperator",
    args: [ZAKU_ADDRESS, 281474976710655], // type(uint48).max — never expires
    account: session.account,
    chain: session.walletClient.chain,
  });
  await waitOk(session, tx);
  return tx;
}

// --- v6 escrow operations ---------------------------------------------------

/** Read the escrow row for a match (state 0 = never locked). */
export async function readEscrow(session: Session, matchId: number): Promise<EscrowRow> {
  const r = (await session.publicClient.readContract({
    address: ZAKU_ADDRESS,
    abi: ZAKU_ABI,
    functionName: "escrows",
    args: [BigInt(matchId)],
  })) as readonly [`0x${string}`, bigint, bigint, number, `0x${string}`];

  return { matchId, locker: r[0], lockedAt: r[1], bond: r[2], state: Number(r[3]), receipt: r[4] };
}

/** Read the deployment parameters (arbiter, window, bond). */
export async function readPoolConfig(src: { publicClient: PublicClient }): Promise<PoolConfig> {
  const [arbiter, settleWindow, lockBond] = await Promise.all([
    src.publicClient.readContract({ address: ZAKU_ADDRESS, abi: ZAKU_ABI, functionName: "ARBITER" }),
    src.publicClient.readContract({ address: ZAKU_ADDRESS, abi: ZAKU_ABI, functionName: "SETTLE_WINDOW" }),
    src.publicClient.readContract({ address: ZAKU_ADDRESS, abi: ZAKU_ABI, functionName: "LOCK_BOND" }),
  ]);
  return {
    arbiter: arbiter as `0x${string}`,
    settleWindow: settleWindow as bigint,
    lockBond: lockBond as bigint,
  };
}

/**
 * The same read without a wallet, so the status strip is honest on first
 * paint: a visitor who has not connected still sees the deployment's
 * arbiter, window and bond rather than placeholders. Tries each RPC in
 * turn — a single unreachable endpoint used to leave the strip on "—"
 * for the whole session.
 */
export async function readPoolConfigAnon(): Promise<PoolConfig> {
  let lastError: unknown = null;
  for (const url of RPC_URLS) {
    try {
      const publicClient = createPublicClient({
        chain: viemBscTestnet,
        transport: http(url, { timeout: 8_000, retryCount: 1 }),
      });
      return await readPoolConfig({ publicClient });
    } catch (e) {
      lastError = e;
    }
  }
  throw lastError ?? new Error("no RPC reachable");
}

/**
 * v6 lock: post the bond AND pull the fill — one transaction. The pool
 * re-grants the fill handle to the token itself and stores the pull's
 * returned handle as the escrow receipt (what actually moved, readable
 * by both makers). Requires `ensureOperator` first; there is no
 * separate transfer step to front-run (docs/THREAT-MODEL.md 6.2).
 */
export async function lockEscrow(session: Session, matchId: number, bond: bigint): Promise<`0x${string}`> {
  return session.walletClient.writeContract({
    address: ZAKU_ADDRESS,
    abi: ZAKU_ABI,
    functionName: "lockSettlement",
    args: [BigInt(matchId)],
    value: bond,
    account: session.account,
    chain: session.walletClient.chain,
  });
}

/** Permissionless once BOTH makers attested: fill → counterparty, bond → locker. */
export async function releaseEscrow(session: Session, matchId: number): Promise<`0x${string}`> {
  return session.walletClient.writeContract({
    address: ZAKU_ADDRESS,
    abi: ZAKU_ABI,
    functionName: "releaseSettlement",
    args: [BigInt(matchId)],
    account: session.account,
    chain: session.walletClient.chain,
  });
}

/** Permissionless after the window elapses with nobody claiming payment. */
export async function refundEscrow(session: Session, matchId: number): Promise<`0x${string}`> {
  return session.walletClient.writeContract({
    address: ZAKU_ADDRESS,
    abi: ZAKU_ABI,
    functionName: "refundSettlement",
    args: [BigInt(matchId)],
    account: session.account,
    chain: session.walletClient.chain,
  });
}

/** Either maker freezes the timeout — only an arbiter ruling ends it. */
export async function disputeEscrow(session: Session, matchId: number): Promise<`0x${string}`> {
  return session.walletClient.writeContract({
    address: ZAKU_ADDRESS,
    abi: ZAKU_ABI,
    functionName: "disputeSettlement",
    args: [BigInt(matchId)],
    account: session.account,
    chain: session.walletClient.chain,
  });
}

/** Arbiter ruling, binary: whole fill one way. `release` = to counterparty. */
export async function arbitrateEscrow(
  session: Session,
  matchId: number,
  release: boolean,
): Promise<`0x${string}`> {
  return session.walletClient.writeContract({
    address: ZAKU_ADDRESS,
    abi: ZAKU_ABI,
    functionName: "arbitrate",
    args: [BigInt(matchId), release],
    account: session.account,
    chain: session.walletClient.chain,
  });
}

/** Arbiter: the lock never held tokens — bond slashed to counterparty, no fill moves. */
export async function voidEscrowTx(session: Session, matchId: number): Promise<`0x${string}`> {
  return session.walletClient.writeContract({
    address: ZAKU_ADDRESS,
    abi: ZAKU_ABI,
    functionName: "voidEscrow",
    args: [BigInt(matchId)],
    account: session.account,
    chain: session.walletClient.chain,
  });
}

/**
 * What an observer gets: the same fill handle, decrypted through the PUBLIC
 * path. Must fail — Zaku never calls makePubliclyDecryptable on fill data.
 */
export async function attemptObserverDecrypt(fillHandle: `0x${string}`): Promise<string> {
  const { clearValues } = await windowObserverDecryptPublic(fillHandle);
  const v = clearValues[fillHandle];
  return `LEAK: ${v?.toString() ?? "?"}`;
}

// indirection so the import stays in chain-adjacent code only where needed
async function windowObserverDecryptPublic(fillHandle: `0x${string}`) {
  // lazily reuse the global session SDK set by main.ts
  const sdk = getObserverSdk();
  return sdk.decryption.decryptPublicValues([fillHandle]);
}

let _observerSdk: import("@zama-fhe/sdk").ZamaSDK | null = null;

export function setObserverSdk(sdk: import("@zama-fhe/sdk").ZamaSDK): void {
  _observerSdk = sdk;
}

function getObserverSdk(): import("@zama-fhe/sdk").ZamaSDK {
  if (!_observerSdk) throw new Error("SDK not ready — connect a wallet first.");
  return _observerSdk;
}
