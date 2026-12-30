# Zaku — Threat Model

**Zaku — built on Zama Protocol** · BNB Smart Chain testnet (chainId 97)

This document states precisely what Zaku protects, who can see what, and
what still leaks. Sections marked **[DONE]** are implemented and tested
today; **[PLANNED]** items are design decisions not yet in the code — they
are labeled honestly, never claimed as shipped.

## 1. Assets

| Asset | Sensitivity | Where it lives |
|---|---|---|
| Quote terms: side, price (NGN/USDT rate), size | **high** — the trader's book | FHE ciphertext in contract state (`ebool`/`euint64` handles) |
| Match verdict (`matched`) | high — reveals a trading decision | FHE ciphertext, granted to the 2 makers only after **both open** **[DONE]** |
| Fill price / fill size | **high** — the trade itself | FHE ciphertext, granted to the 2 makers only after **both open** **[DONE]** |
| Counterparty identities | medium | on-chain addresses (public by nature of EVM) **[LEAK — by design]** |
| Settlement amount | high | must never travel in plaintext — see §6 |

## 2. Encryption inventory

**Encrypted at rest (contract state):** side, price, size of every quote;
matched verdict, fill price, fill size of every match. Stored as handles —
`getQuote`/`getMatch` return ciphertext, never numbers. **[DONE]**

**Encrypted in motion (inputs):** quote terms enter the chain as FHE
encrypted inputs under a single Zama SDK input proof. The proof binds each
handle to `(pool contract, sender)` — an observer or relayer replaying the
calldata cannot re-target another contract or another sender, and cannot
substitute different values. **[DONE — verified on the live input verifier,
`ZakuPoolForkTest`]**

**Encrypted in motion (decryption):** cleartexts only ever move over the
Zama relayer under a user-signed EIP-712 decryption permit — never on-chain,
never to the app operator. **[DONE]**

## 3. Who can decrypt what (the matrix)

| Data | Maker of the quote | Counterparty | Contract | Anyone else / public |
|---|---|---|---|---|
| Own quote terms | ✅ (their own input, they hold it; contract also grants read on their own `remaining`) | ❌ | persistent `allowThis` (to re-read in match) | ❌ |
| Match verdict | ✅ (after **both** makers call `reveal`) | ✅ (after both open) | ✅ `allowThis` | ❌ **[DONE — tested]** |
| Fill price / fill size | ✅ (after both open) | ✅ (after both open) | ✅ `allowThis` | ❌ **[DONE — tested]** |
| Someone else's quote | ❌ | ❌ | — | ❌ |

- Selective grants happen in `reveal()` — the **second** maker to open
  triggers `FHE.allow(handle, maker)` for exactly two addresses. Before
  that, even the pair cannot decrypt (tested: `test_revealRequiresBothMakers`).
  **There is no `makePubliclyDecryptable` call anywhere in the codebase.**
- Negative tests: a third party attempting user-decrypt on a fill reverts
  (`test_thirdPartyCannotDecryptFill`, `test_fullFlowOnLiveBscTestnetStack`),
  and `decryptPublicValues` on a fill handle fails
  (`test_fillNotPubliclyDecryptable`). The demo's **ATTEMPT PUBLIC DECRYPT**
  button exercises the same denial in the browser.

## 4. What still leaks (documented, by design)

Honesty beat — judges should know we counted:

1. **Participant addresses** — `QuoteSubmitted(quoteId, maker, expiry, counterparty)` and
   who signed each tx. EVM public by default; not hidden. (Since v8 the
   event also carries the counterparty; see §4.9.)
2. **Quote existence and timing** — event + timestamp.
3. **"A match was attempted"** — `MatchCreated` event names the pair, and
   the public `revealed(matchId, maker)` flags plus `RevealRequested` /
   `MatchOpened` events show who asked to open a match and when a pair
   opened one. The *pair* and the *consent state* are public; the *terms*
   are not. Matching never changes a quote's public state — `active` flips
   only on cancellation (no burn, see §5.3).
4. **Cancellation** — `QuoteCancelled` is a public flag flip. Cancelling
   reveals that address X was in the book and is no longer.
5. **Expiry** — stored in plaintext (needed for the cheap on-chain liveness
   check; encrypting it would require decrypt-per-match for a low-value field).
