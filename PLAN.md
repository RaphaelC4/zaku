# PLAN — Zaku (BNB Privacy Hackathon)

**Zaku** — *private RFQ for naira/USDT P2P desks.* Sealed quotes in, one number out.
Nobody sees your book.

**Track:** Zama — Confidential Onchain Finance ($10,000 cUSDT)
**Host:** BNB Chain via HackQuest · online · Dec 15 2026 → Jan 15 2027 23:59 UTC
**Judging ends:** Jan 22 2027 23:59 UTC · winners after that

**Prize structure:** 10,000 cUSDT across up to five winners — proposed split
3,500 / 2,500 / 2,000 / 1,000 / 1,000. Zama may adjust based on quality.
**→ Playing for a top-3 finish.**

**Environment:** BNB Smart Chain **testnet** (chainId 97) — no mainnet, no
real funds, faucet tBNB only. Hard requirement; satisfied.

**Naming note:** "Zaku" is close to sponsor "Zama" — always write it as
*"Zaku — built on Zama Protocol"* so no judge wonders about official status.

## Target user

**Nigerian P2P crypto traders** — Nigeria is Africa's biggest P2P crypto
market, and every order book in it is public.

The problem: visible liquidity gets hunted. Scammers target visible size,
competitors undercut your price, and your position — the one thing that
should be yours — is on display for the whole market. Traders already work
around it with half-masked amounts and burner habits; the market punishes
anyone who shows their hand.

## The build

A **private RFQ pool**: sealed two-sided quotes in, one number out.

1. **Quote (sealed):** trader A submits an encrypted price (and side/size
   as encrypted state) for the naira/USDT pair. Trader B submits theirs.
   Both are `euint` inputs — never in the clear, not even to the operator.
2. **Match (computed in FHE):** the contract checks for price overlap
   (buyer max ≥ seller min) **entirely on ciphertext** — FHE comparison +
   `select`. Result: `matched?` as an encrypted boolean.
3. **Reveal (minimal):** if matched, decrypt **the fill price only** (e.g.
   the overlap midpoint). Neither side's original quote, limit, or size is
   ever published. If not matched: both quotes stay sealed, no leak.
4. **Settle:** the fill executes through a confidential amount path (see
   ⚠️ note) so the trade size doesn't re-leak what the quote hid.

**The agent:** Zaku's trading agent places and tracks quotes on the trader's
behind — submits encrypted inputs, watches for match verdicts, reports
*"filled at X"* to its owner only. The agent never needs the counterparty's
number, and the chain never publishes either.

**One-line pitch:** *The private RFQ where your book stays yours — sealed
quotes, encrypted matching, one number revealed: the fill.*

**Scope discipline:** bilateral matching ONLY — two quotes, one verdict.
No order book, no multi-party auction, no matching engine. A book is a
different (heavier) project and this plan refuses it. (Upgrade ladder:
bilateral ✅ → batch crossing ✅ shipped in v3 — `batchCross`, up to 6
quotes, every cross-maker pair, still no book → full book: still
refused.)

## MEV & front-running — the claim, and its limits

**Claim (safe, true):** Zaku eliminates *intent leakage* — the root cause of
the MEV that actually hits P2P traders. A quote never exists in plaintext,
so it cannot be front-run, sniped, or cherry-picked.

**Does NOT claim:** full "MEV solved." What remains, documented honestly in
the threat model:

1. **Ordering/validator MEV** — existence and timing of a Zaku tx are
   visible; a sequencer can choose inclusion order. FHE hides contents, not
   existence.
2. **Post-fill reaction** — anything observable at settlement can be
   reacted to by fast observers.
3. **Statistical correlation** — timing, addresses, block patterns across
   fills.
4. **Out-of-scope mempool** — Zaku does not protect the user's *other* BSC
   transactions (approvals, bridges, wallet moves).

**Why this framing wins:** "root cause" shows mechanism-level understanding;
the limits beat maps straight onto the confidentiality-design criterion
(answers "what still leaks" with specifics); honesty about limits scores
above overclaiming.

### Phase 2 investigation item (evidence for the above)

Document precisely what a **settled confidential fill leaks on BSC testnet**:
event topics, encrypted-blob presence, gas patterns. This is the evidence
for the MEV section — do not write claims without it.

### Agent mandate — signed exact terms (added Dec 17)

Inspired by the Airwallex Agentic Banking Hackathon winners (Dan Kim,
Dec 15): *"1-cent change voids approval."*

- Trader signs an **EIP-712 message over exact quote terms**: pair, side,
  price, size, expiry.
- The agent may only submit a quote matching that signature
  **byte-for-byte** — any alteration invalidates it before anything hits
  chain. No signature → no quote.
- Two properties, one feature: **FHE hides the terms, the signature binds
  them** — *encrypted but committed.*
- Serves as the **agent prompt-injection defense**: an injected instruction
  cannot produce a valid signed quote. Note this in the threat model's
  agent section.
- Cost: ~1 day (EIP-712 + `ecrecover`), no FHE complexity. Phase 1 if
  core matching is green, else early Phase 2. **Cut it first if behind.**
- Write-up/video framing: *"Airwallex's agentic-finance judges concluded
  humans must control intent, state and spend policy — Zaku adds the
  dimension they didn't cover: intent privacy."*

## Why confidentiality is essential (the track's key question)

Remove FHE and Zaku collapses: a "private pool" with public quotes is just an
order book, and a private quote table with public settlement amounts leaks
the trade on the fill block. Encryption is load-bearing at **both** ends —
quote and size. That's the "essential, not bolted-on" test, answered.

## Judging rubric → evidence

