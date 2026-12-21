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

1. **Participant addresses** — `QuoteSubmitted(quoteId, maker, expiry)` and
   who signed each tx. EVM public by default; not hidden.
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
  - **v5 — escrow.** The CRYPTO side is enforceable, and now is: the fill
    is held by the pool and moves only on both attestations, a timeout
    refund, or an arbiter ruling (§6). Tested in `test/ZakuEscrow.t.sol`
    and on the live stack in `test/SettleFork.t.sol`.
- A **stale match** (created before an earlier match on the same quote
  was opened) decrypts a fill computed against pre-consumption remaining —
  the over-claim is visible to the quote's maker, who holds both fills.
  Consumption saturates, so the quote never underflows, and nothing
  forces settlement of the stale fill. Tested:
  `test_staleMatchOverclaim_saturatesNeverUnderflows`.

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
(14 tests), worst case sized against the local 20M HCU per-tx cap.

### 5.4 Claims table

| Claim | Status |
|---|---|
| "Intent leakage is eliminated" | ✅ supported: ciphertext-only inputs/state/events, tested observer denial |
| "Front-running your fill price is impossible" | ✅ supported: fill granted to 2 makers only after both open, third-party decrypt reverts |
| "A forced match leaks your terms" | ✅ **not possible in v2** — consent-to-open, tested (`test_forcedMatch_revealsNothingUntilBothOpen`); walkthrough in §5.3 |
| "Matching destroys a non-crossing order" | ✅ **not possible in v2** — matching never touches `active`; consumption is encrypted `remaining`, tested |
| "No MEV exists" | ❌ **not claimed** — ordering griefing and post-fill reaction documented above |
| "Private mempool / no tx observation" | ❌ **not claimed** — out of scope on BSC testnet |

## 6. Settlement (must not re-leak, must not be grabbable) — [DONE v5]

Hiding the quote but settling on a plain ERC-20 transfers a public amount —
the trade re-leaks on the fill block. And letting the seller move the fill
on a manual action means the buyer is protected by nothing but goodwill.
v5 fixes both: the crypto side is **held by the pool**, and it still never
becomes a plaintext.

### 6.1 The confidential path (unchanged, proven on the live stack)

- Settlement leg goes through the **confidential token path** on testnet
  (`cUSDCMock`, confidential amount transfers), never a plaintext
  `transfer(amount)`.
- The **NGN leg is an encrypted quoted rate** (fixed 1e6 precision integer),
  not a token — naira has no onchain testnet asset; a P2P desk negotiates
  rates. Stated plainly in the write-up.
- **Mechanics (empirically confirmed**, `test_escrowLockAndReleaseOnLiveStack`
  on the real BSC testnet FHEVM stack): the seller re-grants `fillSize` to
  the token with one `ACL.allow(fillHandle, CUSDC)` call (persistent, public
  `Allowed` event — reveals *that* H is spendable by the token, not what H
  is worth), then calls `confidentialTransfer` — no operator grant.
