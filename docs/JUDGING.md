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
  BSC testnet FHEVM stack via fork). 46 tests total: 41 local green
  against v3, the 5 fork suites green at v2 (single-pair path unchanged
  in v3 — not re-run, data budget).
- **Batch crossing (v3):** `batchCross` puts up to 6 sealed quotes
  through every cross-maker pair in one tx — 14 tests in `ZakuBatch.t.sol`
  (running remaining no-over-fill, `MAX_BATCH` vs the HCU cap,
  all-or-nothing validation, per-match consent), demo step 3 gained a
  multi-select + **CROSS BATCH** button.
- Settlement E2E on the live stack: `test_settlementOnLiveStack` — seller
  ACL re-grant → `confidentialTransfer` → balances decrypt to buyer=6,
  seller=94; `test_thirdPartyCannotSpendFill` denies a non-holder.
- Deploy **live on chain 97**: `ZakuPool` = `0xf8195d93567718F182A46BB207ae045Bc4c93B1d`
  (v4 settlement attestation + 15s match rate limit; supersedes v3 `0x0bFf…`,
  v2 `0xBa01…` and v1 `0xd8C66…`, which stay on-chain). (`forge script
  script/Deploy.s.sol --broadcast --legacy --gas-price 3000000000`,
  --gas-price 3000000000`).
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

**Evidence:** `README.md` §Test/§Deploy, this table.

- Clean, commented, tested code: 46 tests including live-stack E2E, a
  confidential-settlement E2E, the signed-mandate suite, and the batch
  suite; deploy script; pinned toolchain (`foundry.toml`).
- **Path to production:** `ZamaBscConfig` already covers chainId 56 —
  BSC *mainnet* FHEVM stack exists (`bnb_smart_chain`), so the same code
  deploys there with a config/chain switch and no contract changes.
  No mainnet deployment is attempted (hackathon rule).
- Known gaps stated openly: demo settlement wiring is done; the
  agent-mandate **UI** shipped (step 5 in the demo: maker signs an
  EIP-712 mandate, agent wallet relays via `submitQuoteFor`); no
  admin/upgrade (deliberate for a demo pool).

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