| Criterion | Evidence |
|---|---|
| Use case | Nigeria = Africa's top P2P market; visible-book predation is a lived trader complaint; write-up names the user and the leak |
| Confidentiality design | `docs/THREAT-MODEL.md` — encrypted at rest: quotes/sizes; encrypted in motion: settlement amount; who can decrypt: counterparties → fill price only, owner → own fills; what still leaks: tx existence, timing, participant addresses, "a match happened". **Includes an explicit MEV & front-running section** (see below) |
| End-to-end functionality | Full flow on BSC testnet + live web demo: two quotes → match verdict → fill → settlement |
| User experience | One flow: connect → quote (encrypted in UI) → wait → "FILLED @ rate" tape; observer view shows nothing |
| Mainnet readiness | Clean tested documented code + path-to-production (BSC mainnet FHEVM stack exists — same code, config change) |

## Submission checklist (all required)

- [x] Functioning **BSC testnet** deployment + live web demo
- [x] Smart contract + frontend code + clear project documentation
- [x] 3-minute video pitch — https://youtu.be/OXxEGwESmAQ (2:25, uploaded 2026-12-18)
- [ ] X thread **or** article introducing the project
- [ ] The four standard HackQuest links (repo ✅, app site ✅, X post ⏳, video ✅)

## Hard facts (read before coding)

Sources: docs.zama.org (chains-and-rpc, foundry quickstart) and the HackQuest
track page, read 2026-12-15.

### ⚠️ Settlement must not re-leak (read first)

Hiding the *quote* while settling on a plain ERC-20 transfers a public
amount — the trade leaks on the fill block anyway. Therefore settlement must
go through a **confidential amount path** on testnet:

- Confidential token registry: `0x84c5B9669b1BA109D31096c64AFEF1473Ac4Db43`
- **`cUSDCMock`: `0xbD875FBC6048461f703691793049Da082CeF9e78`** ← settlement token
- `USDCMock` (public reference): `0xf468c93b4f9c5fc72698d0674b7c5c61ced124dc`

Naira has no on-chain testnet asset — the **NGN leg is represented as a
quoted price rate** (USDT-per-NGN or NGN-per-USDT as encrypted integer
scaled by a fixed precision, e.g. 1e6). The demo trades *rates*, which is
what a P2P desk actually negotiates. Say this plainly in the write-up.

If cUSDCMock fights us: fall back to FHE-wrapped amounts over USDCMock and
document the compromise honestly.

### Testnet stack — `testnet` group, alias `bnb_smart_chain_testnet`, chainId 97

Relayer: `https://relayer.testnet.zama.org`

| Field | Address |
|---|---|
| acl | `0x9Adac873Ae2f737AF011f0778305Cff0B220ac36` |
| fhevmExecutor | `0x24f6bBCd97E2FE90E43cb9C32B89A9828d8Ece08` |
| inputVerifier | `0xDd378841F0125656b97818d9d371e1027Df4c424` |
| kmsVerifier | `0x1F7CAD0c05fDED5F988683AdfDB4F242b310cdcB` |
| protocolConfig | `0xC320dd3d4e15D8E4c20dff42fE09Aa936A88b3ED` |
| decryption | `0x5D8BD78e2ea6bbE41f26dFe9fdaEAa349e077478` |
| inputVerification | `0x483b9dE06E4E4C7D35CCf5837A1668487406D955` |

BSC mainnet FHEVM stack exists (`mainnet`/`bnb_smart_chain`, chainId 56) —
cite in "mainnet readiness", do not deploy to it.

### Toolchain (Foundry quickstart — pinned versions matter)

- solc **0.8.24**, evm `cancun`
- `forge install foundry-rs/forge-std@v1.11.0`
- `forge install confidential-token-association/encrypted-types@v0.4.0`
- `forge install fhevm-forge=zama-ai/fhevm-forge@v0.14.1`
- `forge soldeer install @fhevm-solidity~0.14.9` (**last** — ordering matters)
- `remappings.txt`: forge-std, encrypted-types (single line!), @fhevm/solidity, @fhevm/forge
- Pattern: `contract X is ZamaEthereumConfig`; quotes as `euint64` state;
  inputs via `FHE.fromExternal(externalEuint, proof)`; overlap via
  `FHE.ge/le` + `FHE.select` + `FHE.and`; permissions `FHE.allowThis` /
  `FHE.allow(addr, handle)`; decrypt fill price **selectively** to the two
  counterparties only — never `makePubliclyDecryptable` for fill data
- Tests: `TestFhevm` — `encryptUint64(...)`, `decryptPublic(...)`, local
  in-memory stack: full suite runs with **zero network** (`forge test`)

### Templates & resources

- Foundry template: github.com/zama-ai/fhevm-foundry-template
- Hardhat template: github.com/zama-ai/fhevm-hardhat-template
- Zama SDK: docs.zama.org/protocol/sdk · OpenZeppelin Confidential Contracts
- **Zama Skills for coding agents:** github.com/zama-ai/skills
- Goldsky guide: indexing confidential transfers
- Agent-ready docs: `llms.txt` / `llms-full.txt`, GitBook MCP,
  ask-endpoint — `GET docs.zama.org/protocol/<page>.md?ask=<q>&goal=<g>`

### Dates that matter

| When (UTC) | What |
|---|---|
| **Today** | **Register for Zama office hours → luma.com/zama-bnb-workshop** |
| Dec 22 2026, 10:00 | **Zama developer office hours.** Bring: cUSDCMock mechanics + FHE comparison/`select` on quotes questions |
| Jan 15 2027, 23:59 | Submissions close |
| Jan 22 2027, 23:59 | Judging ends |

## Phases

### ✅ PHASE 1 — CORE CONTRACT (2026-12-17)

- **`src/ZakuPool.sol`** written: `submitQuote` (side/price/size all FHE-encrypted,
  `FHE.fromExternal` proofs bind inputs to sender; `FHE.allowThis` for persistence),
  `cancelQuote` (public flag — documented leak), `matchQuotes` (permissionless,
  fully on-ciphertext: select on encrypted side → buyer/seller price assignment →
  `ge` overlap + `xor` sides-differ → `and` verdict; fill = midpoint, size = min,
  zeroed via `select` when no match; **selective `FHE.allow` to the two makers only**;
  self-match blocked, expiry checked, both quotes consumed).