6. **Calldata size / gas patterns** — FHE ops cost more gas than plaintext;
   a sophisticated analyst can infer "FHE comparison happened" but not its
   operands (ciphertext carries no structure).
7. **Correlation** — an observer who sees two addresses interact twice may
   infer a relationship. Cover traffic is out of scope for this hackathon.
8. **Both sides public at settlement (v8 wording)** —
   `SettlementLocked(matchId, locker)` names the address that posted the
   lock (and the bond). Addresses are already public (§4.1), and the
   contract cannot tell which maker is the seller (sides are encrypted);
   but in this demo only the seller locks, so **both sides become public
   at settlement**: the locker is the seller and the other party is the
   buyer. Stated plainly in the README, the demo story card, the step hint
   and the observer view (which shows the escrow row — locker, state,
   receipt handle — with "(seller; the other party is the buyer)"). No
   encrypted term — side, price, size, verdict, fill — is revealed by the
   lock; price, size and fill stay sealed at settlement.
9. **Named counterparty (v8, targeted RFQ — public by design)** — a quote
   may name the one wallet allowed to match it (`counterparty` on the
   quote, emitted in `QuoteSubmitted` / `QuoteSubmittedFor`, readable via
   `quoteCounterparty(quoteId)`). That name is the RFQ recipient and is
   public by design; an observer sees who a quote is addressed to (or
   `0x0`, open to anyone). It is what makes consent informed for a named
   quote (§5.3); it says nothing about the terms.

## 5. MEV & front-running

*(The track asks directly about this. Claims are limited to what the design
actually delivers.)*

### 5.1 What is eliminated: intent leakage

The classic MEV story starts with *seeing the intent*. On a public order
book, the intent is the mempool: `buy 500 USDT @ 1612.50` sits in calldata
for everyone to read, and searchers act on it — copy, undercut, sandwich the
reaction. **Zaku removes intent from the observable surface entirely:**
calldata holds handles and an input proof, contract state holds handles,
events hold ids and addresses. There is no number to act on. This is the
claim we make: **intent leakage is eliminated**, and it is backed by the
observer view in the demo (same chain, same data, zero prices).

### 5.2 What remains — stated precisely

**a) Ordering / "MEV on the match"** — `matchQuotes(idA, idB)` is
permissionless, so a searcher *can* front-run the pair's own match call.
What can they extract? Nothing from ordering alone: the verdict and fill are
computed on ciphertext and granted to the two makers only when both of them
open the match — regardless of which transaction order recorded the pair.
There is no arbitrage to capture from an event whose contents are opaque
to the capturer. What ordering *does* buy:
timing influence over **when** a match is recorded (block-level censorship or
delay), i.e. liveness interference, not value extraction.

**b) Post-fill reaction MEV** — once a pair decrypts their fill, the trade
is economically real: someone might react to on-chain traces (e.g. if a
settlement leg moves tokens). Zaku settles through the confidential token
path (§6): the transfer moves a ciphertext amount, so the trace shows *that*
tokens moved between two addresses, not how many. Any residual reaction
(e.g. trading the *underlying rate* elsewhere) is ordinary market
competition, not protocol MEV.

**c) Mempool observation** — BSC has a single sequencer-ish production
client culture and public mempools; we do **not** claim mempool privacy.
Mitigation for what mempool can see: it only ever sees handles + proof
(see §5.1). We deliberately avoid claiming "private ordering" or
"encrypted mempool" — out of scope, out of honest claims.

**d) Decryption-time leakage** — an observer watching the relayer sees
*that* a decryption happened and *for whom* (permits are signed per user),
but not the cleartext. Repeated decryption patterns could correlate a
trader's activity across quotes they own — same leak class as §4.7.

**e) Griefing / denial** — anyone can spam `matchQuotes` with non-crossing
pairs (gas-heavy FHE work, no value extracted). It costs them gas and emits
events that pollute the tape. Since v2 it changes **nothing else**: no
decryption (§5.3), no burn (`active` is never touched by matching), no
victim funds, no victim order destroyed. **Since v4** matching is bounded
per address: one attempt per `MATCH_COOLDOWN = 15` seconds on both
`matchQuotes` and `batchCross` (`MatchRateLimited`) — matching stays
permissionless, tape spam is capped at ~4 attempts/minute/address.
Time-based only: no stake, no allowlist (both rejected as scope
pre-deadline). The cooldown is written at tx entry and rolls back with
any revert below it; the `lastMatchAt != 0` guard means "never matched"
always passes regardless of timestamp. Not free for the attacker, and
since v4 not unbounded either. Self-match (wash trading) *is* prevented.
Tested: `test_matchRateLimited_perCallerCooldown`,
`test_batchRateLimited_perCallerCooldown`.

