# ZAKU — private RFQ for naira/USDT P2P desks

**Zaku — built on Zama Protocol** · BNB Smart Chain **testnet** (chainId 97)
· Zama track, BNB Privacy Hackathon

| | |
|---|---|
| **Live demo** | https://zaku-bnb.vercel.app |
| **Pitch video (1:20)** | https://youtu.be/oHoDFjtbKcY |
| **Proof index (1 page)** | [docs/PROOF.md](docs/PROOF.md) |
| **Gap corrections** | [docs/GAP-CORRECTIONS.md](docs/GAP-CORRECTIONS.md) |
| **Security review** | [docs/SECURITY-REVIEW.md](docs/SECURITY-REVIEW.md) (not a formal audit) |
| **Demand validation** | [docs/DEMAND-VALIDATION.md](docs/DEMAND-VALIDATION.md) |
| **Pool (v10, current)** | `0xa34be7e7b6f5c52346887f2fa5cbb9f996f23849` |
| **Resolver** | Safe 2-of-3 `0x2ad5694482031ed4f291045a058cece439f1e69c` |
| **CI** | [![CI](https://github.com/RaphaelC4/zaku/actions/workflows/test.yml/badge.svg)](https://github.com/RaphaelC4/zaku/actions/workflows/test.yml) |

## TL;DR

Sealed quotes in. One number out. Nobody sees your book.

- Nigerian P2P traders quote on **public order books**.
  Visible size gets hunted: scammers target it, rivals undercut it.
- Zaku is a **private RFQ pool** (RFQ = "what's your rate?").
- Side, price and size are **FHE-encrypted in the browser**.
- Matching runs **on ciphertext**. Nothing opens to match.
- Only the verdict, fill price and fill size ever decrypt —
  **after both sides consent, to those two only**.
- Settlement sits in **escrow** until both sides confirm.

**Claim boundary:** Zaku reduces quote leakage and adds enforceable
settlement mechanics. It does not eliminate fraud.
The NGN leg happens in a bank app and is attested on-chain,
never verified by the contract.

## Strongest points

| # | Point | Why it matters |
|---|---|---|
| 1 | **Negotiation itself is sealed** | Not just the payment amount — side, price, size |
| 2 | **Consent-gated reveal** | Fill opens only when both makers agree |
| 3 | **Strangers refused, live** | Public decrypt attempt fails on-chain |
| 4 | **Escrow with exits** | Release, timeout refund, dispute, arbiter ruling — all run live on v10, Safe-ruled |
| 5 | **Targeted RFQ** | Name one counterparty; nobody else can pair |
| 6 | **Agent relay, no invention** | Signed mandate relays terms, cannot change them |
| 7 | **Layman UX** | Amina/Bola story, few words, mobile-first |
| 8 | **Honest limits** | Testnet, Safe owners not yet independent, demand unmeasured — stated, not hidden |

## Screenshots (live demo, 2026-12-30, no wallet connected)

**1 · Home — sealed terms in plain words.**
Amina sells, Bola buys; rate and amount stay scrambled.
Strongest point: confidentiality a layman gets in 5 seconds.

![Home desktop](docs/screenshots/home-desktop.svg)

**2 · Privacy — the pain, then the fix.**
Public P2P: Amina posts ₦1,540, a rival undercuts at ₦1,525.
With Zaku her rate and amount never show.
Strongest point: real Nigerian undercutting problem, made visual.

![Privacy undercutting](docs/screenshots/privacy-desktop.svg)

**3 · Privacy — strangers see nothing.**
Judges can try public decrypt themselves, like an attacker.
The contract must refuse. Strongest point: proof, not promises.

![Stranger test](docs/screenshots/stranger-desktop.svg)

**4 · Trade room — the real desk, production pool.**
Seal offer → match privately → escrow. Status strip shows the
live production pool on BSC 97 (screenshot: v9 status strip; v10 Safe resolver now live). Strongest point: working product,
not a mockup. (Resolver/window/bond read from chain;
values verified in [docs/PROOF.md](docs/PROOF.md).)

![Trade room desktop](docs/screenshots/trade-desktop.svg)

**5 · Proof — simple words, check everything.**
Six plain claims beside the tech terms, honest limits below.
Strongest point: judge-readable transparency.

![Proof desktop](docs/screenshots/proof-desktop.svg)

**6 · Mobile — built for the phone first.**
Bottom tabs, few words, same sealed story.

![Home mobile](docs/screenshots/home-mobile.svg)
![Trade room mobile](docs/screenshots/trade-mobile.svg)

## Judge path (5 minutes)

**One line:** trade USDT without showing your price or amount —
sealed offers, private matching, escrow settlement.
Built for Nigerian P2P, ready to travel. Testnet only, no real funds.

1. **Home** — watch Amina/Bola seal → match → escrow → release.
2. **Privacy** — undercutting story, then try to open a sealed
   trade like a stranger. The contract refuses.
3. **Trade room** (two wallets) — A seals BUY 6 @1610 naming B,
   B seals SELL 6 @1590, match, both open (fill 6 @ ₦1,600),
   B locks escrow, both check receipt, both confirm, release.
4. **Proof** — plain claims beside tech terms, honest limits.
5. **Repo proof index** — [docs/PROOF.md](docs/PROOF.md):
   addresses, live txs, adversarial tests, decrypt table,
   escrow exits, gas, security review, Nigerian use case.

### Live proof (BSC testnet)

| Proof | Tx |
|---|---|
| Match | [0x4f93…78a](https://testnet.bscscan.com/tx/0x4f93be30e9bd182bbd95dfe3c6930c014c3c0b1d158c4304cead92081e87778a) |
| Escrow lock | [0x32da…42](https://testnet.bscscan.com/tx/0x32daee91bbc247a27ba268c3cc70650e95ecbd27ec18e52081977ac8f03dfb42) |
| Release | [0xe8c0…47c](https://testnet.bscscan.com/tx/0xe8c0302d6f356094b683a8bad4818232341ab340184f014d1d46dc2ea428947c) |
| Batch cross | [0x455f…d93](https://testnet.bscscan.com/tx/0x455fe25151f10517823c5c3a74f4ae117c7dba7448e9c0c4ecf5dd1f9b7fed93) |
| Agent relay | [0x078d…944](https://testnet.bscscan.com/tx/0x078de12b1e921358e81b8ca960dac7d60055ef63aa20606237747065678ea944) |
| Timeout refund | [0xa3c2…0a7](https://testnet.bscscan.com/tx/0xa3c2a55eb98855296d6a9da0f0b8dcb27070d37821294dd330137d0d420730a7) |
| Dispute freeze (v9) | [0xf2a7…696](https://testnet.bscscan.com/tx/0xf2a76021e8fc85da013a27df40ebf3683b8373ea99aeefc402a802c7c68ca696) |
| Arbiter release (v9) | [0x6a89…5ab](https://testnet.bscscan.com/tx/0x6a8982595d25d2db37358902034fbc15557d9acc4b5cba72807ea3ae635de5ab) |
| Arbiter refund (v9) | [0xbc44…50b](https://testnet.bscscan.com/tx/0xbc440c11651c44a332870928ef69b83e32ca567a8fea63c1610afa600963150b) |

Also live: observer public decrypt **refused**;
wrong-counterparty match **reverted**;
stranger dispute/arbitrate and refund-while-disputed **reverted**.

Mainnet-ready in design, waiting on Zama BSC mainnet
(planned Q1 2027). No off-ramp partner signed yet.

## How it works

```
maker A ─ encrypt(side, price, size) ─▶ submitQuote(…, counterparty) ─┐
                                                                       ├─ matchQuotes (FHE on ciphertext)
maker B ─ encrypt(side, price, size) ─▶ submitQuote(…, counterparty) ─┘
                                                                       │
                both makers call reveal()                              ▼
                (2nd consent opens the pair)      fill price / size / verdict
                                                  granted to A + B only
```

| Step | What happens | Guard |
|---|---|---|
| **Quote** | One Zama input proof covers side+price+size. Optional: name one counterparty (public by design — the RFQ recipient) | Proof binds values to (pool, sender); front-runner cannot swap terms. Other makers revert `CounterpartyNotAllowed` |
| **Match** | Permissionless. Sides differ (encrypted XOR), buyer ≥ seller (encrypted compare), fill = midpoint, size = min | Nothing decrypts, nothing burns. Targeted quote only pairs with its named wallet |
| **Open** | Each maker calls `reveal(matchId)`. 1st records intent, 2nd grants verdict+fill to the two makers | Never `makePubliclyDecryptable` on fill. Cancelled/expired quote reverts. Stranger forced match learns nothing |
| **Settle** | Seller approves pool as operator once, then `lockSettlement` **pulls the fill into escrow in the same tx** with the bond | No separate transfer to front-run. Receipt handle = per-match escrow. Fill moves only on both-confirm release, timeout refund, or arbiter ruling |
| **Delegate** | Agent relays a maker-signed sealed quote | See below — relay only, never invent |

Settlement notes, plainly:

- Each match has its own escrow. One dispute cannot block another.
- Demo shield wraps a fixed **100,000 USDC** constant, never the fill.
  The form warns in red above that limit.
- **CHECK RECEIPT** decrypts what actually moved vs the fill.
  **CONFIRM NGN PAID stays disabled** until the receipt covers it.
- **Both sides become public at settlement** (locker = seller in
  demo, other party = buyer). Price, size, fill stay sealed.

## Agent delegation (signed mandate)

Hand an agent the right to *relay* a sealed quote —
never the right to invent one. Demo step 5 (AGENT RELAY).

- Maker encrypts terms, signs EIP-712
  `QuoteMandate(maker, counterparty, side, price, size, expiry)`
  under domain `("Zaku", "1", chainId, pool)`.
- `submitQuoteFor` accepts only bytes recovering to `maker`.
  Flip one byte → `InvalidSignature`.
- Input proof binds to `msg.sender`, so the maker encrypts
  bound to the agent: only that agent can relay that proof.

| Property | Rule |
|---|---|
| Replay | One mandate digest = exactly one quote (`MandateAlreadyUsed`) |
| Cancel | Agent can never cancel; `msg.sender == maker` required |
| Ownership | Quote stays the maker's; fill decrypts to the pair, not the agent |
| Limit | Signature binds **ciphertexts**, not plaintext. Sign only handles your own wallet encrypted |
| Privacy | Delegation is public: maker + agent addresses, never terms |

Evidence: `test/ZakuMandate.t.sol` — 11 tests
(relay, tamper, wrong signer, replay, agent-cannot-cancel,
counterparty binding). Analysis: [THREAT-MODEL §7](docs/THREAT-MODEL.md).

## Repository layout

| Path | What |
|---|---|
| `src/ZakuPool.sol` | Pool: sealed quotes, ciphertext matching, selective reveal, escrow |
| `test/ZakuPool.t.sol` | 28 local tests |
| `test/ZakuBatch.t.sol` | 15 tests: `batchCross` |
| `test/ZakuEscrow.t.sol` | 13 tests: escrow state machine |
| `test/ZakuTargeted.t.sol` | 13 tests: targeted RFQ |
| `test/ZakuMandate.t.sol` | 11 tests: signed mandate |
| `test/ZakuAuditExploits.t.sol` | 5 regressions: 2026-12-22 audit findings |
| `test/mocks/ConfidentialTokenMock.sol` | ERC-7984 mirror for local tests |
| `test/ZakuPoolFork.t.sol` | E2E on live BSC testnet FHEVM stack (fork) |
| `test/SettleFork.t.sol` | Pull-lock, release, arbiter on live stack (fork) |
| `script/Deploy.s.sol` | Deploy (`ZAKU_PK`, optional arbiter/token/window) |
| `demo/` | Vite + TypeScript demo: browser encryption, reveal, escrow, observer |
| `docs/PROOF.md` | One-page proof index for judges |
| `docs/screenshots/` | Labeled live-demo screenshots |
| `docs/THREAT-MODEL.md` | Confidentiality design, decrypt matrix, MEV |
| `docs/JUDGING.md` | Rubric → evidence map |
| `PLAN.md` | Build plan and session log |

## Requirements

- [Foundry](https://book.getfoundry.sh/) (tested 1.9.0), solc 0.8.24
- Node 20+ (demo)
- Dependencies vendored in `lib/` (forge-std v1.11.0,
  encrypted-types v0.4.0, fhevm-forge v0.14.1,
  `@fhevm/solidity` 0.14.9 via soldeer)

## Test

```shell
forge test
```

**92 tests: 85 local (zero network) + 7 fork (live stack).**

| Suite | Covers |
|---|---|
| `ZakuBatch` (15) | Pair loop, running remaining (no over-fill), `MAX_BATCH`, all-or-nothing validation, per-match consent |
| `ZakuTargeted` (13) | Named counterparty only; stranger reverts both orders; batch skips blocked pairs; self-naming reverts |
| `ZakuEscrow` (13) | Atomic pull + receipt, both-attestation release, refund guards, dispute freeze, arbiter rulings, parallel escrows |
| `ZakuPool` (28) | Consent-gated reveal; cancel/expiry reverts |
| `ZakuMandate` (11) | Signed relay, tamper, replay, agent-cannot-cancel |
| `ZakuAuditExploits` (5) | Fake-lock theft, tokenless lock, midpoint overflow, cross-match over-fill — reproduced pre-fix, asserted closed |
| Fork (7) | Real input verifier, real ACL, real `cUSDCMock` wrapper. ~90–150 s each |

## Deploy (BSC testnet)

1. tBNB faucet: https://www.bnbchain.org/en/testnet-faucet
2. Deployer key in `.env` as `ZAKU_PK=0x…` (gitignored)
3. Run:

```shell
forge script script/Deploy.s.sol --rpc-url bnb_smart_chain_testnet --broadcast
```

| Constructor arg | Env | Default |
|---|---|---|
| `arbiter_` | `ZAKU_ARBITER` | deployer |
| `token_` | `ZAKU_TOKEN` | Zama `cUSDCMock` (BSC testnet) |
| `settleWindow_` | `ZAKU_SETTLE_WINDOW` | `60` s demo value (production 48–72h) |

### Current deployment — v10 (2026-12-30)

| | |
|---|---|
| `ZakuPool` v10 | `0xa34be7e7b6f5c52346887f2fa5cbb9f996f23849` |
| Arbiter / resolver | **Safe 2-of-3** `0x2ad5694482031ed4f291045a058cece439f1e69c` |
| Deploy tx | `0x849db3e3219e1949c2af3102ef47382b4bb3676036a0f88d573182dabf382338` |
| Live proof | Happy release, batchCross (2 matches / 1 tx), dispute freeze, single-signer denial, Safe 2-of-3 release + refund — txs in [docs/PROOF.md](docs/PROOF.md) |
| Honest limit | Safe owners are generated testnet keys held by one operator today; mainnet requires three independent holders |

### Previous deployment — v9 (2026-12-30, superseded)

| Item | Value |
|---|---|
| `ZakuPool` | `0xe73e7a5e3cf3fedf55cb52454889b63bcfe43bd2` |
| Arbiter | `0x9FC8dAFF60ca09BEe8d4aEeA8F3fc84c9E8c3167` |
| Deploy tx | `0xf30b7228af6162aceb5b74e6ed3471cf9ccb13e0fa4cb5b7b8099caf30ad0cdc` |
| Block / gas | 151407727 · 3,519,232 @ 0.1 gwei |

Same contract code as v8, fresh arbiter: the v8 arbiter key was
not available to the operator, so the pool was redeployed rather
than leaving dispute resolution unreachable. Bytecode differs only
in immutable arbiter/domain slots.

Full v9 E2E (30 Dec 2026): seal → match → reveal (1.00 @ ₦1,600)
→ lock → receipt check → both confirm → release;
observer decrypt refused; both dispute rulings, bonds returned.

### Superseded pools (stay on-chain)

| Ver | Pool | Note |
|---|---|---|
| v8 | `0x0e299430799aAD8B39595B20040aD7841b99310a` | Targeted RFQ, receipt-gated confirm. Arbiter `0x15Ab16387D598711712C9e1aFe299965DbA3F709` |
| v7 | `0x7516323744e2E542603b1d616750E1c9709deF33` | Parallel escrows, consent expiry guard |
| v6 | `0x1a2810ee64ae4d07399dF53F5692E5124eDaFD04` | Atomic pull-lock, receipt handle |
| v5 | `0x47C5fA48c09d1Ec438C7F55DDA5BC3369C78aAc5` | Escrow + arbiter |
| v4 | `0xf8195d93567718F182A46BB207ae045Bc4c93B1d` | Attestation, match rate limit |
| v3 | `0x0bFf9A0B185a96B0d73cF6e5cd6f28997A52f195` | Batch crossing |
| v2 | `0xBa01364AF1547e82c9e5db6AE12ea087ebaC6D36` | — |
| v1 | `0xd8C66bb145E86CdEa9bEEeC228740f229396e97e` | — |

History note: an earlier v8 deploy was replaced after local E2E
harness keys were found served by old Vercel deployments.
Exposed keys retired, 7 deployments removed, harness moved
outside the build tree (`demo/e2e-local/`, localhost only).
Broadcast note: EIP-1559 txs sat unmined;
`--legacy --gas-price 3000000000` includes immediately.

## Demo

**Live:** https://zaku-bnb.vercel.app — zero setup.
Two wallets for the full flow; one wallet works too
("USE MY ADDRESS" in step 5).

Run locally:

```shell
cd demo
npm install
cp .env.example .env    # set VITE_ZAKU_ADDRESS to the deployed pool
npm run dev             # http://localhost:5173
```

Flow: connect (chain 97 auto-switch) → seal quote in browser →
match on ciphertext → both open → reveal fill →
shield + lock escrow → check receipt → confirm → release.
Observer view shows exactly what everyone else sees,
and its `ATTEMPT PUBLIC DECRYPT` button is *supposed* to fail.

## Market & validation

- Nigeria: **$92.1B** received in 12 months, **6th worldwide**
  (Chainalysis 2025), ~3× the next African country.
  [Source](https://chainalysis.com/blog/subsaharan-africa-crypto-adoption-2025)
- P2P is the main naira↔USDT rail; Nigeria is one of the
  world's largest P2P markets.
  [Source](https://chainalysis.com/blog/africas-grassroots-cryptocurrency-adoption)
- Documented hostility: **60%+** of surveyed Nigerian P2P traders
  did not receive the full amount; **45%+** got fake payment
  screenshots; ~**1 in 6** trades suspicious in a 100-trade test.
  [BusinessDay](https://businessday.ng/bd-weekender/article/the-common-problems-with-p2p-inside-breets-new-report-on-nigerias-crypto-cashout-reality) ·
  [Techpoint](https://techpoint.africa/insight/breet-state-of-p2p-in-nigeria)
- **First-hand:** Zaku came from the founder's own P2P trading.
  The leak it closes was lived, not read in a report.

**Validation status (honest):**

| Claim | Status |
|---|---|
| Problem | ✅ citations + first-hand experience |
| Solution | ✅ 92 tests, two-wallet E2E, live demo |
| Desk demand | ⏳ **not yet measured** — no interviews/survey, no demand claim |

Fraud figures document P2P harm generally; they do not prove
visible quotes cause it. That link is founder experience and
design rationale, not a measured causal result.

## Scope (honest)

- **Bilateral fills, optionally batched** (`batchCross`, ≤6 quotes,
  one tx, no over-fill). No order book, no matching engine:
  each pair prices its own midpoint.
- NGN leg is an **encrypted quoted rate** (1e6 precision).
  Naira has no on-chain testnet asset; desks negotiate rates.
- Settlement moves **`cUSDCMock`**, the confidential token that
  exists on testnet. Rate is the quoted term.
- **Public by design:** addresses, quote/match existence, timing,
  cancellation, gas, named counterparty, both sides at settlement.
  Full leak inventory: [docs/THREAT-MODEL.md](docs/THREAT-MODEL.md).
- Arbiter is a **single known operator** on testnet.
  Mainnet step: multisig/committee before real value.

## Roadmap (after the hackathon)

1. **Escrow-gated release** — SHIPPED v5→v8 (pull-lock, receipt,
   parallel escrows, targeted RFQ, receipt-gated confirm).
   Not solved: wrapper saturates on short balance (receipt check
   surfaces it; buyer disputes instead of paying), NGN leg
   attested not verified, arbiter trusted. [THREAT-MODEL §6](docs/THREAT-MODEL.md)
2. **Stake-based matching economics** — rate limit shipped (v4);
   stake/slash if cooldown proves too soft.
3. **Audit + mainnet numbers** before real value touches the pool.
4. **RFQ desk UX + agent SDK** — then, only then, price-priority
   matching. RFQ may be the whole product.

## Naming

"Zaku" is close to sponsor "Zama" — written as
**"Zaku — built on Zama Protocol"** everywhere.
Independent hackathon submission; not an official Zama product.
