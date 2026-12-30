# Zaku — proof index

**Zaku — built on Zama Protocol** · BNB Smart Chain **testnet** (chainId 97)

## TL;DR for judges

| Question | Answer |
|---|---|
| What is it? | Private RFQ + escrow for Nigerian naira/USDT P2P |
| What is sealed? | Side, price, size — FHE-encrypted in the browser |
| Who sees the fill? | Buyer + seller only, after both consent |
| Stranger tries to open it? | Refused on-chain, live |
| Money safety? | Escrow: release / refund / dispute / arbiter — all run live |
| Mainnet? | Zama BSC mainnet planned Q1 2027; testnet by design today |
| Honest limits | Safe owners not yet independent, demand unmeasured, no formal audit, no partner signed |

| Link | |
|---|---|
| Live demo | https://zaku-bnb.vercel.app |
| Video (1:20) | https://youtu.be/oHoDFjtbKcY |
| Repo | https://github.com/RaphaelC4/zaku |
| Detail | [README](../README.md) · [JUDGING](JUDGING.md) · [THREAT-MODEL](THREAT-MODEL.md) · [SECURITY-REVIEW](SECURITY-REVIEW.md) · [DEMAND](DEMAND-VALIDATION.md) |

Every claim below points at a deployed address, a transaction,
a named test, or an honest limit. This page is the map.

## Screenshots — what judges are looking at

Captured 2026-12-30 from the live demo, no wallet connected.

**Home — sealed terms, plain words.**
Strongest point: confidentiality anyone understands in 5 seconds.

![Home desktop](screenshots/home-desktop.svg)

**Privacy — public undercutting vs sealed rate.**
₦1,540 posted, ₦1,525 undercut. With Zaku, nothing shows.
Strongest point: the Nigerian P2P pain, made visual.

![Privacy undercutting](screenshots/privacy-desktop.svg)

**Privacy — strangers see nothing.**
Try public decrypt like an attacker; the contract refuses.
Strongest point: judges verify, not trust.

![Stranger test](screenshots/stranger-desktop.svg)

**Trade room — real desk on the production pool.**
Seal → match privately → escrow, BSC 97 status strip.
Strongest point: working product, not a mockup.

![Trade room desktop](screenshots/trade-desktop.svg)

**Proof — simple words, check everything.**
Six plain claims, tech terms beside them, limits public.
Strongest point: transparency as a feature.

![Proof desktop](screenshots/proof-desktop.svg)

**Mobile — phone-first, bottom tabs, few words.**

![Home mobile](screenshots/home-mobile.svg)
![Trade room mobile](screenshots/trade-mobile.svg)

## 1. Deployed addresses + reproducible live flow

| Item | Value (BSC testnet, chain 97) |
|---|---|
| `ZakuPool` (v10, current) | `0xa34be7e7b6f5c52346887f2fa5cbb9f996f23849` |
| Deploy tx | `0x849db3e3219e1949c2af3102ef47382b4bb3676036a0f88d573182dabf382338` |
| Block / gas | 151407727 · 3,519,232 @ 0.1 gwei |
| Arbiter (dispute resolver) | **Safe 2-of-3** `0x2ad5694482031ed4f291045a058cece439f1e69c` (owners `0x4577…3641`, `0xBE53…1645`, `0xD886…7840B`; threshold 2 read on-chain) |
| Settlement token | Zama `cUSDCMock` (testnet mock, by hackathon rule) |
| Settle window / bond | 60s demo value (production 48–72h) / 0.0005 tBNB |

v10 = same code, arbiter is a Safe 2-of-3 multisig — no single
person can rule a dispute. Owners are generated testnet keys held
by one operator today (mechanism proven, decentralisation not
claimed); mainnet requires three independent holders.
Superseded: v9 single-EOA pool `0xe73e…bd2`, v8, earlier.

**Reproduce it (two wallets, ~5 minutes):**

1. Open live demo, connect wallet A on chain 97.
2. A seals BUY 6 @1610 naming wallet B.
3. B seals SELL 6 @1590. Match.
4. Both open: fill 6 @ ₦1,600 decrypts to A and B only.
5. B locks escrow. Both CHECK RECEIPT. Both confirm. Release.
6. Privacy → "try to open it as a stranger": refused.

Locally: `forge test` — 85 local tests, zero network;
7 fork tests hit the live BSC testnet FHEVM stack.

