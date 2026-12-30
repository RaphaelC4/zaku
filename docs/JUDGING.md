# Zaku — Judging rubric → evidence

**Zaku — built on Zama Protocol** · Zama track ($10,000 cUSDT) · BNB Privacy Hackathon

Quick map: each judging criterion → where to verify it in this repo.
Status marks: **[DONE]** = shipped and tested now, **[NEXT]** = lands before
Jan 13 submission.

## Use case — Nigeria P2P traders

**Evidence:** `README.md` §How it works + §Market & validation (cited),
`PLAN.md` "Target user", video beat 1.

Nigeria is Africa's biggest P2P crypto market — $92.1B received in 12
months, 6th worldwide for adoption (Chainalysis 2025) — and every order
book in it is public. Visible liquidity gets hunted: scammers target
visible size, competitors undercut your price, your position is
front-run before you finish filling. This is documented at trader level:
Nigerian P2P surveys report 60%+ not receiving the full amount and 45%+
receiving fake payment screenshots, with suspicious behaviour in ~1 of 6
trades (Breet report via BusinessDay/Techpoint). The founder also traded
P2P first-hand — the leak is lived, not theorized. Zaku names the user
and the leak — a private RFQ pool where the book itself is the
secret. The NGN leg is an encrypted quoted rate, which is what a P2P desk
actually negotiates.

## Confidentiality design

**Evidence:** `docs/THREAT-MODEL.md` (all five sub-items below).

| Requirement | Where |
|---|---|
| Encrypted at rest: quotes / sizes | §2 **[DONE]** — `ebool`/`euint64` handles in state, `getQuote` returns ciphertext |
| Encrypted in motion: settlement amount | §6 **[DONE]** — confidential token path, atomic pull-lock with per-match receipt, proven on live stack (`test_escrowLockAndReleaseOnLiveStack`) |
| Who can decrypt | §3 matrix **[DONE]** — counterparties → fill only, granted when both open; third-party denial is a passing test |
| What still leaks | §4 — addresses, timing, existence, cancellation, correlation, all enumerated |
| **MEV & front-running section** | §5 **[DONE]** — intent-leakage claim supported, ordering/post-fill/mempool limits stated, explicit *not claimed* table |
| **Probing / forced counterparty** | §5.3 **[DONE]** — v1 attack confirmed line-by-line, consent-to-open fix shipped in v2, 6 dedicated tests (`test_forcedMatch_revealsNothingUntilBothOpen` …); v8 targeted RFQ closes blind consent for named quotes (`ZakuTargeted.t.sol`, 13 tests) |

Key tests: `test_thirdPartyCannotDecryptFill`,
`test_fillNotPubliclyDecryptable`, `test_fullFlowOnLiveBscTestnetStack`
(third party denied on the live stack too).

## End-to-end functionality

**Evidence:** tests + demo.

**[DONE]**
- Two sealed quotes → match on ciphertext → both makers reveal → fill
  decrypts to the pair only: `test_fullFlowOnLiveBscTestnetStack` (real
  BSC testnet FHEVM stack via fork). 92 tests total: 85 local green
  against v8 (targeted RFQ, escrow, audit-regression, settlement-attestation,
  rate-limit, reveal expiry/cancel, mandate and fuzz suites included), and the 7
  fork tests re-run green against the v8 source on 2026-12-27 (and on
  every CI push; public annotations name any failing test).
- **Targeted RFQ (v8):** a quote may name ONE counterparty it will match
  with (`quoteCounterparty`, bound into `QuoteMandate`); `matchQuotes`
  reverts `CounterpartyNotAllowed` for any other maker, `batchCross` skips
  blocked pairs. 13 tests in `ZakuTargeted.t.sol` + 3 in
  `ZakuMandate.t.sol`.
- **Batch crossing (v3):** `batchCross` puts up to 6 sealed quotes
  through every cross-maker pair in one tx — 15 tests in `ZakuBatch.t.sol`
  (running remaining no-over-fill, `MAX_BATCH` vs the HCU cap,
  all-or-nothing validation, per-match consent), demo step 3 gained a
  multi-select + **CROSS BATCH** button.
- **Settlement escrow (v5 → v6 → v7 → v8) on the live stack:**
  `test_escrowLockAndReleaseOnLiveStack` — seller `setOperator` once →
  `lockSettlement` **pulls the fill atomically** in the same tx as the
  bond → both makers `confirmSettlement` → a
  stranger calls `releaseSettlement` → balances decrypt to buyer=6,
  seller=94, pool holding neither ciphertext nor bond;
  `test_arbiterRulesDisputeOnLiveStack` proves the timeout refund is
  blocked by the payer's claim, a dispute freezes it, and the arbiter's
  ruling moves the fill. `test_thirdPartyCannotSpendFill` denies a
  non-holder, and `test_auditFakeLockCannotStealOrFreezeOnLiveStack`
  replays the audit's fake-lock attacks against the **real wrapper**
  (shortfall and never-held locks: both lock with a zero receipt and
  resolve through the normal window without the arbiter — observed
  live, not assumed). These 7 fork tests pass against the current v8
  source (re-run 2026-12-27: 7/7); v7's parallel-escrow independence and
  reveal cancel/expiry guards are covered locally in `ZakuEscrow.t.sol` /
  `ZakuPool.t.sol`, and v8's targeted RFQ in `ZakuTargeted.t.sol` /
  `ZakuMandate.t.sol`.
