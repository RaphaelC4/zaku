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
| Match verdict (`matched`) | high — reveals a trading decision | FHE ciphertext, ACL'd to 2 makers **[DONE]** |
| Fill price / fill size | **high** — the trade itself | FHE ciphertext, ACL'd to 2 makers **[DONE]** |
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
| Own quote terms | ✅ (their own input, they hold it) | ❌ | persistent `allowThis` (to re-read in match) | ❌ |
| Match verdict | ✅ (after match) | ✅ (after match) | ✅ `allowThis` | ❌ **[DONE — tested]** |
| Fill price / fill size | ✅ | ✅ | ✅ `allowThis` | ❌ **[DONE — tested]** |
| Someone else's quote | ❌ | ❌ | — | ❌ |

- Selective grants happen in `matchQuotes` via `FHE.allow(handle, maker)`
  for exactly two addresses. **There is no `makePubliclyDecryptable` call
  anywhere in the codebase.**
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
3. **"A match happened"** — `MatchCreated` event and both quotes flipping
   `active=false`. The *pair* is public; the *terms* are not.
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
computed on ciphertext and ACL'd to the two makers regardless of which
transaction order executes them. There is no arbitrage to capture from an
event whose contents are opaque to the capturer. What ordering *does* buy:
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
pairs (gas-heavy FHE work, no value extracted). It costs them gas, emits
events that pollute the tape, and consumes no victim funds. Not free for
the attacker; not prevented by us. Self-match (wash trading) *is* prevented.

### 5.3 Claims table

| Claim | Status |
|---|---|
| "Intent leakage is eliminated" | ✅ supported: ciphertext-only inputs/state/events, tested observer denial |
| "Front-running your fill price is impossible" | ✅ supported: fill ACL'd to 2 makers, third-party decrypt reverts |
| "No MEV exists" | ❌ **not claimed** — ordering griefing and post-fill reaction documented above |
| "Private mempool / no tx observation" | ❌ **not claimed** — out of scope on BSC testnet |

## 6. Settlement (must not re-leak) — [DONE]

Hiding the quote but settling on a plain ERC-20 transfers a public amount —
the trade re-leaks on the fill block. Design decision, implemented and
proven on the live stack:

- Settlement leg goes through the **confidential token path** on testnet
  (`cUSDCMock`, confidential amount transfers), never a plaintext
  `transfer(amount)`.
- The **NGN leg is an encrypted quoted rate** (fixed 1e6 precision integer),
  not a token — naira has no onchain testnet asset; a P2P desk negotiates
  rates. Stated plainly in the write-up.
- **Mechanics (empirically confirmed**, `test_settlementOnLiveStack` on the
  real BSC testnet FHEVM stack): the seller re-grants `fillSize` to the token
  with one `ACL.allow(fillHandle, CUSDC)` call (persistent, public `Allowed`
  event — reveals *that* H is spendable by the token, not what H is worth),
  then calls `confidentialTransfer(buyer, fillSize)` directly — no operator
  grant, no pool involvement. Post-transfer balances decrypt to buyer=6,
  seller=94 as expected.
- Gotcha recorded for implementers: `confidentialTransfer` returns a
  **handle** (the resulting balance ciphertext), not a `bool`. An interface
  declaring `returns (bool)` passes solc but reverts with empty data at the
  first instruction after the call (solc's `word <= 1` ABI validation) —
  bisected and confirmed on-chain (`settle_v4..v7` traces).
- The web demo currently reveals the fill *number*; the settlement step is
  proven in tests and is the remaining demo wiring item. No submission claim
  will say the demo settles until it does.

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
| ZakuPool contract | trust-minimized: no admin keys, no owner functions, permissionless match |
| Demo frontend | untrusted viewer — handles all user keys in-browser, no server |
| Wallet (EIP-712 permits) | user trust — user signs exactly what they see |
| Deployer key (`.env`) | local only, gitignored, testnet-only value |

ZakuPool itself: **no owner, no admin, no upgrade, no pause** — anyone can
`matchQuotes`, only a maker can `cancelQuote`, nobody can read a fill they
are not party to.