**Live transactions (v10, 2026-12-30):**

| Step | Tx |
|---|---|
| Seal (happy) | `0x1f5e7439d3cfb3848705c1ad68d591a15644b12d21cd281d1cf7718f206f3e8e` |
| Match | `0x6c3d73bd1ef98fa60673bc7c96a3671f4ea979b44cf099e2ee52550e7ab58922` |
| Lock escrow | `0x00844e66f3ec68a48c2083146b9f44170460ef07853f2ae9bd3cf6b7a1f4c815` |
| Mutual confirm + release | `0xa8970ea41a67e1dc327de16338745537c59b4564f457fb67885b91f7147e3e25` · `0x29be583328599bf916e837416809a3ba993bb1cc5ee68733c68e0dafa08b115c` |
| BatchCross — 2 matches, 1 tx | `0x182e91be9889c572feea1290c9e409df84100b2054cd0e02ef579ea9c4d2f02b` |
| Dispute freeze | `0xcfb5da605786b0ee252f46dd4e0bc93813e294a8c80da790a73b1f2cf8e6bc31` |
| Safe 2-of-3 release ruling | `0xa24ab3cfbb86924983e7ed38aae05e4ea3ba770505e37aae68efe904d7e550f2` |
| Safe 2-of-3 refund ruling | `0x6c7ccc7c5858158c27785a7f515f65290213ea197d5145fdb0311a90c82d13a7` |

Also live on v10: observer public decrypt refused; direct EOA
arbitrate reverted; single Safe signer reverted (1-of-3 cannot
rule); NGN evidence-hash attestation signed by both parties
(hash only, synthetic demo reference — see GAP-CORRECTIONS).
Earlier v8 proof (batch, agent relay, refund,
wrong-counterparty): README §Judge path.

## 2. Adversarial tests

**92 tests: 85 local + 7 fork on the live stack.**

| Attack | Answer | Evidence |
|---|---|---|
| Stranger decrypts fill | ACL to exactly two makers, after both consent; no `makePubliclyDecryptable` on fill | `test_thirdPartyCannotDecryptFill`, `test_fillNotPubliclyDecryptable`, `test_revealRequiresBothMakers` |
| Forced match / probing | Matching decrypts nothing; forced pair reveals zero until victim opens; targeted quotes pair only with named wallet | `test_forcedMatch_revealsNothingUntilBothOpen`, `ZakuTargeted.t.sol` (13) |
| Replay signed mandate | One digest = one quote; tamper reverts | `test_mandateReplayReverts`, `test_tamperedHandleReverts`, `test_wrongSignerReverts` |
| Cancel abuse | `cancelQuote` needs `msg.sender == maker`; reveal after cancel/expiry reverts | `test_agentCannotCancel`, `test_revealRevertsAfterQuoteCancelled` |
| Timeout games | Refund only after window; blocked by claim, attestation, or open dispute | `test_refundAfterWindow`, `test_disputeFreezesTimeoutThenArbiterReleases` |
| Front-running | Handles only on-chain, no numbers to act on; proof binds (pool, sender) | THREAT-MODEL §5; rate-limit tests |
| Oracle failure | **No oracle exists.** Rate is the makers' encrypted quote; fill is encrypted midpoint | `src/ZakuPool.sol`; THREAT-MODEL §8 |
| Relayer / RPC failure | Relayer outage delays reveal, cannot forge/read. Demo tries 3 RPCs with retry | THREAT-MODEL §2/§8; `demo/src/chain.ts` |
| Escrow theft | Atomic pull-lock; release/refund spend per-match receipt; fake lock moves nothing | `ZakuAuditExploits.t.sol` (5) |
| Spam / griefing | Per-caller match cooldown; batch capped vs HCU budget | `test_maxBatchWorstCase` |

Honest residual: midpoint clearing lets each maker infer the
other's limit (`theirs = 2·fill − yours`) — arithmetic on values
the pair legitimately holds (THREAT-MODEL §5.2f).

## 3. Encrypted / who decrypts / what stays public