- Deploy **live on chain 97**: `ZakuPool` = `0xe73e7a5e3cf3fedf55cb52454889b63bcfe43bd2`
  (v9, 2026-12-30: same contract code as v8, fresh arbiter
  `0x9FC8dAFF60ca09BEe8d4aEeA8F3fc84c9E8c3167` because the v8 arbiter key was not
  available to the operator; deploy tx
  `0xf30b7228af6162aceb5b74e6ed3471cf9ccb13e0fa4cb5b7b8099caf30ad0cdc`, block 151407727. Full live E2E on
  v9 incl. both dispute rulings — release
  `0x6a8982595d25d2db37358902034fbc15557d9acc4b5cba72807ea3ae635de5ab`,
  refund `0xbc440c11651c44a332870928ef69b83e32ca567a8fea63c1610afa600963150b`).
  Previous v8 pool:
  (v8 review fixes, fresh pool after the harness-key rotation; tx
  `0xad92565b1cef7dd182b3dc59853baa0e6187011476b6d03f4b555c4c57b40f25`,
  block 150960024, gas 3,519,232 at 0.1 gwei; arbiter = deployer
  `0x15Ab16387D598711712C9e1aFe299965DbA3F709`; supersedes the first v8
  deploy `0xA12C…c46e` (tx `0x28eb90…57e8ea`, block 150811407, replaced the
  same day after the harness-key rotation below), v7 `0x7516…`, v6 `0x1a28…`,
  v5 `0x47C5…`, v4 `0xf819…`, v3 `0x0bFf…`, v2 `0xBa01…` and v1 `0xd8C66…`,
  which stay on-chain).
  (`forge script script/Deploy.s.sol --broadcast --legacy --gas-price 100000000`).
- **Video vs live demo (stated, not papered over):** the recorded pitch
  shows the v4 direct-settle flow (shield → grant → transfer), because
  the video is FINAL and is never re-rendered; the live demo runs the v8
  escrow (atomic pull-lock → attest → release / refund / arbitrate, with
  parallel per-match escrows, a fixed 1,000 USDC shield, a receipt-gated
  CONFIRM NGN PAID, targeted quotes and a named-counterparty field) against a later build of the same contract. Same
  codebase, later version — no claim in
  the video depends on the escrow. The 2026-12-22 UI pass (hero story
  cards, live deployment status strip, step 4 renamed TAPE & ESCROW,
  settle button → LOCK IN ESCROW) changed presentation copy only — every
  flow the video shows (seal → match → both open → reveal → observer) is
  unchanged and still runs live.
- Web demo: connect → seal → match → open (both makers) → reveal →
  observer view, `npm run build` green, loads with zero console errors.
- **Full browser E2E through the real UI, two wallets, live chain (2026-12-18):**
  seal BUY (wallet A) + seal SELL (wallet B) → match on ciphertext →
  buyer reveal `FILLED @ 1,612.40 · 100.00 USDT` → observer
  `ACCESS DENIED` → seller reveal → **settlement** (shield → ACL grant →
  `confidentialTransfer`, tx mined). Signer: an injected test-harness
  EIP-1193 provider with real local testnet keys — every tx was a real
  BSC testnet transaction; MetaMask is the intended path for humans.
- **Full escrow E2E through the real UI, two wallets, live chain (2026-12-22, v5):**
  seal BUY 6 @ 1,610 (A) + seal SELL 6 @ 1,590 (B) → match on ciphertext →
  both open → both reveal `FILLED @ 1,600.00 · 6.00 USDT` (midpoint) →
  seller **LOCK IN ESCROW** (shield → ACL grant → `confidentialTransfer`
  to the pool → `lockSettlement` + 0.0005 tBNB bond; tape chip counts the
  60s window down) → both `confirmSettlement` → wallet A calls
  `releaseSettlement` (permissionless) → chip `released · fill moved`. Read back from chain:
  `escrows(0)` state 3 (Released), bond returned
  to the locker. Zero console errors in the final flow; the transient RPC
  drops during the run were network-side (connection closed / timed out)
  and the app recovered on retry.
