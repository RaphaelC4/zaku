# Gap corrections — fix now vs mainnet-only

Honest split. Nothing below claims mainnet, a signed partner, measured
demand, or bank-verified naira before it exists.

| Gap | Fix now (before 15 Jan) | Mainnet-only |
|---|---|---|
| NGN leg not verified on-chain | Mutual attestation is on-chain (`confirmSettlement`, `SettlementCompleted`); buyer confirms only after receipt covers fill; dispute freeze + Safe ruling proven live on v10. Evidence flow implemented as demo: SHA-256 hash of bank reference + both parties' signatures over `pool+match+refHash` (hash only, no BVN/account stored); synthetic demo reference hash `0xaa1d3deca4b79ba4ba562ebe828679e88557df2c0b4b2d9e4447626c238b5454` | Licensed off-ramp partner webhook/reconciliation; contract still cannot see bank transfers |
| Single arbiter | **Closed on testnet:** production pool v10 arbiter IS the Safe 2-of-3; single-signer + EOA denial and 2-of-3 release/refund run live on v10 | Safe owners independent of operator (today: generated testnet keys, one operator); SLA + lost-key drill |
| Bilateral fills, not full order book | Framing corrected: Zaku is a sealed RFQ / batch-crossing venue, not a CLOB. `batchCross` crosses up to 6 sealed quotes atomically; targeted RFQ is the cold-start wedge. Batch proof live on v10: one `batchCross` tx created 2 matches (`0x182e91be9889c572feea1290c9e409df84100b2054cd0e02ef579ea9c4d2f02b`) | Continuous sealed book / partial-fill engine if demand proves it |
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
   arbiter (Safe 2-of-3) releases or refunds on-chain. Proven live on v10.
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

## v10 closure evidence (2026-12-30)

- Pool `0xa34be7e7b6f5c52346887f2fa5cbb9f996f23849`, deploy
  `0x849db3e3219e1949c2af3102ef47382b4bb3676036a0f88d573182dabf382338`, `ARBITER()` read back = Safe
  `0x2ad5694482031ed4f291045a058cece439f1e69c`, threshold 2.
- Happy: fill 1.00 @ ₦1,600 decrypted to parties only; observer
  public decrypt refused; mutual confirm; release state 3.
- Batch: 3 sealed quotes, one `batchCross`, matchCount 1 → 3.
- Disputes: freeze state 2; EOA arbitrate reverted; 1-of-3 Safe
  exec reverted; 2-of-3 release (owners 1+2) state 3 and refund
  (owners 2+3, lost-key drill) state 4; bonds returned.
- Demand, security review: [DEMAND-VALIDATION.md](DEMAND-VALIDATION.md),
  [SECURITY-REVIEW.md](SECURITY-REVIEW.md).