**f) Limit disclosure to the counterparty (algebra, not a bug)** — the
fill price is the midpoint `(bid + ask) / 2`. Once both makers decrypt
their fill, each side can solve for the other's limit:
`theirs = 2 * fill - yours`. This is inherent to midpoint clearing and
is **not** fixable on-chain — any two-sided price reveal does it. It
stays private from *everyone else* (granted to the pair only, §5.3);
it is the cost of the pair both seeing one clearing price. Documented
here because the 2026-12-22 external audit raised it (finding 4): it
cannot be "tested" on-chain because it is arithmetic on two values the
pair legitimately holds. Mitigations: **v8 targeted RFQ** (name the one
counterparty you are willing to trade with — only that wallet can match
you, so no stranger can even create the pair; see §5.3), with the
remaining roadmap items a batch uniform-clearing price and a full RFQ
desk with the taker naming the price (README roadmap item 4). Open quotes
(zero counterparty) keep the residual below.

### 5.3 Probing & pinging — the forced-counterparty attack

*(Found by an external review of our own docs, then confirmed line-by-line
in the v1 code. We fix it in v2 rather than merely documenting it — the
walkthrough stays here so judges can audit the reasoning.)*

**The attack against v1 (confirmed, now closed).** The fill was the
midpoint of the two prices and the size the min of the two sizes, both
granted to both makers at match time — and `matchQuotes` was
permissionless. A counterparty who knows their own terms recovers yours
exactly: `your price = 2 × fill − their price`; if the fill size is below
theirs, it *is* your size; the side comes from the match itself. So:

1. Attacker seals `SELL @ ~0, size = huge` (cost: one ordinary quote).
2. Attacker calls `matchQuotes(victimQuote, theirs)` — permissionless,
   no consent, price never validated against anything.
3. If the victim was a BUY: the pair crosses, the attacker decrypts the
   fill, and learns the victim's **exact price and size** (1–2 txs, gas
   only). If the victim was a SELL: no fill, but the attacker still learns
   **the side** — and in v1 *both quotes were marked inactive on every
   match, crossing or not*, so the victim's order was destroyed either way.

v1's own threat model did not model an adversary who *becomes* the pair.
Claims like "nothing decrypts publicly" stayed literally true while the
forced counterparty extracted terms — the gap was consent, not encryption.

**The v2 defense — consent-to-open (implemented, tested).** `matchQuotes`
now grants nothing to any maker and never touches quote state; it only
records `MatchCreated` and computes the fill on ciphertext (contract keeps
`allowThis` for the later open). The verdict and fill are granted to the
pair **only when both makers call `reveal(matchId)`**:

- first `reveal` — records intent only (`RevealRequested`, public flag);
  the caller chose to reveal, nothing decrypts;
- second `reveal` — grants verdict + fill to both makers, consumes the
  encrypted `remaining` size (saturating), emits `MatchOpened`.
- **v7 — consent dies with the quote.** `reveal()` reverts `Inactive` if
  either quote was cancelled and `Expired` once either quote's expiry has
  passed, so a first reveal cannot be held open until the price suits the
  first opener. Tested: `test_revealRevertsAfterQuoteCancelled`,
  `test_revealRevertsAfterQuoteExpiry`. The demo tape renders a
  cancelled/expired match as closed with no OPEN button.
