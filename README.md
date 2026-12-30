# ZAKU — private RFQ for naira/USDT P2P desks

**Zaku — built on Zama Protocol** · BNB Smart Chain **testnet** (chainId 97) · Zama track, BNB Privacy Hackathon

**Live demo:** https://zaku-bnb.vercel.app · **Pitch video (1:20):** https://youtu.be/oHoDFjtbKcY

[![CI](https://github.com/RaphaelC4/zaku/actions/workflows/test.yml/badge.svg)](https://github.com/RaphaelC4/zaku/actions/workflows/test.yml)

Sealed quotes in. One number out. Nobody sees your book.

**A sealed-quote and escrow rail for Nigerian P2P desks that don't want
their quoted liquidity exposed.**

*In plain terms: private RFQ (a request for a quote — the desk version of
"what's your rate?") for naira/USDT P2P desks. Quotes are sealed on-chain,
matched on ciphertext, and settled in escrow on BSC testnet.*

Nigerian P2P traders quote on public order books, where visible size gets
hunted — scammers target it, competitors undercut it. Zaku is a **private
RFQ pool**: side, price and size are **FHE-encrypted in the browser** before
they touch the chain, the match check runs entirely on ciphertext, and the
only values ever decrypted are the match verdict, fill price and fill size
— only after both counterparties open the match, to those two, nobody else.

**Claim boundary:** Zaku reduces quote leakage and adds enforceable
settlement mechanics — it does not eliminate fraud. The NGN leg happens in
a bank app and is attested on-chain, never verified by the contract.

## Judge path (5 minutes)

**One line:** trade USDT without showing your price or amount — sealed
offers, private matching, escrow settlement. Built for Nigerian P2P,
ready to travel. Testnet only, no real funds.

1. **Home** — watch Amina/Bola seal → match → escrow → release.
2. **Privacy** — public P2P undercutting story, then try to open a
   sealed trade like a stranger. The contract refuses.
3. **Trade room** (two wallets) — A seals BUY 6 @1610 naming B, B seals
   SELL 6 @1590, match, both open (fill 6 @ ₦1,600), B locks escrow,
   both check the receipt, both confirm, release.
4. **Proof** — plain-language claims beside the tech terms, honest limits.
5. **Repo proof index** — [docs/PROOF.md](docs/PROOF.md): deployed
   addresses, live txs, adversarial-test map, decrypt/metadata table,
   escrow exits, gas, security review, Nigerian use case — one page.

Live proof (BSC testnet, 29 Dec 2026): match
[0x4f93…78a](https://testnet.bscscan.com/tx/0x4f93be30e9bd182bbd95dfe3c6930c014c3c0b1d158c4304cead92081e87778a),
lock [0x32da…42](https://testnet.bscscan.com/tx/0x32daee91bbc247a27ba268c3cc70650e95ecbd27ec18e52081977ac8f03dfb42),
release [0xe8c0…47c](https://testnet.bscscan.com/tx/0xe8c0302d6f356094b683a8bad4818232341ab340184f014d1d46dc2ea428947c),
batch [0x455f…d93](https://testnet.bscscan.com/tx/0x455fe25151f10517823c5c3a74f4ae117c7dba7448e9c0c4ecf5dd1f9b7fed93),
agent relay [0x078d…944](https://testnet.bscscan.com/tx/0x078de12b1e921358e81b8ca960dac7d60055ef63aa20606237747065678ea944),
refund [0xa3c2…0a7](https://testnet.bscscan.com/tx/0xa3c2a55eb98855296d6a9da0f0b8dcb27070d37821294dd330137d0d420730a7).
Observer public decrypt refused; wrong-counterparty match reverted.
Dispute/arbiter run live on the v9 pool (30 Dec 2026): dispute freeze
[0xf2a7…696](https://testnet.bscscan.com/tx/0xf2a76021e8fc85da013a27df40ebf3683b8373ea99aeefc402a802c7c68ca696),
arbiter release ruling
[0x6a89…5ab](https://testnet.bscscan.com/tx/0x6a8982595d25d2db37358902034fbc15557d9acc4b5cba72807ea3ae635de5ab),
arbiter refund ruling
[0xbc44…50b](https://testnet.bscscan.com/tx/0xbc440c11651c44a332870928ef69b83e32ca567a8fea63c1610afa600963150b);
stranger dispute/arbitrate and refund-while-disputed reverted.
Mainnet-ready in design, waiting on Zama
BSC mainnet (planned Q1 2027); no off-ramp partner signed yet.

## How it works

```
maker A ── encrypt(side, price, size) ──▶ submitQuote(…, counterparty) ──┐
                                                                          ├─ matchQuotes (FHE on ciphertext)
maker B ── encrypt(side, price, size) ──▶ submitQuote(…, counterparty) ──┘
                                                                          │
                   both makers call reveal()                              │
                   (2nd consent opens the pair)                           ▼
                   fill price / size / verdict ──▶ "FILLED @ 1,612.40"
                   granted to makers A+B only
```

- **Quote**: `submitQuote` takes one Zama SDK input proof covering all three
  encrypted inputs. The proof binds the values to (pool, sender) — a
  front-runner cannot swap in different terms. Since v8 a quote may also
  **name one counterparty** (`submitQuote(…, expiry, counterparty)`; zero
  address = open to anyone). Only that wallet may pair with the quote —
  matching any other maker reverts `CounterpartyNotAllowed`, in
  `matchQuotes` and in `batchCross` (blocked pairs are skipped; a batch
  with no eligible pair reverts). The name is public by design: it is the
  RFQ recipient. The 5-argument v5 overload still works and stays open.
- **Match**: `matchQuotes` is permissionless. Sides must differ (encrypted
  XOR), buyer price ≥ seller price (encrypted compare), fill = midpoint,
  size = min, zeroed when quotes don't cross. Nothing decrypts here,
  nothing burns — matching never touches a quote's public state. A match
  never bypasses a named target: a targeted quote only ever pairs with the
  wallet it names.
- **Open + reveal**: each maker calls `reveal(matchId)` to consent. The
  first call only records intent; the second grants the pair the verdict
  and fill — `FHE.allow` in `reveal()` for exactly the two makers, never
  `makePubliclyDecryptable` on fill data. A forced match by a stranger
  learns nothing (see [THREAT-MODEL §5.3](docs/THREAT-MODEL.md)). Consent
  expires with the quote: since v7 `reveal()` reverts `Inactive` if either
  quote was cancelled and `Expired` after either quote's expiry, so a
  first opener cannot wait days for the second consent. Third-party
  decrypt is tested (and denied).
- **Settle**: the seller approves the pool as token operator once
  (`setOperator`, gated client-side on `isOperator`), then
  `lockSettlement{value: LOCK_BOND}` **pulls the fill into the escrow in
  the same transaction** (`confidentialTransferFrom` — no separate
  transfer step to front-run, no plaintext amount anywhere). The pull's
  returned handle is the per-match escrow receipt; the fill moves again
  only on release (both `confirmSettlement` attestations), a timeout
  refund, or an arbiter ruling. Proven end-to-end on the live stack
  (`test_escrowLockAndReleaseOnLiveStack`: buyer=6, seller=94). Each
  match has its own escrow (v7: no global serial slot), so a lock,
  dispute or frozen timeout on one match cannot block another. The demo
  shield step wraps a fixed 1,000 USDC constant (never the fill size),
  and **both sides become public at settlement**: on lock the locker
  address is public and in this demo only the seller locks, so the locker
  is the seller and the other party is the buyer (addresses were already
  public by nature of the chain; price, size and fill stay sealed). The
  demo's **CHECK RECEIPT** button decrypts the escrow receipt to compare
  what actually moved against the fill — and until that receipt covers
  the fill, **CONFIRM NGN PAID stays disabled** (hard UI gate plus a
  defensive guard in the confirm handler). The quote form shows the
  1,000 USDC demo shield limit and warns in red above it, because a
  larger fill can only pull a short receipt in the demo.
- **Delegate**: an agent can relay a quote the maker signed — see
  [Agent delegation](#agent-delegation-signed-mandate) below.

## Agent delegation (signed mandate)

A trader can hand an agent — a bot, an assistant, an automation — the right
to *relay* a sealed quote, without ever handing it the right to invent one.
Live in the demo as **step 5 (AGENT RELAY)**: sign the mandate, switch
wallets, relay.

**How it works.** Before the agent acts, the maker's wallet encrypts the
terms and signs an EIP-712 message over the *exact* values:
`QuoteMandate(maker, counterparty, side, price, size, expiry)` under domain
`(name "Zaku", version "1", chainId, this pool)`. `submitQuoteFor` only
accepts a quote whose bytes recover to `maker` under that signature — flip
one byte of any handle, one second of expiry, the named counterparty, or
the maker address, and it reverts `InvalidSignature`. The mandate also
cannot name the maker as its own counterparty (`InvalidCounterparty`).
No signature → no quote through this path.

**Why the maker encrypts bound to the agent.** The Zama input proof
verifies against `msg.sender`, so the maker's wallet encrypts with the
agent's address as the bound user: only that agent can relay that proof,
and only with the maker's signature over it.

**Properties.**

- Replay guard: one mandate digest creates exactly one quote
  (`MandateAlreadyUsed`).
- Submit-only: the agent can never cancel — `cancelQuote` still requires
  `msg.sender == maker` (tested).
- The quote stays the maker's: it matches normally, and once both makers
  open the match the fill decrypts to the maker, not the agent.

**Honest limits.**

- The signature binds the **ciphertexts**, not plaintext numbers — the
  contract cannot read plaintexts. The maker must sign handles produced by
  their own wallet's encryption; signing handles someone else encrypted
  would authorize terms they never saw.
- Delegation is public: `QuoteSubmittedFor(quoteId, maker, agent, expiry, counterparty)`
  names both parties — addresses, never terms.

**Evidence.** `test/ZakuMandate.t.sol` — 11 tests: valid relay, normal
match with the fill staying with the pair, tampered expiry, tampered
handle, wrong signer, garbage signature, replay, agent-cannot-cancel, and
the v8 counterparty bindings (mandate cannot be redirected to another
target, cannot name the maker, and a targeted relayed quote only matches
the named maker). Full analysis in [docs/THREAT-MODEL.md §7](docs/THREAT-MODEL.md).

**Demo status:** shipped — step 5 (AGENT RELAY) in the web demo: the
maker signs the mandate in-wallet, the agent wallet relays it via
`submitQuoteFor` (one wallet can do both via "USE MY ADDRESS").

## Repository layout

| Path | What |
|---|---|
| `src/ZakuPool.sol` | the pool: sealed quotes, ciphertext matching, selective fill reveal, settlement escrow |
| `test/ZakuPool.t.sol` | 28 local tests (zero network) |
| `test/ZakuBatch.t.sol` | 15 local tests over `batchCross` (pair loop, remaining tracking, `MAX_BATCH`, validation, consent per match) |
| `test/ZakuEscrow.t.sol` | 13 local tests over the escrow state machine (release / refund / dispute / arbiter / void / parallel escrows) |
| `test/ZakuTargeted.t.sol` | 13 local tests over v8 targeted RFQ (named counterparty allowed / blocked on both match paths, batch skip rules) |
| `test/ZakuMandate.t.sol` | 11 local tests over the signed mandate path (incl. the counterparty binding) |
| `test/ZakuAuditExploits.t.sol` | 5 regression tests — every 2026-12-22 audit finding reproduced against the old code, now asserting the v6 fix |
| `test/mocks/ConfidentialTokenMock.sol` | ERC-7984 mirror for the local escrow tests (saturating `_update`, operator model; balances stay ciphertext) |
| `test/ZakuPoolFork.t.sol` | full-flow E2E against the **live BSC testnet FHEVM stack** (fork) |
| `test/SettleFork.t.sol` | pull-based escrow lock, release, arbiter ruling and the live-wrapper audit regression (fork) |
| `script/Deploy.s.sol` | deploy script (reads `ZAKU_PK` from `.env`, optional `ZAKU_ARBITER` / `ZAKU_TOKEN` / `ZAKU_SETTLE_WINDOW`) |
| `demo/` | Vite + TypeScript web demo (browser-side encryption, wallet reveal, escrow tape, observer view) |
| `docs/THREAT-MODEL.md` | confidentiality design, decrypt matrix, **MEV & front-running section** |
| `docs/PROOF.md` | one-page proof index: addresses, txs, adversarial tests, gas, limits |
| `docs/JUDGING.md` | hackathon rubric → evidence map |
| `PLAN.md` | build plan and session log |

## Requirements

- [Foundry](https://book.getfoundry.sh/) (tested with 1.9.0), solc 0.8.24
- Node 20+ (demo app)
- Dependencies are vendored in `lib/` (forge-std v1.11.0, encrypted-types
  v0.4.0, fhevm-forge v0.14.1, `@fhevm/solidity` 0.14.9 via soldeer)

## Test

```shell
forge test
```

- Local suites run with **zero network** (85 tests across 6 suites).
- `ZakuBatch` covers `batchCross` (15 tests): pair loop, running
  remaining (no over-fill), `MAX_BATCH` cap sized against the local HCU
  cap, all-or-nothing validation, consent-gating per resulting match.
- `ZakuTargeted` covers v8 targeted RFQ (13 tests): open quotes still
  match anyone; the 5-arg overload stays open; a named quote matches only
  its named maker and reverts `CounterpartyNotAllowed` for a stranger in
  either argument order; one-sided and mutual targets; open × targeted;
  naming yourself reverts `InvalidCounterparty`; `batchCross` skips
  blocked pairs, reverts `CounterpartyNotAllowed` when every cross-maker
  pair was blocked, and still reverts `SelfMatch` for one maker.
- `ZakuEscrow` covers the v6 settlement escrow end to end (13 tests):
  the atomic pull and its readable receipt, both-attestation release,
  the refund window and its two claim guards, dispute freezing the
  timeout, arbiter release/refund/void, and v7 parallel escrows (a
  dispute on one match leaves other matches able to lock and settle).
- `ZakuPool` covers consent-gated reveal including v7 quote cancellation
  and expiry (`reveal` reverts `Inactive` / `Expired`).
- `ZakuMandate` covers the signed-mandate agent path (11 tests),
  including the v8 counterparty binding.
- `ZakuAuditExploits` (5 tests) replays every finding of the
  2026-12-22 external audit as a regression: fake-lock theft, tokenless
  lock freeze/mint, midpoint overflow, and the cross-match over-fill —
  each first reproduced against the pre-fix code, now asserted closed.
- `ZakuPoolForkTest`, `ForkTest` and `SettleForkTest` fork the live
  BSC testnet stack (7 tests) — expect ~90–150 s per fork test. They prove the real
  input verifier, real ACL and the real `cUSDCMock` wrapper accept our
  flow (including the atomic pull, the receipt spend, and the live
  wrapper's saturating shortfall behavior — observed, not assumed).

## Deploy (BSC testnet)

1. Get tBNB for the deployer: https://www.bnbchain.org/en/testnet-faucet (manual captcha)
2. Put the deployer key in `.env` as `ZAKU_PK=0x…` (gitignored)
3. Run:

```shell
forge script script/Deploy.s.sol --rpc-url bnb_smart_chain_testnet --broadcast
```

The constructor takes three arguments, all optional env overrides
(defaults in `script/Deploy.s.sol`):

| Arg | Env | Default |
|---|---|---|
| `arbiter_` | `ZAKU_ARBITER` | the deployer (demo wallet) |
| `token_` | `ZAKU_TOKEN` | Zama `cUSDCMock` wrapper on BSC testnet |
| `settleWindow_` | `ZAKU_SETTLE_WINDOW` | `60` seconds |

The **60s window is a demo value** so the refund path is watchable live;
a production deployment would use 48–72h. `ZamaBscConfig` still resolves
the FHEVM stack from `block.chainid` in the base constructor.

**Deployed 2026-12-30 (v9 — same contract code as v8, fresh arbiter):**
`ZakuPool` = `0xe73e7a5e3cf3fedf55cb52454889b63bcfe43bd2` (BSC testnet, chain 97; deploy tx
`0xf30b7228af6162aceb5b74e6ed3471cf9ccb13e0fa4cb5b7b8099caf30ad0cdc`, block 151407727, gas 3,519,232 at
0.1 gwei; arbiter `0x9FC8dAFF60ca09BEe8d4aEeA8F3fc84c9E8c3167`). The v8 arbiter key was
not available to the operator, so the pool was redeployed unchanged with a
fresh arbiter rather than leaving dispute resolution unreachable; runtime
bytecode differs from v8 only in the immutable arbiter/domain-separator
slots. Full live E2E on v9 (30 Dec 2026): happy-path seal → match →
reveal (fill 1.00 @ ₦1,600) → lock → receipt check → both confirm →
release, observer public decrypt refused, and both dispute rulings
(release and refund) with bonds returned. Supersedes the v8 pool below,
which stays on-chain.

**Deployed 2026-12-27 (v8, second review fixes — targeted RFQ, receipt-gated
confirm, 1,000 USDC limit on the form):**
`ZakuPool` = `0x0e299430799aAD8B39595B20040aD7841b99310a` (BSC testnet,
chain 97; deploy tx `0xad92565b1cef7dd182b3dc59853baa0e6187011476b6d03f4b555c4c57b40f25`,
block 150960024, gas 3,519,232 at 0.1 gwei; arbiter = deployer
`0x15Ab16387D598711712C9e1aFe299965DbA3F709`). Supersedes the first v8
deploy (`0xA12C…c46e`, tx `0x28eb90…57e8ea`, block 150811407), replaced the
same day after the local E2E harness keys were found served by old Vercel
deployments: the exposed keys (wallet A was that pool's deployer/arbiter)
are retired, the 7 leaking deployments were removed, and the harness now
lives outside the build tree (`demo/e2e-local/`, served only on
`127.0.0.1:5180`; see JUDGING). What v8 adds: a quote may name
**one counterparty** (`counterparty` on the quote, public by design;
`quoteCounterparty(quoteId)` getter; `submitQuote` 6-arg with the 5-arg
overload kept open; `submitQuoteFor` 8-arg with `counterparty` bound into
`QuoteMandate`); `matchQuotes` rejects a target mismatch with
`CounterpartyNotAllowed`; `batchCross` skips blocked pairs (reverts
`CounterpartyNotAllowed` when cross-maker pairs existed but all were
blocked); naming yourself reverts `InvalidCounterparty`. Demo-side fixes
shipped with it: the quote form shows the 1,000 USDC demo shield limit and
warns in red above it; **CONFIRM NGN PAID is disabled until CHECK RECEIPT
shows the receipt covers the fill** (plus a defensive handler guard); the
wording states plainly that both sides become public at settlement; the
table gains a TARGET column; the observer shows each quote's target; an
explicit post-tx refresh is queued behind any in-flight 6s poll, so a
freshly sealed quote's side is always recorded locally. The deploy log
label is v8.

**v7 (superseded, 2026-12-25 — parallel escrows + consent expiry/cancel
guard):** `ZakuPool` = `0x7516323744e2E542603b1d616750E1c9709deF33` — each
match held its own escrow and `reveal()` refused cancelled/expired quotes.
Deploy gas 3,295,980 at 0.1 gwei.

**v6 (superseded, 2026-12-22 — atomic pull-lock):**
`ZakuPool` = `0x1a2810ee64ae4d07399dF53F5692E5124eDaFD04` — `lockSettlement`
pulled the fill atomically via `confidentialTransferFrom` with the bond
and stored the pull's returned handle as the per-match escrow receipt;
`MAX_PRICE` clamp at submit and cross-match fill cap at open. Deploy gas
3,284,717.

v5 `0x47C5fA48c09d1Ec438C7F55DDA5BC3369C78aAc5` (settlement escrow +
arbiter), v4 `0xf8195d93567718F182A46BB207ae045Bc4c93B1d` (settlement attestation
+ 15s match rate limit), v3 `0x0bFf9A0B185a96B0d73cF6e5cd6f28997A52f195`
(batch crossing), v2 `0xBa01364AF1547e82c9e5db6AE12ea087ebaC6D36` and v1
`0xd8C66bb145E86CdEa9bEEeC228740f229396e97e` remain on-chain,
superseded. Broadcast note: EIP-1559 txs sat unmined in the
public mempool; `--legacy --gas-price 3000000000` includes immediately
(v8: 3,519,232 gas at 0.1 gwei effective; v7: 3,295,980 gas at 0.1 gwei;
v6: 3,284,717 gas at 0.1 gwei;
v5: 3,186,176 gas at 0.05 gwei effective; v4: 2,370,274 gas at 0.1 gwei;
v3: 2,135,181 gas).

## Demo

**Live:** https://zaku-bnb.vercel.app — deployed pool, zero setup.
Two wallets make the full flow (and the agent relay) possible; one wallet
works too ("USE MY ADDRESS" in step 5).

Run locally:

```shell
cd demo
npm install
cp .env.example .env    # set VITE_ZAKU_ADDRESS to the deployed pool
npm run dev             # http://localhost:5173
```

Flow: connect wallet (chain 97 auto-switch) → **seal a quote** (FHE WASM
encryption happens in your browser; optionally **name one counterparty** —
public by design, blank keeps it open — and the form shows the 1,000 USDC
demo shield limit, warning in red above it) → **match on ciphertext** → **open the
match** (both makers consent; nothing decrypts until the second one) →
**reveal** your fill (wallet signs an EIP-712 decryption permit on first use) →
**settle** (seller: shield a fixed 1,000 USDC constant into an encrypted
balance, approve the pool once as operator, `lockSettlement` pulls the
encrypted fill — the fill amount never appears in calldata; both makers can
**CHECK RECEIPT** to see what actually moved and compare it with the fill;
**CONFIRM NGN PAID stays disabled until that receipt covers the fill**;
then release on mutual attestation, timeout refund, or dispute → arbiter
ruling) → **observer view** shows exactly what everyone else sees:
addresses, timing, handles, each quote's named target, and on lock the escrow
row (locker address, state, receipt handle). **Both sides become public at
settlement**: in this demo only the seller locks, so the locker is the
seller and the other party is the buyer — addresses were already public;
price, size and fill stay sealed. The observer `ATTEMPT PUBLIC DECRYPT`
button is *supposed* to fail.
Optional **step 5 — agent relay**: the maker signs an EIP-712 mandate over
the sealed handles + named counterparty, then a second wallet relays it
on-chain as `submitQuoteFor` (the demo's "USE MY ADDRESS" lets one wallet do
both).

## Market & validation

- Nigeria is Africa's largest crypto market: **$92.1B** received in 12
  months and **6th worldwide** on the Chainalysis 2025 adoption index —
  about 3× the next African country
  ([Chainalysis, Oct 2025](https://chainalysis.com/blog/subsaharan-africa-crypto-adoption-2025)).
- P2P is the main rail: the naira↔USDT trade has run buyer-to-seller for
  years — Nigeria is one of the world's largest P2P markets
  ([Chainalysis on Africa's grassroots adoption](https://chainalysis.com/blog/africas-grassroots-cryptocurrency-adoption)).
- The hostility is documented, not asserted: a survey of Nigerian P2P
  traders found **60%+ did not receive the full amount** from buyers and
  **45%+ were sent fake payment screenshots**; a 100-trade field test
  found suspicious behaviour in **about 1 in 6 trades**
  ([BusinessDay](https://businessday.ng/bd-weekender/article/the-common-problems-with-p2p-inside-breets-new-report-on-nigerias-crypto-cashout-reality),
  [Techpoint Africa](https://techpoint.africa/insight/breet-state-of-p2p-in-nigeria)).
- **First-hand:** Zaku came out of the founder's own P2P trading — the
  leak it closes (public price and size getting targeted) was lived on
  the other side of the book, not read in a report.

**Validation status (honest):** problem ✅ (citations + first-hand
experience) · solution ✅ (92 tests: 85 local + 7 fork, two-wallet E2E,
live testnet demo) · desk demand ⏳ **not yet measured** — no desks were
interviewed or surveyed; we make no demand claim. The fraud figures
(fake screenshots, short payments) document the harm in P2P trade
generally; they do not by themselves prove that visible quotes cause it —
that link is the founder's first-hand trading experience and the stated
design rationale, not a measured causal result.

## Scope (honest)

- **Bilateral fills, optionally batched** — `batchCross` runs every
  cross-maker pair among up to 6 sealed quotes in ONE transaction
  (running remaining in memory: 100 fills 60 + 40, never 80 + 80), but
  there is still **no order book and no matching engine**: each pair
  prices its own midpoint, and uniform clearing would need encrypted
  sorting. Anyone can poke `matchQuotes`/`batchCross` — a forced match
  learns nothing and burns nothing — and only each pair ever learns its
  result, once both makers open it.
- The NGN leg is an **encrypted quoted rate** (integer, 1e6 precision) —
  naira has no onchain testnet asset, and a P2P desk negotiates rates.
- Settlement moves **`cUSDCMock`** (Zama's confidential USDC on testnet) —
  the naira/USDT rate is the quoted term; the stablecoin leg uses the
  confidential token that actually exists on testnet.
- Public by design: participant addresses, quote/match existence and timing,
  cancellation, gas, the **named counterparty** on a targeted quote (the RFQ
  recipient), and **both sides at settlement** — on lock the locker address
  is public and in the demo only the seller locks, so the locker is the
  seller and the other party is the buyer (price, size and fill stay sealed
  throughout). See [docs/THREAT-MODEL.md](docs/THREAT-MODEL.md) for the full
  leak inventory including MEV limits.
- The arbiter is a **single known operator** (the deployer) — fine for
  testnet, not for mainnet: the post-hackathon step is a multi-sig or
  arbiter committee before any real value touches the pool (roadmap 3).

## Roadmap (after the hackathon)

Honest order of what comes next — items 1–2 shipped (what shipped is
marked; what remains is stated):

1. **Gate token release on the settlement attestation** — SHIPPED in v5,
   hardened to **v6/v7/v8**: the confidential fill is held by the pool
   (`lockSettlement` **pulls** it in the same transaction as the
   `0.0005 tBNB` bond, storing the pull's returned handle as the
   per-match receipt) and moves again only on `releaseSettlement` (both
   `confirmSettlement` attestations — spending the receipt), a timeout
   `refundSettlement`, or a binary arbiter ruling (`arbitrate`);
   `disputeSettlement` freezes the timeout for that match only. Since v7
   each match has its own escrow (a dispute on one cannot freeze another),
   and `reveal()` refuses cancelled/expired quotes. Since v8 a quote can
   name its one allowed counterparty (closing blind-probe consent for named
   quotes) and the demo's CONFIRM NGN PAID stays disabled until the receipt
   covers the fill. The demo shield is a fixed 1,000 USDC constant shown on
   the quote form (with a red warning above it), and the buyer checks the
   receipt against the fill before paying. What is honestly NOT solved: the wrapper saturates
   instead of reverting on a short balance (observed live — a zero-receipt
   lock resolves through the normal window without the arbiter), a demo
   fill above the 1,000 USDC shield comes up short (the receipt check
   surfaces it so the buyer disputes instead of paying), the NGN leg is
   attested not verified, and the arbiter is a trusted role (voiding a
   non-zero receipt would strand it) — [THREAT-MODEL §6](docs/THREAT-MODEL.md).
2. **Stake-based matching economics** — v4 shipped a rate limit (one
   match attempt per address per 15s on both match paths,
   THREAT-MODEL §5.2e); what remains is making spam *expensive*
   (stake/slash) if the cooldown proves too soft.
3. **Audit + mainnet numbers** before any real value touches the pool.
4. **RFQ desk UX + agent SDK** — and only then any price-priority
   matching; RFQ may be the whole product.

## Naming

"Zaku" is close to sponsor "Zama" — this project is written as
**"Zaku — built on Zama Protocol"** everywhere. Independent hackathon
submission; not an official Zama product.