- **Full v6 escrow E2E through the real UI, two wallets, live chain (2026-12-22, v6):**
  seal BUY 6 @ 1,610 (A, tx `0xcf3be0…c737aa`) + seal SELL 6 @ 1,590
  (B, tx `0x6d8b61…620f28`) → match on ciphertext (tx `0x1bcb28…d79bfc`)
  → both makers open by consent → both reveal `FILLED @ 1,600.00 ·
  6.00 USDT` (midpoint; size = min of the two) → seller **LOCK IN
  ESCROW**: shield (mint + approve + wrap) → one-time `setOperator` →
  `lockSettlement` **pulls the fill atomically and posts the bond in one
  tx** (tx `0xb3d91e…3d1213` — no separate transfer step, no manual ACL
  grant; the pull's returned handle becomes the escrow receipt) → both
  `confirmSettlement` (B tx `0x95dc76…a3f988`, A tx `0x0ea097…1ca006`) →
  A calls `releaseSettlement` (tx `0x2b1ad7…bce590`) → chip
  `released · fill moved`. Read back from chain: `escrows(0)` state 3
  (Released), locker = the seller, bond = 0.0005 tBNB, **non-zero
  receipt** `0xdcb8d63d…0500` (the handle the atomic pull actually
  moved) (v6 had one global escrow slot, removed in v7); the seller's balance shows only gas
  spent, so the bond round-tripped. Zero console errors in both tabs
  throughout. The run also caught a real demo bug: A's first
  `confirmSettlement` tx reverted on-chain while the UI narrated it as
  success (viem resolves reverted receipts) — every tx wait now checks
  `receipt.status` and fails loudly instead, and A's re-send was
  verified on-chain (`settlementConfirmed` = true) before release.
- **Full v7 escrow E2E through the real UI, two wallets, live chain (2026-12-25, v7):**
  seal BUY 6 @ 1,610 (A, tx `0x0ad02b…7568f9`) + seal SELL 6 @ 1,590
  (B, tx `0xbfbedf…85bc2c`) → match on ciphertext (tx `0x269459…813f7f`)
  → both makers open by consent → both reveal `FILLED @ 1,600.00 ·
  6.00 USDT` (midpoint; size = min of the two) → seller **LOCK IN
  ESCROW**: shield wraps the **fixed 1,000 USDC** constant (log:
  "shielding a fixed 1,000.00 cUSDCMock … never the fill size") → one-time
  `setOperator` → `lockSettlement` **pulls the fill atomically and posts
  the bond in one tx** (tx `0x277c4c80427719dbbab6ed9560633b77f13bbfa28206a7c14a83a57f4efd138c`,
  block 150485104; readback `escrows(0)`: locker = seller, state 1
  Locked, bond 0.0005 tBNB, receipt `0x6de733bb…0500`). **CHECK RECEIPT**
  by B then by A decrypts the receipt: "receipt says 6.00 USDT actually
  entered the pool — covers the 6.00 fill ✓" (chip `RECEIPT ✓ 6.00 USDT
  IN ESCROW`). Switching wallets clears decrypted fills from memory by
  design, so A re-ran REVEAL FILL (wallet permit only, no tx) before
  checking. Both `confirmSettlement` (B tx
  `0x43c61f5abfa62c8a509aad1e8d61866727072efd9ddfc014cd4e6ad26064ba1e`,
  block 150485289; A tx
  `0x1269f4c12a5c519df5aee0d6ad3bed358b45b18d9c59353fb22c3a9bd280b176`,
  block 150485447, which also emitted `SettlementCompleted`) → the 60s
  window had elapsed while the wallets switched (tape showed REFUND
  AVAILABLE; release is gated on attestation, not the window) → A calls
  **RELEASE FILL** (tx
  `0x2318db44f8c32a57ca0ff40357c007e2bf98af7c98be036deed831fc325f7aba`,
  block 150485478, status 1, gas 434,064 at 0.1 gwei; `SettlementReleased`
  to = buyer A, bondTo = locker B) → chip `released · fill moved`. Read
  back: `escrows(0)` state 3 (Released), receipt still
  `0x6de733bb…0500`, `settlementComplete(0)` true; the seller's balance
  moved by gas only, so the bond round-tripped. Observer view live: escrow
  row `locker 0x32fC…3163 · released · receipt 0x6de733…`, the note
  "public on lock: the locker address — in this demo only the seller
  locks, so the seller role is public" (v7 wording; v8 states plainly
  that both sides become public at settlement), quotes/matches as
  handles only, and **ATTEMPT PUBLIC DECRYPT** → `✗ ACCESS DENIED … Public decryption
  failed`. No app console errors; the only console noise is the test
  harness itself (`Identifier '__$G' has already been declared` — the
  ethers UMD script re-injected on harness wallet swaps), not app code.
- **Full v8 E2E through the real UI, two wallets, live chain (2026-12-27, v8, first v8 deploy — superseded):**
  quote-form size hint verified live (typing `1500` turns the red warning
  on; `1000` and `6` keep it hidden). A (BUY maker) sealed **Q#0** BUY 6 @
  1,610 **naming B as counterparty** (tx `0x4b2720…59f3ad`; table TARGET
  `0x32fC87…B63163`; observer `target 0x32fC87… ← named counterparty,
  public by design`) and **Q#1** BUY 5 @ 1,605 naming `0x…dEaD`
  (tx `0xe1ea6d…6c92e6`). B connected: Q#0 shows target `(you)`. B's
  first SELL send hit a public-RPC `txpool is full` (-32003); retry
  sealed **Q#2** SELL 6 @ 1,590 open (tx `0x0bd06f…225e9c`). Batch bar:
  Q#1+Q#2 → "no eligible pair — a named quote only matches the wallet it
  names", CROSS BATCH disabled; adding Q#0 → "3 quotes · 1 eligible pair",
  enabled. Targeted block: Q#1×Q#2 refused by the UI pre-check
  ("match failed: counterparty not allowed — a named quote only matches
  the wallet it names", no tx); `cast call matchQuotes(1,2)` from a
  stranger reverts `CounterpartyNotAllowed` (0x72c0baba); matchCount 0.
  Then Q#0×Q#2 matched (tx `0x84b74a…cb60cb`, block 150813622) → B OPEN
  MATCH (tx `0xfde9c0…51a061`, block 150813672) → A OPEN MATCH (tx
  `0xbb3c6c…6409e0`, block 150813744) → both reveal `FILLED @ 1,600.00 · 6.00 USDT` →
  B **LOCK IN ESCROW**: fixed 1,000 shield → one-time operator → lock
  pulls the fill with the 0.0005 tBNB bond (tx `0xf8a93f…d85107`, block
  150813908). On
  lock the tape showed **CONFIRM NGN PAID disabled** with "CHECK RECEIPT
  first — CONFIRM NGN PAID unlocks only when the receipt covers the
  fill"; a synthetic click on the disabled button (dispatched event
  bypassing the attribute) logged "CONFIRM NGN PAID is locked — CHECK
  RECEIPT first; it unlocks only when the escrow receipt covers the fill"
  and sent **no tx**; CHECK RECEIPT read "receipt says 6.00 USDT actually
  entered the pool — covers the 6.00 fill ✓" and enabled CONFIRM → B
  confirmed (tx `0xb21f60…fe98f5`). Switching to A: A's CONFIRM was
  likewise **disabled until A ran CHECK RECEIPT** (same "covers the 6.00
  fill ✓") → A confirmed (tx `0x0fb09a…0c5256`) → RELEASE FILL appeared →
  released (tx `0xe3d823…fd6612`). Read back from chain: `escrows(0)` =
  (locker B, lockedAt 1798327371, bond 0.0005 tBNB, **state 3 Released**,
  receipt `0x2664a2d9…0500`), matchCount 1. Observer view live: "public at
  settlement: BOTH sides — in this demo only the seller locks, so the
  locker is the seller and the other party is the buyer", "still sealed
  at settlement: price · size · fill", escrow row `locker 0x32fC…3163
  (seller; the other party is the buyer) · released · receipt 0x2664a2…`,
  and **ATTEMPT PUBLIC DECRYPT** → `✗ ACCESS DENIED`. No app console
  errors (only the harness ethers re-inject). Also fixed during this pass:
  disconnecting during an in-flight 6s refresh logged
  `refresh failed: Cannot read properties of null`; `refresh()` now
  captures its session, drops a stale snapshot when the session changed,
  and stays quiet on a lost session — verified locally across repeated
  connect/disconnect cycles (0 failures, state cleared). Prod bundle then
  was `index-C2qXRZIj.js` (superseded the same day — this pool was replaced
  after the harness-key rotation).
- **Full v8 E2E through the real UI, two wallets, live chain (2026-12-27, v8, fresh pool — current):**
  run locally with `npm run dev` on `127.0.0.1:5173`, with the test harness
  loaded from its own localhost-only server (`demo/e2e-local/harness-server.mjs`
  on `127.0.0.1:5180`, added via
  `<script src="http://127.0.0.1:5180/harness/inject.js">`); the harness
  never ships — `/harness/*` and `/e2e-local/*` are 404 on prod. Size hint
  verified on this page: `1500` turns the red warning on; `1000` and `6`
  keep it hidden. **First pass (pre-fix code, same fresh pool):** A sealed
  **Q#0** BUY 6 @ 1,610 naming B (tx `0x1162a2…85698e`, block 150961532)
  and **Q#1** BUY 5 @ 1,605 naming `0x…dEaD` (`0xb584db…e46be5`, block
  150961600); B sealed **Q#2** SELL 6 @ 1,590 open (`0x4af298…c92355`,
  block 150961710). Batch bar: Q#1+Q#2 → "no eligible pair — a named quote
  only matches the wallet it names"; adding Q#0 → "3 quotes · 1 eligible
  pair"; Q#1×Q#2 refused by the pre-check ("match failed: counterparty not
  allowed — a named quote only matches the wallet it names", no tx).
  Q#0×Q#2 matched (tx `0x6ca265…99592b`, block 150961769, MatchCreated),
  both opened (B `0x559cb6…c2531`, block 150961801; A `0x09f7c8…64379`,
  block 150961837, MatchOpened), both revealed `FILLED @ 1,600.00 · 6.00
  USDT`. **Race found:** B's tape said "waiting for the seller to lock the
  fill" instead of offering LOCK IN ESCROW — the local side map
  (`zaku.sides`) had no entry for Q#2 because `onSeal`'s post-tx
  `refresh()` silently returned while the 6s background refresh was in
  flight. Fixed: explicit refreshes queue behind any in-flight pass and run
  a fresh pass (`refreshChain` / `refreshPending`); the 6s tick skips while
  one is pending (`refresh({ background: true })`). Match #0 was left
  opened, never locked. **Second pass after the fix (fresh quotes on the
  same pool):** A sealed **Q#3** BUY 6 @ 1,610 naming B (tx
  `0xb6e315…4777b4`, block 150962265); B sealed **Q#4** SELL 6 @ 1,590 open
  (`0x1369b5…304e1b`, block 150962384); the side map recorded both
  automatically (`"3":"BUY"`, `"4":"SELL"`) and after a dev-page reload B
  still got LOCK IN ESCROW. Q#3×Q#4 matched (tx `0x39c4c3…f223b5`, block
  150962435); A opened (`0xcce5f4…59fa01`, block 150962652), B opened
  (`0x445e7b…2d4b7d`, block 150962777, MatchOpened); B revealed, A revealed
  `FILLED @ 1,600.00 · 6.00 USDT` (midpoint). B **LOCK IN ESCROW**: fixed
  1,000 USDC shield → one-time operator approve → pull-lock with the
  0.0005 tBNB bond (tx `0x2f4b94…efbf26`, block 150964142,
  SettlementLocked). CONFIRM NGN PAID rendered **disabled** with "CHECK
  RECEIPT first — CONFIRM NGN PAID unlocks only when the receipt covers
  the fill"; a synthetic click on the disabled button logged "CONFIRM NGN
  PAID is locked — CHECK RECEIPT first; it unlocks only when the escrow
  receipt covers the fill" and sent **no tx**. CHECK RECEIPT read "receipt
  says 6.00 USDT actually entered the pool — covers the 6.00 fill ✓" and
  enabled CONFIRM → B confirmed (tx `0xc2fb92…f6eaa9`, block 150964246).
  Switching to A: A revealed, A's CONFIRM was likewise disabled until its
  own CHECK RECEIPT ("covers the 6.00 fill ✓") → A confirmed
  (`0x1004e0…76d9bb`, block 150964560, SettlementCompleted) → RELEASE FILL
  appeared → released (`0xa20827…f7ca50`, block 150964680,
  SettlementReleased). Read back from chain: `escrows(1)` = (locker B
  `0xB0DB…e4AB`, lockedAt 1798395106, bond 0.0005 tBNB, **state 3
  Released**, receipt
  `0xc447dce5dfebfd7f62c7ce2f5bae7915648c064bb2ff00000000000000610500`),
  `escrows(0)` empty, quoteCount 5, matchCount 2, arbiter `0x15Ab…F709`,
  `quoteCounterparty(0)` = B, `(1)` = `0xdEaD`, `(2)` = zero, `(3)` = B,
  `(4)` = zero; `matchQuotes(1,2)` from a stranger reverts
  `CounterpartyNotAllowed`, `matchQuotes(1,3)` reverts `SelfMatch`. Observer
  view live: "public at settlement: BOTH sides — in this demo only the
  seller locks, so the locker is the seller and the other party is the
  buyer", "still sealed at settlement: price · size · fill", escrow row
  `locker 0xB0DB…e4AB (seller; the other party is the buyer) · released ·
  receipt 0xc447…`, **ATTEMPT PUBLIC DECRYPT → `✗ ACCESS DENIED`**. Zero
  console errors or warnings. Prod redeployed from the fixed build:
  deployment `zaku-9ngcl4pl8-raphael-c4.vercel.app` → https://zaku-bnb.vercel.app,
  bundle `index-3WeNP4ee.js` (served SHA-256 == local `dist` build), fresh
  address present, old `0xA12C…` address absent, no key material in served
  JS, `/harness/wallets.json`, `/harness/inject.js` and `/e2e-local/*` 404.

## User experience

**Evidence:** `demo/` — one screen, five numbered steps (step 5 optional).

Connect wallet (chain-97 auto-switch) → seal a quote (encryption is
invisible: "encrypting in your browser…" → wallet confirm) → pick two
quotes on the tape → **OPEN MATCH** (both makers consent; sealed until
the second one) → **REVEAL** → `FILLED @ 1,612.40 · 100.00 USDT`. Or tick
up to 6 quotes → **CROSS BATCH** — every pair in one tx, each match still
opens only by consent. The
**observer view**
panel shows the same chain data with zero prices and a button that
demonstrates public decryption being denied. Session log narrates every
step in plain language.

## Mainnet readiness

**Evidence:** `README.md` §Test/§Deploy, the gas tables below, and the
gap table (the seven deductions we raised against this build ourselves —
nothing hidden, each with status and path).

- Clean, commented, tested code: 92 tests including live-stack E2E, a
  confidential-settlement E2E, the signed-mandate suite, the batch
  suite, the v8 targeted RFQ suite, the v7 escrow + arbiter suite (including parallel escrows and
  reveal cancel/expiry guards), the **audit-regression suite**
  (all five 2026-12-22 findings reproduced against the pre-fix code),
  the v4 settlement-attestation + rate-limit suites, and 3 fuzz
  properties x 64 runs (fill = min, batch
  remaining conservation, saturating consumption — no underflow at the
  clamp boundary); deploy script; pinned toolchain (`foundry.toml`).
- **Path to production:** Zama Protocol is live on BSC testnet; BSC
  mainnet is planned Q1 2027, after this hackathon's deadline. The same
  code deploys there with a config/chain switch, multisig arbiter and
  audit. No mainnet deployment is claimed or attempted.
- Known gaps stated openly: demo settlement wiring is done; the
  agent-mandate **UI** shipped (step 5 in the demo: maker signs an
  EIP-712 mandate, agent wallet relays via `submitQuoteFor`); no
  admin/upgrade (deliberate for a demo pool).

### Gas (measured, not estimated)

Real deploy receipts (BSC testnet, chain 97):

| Version | Deploy gas | What shipped |
|---|---|---|
| v9 (current) | 3,519,232 | same code as v8, fresh arbiter `0x9FC8…3167` after v8 arbiter key became unavailable; dispute release+refund proven live |
| v8 | 3,519,232 | targeted RFQ (named counterparty on quote + mandate, `CounterpartyNotAllowed`), `quoteCounterparty`; demo receipt-gated CONFIRM NGN PAID, 1,000 USDC shield limit on quote form, both-sides-public settlement wording, queued post-tx refresh. Same bytecode re-deployed as the fresh pool `0x0e29…` after the harness-key rotation (first v8 deploy `0xA12C…` superseded) |
| v7 | 3,295,980 | review fixes: reveal cancel/expiry guard, parallel per-match escrows (global slot removed); demo fixed-denomination shield + buyer receipt check |
| v6 | 3,284,717 | audit remediation: atomic pull-lock + per-match receipt, `MAX_PRICE` clamp, cross-match fill cap |
| v5 | 3,186,176 | settlement escrow + arbiter |
| v4 | 2,370,274 | settlement attestation + 15s match rate limit |
| v3 | 2,135,181 | batch crossing |
| v2 | 1,777,341 | consent-to-open |
| v1 | ~1,640,000 | signed-mandate build |

Per operation — `forge test --gas-report` on the local Fhevm test
stack (same bytecode, local deployment; cheap-min values are revert
paths, medians are the successful path; re-measured against v6,
2026-12-22 — v7 adds two public storage checks at reveal and removes one
slot write at lock, so medians move by only a few thousand gas at most):

| Operation | Median gas | Max gas |
|---|---|---|
| `submitQuote` (seal a quote) | 419,596 | 436,772 |
| `matchQuotes` (match on ciphertext) | 673,898 | 673,898 |
| `batchCross` (up to 6 quotes) | 1,898,476 | 7,241,829 (MAX_BATCH worst case) |
| `reveal` (consent to open) | 61,073 | 765,322 (second consent grants + v6 cap + consumes) |
| `confirmSettlement` (v4 attestation) | 65,992 | 67,339 |
| `lockSettlement` (v6: atomic pull + bond) | 684,186 | 757,792 |
| `releaseSettlement` (v6: receipt to counterparty) | 537,133 | 559,537 |
| `arbitrate` (arbiter ruling) | 466,626 | 556,138 |
| `cancelQuote` | 28,052 | 30,188 |

Since v6 the expensive path is `lockSettlement` itself: the atomic
pull runs a full wrapper `_update` (two encrypted balance writes plus
ACL grants on the transferred handle) on top of the escrow state and
the bond. Release, refund and arbitrate all pay for one ciphertext
transfer through the wrapper plus the bond transfer (median ~470k–540k);
`reveal`'s first call stays cheap (~61k) while the second carries the
grants, the fill cap and the remaining consumption.

**HCU:** the local stack caps 20M HCU per transaction; the
MAX_BATCH worst-case test (10.03M gas, 15 pairs) is sized against
that cap — a full batch stays inside one transaction's FHE budget.

### The seven honest gaps → status → path

| Gap (self-identified) | Status | Why it is honest | Path |
|---|---|---|---|
| NGN leg is off-chain — no settlement record on-chain | **[SHIPPED v5 → hardened v6/v7/v8]** both legs now have a home: `confirmSettlement` records the off-chain payment (mutual, `SettlementCompleted`), and `lockSettlement` **pulls** the confidential fill atomically so it can only move on `releaseSettlement` (both attestations, spending the per-match receipt), a timeout `refundSettlement`, or a binary arbiter ruling. Each match has its own escrow since v7; demo shield is a fixed 1,000 USDC constant stated on the quote form (with a red warning above it), the buyer checks the receipt against the fill before paying NGN, and since v8 CONFIRM NGN PAID stays disabled until that receipt covers the fill. 18 escrow/regression tests + 13 targeted-RFQ tests + demo | The contract still cannot see bank transfers — the escrow enforces the CRYPTO side only; attribution of the lock is on-chain by construction (the pull's own returned receipt, THREAT-MODEL §6.2), the arbiter remains a trusted role for disputes, a zero-receipt lock resolves through its own window, and a demo fill above 1,000 USDC comes up short (the form warns above 1,000, and the gated receipt check surfaces it) | Longer settle window + dispute-side bonds — roadmap |
| Test settlement asset is `cUSDCMock`, not real money | **by rule** — testnet-only hackathon, no real funds permitted | Real USDC behind the same wrapper is one address swap | Mainnet deploy uses real USDC — roadmap 3 |
| No audit, no mainnet deployment | **by rule** — testnet-only submission | `ZamaBscConfig` already resolves chainId 56; code deploys unchanged | Audit + mainnet numbers before real value — roadmap 3 |
| Desk validation not done | **not done, not claimed** — no desk was interviewed or surveyed (README "Validation status" says ⏳ honestly); this submission ships without one | We refuse to fabricate market validation | Not planned for this submission — validation stays ⏳; revisit only if real desks are engaged post-hackathon |
| Bilateral/batch matching, not an order book | **deliberate** — an RFQ pool matches counterparties; a book would be a different product | `batchCross` already crosses every maker pair in one tx without publishing a book | RFQ desk UX; price-priority only if desks ask — roadmap 4 |
| Metadata public (addresses, existence, timing, gas) | **accepted residual** — full leak inventory in THREAT-MODEL §5.1 | Terms, prices and sizes stay sealed; full metadata privacy needs private ordering, out of scope | Private relay research post-hackathon |
| FHE cost and latency are significant | **real, bounded, published** — gas table above: seal 420k, first reveal 61k, lock 684k, release 537k (medians); the maker's seal takes ~10–30s (in-browser proof + testnet tx), everything after is seconds | The cost lands once per trade, only on the maker (the counterparty never encrypts), exactly where value moves — versus the public rail's price, which is the documented failure: undercut on visible size, 60%+ short-paid, 45%+ fake screenshots, 1-in-6 suspicious (README §Market). Cheap and hunted vs. bounded cost and sealed | Mainnet cost numbers before any real value — roadmap 3; FHE overhead tracks Zama stack upgrades (protocol-apps v3.0 today); private ordering sits with the metadata row above |

### External audit (2026-12-22) → response

An external review of the v5 escrow raised five findings. Each was
first **reproduced as an exploit test against the pre-fix code** (so we
could not talk ourselves out of any of them), then closed in v6 — the
reproductions now live on as regressions in
`test/ZakuAuditExploits.t.sol` (5 tests):

| Finding | Verified? | v6 response |
|---|---|---|
| 1. Fake lock spends a victim's unlocked in-flight deposit | **true** — release debited the pool's aggregate balance | `lockSettlement` **pulls** atomically; release/refund spend the per-match **receipt** — a fake lock's receipt is zero, so it moves nothing (THREAT-MODEL §6.2) |
| 2. Tokenless lock freezes the serial slot or mints value | **true** — release/refund either reverted or minted | The wrapper saturates — **observed live** in `test_auditFakeLockCannotStealOrFreezeOnLiveStack`: a zero receipt resolves through the normal window with no arbiter, no freeze, no mint |
| 3. Midpoint sum wraps `euint64` (u64max bid vs 1590 ask → 794 fill) | **true** — below the seller's limit | `MAX_PRICE = 1e12` clamp on the encrypted price at submit (`test_regression_midpointClampedAtSubmit`) |
| 4. Counterparty learns your limit from the fill (`theirs = 2·fill − yours`) | **true** — arithmetic on two values the pair legitimately holds | Inherent to midpoint clearing, documented in THREAT-MODEL §5.2f; uniform clearing is roadmap. **v8 shipped targeted RFQ** — a quote names the one wallet allowed to match it, so no stranger can force a pair against it; open quotes keep the residual |
| 5. One quote matched twice opens two full-size fills | **true** — consumption happens at reveal, so pre-reveal matches double-claimed | Fill capped to both quotes' **current** remaining at the second reveal, before any grant leaves the contract (`test_regression_quoteNeverOverFilledAcrossMatches`) |

Also closed from the same review: the template `Counter.sol` (dead
`src/` code whose value was made publicly decryptable) is deleted, and
the docs' former "no pull API" / "arbiter-verified attribution" claims
were rewritten to match the v6 mechanics (THREAT-MODEL §6.1/§6.2) —
including recording the wrapper's saturating shortfall behavior as
*observed on the live stack*, not assumed.

### Judge-style review fixes (2026-12-25) → v7

A second, judge-style review (5.7/10) raised size/role leaks, a global
escrow freeze, unbounded reveal consent, a missing buyer receipt check,
and presentation gaps. Each was verified in code before editing; all
code items are fixed and deployed in v7:

| Finding | Verified in code? | v7 response |
|---|---|---|
| Demo shield mints/wraps the exact fill size in plaintext | **true** — `shieldForSettlement(session, rev.fillSize)` | Demo shields a fixed 1,000 USDC constant (`SETTLE_SHIELD`), never the fill size; `lockSettlement` pulls only the encrypted fill |
| Seller exposed by lock tx | **true by design** — addresses are already public and only the seller locks in the demo | Stated openly: v8 wording says plainly that **both sides become public at settlement** — in this demo only the seller locks, so the locker is the seller and the other party is the buyer; price, size and fill stay sealed. Not hidden and not claimed as private |
| Two wallets can freeze all escrow via dispute | **true** — global `activeEscrow` slot + `EscrowBusy` | Removed the global slot and guard; each match owns its own escrow. `test_parallelEscrowsSettleIndependently`: match 1 locks, attests and releases while match 0 stays disputed until the arbiter rules |
| `reveal()` ignores cancel/expiry — first opener can wait | **true** — no `active`/`expiry` checks in `reveal()` | `reveal()` now reverts `Inactive` if either quote was cancelled and `Expired` after either quote's expiry; `test_revealRevertsAfterQuoteCancelled` + `test_revealRevertsAfterQuoteExpiry` |
| Blind consent / midpoint reveals the other side's limit | **true, inherent to midpoint clearing** — two values the pair legitimately holds | Not a code bug and not hidden: already documented in THREAT-MODEL §5.2f; uniform clearing is roadmap. **v8 shipped targeted RFQ** (named counterparty closes blind consent for named quotes) |
| Buyer's receipt safety check missing from demo | **true** — docs described it; UI never decrypted the receipt | Each locked match shows **CHECK RECEIPT** to makers; decrypts the per-match receipt and displays `receipt ✓ X USDT in escrow`, or a short-receipt warning: do not pay naira, dispute |
| Fraud figures don't prove visible quotes cause harm | **true** — the reports document P2P fraud generally | README now states the figures document the harm generally; the causal link to visible quotes is the founder's first-hand experience and design rationale, not a measured result |
| README says "dark pool" and old settle flow | **true** | Lead and body now say private RFQ; settle flow rewritten to v6/v7 mechanics (fixed shield → operator → pull → receipt check → release/refund/dispute) and v8 additions (targeted quotes, receipt-gated confirm, 1,000 limit on the form) |
| Video shows v4 | **true then** — superseded | Final 1:20 video https://youtu.be/oHoDFjtbKcY shows the current build; live demo runs v9 |

### Second review (2026-12-27) → v8

A four-point review of the v7 build was applied to code, demo and docs.
Each item was checked against the real code before editing; all are
implemented and deployed in v8:

| Finding | Verified in code? | v8 response |
|---|---|---|
| Side-privacy wording implied only the locker is exposed | **true** — copy said only the seller role is public; in a bilateral fill the other party is the buyer by elimination, so **both sides are public at settlement** | Wording rewritten everywhere (README, demo story card, step hint, tape/escrow row, observer view, colophon): "both sides become public at settlement — in this demo only the seller locks, so the locker is the seller and the other party is the buyer; price, size and fill stay sealed". Observer shows `locker … (seller; the other party is the buyer)` and the line `public at settlement: BOTH sides …` |
| A quote cannot name its counterparty — blind consent for the named RFQ use case | **true** — v1–v7 had open quotes only; a probe could pair any quote | **Contract:** `Quote.counterparty` (zero = open), `submitQuote(…, expiry, counterparty)` 6-arg with the 5-arg overload kept open, `submitQuoteFor` 8-arg with counterparty bound into `QuoteMandate`, errors `InvalidCounterparty` / `CounterpartyNotAllowed`, events carry the counterparty, `quoteCounterparty(quoteId)` getter; `matchQuotes` rejects a target mismatch; `batchCross` skips blocked pairs (reverts `CounterpartyNotAllowed` if cross-maker pairs existed but all blocked; `SelfMatch` only for one maker). **Demo:** optional named-counterparty field (public, validated, blank = open), TARGET column, eligibility pre-check, batch bar counts eligible pairs, mandate bundles carry the counterparty (stale v7 bundles dropped). **Tests:** `ZakuTargeted.t.sol` 13 + `ZakuMandate.t.sol` 3 new |
| CONFIRM NGN PAID was clickable before checking the receipt | **true** — the button rendered regardless of receipt state | **Hard gate:** the button renders disabled with "CHECK RECEIPT first — CONFIRM NGN PAID unlocks only when the receipt covers the fill" (or "receipt is short … do not pay naira, dispute") until this wallet's receipt check shows `receipt >= fill`; `onConfirm` repeats the check defensively. Verified live on v8: synthetic click on the disabled button refused, no tx; both wallets unlocked only after CHECK RECEIPT |
| 1,000 USDC demo shield limit known only after lock | **true** — no hint on the quote form | Static hint under the size field ("demo shield is 1,000 USDC — fills up to 1,000 lock properly; a larger fill pulls a short receipt") plus a dynamic red warning (`#sizeLimitWarn`) the moment the typed size exceeds 1,000; tape and lock handler also warn if a revealed fill is above the shield. Verified live: 1500 → warning shown, 1000 / 6 → hidden |
| (found during v8 E2E) disconnect during an in-flight refresh logged `refresh failed: Cannot read properties of null` | **true** — `refresh()` dereferenced the module-level `session` after awaits | `refresh()` captures its session, drops a stale snapshot if the session changed, and stays quiet on a lost session; verified locally over repeated connect/disconnect cycles |
| (found during v8 deploy) local E2E harness keys were publicly served from production | **true** — `https://zaku-bnb.vercel.app/harness/wallets.json` returned 200 (327 bytes; wallet A was the first v8 pool's deployer/arbiter) and 7 old Vercel deployments still served the real file; never in git history or the committed bundle | Retired both old testnet keys (swept to dust), generated a fresh deployer/arbiter (`0x15Ab…F709`, only in gitignored `.env`) and fresh harness wallets (A `0x40C5…d914` is a plain E2E wallet, not the deployer); removed the 7 leaking deployments (`vercel remove` → 404); probed the remaining 46 deployments for `/harness/wallets.json` + `/harness/inject.js` (0 leaks); moved the harness out of the build tree to `demo/e2e-local/` (gitignored, excluded by `.vercelignore`) served only by `harness-server.mjs` on `127.0.0.1:5180`; deployed the fresh v8 pool (`0x0e29…`) and redeployed prod (bundle `index-3WeNP4ee.js`; `/harness/*` and `/e2e-local/*` 404; no key material in `dist` or served JS) |
| (found during fresh-pool v8 E2E) the side of a freshly sealed quote could be dropped when the 6s background refresh was in flight | **true** — `refresh()` returned immediately on the `refreshing` guard, so `onSeal`'s post-tx refresh could be skipped and the local side map (`zaku.sides`) missed the new quote; B's own SELL quote then rendered "waiting for the seller to lock" instead of LOCK IN ESCROW | Explicit post-tx refreshes queue behind any in-flight pass and run a fresh pass (`refreshChain` / `refreshPending`); the 6s tick skips while one is pending (`refresh({ background: true })`). Verified live on the fresh pool: Q#3/Q#4 sides recorded automatically, B got LOCK IN ESCROW after a page reload, and the full flow through release passed |

## Submission checklist → status

| Item | Status |
|---|---|
| BSC testnet deployment | [DONE] `0xe73e7a5e3cf3fedf55cb52454889b63bcfe43bd2` on chain 97 (v9, same code as v8, fresh arbiter `0x9FC8…3167` after the v8 arbiter key became unavailable; supersedes v8 `0x0e299430799aAD8B39595B20040aD7841b99310a`; supersedes the first v8 deploy `0xA12C…`, v7 `0x7516…`, v6 `0x1a28…`, v5 `0x47C5…`) |
| Live web demo | [DONE] https://zaku-bnb.vercel.app — pointed at deployed v9 pool, full 2-wallet E2E incl. both dispute rulings incl. targeted + open quotes, atomic escrow lock → receipt-gated confirm → release; fixed-denomination shield + CHECK RECEIPT; harness lives only in `demo/e2e-local/` on localhost, `/harness/*` 404 in prod |
| Smart contract + frontend code | [DONE] |
| Project documentation | [DONE] README + THREAT-MODEL + JUDGING |
| Pitch video | [DONE] 1:20 final demo — https://youtu.be/oHoDFjtbKcY |
| X thread / article | [NEXT] Phase 4 — last content item |
| 4 HackQuest links (repo, app, X, video) | [3/4] repo ✅ app ✅ video ✅ · X post pending |