- **v8 — name who may match you (targeted RFQ).** A quote may name ONE
  counterparty (`submitQuote(…, expiry, counterparty)`; zero = open). A
  named quote can only be paired with that wallet: `matchQuotes` reverts
  `CounterpartyNotAllowed` for any other maker (either argument order),
  and `batchCross` skips pairs blocked by a name — reverting
  `CounterpartyNotAllowed` when cross-maker pairs existed but every one
  was blocked (it still reverts `SelfMatch` when every pair was one
  maker). Naming yourself reverts `InvalidCounterparty`. This closes
  blind consent for named quotes: a probe from an address you did not
  choose cannot even create a match, so the victim never has to see a
  stranger's `MatchCreated` before deciding. Open quotes keep consent-to-open
  exactly as in v2. Tested: `test/ZakuTargeted.t.sol` (13 tests —
  open matches anyone, 5-arg overload stays open, targeted only named
  maker, stranger blocked both orders with a blocked probe burning
  nothing, one-sided and mutual targets, open × targeted, self-counterparty
  reverts, batch skip / all-blocked / mutual-mismatch / SelfMatch), plus
  `test_mandateBindsCounterparty`, `test_mandateCannotNameMaker`,
  `test_mandateTargetedQuoteOnlyMatchesNamedMaker` in `ZakuMandate.t.sol`.
  Demo: TARGET column in the quote table, optional named-counterparty field
  on the quote form (validated: blank = open, not yourself), pre-match
  eligibility check, batch bar counts eligible pairs.

An attacker can still force-match anything — but learns **nothing**, not
even the side, and the victim's quote survives untouched. The victim sees
the attacker's address in `MatchCreated` *before* choosing whether to open.
Informed consent, on-chain, per match — and it doubles as the settlement
gate: nothing is fillable until both desks agreed to open.

**Tests:** `test_forcedMatch_revealsNothingUntilBothOpen` (attacker
decrypts nothing, no burn, no consent flags), `test_revealRequiresBothMakers`
(one-sided reveal stays sealed), `test_doubleRevealReverts`,
`test_nonMakerRevealReverts`, `test_consumedQuoteCannotMatchAgain`,
`test_failedMatch_quotesSurviveForRealCounterparty` — plus the live-stack
versions in `ZakuPoolForkTest`.

**Residual (honest):**

- Your **agreed** counterparty learns the trade terms after both open —
  inherent to bilateral trading, not a leak.
- **Open quotes can still be probed.** Targeting closes blind consent for
  named quotes; a quote left open (zero counterparty) can still be paired
  by any address — both makers still consent before anything decrypts, so
  the probe learns nothing, but the victim still sees the stranger's match
  before declining. Name a counterparty when that matters.
- Fill size = `min(remaining)` bounds what one open reveals about the
  larger side (they reveal only the smaller number).
- `MatchCreated` spam remains possible (gas-funded tape pollution, §5.2e);
  it reveals nothing and burns nothing.
- Consent is not settlement enforcement: a party who opens may still fail
  to pay off-chain — and no chain can escrow a bank transfer, stated in
  README scope. What this build does instead, in two steps:
  - **v4 — attestation.** Both makers may `confirmSettlement(matchId)`: a
    mutual on-chain record that the off-chain NGN leg settled
    (`SettlementCompleted` fires when both confirm, one confirmation per
    party, only once the match is open). It records, it does not enforce:
    the contract cannot see bank transfers. Tested:
    `test_settlementAttestation_bothPartiesComplete`,
    `test_settlementConfirm_requiresOpenMatch`,
    `test_settlementConfirm_notMakerReverts`,
    `test_settlementConfirm_twiceReverts`.
  - **v5 → v6 — escrow.** The CRYPTO side is enforceable, and now is:
    since v6 the lock PULLS the fill atomically (receipt-attributed,
    §6.2); it moves only on both attestations, a timeout refund, or an
    arbiter ruling (§6). Tested in `test/ZakuEscrow.t.sol`,
    `test/ZakuAuditExploits.t.sol` and on the live stack in
    `test/SettleFork.t.sol`.
- A **stale match** (created before an earlier match on the same quote
  was opened) used to decrypt a fill computed against pre-consumption
  remaining — on v5 the second match could claim more than was left
  (audit finding 5). **v6 caps each match's fill to both quotes' CURRENT
  remaining at the second reveal**, before any grant leaves the
  contract: the stale match settles exactly what is left (or re-derives
  as no-match when nothing is left), and consumption still saturates, so
  the quote never underflows. Tested:
  `test_staleMatchCappedToRemaining_neverOverClaims`.

