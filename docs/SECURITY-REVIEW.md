# Zaku — independent security review (not a formal audit)

**Scope:** `ZakuPool` on BSC testnet v10
`0xa34be7e7b6f5c52346887f2fa5cbb9f996f23849`, Safe resolver,
demo frontend. **This is a structured self/external-style review,
not a formal audit.** No audit firm has signed this code; a paid
audit is a pre-mainnet requirement and is not claimed.

## What was checked

| Area | Evidence |
|---|---|
| Reveal ACL | Fill decrypts to exactly two makers after both consent; public decrypt refused live on v10; named tests in PROOF §2 |
| Replay / mandate | EIP-712 mandate bound to terms+counterparty; replay/tamper/wrong-signer revert tests |
| Escrow exits | Release (mutual confirm), timeout refund, dispute freeze, Safe 2-of-3 release+refund — all live on v10; bond returned each ruling |
| Arbiter power | `ARBITER` immutable = Safe 2-of-3; 1-of-3 exec reverts; direct EOA `arbitrate` reverts; arbiter cannot move non-disputed escrow |
| Front-running / probing | Matching decrypts nothing; forced match reveals zero until victim opens; targeted quotes pair only with named wallet; match rate-limit |
| Relayer / RPC failure | Agent relay cannot alter/cancel; status strip seeds known v10 config, verifies via 3 RPC fallbacks in background |
| Shield leakage | Fixed 100,000 denomination, never fill size |
| Keys | No secrets in frontend/repo; harness keys rotated after earlier exposure, localhost-only; Safe owner keys testnet-only, never reuse on mainnet |

## Residual risks (stated, not hidden)

1. **No formal audit.** 92 tests (85 local + 7 fork) and audit-regression
   tests for a 2026-12-22 external review exist; that is not an audit.
2. **Safe owners not independent yet** — generated testnet keys, one
   operator. Mainnet: three independent holders, no person with 2 keys.
3. **Metadata public:** addresses, timing, quote existence, named
   counterparty, gas. Commercial terms sealed; network metadata is not.
4. **Midpoint inference:** fill price lets each side bound the other's limit.
5. **NGN leg attested, not bank-verified.** Hash-evidence flow reduces
   dispute ambiguity; it does not prove a bank transfer to the contract.
6. **Immutable config:** wrong arbiter/token/window = redeploy; no pause,
   no upgrade, no arbiter rotation. Deliberate, but operationally rigid.
7. **Demo window 60s** (production 48–72h) and testnet mock token.

## Pre-mainnet checklist

Paid audit + fix cycle · independent Safe owners + dispute SLA ·
Zama BSC mainnet token · licensed off-ramp partner (KYB) ·
monitoring/RPC/incident runbook · bug bounty at volume.