- **Build gotchas fixed:**
  - stack-too-deep at match push → split FHE computation into `_computeFill()` private helper
  - `via_ir = true` **crashes solc** on this machine (exit 0xc00000fd stack overflow) —
    do NOT enable via-ir; `optimizer = true, optimizer_runs = 200` + helper split is the fix
- **`test/ZakuPool.t.sol`: 10 tests, all PASS** (local stack, ~0.5s):
  1. overlapping BUY(100)/SELL(90) → match, fillPrice=95 (midpoint), fillSize=6 (min),
     **decryptable by both makers** (private-key decrypt overload)
  2. non-overlapping (80 < 90) → verdict=false, fill zeroed
  3. same-side (BUY/BUY) → verdict=false
  4. **third party (charlie) cannot decrypt** verdict/fillPrice/fillSize — low-level
     self-call wrapper pattern (`extDecrypt*`), because `vm.expectRevert` attaches to
     the wrong external call inside the decrypt pipeline
  5. **fill not publicly decryptable** (`decryptPublic` fails — no `makePubliclyDecryptable`)
  6. cancelled quote cannot match (Inactive)
  7. self-match reverts (SelfMatch)
  8. expired quote cannot match (Expired)
  9. submit with past expiry reverts (InvalidQuote)
  10. cancel by non-maker reverts (NotMaker)
- **Full suite 12/12 PASS** (Counter + ZakuPool + Fork, ~2min — fork dominates)
- Decrypt pattern: use `decrypt(handle, contract, uint256 privateKey)` overload with
  `makeAddrAndKey` keys — the `walletLabel` overload derives keys differently and is
  ambiguous; ebool/euint64 handles extracted via `ebool.unwrap` / `euint64.unwrap`
  for the low-level wrappers.


### ✅ PHASE 2 — PARTIAL (2026-12-17, in progress)

Done so far (all before the Dec 24 window):

