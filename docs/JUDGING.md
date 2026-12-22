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
and the leak — a bilateral dark pool where the book itself is the
secret. The NGN leg is an encrypted quoted rate, which is what a P2P desk
actually negotiates.

## Confidentiality design

**Evidence:** `docs/THREAT-MODEL.md` (all five sub-items below).

| Requirement | Where |
|---|---|
| Encrypted at rest: quotes / sizes | §2 **[DONE]** — `ebool`/`euint64` handles in state, `getQuote` returns ciphertext |
| Encrypted in motion: settlement amount | §6 **[DONE]** — confidential token path, proven on live stack (`test_settlementOnLiveStack`) |
| Who can decrypt | §3 matrix **[DONE]** — counterparties → fill only, granted when both open; third-party denial is a passing test |
| What still leaks | §4 — addresses, timing, existence, cancellation, correlation, all enumerated |
| **MEV & front-running section** | §5 **[DONE]** — intent-leakage claim supported, ordering/post-fill/mempool limits stated, explicit *not claimed* table |
| **Probing / forced counterparty** | §5.3 **[DONE]** — v1 attack confirmed line-by-line, consent-to-open fix shipped in v2, 6 dedicated tests (`test_forcedMatch_revealsNothingUntilBothOpen` …) |

Key tests: `test_thirdPartyCannotDecryptFill`,
`test_fillNotPubliclyDecryptable`, `test_fullFlowOnLiveBscTestnetStack`
(third party denied on the live stack too).

## End-to-end functionality

**Evidence:** tests + demo.

**[DONE]**
- Two sealed quotes → match on ciphertext → both makers reveal → fill
  decrypts to the pair only: `test_fullFlowOnLiveBscTestnetStack` (real
  BSC testnet FHEVM stack via fork). 67 tests total: 61 local green
  against v5 (escrow, settlement-attestation, rate-limit and fuzz suites
  included), the 6 fork suites green locally and on every CI push
  (public annotations name any failing test; run 32 green, forge
  1.11.0).
- **Batch crossing (v3):** `batchCross` puts up to 6 sealed quotes
  through every cross-maker pair in one tx — 15 tests in `ZakuBatch.t.sol`
  (running remaining no-over-fill, `MAX_BATCH` vs the HCU cap,
  all-or-nothing validation, per-match consent), demo step 3 gained a
  multi-select + **CROSS BATCH** button.
- **Settlement escrow (v5) on the live stack:** `test_escrowLockAndReleaseOnLiveStack`
  — seller ACL re-grant → `confidentialTransfer` to the POOL →
  `lockSettlement` with the bond → both makers `confirmSettlement` → a
  stranger calls `releaseSettlement` → balances decrypt to buyer=6,
  seller=94, pool holding neither ciphertext nor bond;
  `test_arbiterRulesDisputeOnLiveStack` proves the timeout refund is
  blocked by the payer's claim, a dispute freezes it, and the arbiter's
  ruling moves the fill. `test_thirdPartyCannotSpendFill` denies a
  non-holder.
- Deploy **live on chain 97**: `ZakuPool` = `0x47C5fA48c09d1Ec438C7F55DDA5BC3369C78aAc5`
  (v5 settlement escrow + arbiter; supersedes v4 `0xf819…`, v3 `0x0bFf…`,
  v2 `0xBa01…` and v1 `0xd8C66…`, which stay on-chain). (`forge script
  script/Deploy.s.sol --broadcast --legacy --gas-price 3000000000`).
- **Video vs live demo (stated, not papered over):** the recorded pitch
  shows the v4 direct-settle flow (shield → grant → transfer), because
  the video is FINAL and is never re-rendered; the live demo runs the v5
  escrow (lock → attest → release / refund / arbitrate) against a later
  build of the same contract. Same codebase, later version — no claim in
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
  `escrows(0)` state 3 (Released), `activeEscrow` back to 0, bond returned
  to the locker. Zero console errors in the final flow; the transient RPC
  drops during the run were network-side (connection closed / timed out)
  and the app recovered on retry.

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
gap table (the six deductions we raised against this build ourselves —
nothing hidden, each with status and path).

- Clean, commented, tested code: 67 tests including live-stack E2E, a
  confidential-settlement E2E, the signed-mandate suite, the batch
  suite, the v5 escrow + arbiter suite, the v4 settlement-attestation +
  rate-limit suites, and 3 fuzz properties x 64 runs (fill = min, batch
  remaining conservation, saturating consumption — no underflow at the
  clamp boundary); deploy script; pinned toolchain (`foundry.toml`).
- **Path to production:** `ZamaBscConfig` already covers chainId 56 —
  BSC *mainnet* FHEVM stack exists (`bnb_smart_chain`), so the same code
  deploys there with a config/chain switch and no contract changes.
  No mainnet deployment is attempted (hackathon rule).
- Known gaps stated openly: demo settlement wiring is done; the
  agent-mandate **UI** shipped (step 5 in the demo: maker signs an
  EIP-712 mandate, agent wallet relays via `submitQuoteFor`); no
  admin/upgrade (deliberate for a demo pool).

