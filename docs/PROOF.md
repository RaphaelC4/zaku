# Zaku — proof index

**Zaku — built on Zama Protocol** · BNB Smart Chain **testnet** (chainId 97)

One page for a judge who asks: *show me.* Every claim below points at a
deployed address, a transaction, a named test, or an honest limit. Detail
lives in [README](../README.md), [JUDGING](JUDGING.md) and
[THREAT-MODEL](THREAT-MODEL.md); this page is the map, not a second copy.

Live demo: https://zaku-bnb.vercel.app · Video (1:20):
https://youtu.be/oHoDFjtbKcY · Repo: https://github.com/RaphaelC4/zaku

## 1. Deployed addresses + reproducible live flow

| Item | Value (BSC testnet, chain 97) |
|---|---|
| `ZakuPool` (v9, current) | `0xe73e7a5e3cf3fedf55cb52454889b63bcfe43bd2` |
| Deploy tx / block / gas | `0xf30b7228af6162aceb5b74e6ed3471cf9ccb13e0fa4cb5b7b8099caf30ad0cdc` · block 151407727 · 3,519,232 gas @ 0.1 gwei |
| Arbiter (dispute resolver) | `0x9FC8dAFF60ca09BEe8d4aEeA8F3fc84c9E8c3167` |
| Settlement token | Zama `cUSDCMock` confidential wrapper (testnet mock, by hackathon rule) |
| Settle window / lock bond | 60s (demo value; production 48–72h) / 0.0005 tBNB |

v9 is the same contract code as v8 with a fresh arbiter, redeployed
2026-12-30 because the v8 arbiter key was unavailable to the operator —
dispute resolution must never be unreachable. Superseded pools stay
on-chain and are listed in README §Deploy.

**Reproduce it yourself (two wallets, ~5 minutes):** open the live demo,
connect wallet A on chain 97, seal BUY 6 @1610 naming wallet B; switch to
B, seal SELL 6 @1590; match; both open the match (fill 6 @ ₦1,600
decrypts to A and B only); B locks escrow; both CHECK RECEIPT; both
confirm; release. Then use Privacy → "try to open it as a stranger":
public decrypt is refused. Locally: `forge test` (85 local tests, zero
network; 7 fork tests hit the live BSC testnet FHEVM stack).

**Live transactions (v9, 2026-12-30):** happy path seal
`0xfdbf5c26a83c825b4bd730233ba7788350cd1af3c5c0b56dd7c0d18668a90f3d`,
match `0xb5ae6c123dae57bdce7d7af99d9bda8151af80371bd256918810f7180cc41a4e`,
lock `0x3949f0815aedcd7ea22a9f788bbab6ff12baf71c6de069b2826ed270558068f0`,
release `0x2aa03a6888355f1d428350aa61a9cfad64452b737c6de492563982cefaff63d4`;
dispute freeze `0xf2a76021e8fc85da013a27df40ebf3683b8373ea99aeefc402a802c7c68ca696`,
arbiter release ruling
`0x6a8982595d25d2db37358902034fbc15557d9acc4b5cba72807ea3ae635de5ab`,
arbiter refund ruling
`0xbc440c11651c44a332870928ef69b83e32ca567a8fea63c1610afa600963150b`.
Observer public decrypt refused; stranger dispute/arbitrate and
refund-while-disputed reverted. Earlier v8 proof (batch, agent relay,
timeout refund, wrong-counterparty revert) is linked in README §Judge path.

## 2. Adversarial tests

92 tests total: 85 local + 7 fork against the live stack. The attacks a
reviewer would try, and where each is answered:

| Attack | Answer | Evidence |
|---|---|---|
| Reveal access — stranger decrypts the fill | ACL grants go to exactly the two makers, only after both consent; no `makePubliclyDecryptable` on fill data anywhere | `test_thirdPartyCannotDecryptFill`, `test_fillNotPubliclyDecryptable`, `test_revealRequiresBothMakers`, `test_nonMakerRevealReverts`, `test_doubleRevealReverts` |
| Forced match / probing — pair a victim's quote to learn terms | Matching decrypts nothing and burns nothing; consent-to-open means a forced pair reveals zero until the victim also opens; targeted quotes only pair with the named wallet | `test_forcedMatch_revealsNothingUntilBothOpen`, `test_failedMatch_quotesSurviveForRealCounterparty`, `ZakuTargeted.t.sol` (13) |
| Replay — reuse a signed agent mandate | One mandate digest creates exactly one quote; tampered handle/expiry/counterparty/signer reverts | `test_mandateReplayReverts`, `test_tamperedHandleReverts`, `test_tamperedExpiryReverts`, `test_wrongSignerReverts`, `test_garbageSignatureReverts` |
| Cancellation abuse — agent or stranger cancels your quote; reveal after cancel | `cancelQuote` requires `msg.sender == maker`; reveal reverts `Inactive`/`Expired` after cancel/expiry | `test_agentCannotCancel`, `test_cancelByNonMakerReverts`, `test_cancelledQuoteCannotMatch`, `test_revealRevertsAfterQuoteCancelled`, `test_revealRevertsAfterQuoteExpiry`, `test_expiredQuoteCannotMatch` |
| Timeout games — refund early, refund after mutual attestation, refund during dispute | Refund only after window, blocked by counterparty claim, mutual attestation, or an open dispute | `test_refundAfterWindow`, `test_refundBlockedByCounterpartyClaim`, `test_refundBlockedByMutualAttestation`, `test_disputeFreezesTimeoutThenArbiterReleases` |
| Front-running — copy/undercut a visible intent; swap terms in flight | Calldata/state/events carry handles only, no numbers to act on; input proof binds handles to (pool, sender), so terms cannot be substituted; match ordering extracts nothing because grants need both makers | THREAT-MODEL §5; `test_matchRateLimited_perCallerCooldown`, `test_batchRateLimited_perCallerCooldown` |
| Oracle failure | **No price oracle exists to fail.** The NGN/USDT rate is the makers' own encrypted quote; fill is the encrypted midpoint. There is no external feed in the trust path | `src/ZakuPool.sol` (no oracle interface); THREAT-MODEL §8 trust table |
| Relayer / RPC failure | Decryption cleartexts move only over the Zama relayer under a user-signed EIP-712 permit — a relayer outage delays reveal, it cannot forge or read terms. Demo reads try three BSC testnet RPCs with retry, so one dead RPC does not blank the status strip | THREAT-MODEL §2/§8; `demo/src/chain.ts` `RPC_URLS`, `readPoolConfigAnon` fallback |
| Escrow theft — fake lock, tokenless lock, double-claim | Atomic pull-lock; release/refund spend the per-match receipt, so a fake lock's zero receipt moves nothing; fill capped to current remaining at reveal | `ZakuAuditExploits.t.sol` (5 regressions), `test_auditFakeLockCannotStealOrFreezeOnLiveStack`, `test_regression_quoteNeverOverFilledAcrossMatches` |
| Spam / griefing | Per-caller match cooldown; batch capped (`MAX_BATCH`) and sized against the HCU budget | `test_maxBatchWorstCase`, rate-limit tests above |

Honest residual: midpoint clearing lets each maker infer the other's limit
(`theirs = 2·fill − yours`) — arithmetic on values the pair legitimately
holds, documented in THREAT-MODEL §5.2f. Targeted RFQ closes blind consent
for named quotes; uniform clearing is roadmap.

## 3. What is encrypted, who decrypts, what stays public

| Data | Encrypted? | Who can decrypt | Public metadata |
|---|---|---|---|
| Quote side / price / size | Yes — FHE in browser, handles on-chain | The maker (own input); contract via `allowThis` | Maker address, quote existence, timing, expiry, named counterparty |
| Match verdict, fill price/size | Yes | The two makers, only after **both** open | That a match exists, the pair, consent state |
| Settlement amount | Yes — confidential token pull, receipt handle | Both makers (receipt check) | Locker address (= seller in demo; other party is buyer), escrow state, bond |
| Agent mandate terms | Yes — signature binds ciphertexts | Maker, not the agent | Maker + agent addresses, counterparty |
| NGN bank transfer | n/a — off-chain | The two parties' banks | Only the on-chain attestation that both confirmed |

Full matrix and leak inventory: THREAT-MODEL §3–§4.

## 4. Two complete users, end to end

A (buyer) seals BUY 6 @1610 naming B. B (seller) seals SELL 6 @1590.
Anyone may call match — it runs on ciphertext and reveals nothing. A opens,
B opens: fill 6 @ ₦1,600 decrypts to A and B only; a stranger's public
decrypt is refused. B shields, approves the pool once, locks: the fill is
pulled into escrow atomically with the bond. Both decrypt the receipt and
check it covers the fill before any naira moves. A pays naira by bank
transfer, both attest, release spends the receipt to A and returns B's
bond. Failure branches are equally live: timeout refund, dispute freeze,
arbiter release ruling, arbiter refund ruling — all run on v9 above.
Batch crossing (up to 6 sealed quotes, one tx) and signed agent relay
were proven live on v8; same code on v9.

