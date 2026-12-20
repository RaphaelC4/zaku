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
  BSC testnet FHEVM stack via fork). 55 tests total: 50 local green
  against v4 (settlement-attestation, rate-limit and fuzz suites
  included), the 5 fork suites green locally and on every CI push
  (public annotations name any failing test; run 27 green, forge
  1.11.0).
- **Batch crossing (v3):** `batchCross` puts up to 6 sealed quotes
  through every cross-maker pair in one tx — 15 tests in `ZakuBatch.t.sol`
  (running remaining no-over-fill, `MAX_BATCH` vs the HCU cap,
  all-or-nothing validation, per-match consent), demo step 3 gained a
  multi-select + **CROSS BATCH** button.
- Settlement E2E on the live stack: `test_settlementOnLiveStack` — seller
  ACL re-grant → `confidentialTransfer` → balances decrypt to buyer=6,
  seller=94; `test_thirdPartyCannotSpendFill` denies a non-holder.
- Deploy **live on chain 97**: `ZakuPool` = `0xf8195d93567718F182A46BB207ae045Bc4c93B1d`
  (v4 settlement attestation + 15s match rate limit; supersedes v3 `0x0bFf…`,
  v2 `0xBa01…` and v1 `0xd8C66…`, which stay on-chain). (`forge script
  script/Deploy.s.sol --broadcast --legacy --gas-price 3000000000`).
- Web demo: connect → seal → match → open (both makers) → reveal →
  observer view, `npm run build` green, loads with zero console errors.
- **Full browser E2E through the real UI, two wallets, live chain (2026-12-18):**
  seal BUY (wallet A) + seal SELL (wallet B) → match on ciphertext →
  buyer reveal `FILLED @ 1,612.40 · 100.00 USDT` → observer
  `ACCESS DENIED` → seller reveal → **settlement** (shield → ACL grant →
  `confidentialTransfer`, tx mined). Signer: an injected test-harness
  EIP-1193 provider with real local testnet keys — every tx was a real
  BSC testnet transaction; MetaMask is the intended path for humans.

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

- Clean, commented, tested code: 55 tests including live-stack E2E, a
  confidential-settlement E2E, the signed-mandate suite, the batch
  suite, the v4 settlement-attestation + rate-limit suites, and 3 fuzz
  properties x 64 runs (fill = min, batch remaining conservation,
  saturating consumption — no underflow at the clamp boundary); deploy
  script; pinned toolchain (`foundry.toml`).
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
| v4 (current) | 2,370,274 | settlement attestation + 15s match rate limit |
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
| `cancelQuote` | 28,052 | 30,188 |

**HCU:** the local stack caps 20M HCU per transaction; the
MAX_BATCH worst-case test (10.03M gas, 15 pairs) is sized against
that cap — a full batch stays inside one transaction's FHE budget.

### The six honest gaps → status → path

| Gap (self-identified) | Status | Why it is honest | Path |
|---|---|---|---|
| NGN leg is off-chain — no settlement record on-chain | **[SHIPPED v4]** `confirmSettlement`: both makers of an OPEN match attest the off-chain payment settled; `SettlementCompleted` fires on mutual confirmation. 4 tests + demo **CONFIRM NGN PAID** action | The contract cannot see bank transfers — this attests, it never enforces (no escrow) | Gate confidential-token release on both attesting (escrow design) — roadmap 1 |
| Test settlement asset is `cUSDCMock`, not real money | **by rule** — testnet-only hackathon, no real funds permitted | Real USDC behind the same wrapper is one address swap | Mainnet deploy uses real USDC — roadmap 4 |
| No audit, no mainnet deployment | **by rule** — testnet-only submission | `ZamaBscConfig` already resolves chainId 56; code deploys unchanged | Audit + mainnet numbers before real value — roadmap 4 |
| Desk validation not done | **[NEXT]** — no interview is claimed anywhere (README "Validation status" says ⏳ honestly) | We refuse to fabricate market validation | Run the live demo with real Nigerian desks, record what they say — roadmap 3 |
| Bilateral/batch matching, not an order book | **deliberate** — a dark pool matches counterparties; a book would be a different product | `batchCross` already crosses every maker pair in one tx without publishing a book | RFQ desk UX; price-priority only if desks ask — roadmap 5 |
| Metadata public (addresses, existence, timing, gas) | **accepted residual** — full leak inventory in THREAT-MODEL §5.1 | Terms, prices and sizes stay sealed; full metadata privacy needs private ordering, out of scope | Private relay research post-hackathon |

## Submission checklist → status

| Item | Status |
|---|---|
| BSC testnet deployment | [DONE] `0xf8195d93567718F182A46BB207ae045Bc4c93B1d` on chain 97 (v4 settlement attestation + rate limit) |
| Live web demo | [DONE] https://zaku-bnb.vercel.app — pointed at deployed v4 address, full 2-wallet E2E incl. settlement |
| Smart contract + frontend code | [DONE] |
| Project documentation | [DONE] README + THREAT-MODEL + JUDGING |
| 3-min video pitch | [DONE] 2:25, burned-in subtitles — https://youtu.be/OXxEGwESmAQ (uploaded 2026-12-18) |
| X thread / article | [NEXT] Phase 4 — last content item |
| 4 HackQuest links (repo, app, X, video) | [3/4] repo ✅ app ✅ video ✅ · X post pending |
