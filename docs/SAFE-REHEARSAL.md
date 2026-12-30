# Safe 2-of-3 arbiter rehearsal — evidence (BSC testnet)

**Status: rehearsed live on BSC testnet (chain 97), 2026-12-30.**
**Update (2026-12-30): promoted to production.** Pool v10
(`0xa34be7e7b6f5c52346887f2fa5cbb9f996f23849`) uses this Safe as its
immutable `ARBITER`; happy, batch and both Safe dispute rulings ran
live on v10 (docs/PROOF.md). Below is the original rehearsal record.
Owners remain generated testnet keys held by one operator — mechanism
proven, independent holders are the mainnet requirement.

## Deployment

| Item | Value |
|---|---|
| Safe (2-of-3) | `0x2ad5694482031ed4f291045a058cece439f1e69c` |
| Safe version | v1.4.1 (SafeL2 singleton `0x29fcB43b46531BcA003ddC8FCB67FFE91900C762`) |
| SafeProxyFactory | `0x4e1DCf7AD4e460CfD30791CCC4F9c8a4f820ec67` |
| Owner 1 | `0x45773c63F474c54564A0A640857E7d4f688e3641` |
| Owner 2 | `0xBE5332711e669CA980Ce635516454C1B0D1A1645` |
| Owner 3 | `0xD886c752471B2d69FF69f0F0B315602dE3E7840B` |
| Threshold | 2 (read back on-chain: `getOwners` = 3 owners, `getThreshold` = 2) |
| Rehearsal pool | `0x7be9616bd641516094da7f2c00855ef8e6e2a947` |
| Pool `ARBITER()` | Safe address above (read back on-chain) |
| Settlement token | cUSDCMock `0xbD875FBC6048461f703691793049Da082CeF9e78`, window 60s |

Create Safe tx: `0xbea4b9357c22afea646c91c370fb33c99eab4c7f533e03c95c294158b9abe394`
Deploy rehearsal pool tx: `0xb66b5864c54230d0e3c3cb38dde0458199ce5ee28992c9cf01022aac3e69678e`

## Rehearsal flow (both rulings)

Each ruling: seal → match → reveal → lock escrow (0.0005 tBNB bond) →
dispute (escrow state 2, frozen) → Safe `execTransaction(arbitrate)`.

### Release ruling — owners 1+2, match 0

- Dispute freeze: `0x7aa7a6dcf5343ad5f8f2237148090e3e4e8da6b2a9b99c644d5b128bd0f649f2`
- Single-signer denial: `execTransaction` with 1 signature **reverted** (simulation) — one owner cannot rule alone
- EOA denial: direct `arbitrate` from a non-arbiter EOA **reverted** (simulation)
- 2-of-3 execution: `0x6cbfc3c049364e5c41bdf3a51bf01f783b9d9a4802fb362270ff00a120b11b1f`
- Final escrow state: **3 (Released)**, bond returned to locker (+0.0005 tBNB)

### Refund ruling — owners 2+3 (owner 1 unavailable = lost-key drill), match 1

- Dispute freeze: `0xda840559795d055844c81b26c01ef5ac1638701edd7197e306d0446d311da5c8`
- Single-signer denial: `execTransaction` with 1 signature **reverted** (simulation)
- EOA denial: direct `arbitrate` from a non-arbiter EOA **reverted** (simulation)
- 2-of-3 execution: `0x659ca468dc93930688fd099721640f07aac7df706e9b9fa844c3411329020e88`
- Final escrow state: **4 (Refunded)**, bond returned to locker (+0.0005 tBNB)

## Honest limits

- Production v10 resolver is this Safe. Owners are not yet independent.
- Rehearsal owners are generated testnet keys held by one operator for
  this rehearsal — this proves the mechanism, not decentralisation.
  Mainnet requires three independent key holders (operator / independent
  tech / trader-legal-ops), no person holding two keys.
- Safe owner keys for this rehearsal are testnet-only and must never be
  reused on mainnet.
- Mainnet path: deploy pool with `ARBITER = <mainnet Safe 2-of-3>` once
  Zama BSC mainnet is live (planned Q1 2027), plus dispute SOP
  (ack ≤4h, ruling ≤48–72h, evidence rules).

## Claim wording

"Safe 2-of-3 arbiter rehearsed live on BSC testnet: single signer
denied, 2-of-3 release and refund rulings executed. Production testnet
pool still uses a single resolver; multisig is the mainnet design."