**Batch crossing (v3) — same consent, more pairs.** `batchCross(ids)`
builds a match for every cross-maker pair among 2–6 quotes in a single
transaction, filled against a running remaining held in memory (100 →
60 + 40, never 80 + 80 — no storage write at match time). It changes no
consent semantics: it grants nothing to anyone at match time, each
resulting match is opened by its two makers exactly as above, and the
forced-batch adversary learns exactly what a forced single match learns
— nothing, not even a side. Validation is all-or-nothing on public state
(duplicate / unknown / inactive / expired IDs revert before any pair
exists), so a reverted batch reveals only what any single-call revert
would. Same-maker pairs are skipped — addresses are public, so the skip
leaks nothing — and a batch whose every pair is one maker reverts
`SelfMatch`. Batch-specific residual: `MatchCreated` spam gets cheaper
per pair (one tx, up to 15 pairs), inheriting the same gas-funded tape
pollution already noted in §5.2e. Tested by `test/ZakuBatch.t.sol`
(15 tests), worst case sized against the local 20M HCU per-tx cap.

### 5.4 Claims table

| Claim | Status |
|---|---|
| "Intent leakage is eliminated" | ✅ supported: ciphertext-only inputs/state/events, tested observer denial |
| "Front-running your fill price is impossible" | ✅ supported: fill granted to 2 makers only after both open, third-party decrypt reverts |
| "A forced match leaks your terms" | ✅ **not possible in v2** — consent-to-open, tested (`test_forcedMatch_revealsNothingUntilBothOpen`); walkthrough in §5.3 |
| "Matching destroys a non-crossing order" | ✅ **not possible in v2** — matching never touches `active`; consumption is encrypted `remaining`, tested |
| "No MEV exists" | ❌ **not claimed** — ordering griefing and post-fill reaction documented above |
| "Private mempool / no tx observation" | ❌ **not claimed** — out of scope on BSC testnet |

## 6. Settlement (must not re-leak, must not be grabbable) — [DONE v8]

Hiding the quote but settling on a plain ERC-20 transfers a public amount —
the trade re-leaks on the fill block. And letting the seller move the fill
on a manual action means the buyer is protected by nothing but goodwill.
v5 fixed both by holding the crypto side in the pool; v6 makes that hold
**atomic and receipt-attributed** — the pool pulls the fill inside the lock
transaction itself, and everything downstream spends what actually arrived.
v7 makes every match's escrow independent (no global serial slot) and
stops a cancelled or expired quote from holding reveal consent open. v8
makes the demo's payoff gate real: CONFIRM NGN PAID stays disabled until
CHECK RECEIPT shows the receipt covers the fill, and the quote form states
the 100,000 USDC demo shield denomination up front. The settlement path still never
becomes a plaintext.

### 6.1 The confidential path (proven on the live stack)

- Settlement leg goes through the **confidential token path** on testnet
  (`cUSDCMock`, confidential amount transfers), never a plaintext
  `transfer(amount)`.
- The **NGN leg is an encrypted quoted rate** (fixed 1e6 precision integer),
  not a token — naira has no onchain testnet asset; a P2P desk negotiates
  rates. Stated plainly in the write-up.
- **Mechanics (empirically confirmed**, `test_escrowLockAndReleaseOnLiveStack`
  and `test_auditFakeLockCannotStealOrFreezeOnLiveStack` on the real BSC
  testnet FHEVM stack): the seller approves the pool as token operator
  once (`setOperator(pool, until)`, gated client-side on `isOperator`) and
  then `lockSettlement{value: LOCK_BOND}` **pulls the fill in the same
  transaction** via `confidentialTransferFrom`. No separate transfer step,
  no manual ACL grant on the fill — the pull re-grants the fill handle to
  the token itself, inside the transaction.
