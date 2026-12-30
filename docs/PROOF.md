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
| Honest limits | Single arbiter, demand unmeasured, no formal audit, no partner signed |

| Link | |
|---|---|
| Live demo | https://zaku-bnb.vercel.app |
| Video (1:20) | https://youtu.be/oHoDFjtbKcY |
| Repo | https://github.com/RaphaelC4/zaku |
| Detail | [README](../README.md) · [JUDGING](JUDGING.md) · [THREAT-MODEL](THREAT-MODEL.md) |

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

**Trade room — real desk on the v9 pool.**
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
| `ZakuPool` (v9, current) | `0xe73e7a5e3cf3fedf55cb52454889b63bcfe43bd2` |
| Deploy tx | `0xf30b7228af6162aceb5b74e6ed3471cf9ccb13e0fa4cb5b7b8099caf30ad0cdc` |
| Block / gas | 151407727 · 3,519,232 @ 0.1 gwei |
| Arbiter (dispute resolver) | `0x9FC8dAFF60ca09BEe8d4aEeA8F3fc84c9E8c3167` |
| Settlement token | Zama `cUSDCMock` (testnet mock, by hackathon rule) |
| Settle window / bond | 60s demo value (production 48–72h) / 0.0005 tBNB |

v9 = same code as v8, fresh arbiter, redeployed 2026-12-30
because the v8 arbiter key was unavailable to the operator.
Dispute resolution must never be unreachable.
Superseded pools: README §Deploy.

**Reproduce it (two wallets, ~5 minutes):**

1. Open live demo, connect wallet A on chain 97.
2. A seals BUY 6 @1610 naming wallet B.
3. B seals SELL 6 @1590. Match.
4. Both open: fill 6 @ ₦1,600 decrypts to A and B only.
5. B locks escrow. Both CHECK RECEIPT. Both confirm. Release.
6. Privacy → "try to open it as a stranger": refused.

Locally: `forge test` — 85 local tests, zero network;
7 fork tests hit the live BSC testnet FHEVM stack.

**Live transactions (v9, 2026-12-30):**

| Step | Tx |
|---|---|
| Seal | `0xfdbf5c26a83c825b4bd730233ba7788350cd1af3c5c0b56dd7c0d18668a90f3d` |
| Match | `0xb5ae6c123dae57bdce7d7af99d9bda8151af80371bd256918810f7180cc41a4e` |
| Lock | `0x3949f0815aedcd7ea22a9f788bbab6ff12baf71c6de069b2826ed270558068f0` |
| Release | `0x2aa03a6888355f1d428350aa61a9cfad64452b737c6de492563982cefaff63d4` |
| Dispute freeze | `0xf2a76021e8fc85da013a27df40ebf3683b8373ea99aeefc402a802c7c68ca696` |
| Arbiter release | `0x6a8982595d25d2db37358902034fbc15557d9acc4b5cba72807ea3ae635de5ab` |
| Arbiter refund | `0xbc440c11651c44a332870928ef69b83e32ca567a8fea63c1610afa600963150b` |

Also live: observer public decrypt refused;
stranger dispute/arbitrate reverted;
refund-while-disputed reverted.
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

Failure branches, equally live on v9: timeout refund,
dispute freeze, arbiter release, arbiter refund.
Batch (≤6 quotes, one tx) and agent relay proven on v8;
same code on v9.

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
  Arbiter rules release/refund — both proven live on v9.
  Production: multisig arbiter, 48–72h window, dispute bonds.
- **Mainnet readiness:** Zama live on BSC testnet, BSC mainnet
  planned Q1 2027 after the deadline — testnet by design,
  production-ready in architecture. No mainnet/audit/partner/
  demand claim before it exists.