- **V8 DEPLOYED + LIVE TWO-WALLET E2E (2026-12-27) — second review (4 points):**
  contract: `Quote.counterparty` (zero = open); `submitQuote(…, expiry,
  counterparty)` 6-arg with the 5-arg overload kept open; `submitQuoteFor`
  8-arg with `counterparty` bound into `QuoteMandate(address maker,address
  counterparty,bytes32 side,bytes32 price,bytes32 size,uint64 expiry)`;
  errors `InvalidCounterparty` (self-target) and `CounterpartyNotAllowed`
  (match / batch); `matchQuotes` rejects a target mismatch; `batchCross`
  skips blocked pairs and reverts `CounterpartyNotAllowed` when cross-maker
  pairs existed but all were blocked (else `SelfMatch`); events carry the
  counterparty; `quoteCounterparty(uint256)` getter. New suite
  `test/ZakuTargeted.t.sol` (13 tests) + 3 new counterparty tests in
  `test/ZakuMandate.t.sol` (now 11). Demo: optional named-counterparty
  field (public, validated, blank = open), TARGET column, `pairEligible`
  pre-check + batch bar eligible-pair count, mandate bundles carry the
  counterparty (stale v7 bundles dropped), size hint + dynamic red warning
  above 1,000 USDC, CONFIRM NGN PAID disabled + guarded until the wallet's
  receipt check covers the fill, both-sides-public settlement wording
  everywhere (story card, step hint, tape escrow row, observer), colophon
  v8. Also fixed: `refresh()` captures its session so disconnecting during
  an in-flight refresh no longer logs `refresh failed … null`, and
  `.vercelignore` excludes the local harness (`/harness/*` 404 in prod).
  **First v8 deploy (superseded, 2026-12-27 morning):** chain 97 `ZakuPool` =
  `0xA12Ca010C0860Dc34d51903a472571399deBc46e` (deploy tx
  `0x28eb9043860a05d098bb8491f068450eddd03d2fc6916e99835406b00257e8ea`,
  block 150811407, gas 3,519,232 at 0.1 gwei; arbiter = old wallet A, which
  was also the harness key exposed below). Two-wallet v8 E2E passed on it
  (JUDGING "Full v8 E2E, first v8 deploy"): size warning 1500 on / 1000 & 6
  off; targeted Q#0 + dead-target Q#1; open Q#2 (`txpool is full` retried);
  batch bar "no eligible pair" for Q#1+Q#2 and "1 eligible pair" with Q#0;
  Q#1×Q#2 refused by the pre-check and by simulated `matchQuotes` on-chain
  (`CounterpartyNotAllowed`); Q#0×Q#2 matched → both opened → both revealed
  `FILLED @ 1,600.00 · 6.00 USDT` → B locked (`0xf8a93f…d85107`) → CONFIRM
  disabled + synthetic click refused → CHECK RECEIPT (6.00 covers the fill ✓)
  → B (`0xb21f60…fe98f5`) and A (`0x0fb09a…0c5256`) confirmed → released
  (`0xe3d823…fd6612`); `escrows(0)` state 3 Released, receipt
  `0x2664a2d9…0500`, matchCount 1. Prod bundle then was `index-C2qXRZIj.js`
  (deployment `zaku-4vhu28a7r-raphael-c4.vercel.app`).
  **Harness exposure + rotation (2026-12-27):** during the deploy check,
  `https://zaku-bnb.vercel.app/harness/wallets.json` returned 200 (327
  bytes; two testnet keys, wallet A = that pool's deployer/arbiter, B =
  `0x32fC…`), and 7 old Vercel deployments still served the same real file.
  Never in git history or the committed bundle (0 harness commits; key
  strings absent from history and served JS). Rotated anyway: old A/B
  abandoned and swept to dust (residuals 0.00007978 / 0.00005472 tBNB);
  fresh deployer/arbiter `0x15Ab…F709` (key only in gitignored `.env`),
  fresh harness wallets A `0x40C5…d914` (plain E2E wallet, not the deployer)
  and B `0xB0DB…e4AB`. The 7 leaking deployments were removed via
  `vercel remove` (now 404); the remaining 46 deployments were probed for
  `/harness/wallets.json` and `/harness/inject.js` → 0 leaks. The harness
  moved out of Vite's build tree and off `public/` to `demo/e2e-local/`
  (`wallets.json`, `inject.js`, `harness-server.mjs`; gitignored, excluded
  by both `.vercelignore` files) and is served only by the localhost-only
  server on `127.0.0.1:5180`; `inject.js` fetches `wallets.json` relative to
  its own script URL and must be added via `<script>`. Built `dist` has no
  harness dir and no key material.
  **Fresh v8 pool (current, 2026-12-27):** chain 97 `ZakuPool` =
  `0x0e299430799aAD8B39595B20040aD7841b99310a` (deploy tx
  `0xad92565b1cef7dd182b3dc59853baa0e6187011476b6d03f4b555c4c57b40f25`,
  block 150960024, gas 3,519,232 at 0.1 gwei; arbiter = new deployer
  `0x15Ab…F709`, token `0xbD875FBC6048461f703691793049Da082CeF9e78`, window
  60s, bond 0.0005 tBNB; supersedes the first v8 pool and v7 `0x7516…`).
  `quoteCount()` 0 and `matchCount()` 0 at deploy. Suites green: **85 local +
  7 fork = 92 total** against v8 (fork re-run 2026-12-27: 7/7).
  **Live two-wallet v8 E2E on the fresh pool passed** (JUDGING "Full v8 E2E,
  fresh pool"): first pass (Q#0/Q#1/Q#2, match #0) exposed a demo refresh
  race — `refresh()` returned early while the 6s background poll was in
  flight, so `onSeal`'s post-tx refresh could be skipped and the new quote's
  side never reached the local side map (B's own SELL quote rendered
  "waiting for the seller to lock" instead of `LOCK IN ESCROW`). Fixed:
  explicit post-tx refreshes queue behind any in-flight pass (`refreshChain`
  / `refreshPending`) and run a fresh pass; the 6s tick skips while a pass is
  pending (`refresh({ background: true })`). After the fix, fresh quotes Q#3
  (A BUY 6 @ 1,610 naming B) and Q#4 (B SELL 6 @ 1,590 open) recorded their
  sides automatically → match #1 → both opened → both revealed `FILLED @
  1,600.00 · 6.00 USDT` → B locked (fixed 1,000 shield → operator approve →
  pull-lock with 0.0005 tBNB bond, `0x2f4b94…efbf26`) → CONFIRM disabled +
  hint, synthetic click refused with no tx → CHECK RECEIPT "6.00 covers the
  6.00 fill ✓" → B confirmed (`0xc2fb92…f6eaa9`) → A reveal, CONFIRM
  disabled until its CHECK RECEIPT → A confirmed (`0x1004e0…76d9bb`,
  SettlementCompleted) → RELEASE FILL (`0xa20827…f7ca50`,
  SettlementReleased). Readback `escrows(1)` state 3 Released, locker B,
  receipt `0xc447dce5…610500`; `escrows(0)` empty; quoteCount 5, matchCount 2;
  `matchQuotes(1,2)` from a stranger reverts `CounterpartyNotAllowed`;
  observer shows the both-sides-public lines, locker row `(seller; the other
  party is the buyer) · released`, ATTEMPT PUBLIC DECRYPT → `✗ ACCESS
  DENIED`; zero console errors. Prod redeployed from the fixed build
  (bundle `index-3WeNP4ee.js`): fresh address present, old `0xA12C…` absent,
  harness `/harness/*` 404, no key material in `dist` or served JS. Docs
  synced for v8 (README, THREAT-MODEL §4.8/§4.9/§5.2f/§5.3/§6/§7, JUDGING
  incl. the v8 review table, X-THREAD draft, this log).
  **Terminology note (2026-12-27, docs only):** owner updated the GitHub
  repo description from "bilateral dark pool" to "Zaku - built on Zama
  Protocol - private RFQ and escrow for naira/USDT P2P desks on BSC testnet
  (Zama track, BNB Privacy Hackathon)", homepage `https://zaku-bnb.vercel.app/`,
  topics `bsc, fhevm, privacy, zama` (the `dark-pool` topic dropped).
  Rationale on record: "dark pool" overclaims (no hidden order book, no
  pooled liquidity, settlement is public) while "RFQ" is the desk-side word
  used by Nigerian OTC/fintech players (Obiex Business, Prestmit OTC Desk,
  GemOTC, Textile FX, Trove/Arcap) and by judges; retail Nigerian P2P
  traders say "rate"/"quote", so the README opening gained a one-line plain
  gloss ("private RFQ (a request for a quote — the desk version of 'what's
  your rate?') for naira/USDT P2P desks. Quotes are sealed on-chain, matched
  on ciphertext, and settled in escrow on BSC testnet") while "private RFQ"
  stays the lead everywhere. No desk validation of the wording was done
  (no desks were interviewed or surveyed; status stays ⏳ not measured).
  **Desk-interview script removed (2026-12-27):** owner decided not to run
  desk interviews — `docs/DESK-INTERVIEW.md` deleted, the README roadmap
  "Desk validation" item removed (items renumbered: 3 audit + mainnet
  numbers, 4 RFQ desk UX; roadmap references in README, JUDGING and
  THREAT-MODEL updated), X-THREAD rules no longer mention interviews;
  validation status stays ⏳ not measured and no validation is claimed.
  (The earlier gloss commit `1cf18a0` was docs-only; this one too — no
  code, demo bundle or deployment changed.)
- **V7 DEPLOYED (2026-12-25) — second judge-style review fixes:** contract:
  `reveal()` reverts `Inactive` if either quote is cancelled and `Expired`
  after either quote's expiry (consent dies with the quote:
  `test_revealRevertsAfterQuoteCancelled`, `test_revealRevertsAfterQuoteExpiry`);
  global `activeEscrow` / `EscrowBusy` serial slot removed — every match
  owns its own escrow (`test_parallelEscrowsSettleIndependently`,
  `test_terminalEscrowNeverRelocks`: a dispute or frozen timeout on one
  match cannot block another). Demo: shield step wraps a fixed 1,000 USDC
  constant (`SETTLE_SHIELD`), never the fill size; buyer's **CHECK RECEIPT**
  decrypts the per-match receipt and warns do-not-pay / dispute when it is
  below the fill; expired/cancelled matches show a closed state instead of
  an OPEN button; observer view lists the locker/escrow row and states the
  seller role is public at lock. Docs: README leads private RFQ with the
  claim boundary, fraud-stats caveat and honest ⏳ desk-demand status; JUDGING
  gained the review-fix table; THREAT-MODEL §4.8 / §5.3 / §6 updated.
  Deployed chain 97 `ZakuPool` = `0x7516323744e2E542603b1d616750E1c9709deF33`
  (deploy tx `0x3c891e65a68cb6a8f85561715f4debec65fec0be426c8729bf627a05be05d492`,
  gas 3,295,980 at 0.1 gwei effective; arbiter = deployer, token
  `0xbD875FBC6048461f703691793049Da082CeF9e78`, window 60s; supersedes v6
  `0x1a28…`). Vercel production `VITE_ZAKU_ADDRESS` updated and redeployed
  from repo root; live bundle verified serving the v7 address, no
  `activeEscrow`, `CHECK RECEIPT` / `REVEAL FILL` present. Suites green:
  **69 local + 7 fork = 76 total**, all green against the v7 source
  (fork re-run 2026-12-25: 7/7). **Live two-wallet v7 E2E through the UI
  passed** (JUDGING "Full v7 escrow E2E"): A seals BUY 6 @ 1,610, B seals
  SELL 6 @ 1,590 → match → both open → both reveal `FILLED @ 1,600.00 ·
  6.00 USDT` → B locks with the fixed 1,000 USDC shield (lock tx
  `0x277c4c…fd138c`) → CHECK RECEIPT by both: "receipt says 6.00 USDT
  actually entered the pool — covers the 6.00 fill ✓" → both confirm
  (B `0x43c61f…64ba1e`, A `0x1269f4…80b176`) → A releases (`0x2318db…5f7aba`,
  `SettlementReleased` to buyer, bond back to locker) → readback
  `escrows(0)` state 3 Released, receipt `0x6de733bb…0500`,
  `settlementComplete(0)` true; observer view shows the escrow row and
  seller-role note, public decrypt attempt denied.
- **V6 DEPLOYED + LIVE TWO-WALLET E2E (2026-12-22):** v6 live on chain
  97 at `0x1a2810ee64ae4d07399dF53F5692E5124eDaFD04` (supersedes v5
  `0x47C5fA48c09d1Ec438C7F55DDA5BC3369C78aAc5`; deploy gas 3,284,717,
  `--legacy --gas-price 3000000000`); Vercel production env + bundle
  updated and verified serving the new address. Full E2E through the
  real UI with the test-harness wallets (real txs, chain 97): seal BUY
  6 @ 1,610 (A) + seal SELL 6 @ 1,590 (B) → match on ciphertext → both
  open by consent → both reveal `FILLED @ 1,600.00 · 6.00 USDT`
  (midpoint, size = min) → seller shield → one-time `setOperator` →
  `lockSettlement` **pulls the fill atomically + posts the bond in ONE
  tx** (`0xb3d91e…3d1213`) → both `confirmSettlement` → release
  (`0x2b1ad7…bce590`) → readback: `escrows(0)` state 3 (Released),
  non-zero receipt `0xdcb8d63d…0500`, `activeEscrow` 0, bond
  round-tripped to the locker, zero console errors in both tabs. The
  run caught a real demo bug: A's first `confirmSettlement` reverted
  on-chain while the UI narrated success (viem resolves reverted
  receipts) — every tx wait now checks `receipt.status` (`waitOk`
  helper) and fails loudly; A's re-send was verified on-chain before
  release.
- **V6 AUDIT REMEDIATION (2026-12-22):** external audit of the v5
  escrow (five findings, each first REPRODUCED as an exploit test against
  the old code, then closed): (1+2) `lockSettlement` now **pulls** the
  fill atomically — `setOperator(pool, until)` once, then
  `confidentialTransferFrom` inside the lock tx, with the returned
  handle stored as a per-match `Escrow.receipt`; release/refund spend the
  RECEIPT, never `fillSize` and never the aggregate balance, so a fake
  lock moves nothing and cannot spend an in-flight deposit. The wrapper's
  saturating `_update` was pinned against the real deployed cUSDC before
  redeploy (fork log: `shortfall lock locked: true`,
  `never-held lock locked: true`) — a zero receipt resolves through the
  normal attest/release (or window refund) with no arbiter, no freeze,
  no mint, bond round-tripping. (3) `MAX_PRICE = 1e12` clamp at submit
  keeps the midpoint sum from wrapping euint64 (finding 3: a u64max bid
  vs a 1590 ask had filled at 794, below the seller's limit). (4) The
  counterparty learning your limit from the fill (`theirs = 2*fill -
  yours`) is midpoint algebra, not a bug — documented in THREAT-MODEL
  §5.2f. (5) Cross-match fill cap at the second reveal: `fillSize` is
  clamped to both quotes' current remaining BEFORE any grant leaves the
  contract, and `matched` is re-derived, so one quote can no longer open
  two full-size fills. `src/Counter.sol` + `test/Counter.t.sol` deleted
  (template leftover, audit finding). Serial slot kept as a
  throughput/simplicity choice in v6 — the safety argument is the receipt
  (the slot was removed in v7, entry above).
  Suites green: **66 local + 7 fork = 73 total**; stale-match test
  renamed `test_staleMatchOverclaim_saturatesNeverUnderflows` →
  `test_staleMatchCappedToRemaining_neverOverClaims` (its old assertions
  encoded the over-claim finding 5 removed).
- **STALE-MATCH HARDENING (2026-12-20):** review-driven gap closed —
  explicit test for two matches on one quote opened with no reveal
  between (`test_staleMatchOverclaim_saturatesNeverUnderflows` — renamed
  in v6, see entry above): the
  stale fill over-claims visibly, consumption saturates, the quote never
  underflows. THREAT-MODEL §5.3 residual bullet added. Tests/docs only —
  no contract change, no redeploy. Local suite now 41 green + 5 fork =
  46 total (fork not re-run).
- **DEMO BATCH CROSSING + DOCS SWEEP (2026-12-19):** step 3 of the demo
  gained multi-select (max 6, cap pre-checked client-side the same way
  the contract checks it) and one **CROSS BATCH** button → single
  `batchCross` tx; bilateral flow untouched. `npm run build` green,
  preview smoke: zero console errors, batch bar renders disabled until 2+
  valid quotes are ticked. Docs: README scope bullet now "bilateral
  fills, optionally batched — still no book/engine", test counts → 45,
  THREAT-MODEL §5.3 gained the batch paragraph (numbering frozen), demo
  URL → **https://zaku-bnb.vercel.app** (Vercel project domain, follows
  production; old `zaku-raphael-c4.vercel.app` alias kept live so the
  submitted HackQuest link never breaks).
- **V5 LIVE ON CHAIN 97 (2026-12-21):** settlement escrow + arbiter at
  `0x47C5fA48c09d1Ec438C7F55DDA5BC3369C78aAc5` — supersedes v4 (below);
  v4/v3/v2/v1 stay on-chain. The crypto side of a match can now be HELD:
  `lockSettlement` (two-step — the wrapper has no pull API, so the seller
  first `confidentialTransfer`s the fill to the pool, then posts
  `LOCK_BOND = 0.0005 tBNB`), then `releaseSettlement` (both v4
  attestations), `refundSettlement` (window elapsed, blocked by mutual
  attestation or the payer's claim), `disputeSettlement` (freezes the
  timeout), `arbitrate` (arbiter, binary) or `voidEscrow` (arbiter, bond
  slashed to the counterparty). One live lock at a time — the serial slot
  is what makes non-attributive receipts safe; attribution of the lock is
  arbiter-verified against the token's public `ConfidentialTransfer`
  event. Constructor takes `(arbiter, token, settleWindow)`, all
  env-overridable in the deploy script; this deploy is arbiter = demo
  wallet, token = Zama cUSDC wrapper, window = **60s** (demo value so the
  refund path is watchable; production 48–72h). Broadcast:
  `--legacy --gas-price 3000000000`, 3,186,176 gas, 0.05 gwei effective.
  Suites green: 61 local + 6 fork = 67 total (new `ZakuEscrow.t.sol`
  11 tests + `ConfidentialTokenMock`; `SettleFork.t.sol` rewritten to the
  escrow flow, CI run 32 green). Empirical result worth keeping: the live
  wrapper accepts the POOL as a transfer sender spending the fill handle
  as the amount — no balance read needed (a `view` cannot grant ACL).
  Gotchas recorded: `pool.LOCK_BOND()` written inline inside a `vm.prank`
  or `vm.expectRevert` block is itself an external call and eats the
  cheat — hoist it into a local; and a test-side FHE contract needs its
  own `ZamaBscConfig` (coprocessor addresses live in each contract's
  storage, so a missing `setCoprocessor` gives address 0 and the first
  FHE op reverts with "call to non-contract address").
- **DEMO ESCROW UI + SERVICE STORY (2026-12-22):** the demo's settle
  step became the escrow — `settleFill` (transfer straight to the buyer)
  is gone; step 4 is now **TAPE & ESCROW**: `lockSettlement` (shield →
  ACL grant → `confidentialTransfer` to the pool → bond), a chip on every
  match row read from `escrows(matchId)` on each refresh (never
  localStorage — the escrow state IS the on-chain state), a 1s countdown
  over the 60s window, then CONFIRM NGN PAID (v4 attestation gates the v5
  release), RELEASE FILL (both attested), REFUND TO SELLER (window
  elapsed, nobody claimed), DISPUTE, and arbiter-only RULE/VOID buttons
  shown only to the wallet the deployment names. Story pass: hero kicker
  ("built on Zama Protocol · BNB Smart Chain testnet"), three cards (what
  breaks / what Zaku hides / what Zaku holds), a deployment status strip
  (pool, arbiter, window, bond) read anonymously at init so it is honest
  before any wallet connects, focus-visible outlines, and a
  one-action-at-a-time guard (`actionPending` + a capture-phase listener
  + `body.pending` CSS) so a double-click cannot fire a tx twice — it
  earned its keep when automation double-clicked the seal. Verified
  live, two wallets on chain 97: seal → match → both open → both reveal
  `FILLED @ 1,600.00 · 6.00 USDT` → 4-tx lock with the window chip
  counting down → both attest → release; `escrows(0)` state 3 and
  `activeEscrow` back to 0 read straight from the chain. The run also
  proved the failure paths are honest: an expired quote reverts
  `Expired()`, and an RPC outage mid-lock left shield+grant done but no
  broadcast transfer — the retry re-ran the sequence and the escrow
  locked (a redundant mock-mint, testnet-only). Commits `702e5d0`
  (demo) + `ab20ce2` (docs), CI green on `702e5d0`, Vercel serves the
  v5 address with zero console errors.
- **V4 LIVE ON CHAIN 97 (2026-12-20):** settlement-attestation build at
  `0xf8195d93567718F182A46BB207ae045Bc4c93B1d` — supersedes v3 (below);
  v3/v2/v1 stay on-chain. Adds `confirmSettlement` / `settlementComplete`
  (both makers of an OPEN match attest the off-chain NGN leg settled —
  mutual on-chain confirmation, one per party, attests never enforces)
  and a per-caller match rate limit (`MATCH_COOLDOWN = 15s` shared by
  `matchQuotes` + `batchCross`, `MatchRateLimited`). Broadcast:
  `--legacy --gas-price 3000000000`, 2,370,274 gas, 0.1 gwei effective.
  Suites green: 50 local + 5 fork = 55 total (3 fuzz properties x 64
  runs: fill = min, batch running-remaining conservation, saturating
  consumption). Demo: CONFIRM NGN PAID tape action + live cooldown
  countdown on the match buttons. Docs:
  address sweep (README/PLAN/JUDGING), counts → 55, JUDGING gained the
  measured gas/HCU tables + the six-gap mainnet-readiness table,
  THREAT-MODEL §5.2e (rate limit shipped) and §5.3 (attestation)
  updated, README roadmap items 1–2 marked shipped-in-v4 with what
  remains.
- **V3 LIVE ON CHAIN 97 (2026-12-19):** batch-crossing build at
  `0x0bFf9A0B185a96B0d73cF6e5cd6f28997A52f195` — supersedes v2 (below);
  v2 and v1 stay on-chain. Broadcast: `--legacy --gas-price 3000000000`,
  2,135,181 gas, 9,257 bytes code. Suites green: 40 local
  (26 original + 14 batch) + 5 fork = 45 total (fork not re-run).
- **V2 LIVE ON CHAIN 97 (2026-12-18):** consent-to-open build at
  `0xBa01364AF1547e82c9e5db6AE12ea087ebaC6D36` — supersedes v1 (below);
  v1 stays on-chain. Broadcast: `--legacy --gas-price 2500000000`,
  effective 0.1 gwei, 1,777,341 gas, cost 0.000178 tBNB. All four suites
  green against it (26 local + 5 fork = 31/31).
- **V1 LIVE ON CHAIN 97 (2026-12-18):** `ZakuPool` deployed at
  `0xd8C66bb145E86CdEa9bEEeC228740f229396e97e` (mandate build; supersedes
  the day's first deploy `0x8A2CC…` at the pre-mandate code). Gotcha: EIP-1559 txs sat
  unmined in the public mempool (signed at 1 wei, then even at 3 gwei) —
  `--legacy --gas-price 3000000000` includes instantly; use that flag for
  all broadcasts on this endpoint.
- **Full browser E2E through the real UI (2026-12-18), two wallets, live
  chain:** seal BUY (A) + seal SELL (B) @1,612.40 ×100 → match on ciphertext
  → buyer reveal `FILLED @ 1,612.40 · 100.00 USDT` (EIP-712 permit) →
  observer `ACCESS DENIED` → seller reveal → **SETTLE** (mint+approve+wrap →
  `ACL.allow(fill, token)` → `confidentialTransfer`, tx mined, tape row shows
  SETTLED). Signer = injected test-harness EIP-1193 provider (real local
  testnet keys, real txs); MetaMask is the human path.
  Harness lived in `demo/public/harness/` (gitignored) until v8; since the
  2026-12-27 key rotation it lives in `demo/e2e-local/`, served only by a
  localhost-only server and never built or deployed (see the v8 entry).
- **Signed mandate (§7) SHIPPED (2026-12-18):** `submitQuoteFor(maker,
  side, price, size, inputProof, expiry, mandateSig)` — EIP-712
  `QuoteMandate(maker, side, price, size, expiry)` under domain (Zaku, 1,
  chainId, pool), inline low-s ECDSA, one-digest-one-quote replay guard,
  submit-only agent authority (cancel stays maker-only), `QuoteSubmittedFor`
  event. 8 new tests in `test/ZakuMandate.t.sol` (valid relay, tampered
  expiry/handle, wrong signer, garbage sig, replay, agent-cannot-cancel,
  fill-ACL-to-maker). Key mechanic: the input proof verifies against
  `msg.sender`, so the maker encrypts bound to the agent's address — only
  that agent can relay, and only with the maker's signature. Previously the
  "cut first" item — built while ahead of schedule.

- **`script/Deploy.s.sol`** — deploys ZakuPool, reads `ZAKU_PK` from .env.
  **Dry-run SIMULATION COMPLETE on chain 97** (real BSC testnet fork,
  constructor resolves ZamaBscConfig, ~1.64M gas ≈ 1.6e-12 BNB). Broadcast
  blocked only on tBNB balance (faucet = manual captcha, one drip covers
  thousands of txs). Command:
  `forge script script/Deploy.s.sol --rpc-url bnb_smart_chain_testnet --broadcast`
- **`test/ZakuPoolFork.t.sol` — full-flow E2E on the LIVE BSC testnet FHEVM
  stack, 2 tests PASS (~90s):** buy/sell overlap → match → fill 95/6
  decryptable by both makers; third party denied verdict AND price;
  non-crossing quotes → verdict false + fill zeroed.
  **Proves on the real protocol:** one SDK-format input proof covers all
  three encrypted inputs through the real input verifier; selective ACL
  grants hold on the real ACL contract. This was the last big pre-deploy risk.
- **`test/SettleFork.t.sol` — settlement E2E on the LIVE stack, 2 tests
  PASS:** seller ACL re-grant (`ACL.allow(fillHandle, CUSDC)`) →
  `confidentialTransfer(buyer, fillSize)` → post-transfer balances decrypt
  to buyer=6 / seller=94; `test_thirdPartyCannotSpendFill` denies a
  non-holder (expectRevert). Root-caused a nasty bug during this: the real
  `confidentialTransfer` returns a **handle**, not a `bool` — an interface
  declaring `returns (bool)` reverts with empty data right after the call
  (solc ABI validation); fixed in the interface, documented in THREAT-MODEL §6.
- **Full suite 24/24 PASS** (Counter 1 + ZakuPool 10 + Fork 1 + ZakuPoolFork 2 + SettleFork 2 + Mandate 8), `--threads 1`.
- **`submitQuote` signature changed** to single `bytes inputProof` covering
  side+price+size — the standard Zama SDK shape (one proof per encrypt call);
  tests updated to `encryptValues(tvBool, tvUint64, tvUint64, ...)` + `EncryptedInput`
  accessors (`externalEboolAt(0)` etc.; `using ... for ... global`, no extra import).
- **Demo app `demo/` (Vite + TS, vanilla):**
  - deps: `@zama-fhe/sdk@3.9.2` + `viem@2.58` (npm; one transient TLS retry)
  - `npm run build` green (tsc + vite); dev server loads with **zero console errors**
  - flow: connect (chain-97 switch/add) → seal quote (browser-side `sdk.encrypt`
    ebool+2×euint64 → `submitQuote`) → permissionless match → tape **REVEAL**
    (`sdk.decryption.decryptValues`, EIP-712 permit on first click) →
    **SETTLE** (seller only: mint+approve+wrap → `ACL.allow(fill, token)` →
    `confidentialTransfer(buyer, fill)` — all four txs, amount never in
    calldata; button appears on the seller's tape row after reveal) →
    **observer view** (public surface = handles/addresses/timing only) +
    `decryptPublicValues` attempt on a fill handle → expected ACCESS DENIED
  - side map kept in localStorage (the side is ciphertext on-chain; the
    browser that sealed it remembers it)
  - COOP/COEP headers in vite.config for multi-threaded WASM; deploy banner
    shows faucet address until `VITE_ZAKU_ADDRESS` is set
  - SDK gotchas learned: chain preset `bscTestnet` from `@zama-fhe/sdk/chains`
    (includes relayer + contract addresses, testnet relayer needs no key),
    `web()` relayer in browser, `MemoryStorage`, guard `sdk.signer`
- **Faucet page source scanned:** bnbchain.org faucet links out to
  chainstack + quicknode faucets — both are JS apps with no open API.
  Manual captcha remains the one human step.

Remaining for this submission: post the X thread Jan 10–15 (≤280 chars
per post, draft in `docs/X-THREAD.md`) and add its URL as the 4th HackQuest
link; desk interviews were dropped for this submission and the script was
removed (`docs/DESK-INTERVIEW.md` deleted 2026-12-27; README roadmap item
removed and renumbered; no desk validation is claimed). The live two-wallet v8 E2E through the
demo UI ran 2026-12-27 and passed on the live pool
`0x0e299430799aAD8B39595B20040aD7841b99310a` (JUDGING "Full v8 E2E, fresh
pool"; the earlier run on the superseded first v8 pool `0xA12C…` is also on
record). Prod serves bundle `index-3WeNP4ee.js` with the harness only in
`demo/e2e-local/` (localhost). Post-deadline roadmap lives in README.



- Foundry 1.9.0 pre-installed; project skeleton at repo root (`src/`, `test/`, `lib/`)
- All deps pinned per plan: forge-std **v1.11.0**, encrypted-types **v0.4.0**,
  fhevm-forge **v0.14.1**, @fhevm-solidity **0.14.9** (soldeer; needed 3 tries —
  transient S3/DNS failures, just retry)
- **Counter test green** (local in-memory FHEVM stack, zero network)
- **Fork test green** — real BSC testnet fork (chainId 97, block 148905503),
  FHE round-trip against live stack, `acl.code.length > 0` verified
  (`test/Fork.t.sol`)
- **RPC persisted** in `foundry.toml [rpc_endpoints]` →
  `https://bsc-testnet-rpc.publicnode.com` (free, no key; the built-in default
  is Ankr's *keyed* endpoint and fails auth — use the config one, no env var needed)
- **⚠️ Gotcha found & fixed:** the Zama quickstart's `ZamaEthereumConfig` base
  **reverts `ZamaProtocolUnsupported()` on chainId 97**. Our contracts must
  inherit **`ZamaBscConfig`** (supports 56 + 97 + 31337). `src/Counter.sol`
  documents this. Any future contract inherits ZamaBscConfig.
- **cUSDCMock mechanics (the flagged risk) — RESOLVED:**
  - It's a **wrapper** over public `USDCMock` `0xf468c93b4f9c5fc72698d0674b7c5c61ced124dc`
    (6 decimals, symbol USDCMock)
  - Underlying is **freely mintable**: `mint(address,uint256)` = `0x40c10f19`
    succeeds on testnet (no auth revert)
  - Flow: mint underlying → SDK `shield(amount)` (approve+wrap automatic) →
    `confidentialTransfer(to, amount)` (SDK encrypts the amount) — via Zama SDK
    `bscTestnet` preset, hosted relayer needs no API key
  - Plain Solidity `balanceOf`/`totalSupply` on cUSDCMock **revert by design**;
    read via SDK `balanceOf()` (EIP-712 permit) or `confidentialBalanceOf()`
  - Source: docs.zama.org ask-endpoint, 2026-12-17

| # | Window | Done when |
|---|---|---|
| 0 | Dec 16–18 | Foundry + fhevm-forge installed; quickstart Counter test green locally; faucet tBNB; `fhevm.createSelectFork(bnb_smart_chain_testnet)` works; **cUSDCMock mechanics understood** (mint? encrypted balance API?) |
| 1 | Dec 19–23 | Core contract: two encrypted quotes → FHE overlap → `matched?` → selective fill-price decryption, tests green; office hours Dec 22 with concrete questions |
| 2 | Dec 24 – Jan 2 | Deploy to BSC testnet + web demo: two-quote flow, agent submits quotes, owner tape shows "FILLED @ rate", **observer view shows nothing** |
| 3 | Jan 3–9 | Tests hardened, `docs/THREAT-MODEL.md` (**must contain the MEV & front-running section** with Phase 2 evidence), `docs/JUDGING.md` rubric map, README with reproducible run |
| 4 | Jan 10–15 | 3-min video, X thread, write-up; **submit by Jan 13** — two days buffer |

### Video beat sheet (draft)

1. Hook: side-by-side — a public P2P order book (your price hunted by scammers) vs Zaku
2. Two traders quote — UI shows ciphertext going in, not numbers
3. Agent submits on behalf of owner
4. FHE match verdict → "FILLED @ 1,612.40" to the pair only
5. Observer view: txs, addresses, **zero prices**
6. What stays private / what still leaks (honesty beat — judges reward this)
