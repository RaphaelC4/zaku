# Gap corrections — fix now vs mainnet-only

Honest split. Nothing below claims mainnet, a signed partner, measured
demand, or bank-verified naira before it exists.

| Gap | Fix now (before 15 Jan) | Mainnet-only |
|---|---|---|
| NGN leg not verified on-chain | Mutual attestation is on-chain (`confirmSettlement`, `SettlementCompleted`); buyer confirms only after receipt covers fill; dispute freeze + arbiter ruling proven live on v9. Evidence flow: bank alert screenshot hash + amount + timestamp shared counterparty-to-counterparty off-chain, hash anchored in dispute evidence pack | Licensed off-ramp partner webhook/reconciliation; contract still cannot see bank transfers |
| Single arbiter | Safe 2-of-3 rehearsal (separate workstream): dispute freeze, single-signer denial, 2-of-3 release/refund on testnet | Production Safe owners independent of operator; SLA + lost-key drill |
| Bilateral fills, not full order book | Framing corrected: Zaku is a sealed RFQ / batch-crossing venue, not a CLOB. `batchCross` crosses up to 6 sealed quotes atomically; targeted RFQ is the cold-start wedge. Batch proof in E2E evidence | Continuous sealed book / partial-fill engine if demand proves it |
| Demand unmeasured | Public order-book snapshot (19 rows, 29 Dec), founder case study, survey + waitlist copy ready to post | Measured desk demand, liquidity commitments |
| cUSDC mock, not real USDT | Zama BSC is testnet-only; track brief requires BSC testnet. Mock is the sponsor's own test token | Wrap real USDT when Zama BSC mainnet launches Q1 2027 |
| Metadata public | Mitigations documented below; claim boundary stated everywhere | Relayer network, fresh-address guidance, timing decorrelation |
| Shield cap 1,000 | **Fixed:** denomination raised to fixed 100,000 USDC. Still one fixed amount for every trade, so shield txs cannot leak fill size; practical demo cap removed | Production denomination sized to desk flow |
| No off-ramp partner | Sandbox mock below; Breet-first / Bitnob-backup path, outreach draft ready | KYB, licence verification, signed partner, live payout |

## Metadata mitigations (what we do today)

- Side, price, size encrypted; matching on ciphertext; fill revealed
  only to both counterparties after consent; public decrypt refused.
- Fixed shield denomination: shield amount never equals fill size.
- Targeted quotes name one counterparty; strangers cannot match.
- Agent relay: signed mandate, agent cannot alter or cancel terms.
- Still public, stated plainly: addresses, timing, quote existence,
  named counterparty, gas. Zaku hides commercial terms, not network
  metadata. Fresh wallet per desk relationship reduces linkability.

## NGN attestation evidence flow

1. Seller locks escrow; buyer checks receipt covers fill.
2. Buyer sends naira bank transfer; keeps bank alert (amount, time,
   reference).
3. Both call `confirmSettlement`; escrow releases only on mutual
   attestation or arbiter ruling.
4. On dispute: escrow freezes; each side submits evidence pack
   (alert screenshot, reference, timestamps) to arbiter off-chain;
   arbiter releases or refunds on-chain. Proven live on v9.
5. No BVN or bank details stored by Zaku; evidence stays between
   counterparties and arbiter.

## Off-ramp sandbox mock (no partner claimed)

State machine after escrow release only — never coupled inside escrow:
`RELEASED → PAYOUT_REQUESTED → PARTNER_ACCEPTED → BANK_SENT → RECONCILED`
with signed-webhook verification, idempotency key per match, daily
reconciliation report, and failure branch `PAYOUT_FAILED → manual review`.
Sealed terms are never sent to the partner; only payout amount,
destination account token, and match id. Sandbox mock lets judges trace
the flow; live payout requires KYB + signed licensed partner.

## Demand evidence pack

- Public P2P order-book snapshot with undercutting ladder (29 Dec).
- Founder case study: Binance NGN P2P shutdown Feb 2024, countdown
  pressure, incomplete payments, scam attempt.
- Anonymous survey + waitlist copy ready; posting needs owner approval.
- Demand remains **unmeasured** until responses exist. Not claimed.