## 5. Why escrow cannot be stolen or locked forever

- **No unilateral theft:** the fill moves only on (a) both makers'
  attestations, (b) timeout refund under its guards, or (c) an arbiter
  ruling. Release/refund spend the per-match receipt created by the
  atomic pull — there is no aggregate pool balance for a fake lock to
  drain, and a zero-receipt lock moves nothing.
- **No indefinite lock:** every escrow has an exit — mutual release,
  window refund, dispute → arbiter ruling, or arbiter void for abandoned
  locks. A dispute freezes only that match's timeout; parallel escrows
  keep settling (`test_parallelEscrowsSettleIndependently`,
  `test_terminalEscrowNeverRelocks`).
- **Trusted role, stated plainly:** the arbiter is a single known operator
  on testnet. Mainnet path is a Safe multisig/committee as arbiter (the
  constructor already accepts any address) before real value. Voiding a
  non-zero receipt would strand it, so void is for abandoned zero locks;
  non-zero disputes must be arbitrated (THREAT-MODEL §6).

## 6. Threat model in one paragraph

FHE confidentiality protects **terms**: side, price, size, verdict, fill,
settlement amount. It does **not** provide network/address privacy:
addresses, timing, quote/match existence, cancellation, gas patterns and
both sides at settlement are public, and a relayer observer can see that a
decryption happened and for whom, never the cleartext. Zaku claims intent
leakage eliminated and settlement mechanics enforced; it does not claim a
private mempool, anonymity, or fraud elimination — no contract can see a
bank transfer. Full model, MEV section and claim table: THREAT-MODEL.

## 7. Tests, gas, security review

- **Tests:** 92 (85 local zero-network across 6 suites + 7 fork on the
  live BSC testnet FHEVM stack), incl. 3 fuzz properties × 64 runs.
  CI badge in README; `forge test` reproduces.
- **Gas (measured):** deploy 3,519,232. Medians — seal 419,596; match
  673,898; batchCross 1,898,476; reveal 61,073 first / 765,322 second;
  lock 684,186; release 537,133; arbitrate 466,626; cancel 28,052.
  Method and caveats in JUDGING §Gas.
- **Security review:** an external review (2026-12-22) raised five escrow
  findings; each was reproduced as an exploit test against the pre-fix
  code, then closed — regressions live in `ZakuAuditExploits.t.sol`.
  Two later judge-style reviews (v7, v8) were verified in code before
  fixing; tables in JUDGING. This is **not** a formal audit, and none is
  claimed: audit is a pre-mainnet roadmap item.

## 8. The Nigerian use case, concretely

- **Why traders switch:** on public P2P books the rate and size are the
  advertisement — rivals undercut visible liquidity and scammers target
  it, under seller countdowns, with short payments and fake screenshots
  documented in README §Market. Zaku keeps the negotiation sealed until
  both sides consent, then holds the crypto leg in escrow until both
  confirm. Small users get countdown relief; desks stop broadcasting
  their book. Demand is honestly **not yet measured** — no desks were
  interviewed or surveyed, and no demand claim is made.
- **NGN liquidity:** naira has no on-chain testnet asset, so the rate is
  the encrypted quoted term and the bank leg settles off-chain between
  the parties, attested on-chain. Cold-start liquidity is the known
  marketplace risk; targeted RFQ (name your counterparty) is the wedge —
  existing desk relationships move first, no public book to bootstrap.
- **Off-ramp assumptions:** today the buyer pays the seller's bank
  directly; Zaku never holds naira or bank details. Production path is a
  licensed Nigerian partner for cash-out **after** escrow release, never
  coupled inside escrow, with sealed terms never sent to the partner.
  No partner is signed yet and none is claimed.
- **Dispute handling:** either maker disputes, freezing that match's
  timeout; the arbiter rules release or refund (both proven live on v9).
  Production: multisig arbiter, longer window (48–72h vs 60s demo),
  dispute bonds on the roadmap.
- **Mainnet readiness:** Zama Protocol is live on BSC testnet with BSC
  mainnet planned Q1 2027, after this hackathon's deadline — so the
  submission is testnet by design, production-ready in architecture:
  same code, config switch, multisig arbiter, audit, partner off-ramp.
  No mainnet, audit, partner or demand claim is made before it exists.