- Gotcha recorded for implementers: `confidentialTransfer` returns a
  **handle** (the resulting balance ciphertext), not a `bool`. An interface
  declaring `returns (bool)` passes solc but reverts with empty data at the
  first instruction after the call (solc's `word <= 1` ABI validation) —
  bisected and confirmed on-chain (`settle_v4..v7` traces).
- The fill is spent using the **fill handle as the amount**, not a balance
  read: the pool is ACL-allowed on every fill it computes (`allowThis` at
  match time), while `confidentialBalanceOf(this)` is a `view` and a view
  call cannot grant ACL — it would hand back a handle the pool may not be
  allowed to use. The pool re-grants the token immediately before spending,
  so a locker who revokes the token's grant mid-flight cannot deadlock
  release, refund or arbitration.

### 6.2 What the escrow holds — and how attribution actually works

The wrapper has **no pull API**, so a contract cannot take custody of the
fill in one transaction. The lock is therefore two steps, and the second
step is verified by a role, not by code:

1. the seller calls `confidentialTransfer(pool, fillSize)` (their own tx);
2. the same maker calls `lockSettlement{value: LOCK_BOND}(matchId)`.

**Honest limit:** the contract cannot know that step 1 happened — it never
sees its own incoming ciphertext attribution. The **arbiter** checks it
against the token's public `ConfidentialTransfer(from, to, amount)` event
(handle identity, not value). This is a trusted-role check and is stated as
one, not dressed up as an on-chain guarantee.

Why that is still safe, precisely:

- **Serial escrow slot** (`activeEscrow = matchId + 1`, one live lock at a
  time). Receipts are not attributable per match on-chain, so instead of
  pretending they are, only one lock can ever be live — which means the
  pool's token balance belongs to that lock, and a fake lock can never
  spend a real one's funds.
- **Fake lock → `voidEscrow` (arbiter):** no fill moves (there is none to
  move), the slot reopens, and the `0.0005 tBNB` bond is slashed to the
  counterparty — griefing costs money and pays the person it targeted.
- **Residual exposure, stated:** between a fake lock and the arbiter's
  void, the counterparty's protection is the `SETTLE_WINDOW` — they must
  either `confirmSettlement` (which blocks the refund as the payer's claim)
  or `disputeSettlement` before the locker's refund becomes callable. The
  demo deploys a **60s** window so this is watchable; production would use
  48–72h. Dispute-side bonds are roadmap, not built.
- **`voidEscrow` moves no fill on purpose.** A fake lock has no receipt;
  but voiding a lock that *did* receive tokens would strand them, so in
  that case the arbiter must `arbitrate` instead. That is a trusted-role
  mistake with a stated remedy, not a hidden one.

### 6.3 Who can move the fill

| Path | Who | Condition |
|---|---|---|
| `releaseSettlement` | anyone | BOTH makers have `confirmSettlement`ed |
| `refundSettlement` | anyone | window elapsed AND not mutually attested AND the counterparty (the NGN payer) has not attested |
| `disputeSettlement` | either maker | freezes the timeout; only an arbiter ruling ends it |
| `arbitrate` | arbiter only | Locked or Disputed |
| `voidEscrow` | arbiter only | lock with no token receipt; bond → counterparty |

- **Binary rulings only.** `arbitrate(matchId, bool)` sends the whole fill
  one way. A split ruling would require decrypting the fill to the arbiter,
  which this build does not do.
- **State is written before any external call** in `_resolve`, and the
  terminal transition clears the serial slot first — a re-entrant receiver
  of the bond finds a closed escrow (`EscrowNotLocked`) and a busy slot
  (`EscrowBusy`).
- The contract **never auto-fires** anything: refund and release are
  permissionless calls, not timers.

### 6.4 Trust assumptions, listed

- **Arbiter liveness and honesty** (demo: the deployer wallet, shown in the
  UI). It rules disputes, voids fake locks, and can be wrong — voiding a
  real receipt strands it; releasing to the wrong side moves the fill.
- **Counterparty watchfulness** within `SETTLE_WINDOW` for an unattributed
  lock (§6.2).
- **One escrow at a time** — throughput, not safety: parallel settlement
  would need per-match attributable receipts, which needs a wrapper with a
  pull/permit API.

## 7. Agent path (prompt-injection defense) — [DONE]

Implemented: **signed exact terms**. A trader signs an EIP-712 message —
`QuoteMandate(maker, side, price, size, expiry)` under domain
`(name "Zaku", version "1", chainId, pool)` — and an agent may only relay a
quote whose bytes match that signature exactly. Any alteration (one handle
byte, one second of expiry, a different maker) recovers to a different
signer → `InvalidSignature`; no signature → no quote through
`submitQuoteFor`.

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
  - Delegation is public: `QuoteSubmittedFor(quoteId, maker, agent)` names
    both parties (same leak class as §4 — addresses, not terms).
- Evidence: `test/ZakuMandate.t.sol` — 8 tests: valid relay (quote belongs
  to maker, fill decrypts to maker, agent denied), tampered expiry, tampered
  handle, wrong signer, garbage signature, replay, agent-cannot-cancel.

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
exactly two: rule a live escrow (`arbitrate`, binary) and void a lock that
never held tokens (`voidEscrow`). Neither can read anything.