- The pull returns the handle of **what actually moved** (the wrapper's
  `select(sufficient, amount, 0)` — the full amount or zero, never a
  partial), stored as `escrows[matchId].receipt`. Both makers are
  `FHE.allow`ed on the receipt at lock. In the demo the buyer's **CHECK
  RECEIPT** button decrypts it (`revealReceipt`) and compares the amount
  with the revealed fill before paying naira: a receipt below the fill
  shows `RECEIPT X < FILL — do not pay naira, dispute`. **v8 hard gate:**
  CONFIRM NGN PAID is rendered disabled (with the hint "CHECK RECEIPT
  first — CONFIRM NGN PAID unlocks only when the receipt covers the fill")
  until this wallet's receipt check shows `receipt >= fill`; the confirm
  handler repeats the check defensively, so no code path attests before
  the receipt is verified. Tested live on v8: a synthetic click on the
  disabled button logs the refusal and sends no tx; after CHECK RECEIPT
  reads 6.00 USDT the button enables and both wallets confirm (fresh-pool
  E2E: txs `0xc2fb92…f6eaa9` seller, `0x1004e0…76d9bb` buyer, release
  `0xa20827…f7ca50`; the earlier run on the superseded first v8 pool was
  `0xb21f60…fe98f5` / `0x0fb09a…0c5256`).
- **Fixed-denomination demo shield (v7).** The demo's shield step
  mints/approves/wraps a fixed **100,000 USDC** constant (`SETTLE_SHIELD`
  in `demo/src/zaku.ts`) — the same plaintext amount for every trade, never
  the fill size — so the shield transactions cannot leak the trade size.
  The pool still pulls only the encrypted fill from that balance inside
  `lockSettlement`. Honest limit of the demo: a fill above 100,000 USDC (or
  any shortfall) pulls a zero receipt, and CHECK RECEIPT surfaces the
  shortfall so the buyer disputes instead of paying. **v8:** the quote
  form shows the 100,000 USDC demo shield denomination as static hint text and
  turns a red warning on the moment the typed size exceeds 100,000 (the
  tape and lock handler also warn if a fill is above the shield), so the
  limit is visible before a quote is sealed instead of only after lock.
- Gotcha recorded for implementers: `confidentialTransfer` /
  `confidentialTransferFrom` return a **handle** (the transferred amount
  ciphertext), not a `bool`. An interface declaring `returns (bool)` passes
  solc but reverts with empty data at the first instruction after the call
  (solc's `word <= 1` ABI validation) — bisected and confirmed on-chain
  (`settle_v4..v7` traces).
- The fill is spent using the **receipt handle as the amount**, not a
  balance read: the pool is ACL-allowed on the receipt (the wrapper
  granted it persistently on arrival), while `confidentialBalanceOf(this)`
  is a `view` and a view call cannot grant ACL — it would hand back a
  handle the pool may not be allowed to use. The pool re-grants the token
  immediately before spending, so a locker who revokes the token's grant
  mid-flight cannot deadlock release, refund or arbitration.

### 6.2 What the escrow holds — and how attribution actually works

v6 attribution is **by construction, not by role**. The lock is one
transaction:

1. the seller calls `token.setOperator(pool, until)` once (free, any
   address can do it — gated client-side on `isOperator`);
2. the same maker calls `lockSettlement{value: LOCK_BOND}(matchId)`,
   which **pulls the fill atomically**: `confidentialTransferFrom(seller,
   pool, fillSize)` inside the same tx, storing the returned handle as
   `escrows[matchId].receipt`.

There is no step for the contract to fail to see — the receipt *is* the
pull's own return value, so nothing needs verifying against an event, and
no role is involved in attribution.

**Observed live semantics (not assumed).** The wrapper's `_update`
*saturates*: `transferred = select(sufficient, amount, 0)` — it never
reverts on a shortfall and never moves more than the balance covers. This
was pinned down against the real deployed cUSDC wrapper on BSC testnet in
`test_auditFakeLockCannotStealOrFreezeOnLiveStack` (the deliberate fork run
before the v6 redeploy), which logged on-chain:

- `shortfall lock (1 USDC vs 6 fill) locked: true` — the pull succeeded
  with a **zero receipt** (locker had 1, fill was 6, nothing moved);
- `never-held lock locked: true` — a locker who never held the token
  also gets a zero receipt, not a revert.

In both cases the escrow then resolved through the normal flow
(attest → release): the receipt spend moved **nothing**, no value was
minted, the bond round-tripped to the locker, and the escrow closed —
with no arbiter involvement. The local mock mirrors this exact `_update`
(saturating decrease, persistent grants on the transferred handle); the one
documented divergence (a never-held address materializes a zero handle
locally, where the live wrapper reads the mapping directly) is what the
fork test exists to answer, and empirically both stacks saturate.

Why that is still safe, precisely:

- **Receipt-by-pull.** Release and refund spend `escrows[matchId].receipt`
  — per-match, what actually arrived — never the computed `fillSize` and
  never the pool's aggregate balance. A fake lock's zero receipt moves
  zero; no escrow can ever spend another's in-flight deposit. (On v5 it
  could: the audit's finding 1, reproduced against the old code before
  the fix.)
- **Per-match escrow, no global slot (v7).** Every match owns its own
  `escrows[matchId]` record — there is no `activeEscrow` / `EscrowBusy`
  serial slot any more (v6 kept one as a throughput/simplicity choice; a
  review showed two wallets could freeze the pool's other matches with a
  dispute, so v7 removed it). A lock, dispute or frozen timeout on one
  match touches nothing else: `test_parallelEscrowsSettleIndependently`
  locks, attests and releases match 1 while match 0 stays disputed until
  the arbiter rules, and `test_terminalEscrowNeverRelocks` shows a
  terminal escrow (`Released` / `Refunded` / `Voided`) can never reopen.
  A match with an existing record says `EscrowExists`; any other match
  locks independently.
- **A zero-receipt lock self-resolves.** It holds only its own escrow and
  bond until the parties act: both attest → release spends the zero
  receipt and closes the escrow; nobody acts → after `SETTLE_WINDOW`
  anyone calls refund, same outcome. No arbiter, no freeze, no mint (all
  three asserted locally in `ZakuAuditRegressionTest` and on the live
  stack in the fork test above), and other matches keep settling (v7).
  Residual, stated: during the window that match's bond is locked and its
  fill not yet delivered — the counterparty's protection is watching the
  receipt they can both read (granted at lock, surfaced by the demo's
  CHECK RECEIPT) and disputing before the window ends, exactly as for any
  lock. The demo uses a 60s window so this is watchable; production would
  use 48–72h.
- **`voidEscrow` is a safety net, not the only unblock.** It still
  exists for a lock the parties will not resolve: bond slashed to the
  counterparty, that escrow closes, no fill moves. **Voiding a lock whose
  receipt is NOT zero would strand real tokens** — in that case the
  arbiter must `arbitrate` instead. That trusted-role mistake is stated
  plainly, not hidden (and `test_voidSlashesBondToCounterparty` runs it
  on a lock that DID pull a real receipt).

### 6.3 Who can move the fill

| Path | Who | Condition |
|---|---|---|
| `releaseSettlement` | anyone | BOTH makers have `confirmSettlement`ed |
| `refundSettlement` | anyone | window elapsed AND not mutually attested AND the counterparty (the NGN payer) has not attested |
| `disputeSettlement` | either maker | freezes the timeout; only an arbiter ruling ends it |
| `arbitrate` | arbiter only | Locked or Disputed |
| `voidEscrow` | arbiter only | lock the parties will not resolve; bond → counterparty; a NON-zero receipt must be `arbitrate`d instead or it strands |

- **Both terminal paths spend the per-match receipt** (`_sendFill`):
  release hands `escrows[matchId].receipt` to the counterparty, refund
  hands it back to the locker — a zero receipt moves zero on either.
- **Binary rulings only.** `arbitrate(matchId, bool)` sends the whole fill
  one way. A split ruling would require decrypting the fill to the arbiter,
  which this build does not do.
- **State is written before any external call** in `_resolve`: the
  escrow's terminal state (`Released` / `Refunded`) is set first, then
  the fill moves, then the bond — a re-entrant receiver of either finds
  that escrow closed (`EscrowNotLocked`) and cannot re-enter. No other
  match's escrow is touched.
- The contract **never auto-fires** anything: refund and release are
  permissionless calls, not timers.

### 6.4 Trust assumptions, listed

- **Arbiter liveness and honesty** (demo: the deployer wallet, shown in the
  UI). It rules disputes and resolves abandoned locks, and can be wrong —
  `voidEscrow` on a lock with a NON-zero receipt strands that receipt
  (the remedy is `arbitrate`, stated in §6.2); releasing to the wrong
  side moves the fill. Attribution itself needs no role since v6.
- **Counterparty watchfulness** within `SETTLE_WINDOW` — now on better
  footing: the receipt is granted to both makers AT LOCK, so the buyer
  reads exactly what arrived before paying fiat, and disputes if it came
  up short. What remains unverifiable on any chain is the NGN leg itself.
- **Parallel per-match escrows (v7)** — each match settles on its own
  window; a dispute freezes only that match's timeout. There is no
  pool-wide lock slot to grief. `lockSettlement` still requires both
  makers to have opened the match, and a match with any existing escrow
  record (`Released` / `Refunded` / `Voided` included) never reopens.
- **Demo fixed shield limit** — the demo shields 100,000 USDC regardless of
  trade size (so the shield cannot leak size), so a fill above 100,000 USDC
  pulls a zero receipt; since v8 the quote form states this limit and warns
  above it, and the buyer's CHECK RECEIPT (required before CONFIRM NGN
  PAID unlocks) surfaces the shortfall before naira changes hands. A
  production deployment picks a shield
  denomination/range that covers its expected tickets — a demo parameter,
  not a protocol limit. The NGN leg still has no on-chain verification.