| Data | Encrypted? | Who decrypts | Public metadata |
|---|---|---|---|
| Side / price / size | Yes, FHE in browser | Maker; contract via `allowThis` | Maker address, existence, timing, expiry, named counterparty |
| Verdict, fill price/size | Yes | Two makers, after **both** open | Match exists, the pair, consent state |
| Settlement amount | Yes, confidential pull | Both makers (receipt) | Locker (= seller), escrow state, bond |
| Agent mandate terms | Yes, signature binds ciphertexts | Maker, not agent | Maker + agent addresses |
| NGN bank transfer | Off-chain | The two banks | On-chain attestation only |

Full matrix: THREAT-MODEL §3–§4.

## 4. Two complete users, end to end

1. A seals BUY 6 @1610 naming B. B seals SELL 6 @1590.
2. Anyone calls match — ciphertext only, reveals nothing.
3. A opens, B opens: fill 6 @ ₦1,600 to A and B only.
   Stranger public decrypt refused.
4. B shields, approves pool once, locks: fill pulled into
   escrow atomically with bond.
5. Both decrypt receipt, check it covers the fill.
   No naira moves before this check.
6. A pays naira by bank transfer. Both attest.
   Release spends receipt to A, returns B's bond.

Failure branches, equally live on v10: timeout refund,
dispute freeze, arbiter release, arbiter refund.
Batch (≤6 quotes, one tx) and agent relay proven on v8;
same code on v10.

## 5. Escrow cannot be stolen or locked forever

- **No unilateral theft:** fill moves only on both-attestation
  release, guarded timeout refund, or arbiter ruling.
  Release/refund spend the per-match receipt.
  No aggregate balance for a fake lock to drain.
- **No indefinite lock:** every escrow has an exit —
  release, refund, dispute → ruling, or void for abandoned locks.
  Dispute freezes only that match; parallel escrows settle.
- **Trusted role, plainly:** single known arbiter on testnet.
  Mainnet: Safe multisig/committee (constructor accepts any
  address) before real value. Void is for abandoned zero locks;
  non-zero disputes must be arbitrated (THREAT-MODEL §6).

## 6. Threat model in one paragraph

FHE protects **terms**: side, price, size, verdict, fill,
settlement amount. It does **not** provide network/address
privacy: addresses, timing, existence, cancellation, gas and
both sides at settlement are public. A relayer observer sees
that a decryption happened, never the cleartext.
Zaku claims intent leakage eliminated and settlement enforced —
not anonymity, not a private mempool, not fraud elimination.
No contract can see a bank transfer. Full model: THREAT-MODEL.

## 7. Tests, gas, security review

| Item | Evidence |
|---|---|
| Tests | 92 (85 local + 7 fork), incl. 3 fuzz properties × 64 runs. `forge test` |
| Gas medians | seal 419,596 · match 673,898 · batch 1,898,476 · reveal 61,073 / 765,322 · lock 684,186 · release 537,133 · arbitrate 466,626 · cancel 28,052 |
| Deploy gas | 3,519,232 (method/caveats: JUDGING §Gas) |
| Security review | External review 2026-12-22: 5 findings reproduced as exploit tests, then closed (`ZakuAuditExploits.t.sol`). Two later judge-style reviews verified in code before fixing |
| Formal audit | **None claimed.** Pre-mainnet roadmap item |

## 8. The Nigerian use case, concretely

- **Why traders switch:** public books make rate+size the
  advertisement — rivals undercut, scammers target, countdowns
  pressure. Zaku seals negotiation until both consent, then
  escrows the crypto leg until both confirm.
  Small users get countdown relief; desks stop broadcasting.
  Demand **not yet measured**; no demand claim made.
- **NGN liquidity:** naira has no on-chain testnet asset, so
  the rate is the encrypted term; bank leg settles off-chain,
  attested on-chain. Cold-start is the known marketplace risk;
  targeted RFQ is the wedge — existing desk relationships first.
- **Off-ramp:** buyer pays seller's bank directly today.
  Zaku never holds naira or bank details. Production: licensed
  Nigerian partner cash-out **after** escrow release, never
  inside escrow, sealed terms never sent to partner.
  No partner signed; none claimed.
- **Disputes:** either maker disputes, freezing that match.
  Arbiter rules release/refund — both proven live on v10 via Safe.
  Production: multisig arbiter, 48–72h window, dispute bonds.
- **Mainnet readiness:** Zama live on BSC testnet, BSC mainnet
  planned Q1 2027 after the deadline — testnet by design,
  production-ready in architecture. No mainnet/audit/partner/
  demand claim before it exists.