### Gas (measured, not estimated)

Real deploy receipts (BSC testnet, chain 97):

| Version | Deploy gas | What shipped |
|---|---|---|
| v5 (current) | 3,186,176 | settlement escrow + arbiter |
| v4 | 2,370,274 | settlement attestation + 15s match rate limit |
| v3 | 2,135,181 | batch crossing |
| v2 | 1,777,341 | consent-to-open |
| v1 | ~1,640,000 | signed-mandate build |

Per operation — `forge test --gas-report` on the local Fhevm test
stack (same bytecode, local deployment; cheap-min values are revert
paths, medians are the successful path):

| Operation | Median gas | Max gas |
|---|---|---|
| `submitQuote` (seal a quote) | 337,720 | 354,832 |
| `matchQuotes` (match on ciphertext) | 673,935 | 673,935 |
| `batchCross` (up to 6 quotes) | 716,525 | 7,242,471 (MAX_BATCH worst case) |
| `reveal` (consent to open) | 61,073 | 568,691 (second consent grants + consumes) |
| `confirmSettlement` (v4 attestation) | 41,712 | 67,393 |
| `lockSettlement` (v5: hold fill + bond) | 130,097 | 130,109 |
| `releaseSettlement` (v5: fill to counterparty) | 365,179 | 435,606 |
| `arbitrate` (v5: arbiter ruling) | 266,305 | 432,296 |
| `cancelQuote` | 28,052 | 30,188 |

The escrow's expensive paths (`release`/`refund`/`arbitrate`) all pay
for the same work — one ciphertext transfer through the wrapper plus the
bond transfer — so they land in the same 270k–440k band; `lockSettlement`
is cheaper because it only records state and takes the bond.

**HCU:** the local stack caps 20M HCU per transaction; the
MAX_BATCH worst-case test (10.03M gas, 15 pairs) is sized against
that cap — a full batch stays inside one transaction's FHE budget.

### The six honest gaps → status → path

| Gap (self-identified) | Status | Why it is honest | Path |
|---|---|---|---|
| NGN leg is off-chain — no settlement record on-chain | **[SHIPPED v5]** both legs now have a home: `confirmSettlement` records the off-chain payment (mutual, `SettlementCompleted`), and `lockSettlement` holds the confidential fill so it can only move on `releaseSettlement` (both attestations), a timeout `refundSettlement`, or a binary arbiter ruling. 15 tests + demo | The contract still cannot see bank transfers — the escrow enforces the CRYPTO side only; lock attribution is arbiter-verified against the token's public `ConfidentialTransfer` event because the wrapper has no pull API, and the arbiter is a trusted role (THREAT-MODEL §6) | Longer settle window + dispute-side bonds, and per-match attributable receipts if a wrapper with pull/permit ships — roadmap |
| Test settlement asset is `cUSDCMock`, not real money | **by rule** — testnet-only hackathon, no real funds permitted | Real USDC behind the same wrapper is one address swap | Mainnet deploy uses real USDC — roadmap 4 |
| No audit, no mainnet deployment | **by rule** — testnet-only submission | `ZamaBscConfig` already resolves chainId 56; code deploys unchanged | Audit + mainnet numbers before real value — roadmap 4 |
| Desk validation not done | **not done, not claimed** — no interview is claimed anywhere (README "Validation status" says ⏳ honestly); this submission ships without one | We refuse to fabricate market validation | Roadmap 3 (post-hackathon): run the live demo with real Nigerian desks, record what they say |
| Bilateral/batch matching, not an order book | **deliberate** — a dark pool matches counterparties; a book would be a different product | `batchCross` already crosses every maker pair in one tx without publishing a book | RFQ desk UX; price-priority only if desks ask — roadmap 5 |
| Metadata public (addresses, existence, timing, gas) | **accepted residual** — full leak inventory in THREAT-MODEL §5.1 | Terms, prices and sizes stay sealed; full metadata privacy needs private ordering, out of scope | Private relay research post-hackathon |

## Submission checklist → status

| Item | Status |
|---|---|
| BSC testnet deployment | [DONE] `0x47C5fA48c09d1Ec438C7F55DDA5BC3369C78aAc5` on chain 97 (v5 settlement escrow + arbiter) |
| Live web demo | [DONE] https://zaku-bnb.vercel.app — pointed at deployed v5 address, full 2-wallet E2E incl. escrow lock → attest → release |
| Smart contract + frontend code | [DONE] |
| Project documentation | [DONE] README + THREAT-MODEL + JUDGING |
| 3-min video pitch | [DONE] 2:25, burned-in subtitles — https://youtu.be/OXxEGwESmAQ (uploaded 2026-12-18) |
| X thread / article | [NEXT] Phase 4 — last content item |
| 4 HackQuest links (repo, app, X, video) | [3/4] repo ✅ app ✅ video ✅ · X post pending |