## 7. Agent path (prompt-injection defense) — [DONE]

Implemented: **signed exact terms**. A trader signs an EIP-712 message —
`QuoteMandate(maker, counterparty, side, price, size, expiry)` under domain
`(name "Zaku", version "1", chainId, pool)` — and an agent may only relay a
quote whose bytes match that signature exactly. Any alteration (one handle
byte, one second of expiry, the named counterparty, a different maker)
recovers to a different signer → `InvalidSignature`; a mandate naming the
maker as its own counterparty reverts `InvalidCounterparty`; no signature →
no quote through `submitQuoteFor`.

- Property: *FHE hides the terms, the signature binds them* — **encrypted
  but committed.**
- Threat addressed: a prompt-injected agent cannot fabricate terms — it can
  only relay what the owner already signed. This is the "1-cent change voids
  approval" control, applied to intent *privacy* as well as intent *content*.
- **Mechanics (why the maker encrypts bound to the agent):** the Zama input
  proof verifies against `msg.sender` (`Impl.verify →
  verifyInput(handle, msg.sender, proof)`), so the maker's wallet encrypts
  with the agent's address as the bound user — then only that agent can
  submit the proof, and only with the maker's signature over the exact
  handles. One mandate digest creates exactly one quote (replay guard).
- Agent authority is **submit-only**: `cancelQuote` still requires
  `msg.sender == maker` (tested).
- Honest limits, stated plainly:
  - The signature binds the **ciphertexts**, not plaintext numbers — the
    contract cannot read plaintexts. The maker must sign handles produced
    by their own wallet's encryption (a UI should display the plaintext
    terms next to the handles at signing time). Signing handles someone
    else encrypted would authorize plaintexts the maker never saw.
  - Delegation is public: `QuoteSubmittedFor(quoteId, maker, agent, expiry, counterparty)`
    names both parties and the target (same leak class as §4 — addresses,
    not terms).
  - The counterparty is bound into the mandate (v8): the agent cannot
    redirect a named quote to another wallet, and a targeted relayed quote
    only matches the maker it names.
- Evidence: `test/ZakuMandate.t.sol` — 11 tests: valid relay (quote belongs
  to maker, fill decrypts to maker, agent denied), tampered expiry, tampered
  handle, wrong signer, garbage signature, replay, agent-cannot-cancel, plus
  the three v8 counterparty tests (`test_mandateBindsCounterparty`,
  `test_mandateCannotNameMaker`, `test_mandateTargetedQuoteOnlyMatchesNamedMaker`).

## 8. Trusted / untrusted components

| Component | Trust |
|---|---|
| Zama FHEVM stack (executor, ACL, KMS, relayer) | protocol trust — inherited, not ours |
| **Arbiter** (`ARBITER`, immutable) | **trusted role** — rules `arbitrate`/`voidEscrow`; can be wrong or unavailable (§6.4). Demo: the deployer wallet, shown in the UI. No other authority |
| ZakuPool contract | trust-minimized: no admin keys, no owner functions, no upgrade, permissionless match, consent-to-open reveal |
| Demo frontend | untrusted viewer — handles all user keys in-browser, no server |
| Wallet (EIP-712 permits) | user trust — user signs exactly what they see |
| Deployer key (`.env`) | local only, gitignored, testnet-only value |

ZakuPool itself: **no owner, no admin, no upgrade, no pause** — anyone can
`matchQuotes`, only a maker can `cancelQuote`, a match opens only with both
makers' consent, nobody can read a fill they are not party to, and the only
privileged address in the whole system is the arbiter, whose powers are
exactly two: rule a live escrow (`arbitrate`, binary) and resolve a lock
the parties will not (`voidEscrow`, bond slash — safe only for a zero
receipt, §6.2). Neither can read anything.
