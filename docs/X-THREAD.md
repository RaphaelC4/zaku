# Zaku — X thread (draft)

**Status: DRAFT → post Jan 10–15, 2027 · submission buffer Jan 13**
Spine: documented failure → controlled comparison → precise claim.
Revised 2026-12-24 against a 5-point review: side-by-side quote (1),
observer fails to decrypt (2), settlement with/without escrow (3),
remaining leakage named (4), "private RFQ" lead (5).
2026-12-25: post 8 names the locker-role leak; post 10 counts → 76/76
(69 local + 7 fork); v7 (reveal expiry/cancel guard, parallel escrows).
2026-12-27: post 1 says "the counterparty you name"; post 8 says plainly
that BOTH sides become public at settlement (locker = seller, the other
party = buyer in the demo; price/size/fill stay sealed); post 10 counts
→ 92/92 (85 local + 7 fork) and adds v8 (named-counterparty quotes,
receipt-gated confirm; 1,000 USDC demo shield limit shown on the form).
Every number below is already public in `README.md` §Market &
validation — nothing is asserted here that the repo doesn't cite.

Posting notes:
- X counts links as 23 chars (t.co) regardless of length — the
  per-post counts in this file already treat every URL as 23.
- Post as a reply chain, number each post (`n/11`), pin post 1.
- The thread URL becomes the **4th submission link** (repo, demo,
  video, thread) — ACTION-LIST item 1 is not complete until it's posted.

---

## The thread

### 1/11

Nigerian P2P desks quote in public.

Your price and size sit in the open — competitors undercut you, scammers target the visible size.

Private RFQ for P2P desks: quotes go sealed to the counterparty you name, not to a bulletin board.

Zaku — built on Zama Protocol.

### 2/11

Documented, not asserted — Nigerian P2P:
• 60%+ of surveyed traders weren't paid in full
• 45%+ got fake payment screenshots
• ~1 in 6 trades showed suspicious behaviour

Breet report, via BusinessDay + Techpoint Africa:
https://businessday.ng/bd-weekender/article/the-common-problems-with-p2p-inside-breets-new-report-on-nigerias-crypto-cashout-reality
https://techpoint.africa/insight/breet-state-of-p2p-in-nigeria

### 3/11

Zaku — built on Zama Protocol: a private RFQ and escrow rail for Nigerian P2P desks that don't want their quoted liquidity exposed.

Sealed quotes in. One number out. Nobody sees your book.

### 4/11

The same quote, side by side:

PUBLIC — price 1,610 · size 6,000 USDT: plain text, visible to everyone before the trade
ZAKU — the same terms as ciphertext: encrypted in your browser, the chain stores a handle, never the numbers

### 5/11

Now open it as an outside observer:

• price — cannot decrypt
• size — cannot decrypt
• fill — decrypts only after BOTH makers open the match, only to those two

Everyone else sees a hex handle and a timestamp.

### 6/11

PUBLIC vs ZAKU — matching:

• public: order activity observable — who's crossing, when
• Zaku: the match runs on ciphertext, no plaintext terms revealed; the fill decrypts to exactly the two counterparties, after both consent

### 7/11

Same settlement, with and without escrow:

WITHOUT: send crypto → wait for their bank transfer → screenshot → hope it landed
WITH: escrow pulls fill + bond in one tx → both attest → release; timeout refunds; arbiter rules

Same naira transfer. Only one rail holds anything back.

### 8/11

What still leaks:

• settlement reveals both sides: in our demo only the seller locks, so locker = seller, other party = buyer. Price, size, fill stay sealed
• who a quote names; that a quote or match exists, and when
• cancellation, gas

Metadata privacy is out of scope.

### 9/11

The claim, precisely:

✓ Zaku reduces quote leakage
✓ Zaku adds enforceable settlement mechanics

It does NOT eliminate payment fraud — no contract can see a bank transfer. The naira leg is attested on-chain, not enforced. We say the same in the threat model.

### 10/11

Proof, not slides:

• 92/92 tests: 85 local, 7 fork
• 2-wallet E2E, chain 97: seal → match → reveal → lock → release
• v6 fixed 5 audit exploits; v7: parallel escrows; v8: named-counterparty quotes + receipt-gated confirm; v9: dispute release+refund proven live

Live: sealed quotes, matching, escrow. RFQ desk: roadmap.

### 11/11

Zaku — built on Zama Protocol.

Live demo: https://zaku-bnb.vercel.app
Pitch video (1:20): https://youtu.be/oHoDFjtbKcY
Repo: https://github.com/RaphaelC4/zaku

Private RFQ for P2P desks. Sealed quotes in. One number out.

Testnet only — no real funds.

---

## Rules this draft holds to

- Public naming everywhere: **"Zaku — built on Zama Protocol"**.
- Lead is **"private RFQ for P2P desks"**, never "dark pool for
  everything" (review point 5). "RFQ" here is category shorthand for
  *quotes that don't go on a public book* — every mechanics post shows
  only what ships today (sealed bilateral quotes + ciphertext matching
  + escrow); post 10 states the RFQ desk UX is roadmap, so the lead
  never outruns the build.
- Short, simple copy; Nigerian-focused; no other projects mentioned.
- No fabricated validation — no validation claims, no demand numbers
  we didn't measure (README ⏳ stands).
- Claim boundary from review finding: **reduces quote leakage + adds
  enforceable settlement mechanics** — never "eliminates fraud".
- Remaining leakage is named, not hidden (post 8) — matches JUDGING
  gap row "Metadata public" and THREAT-MODEL §4 (incl. §4.8: both sides
  become public at settlement — in the demo only the seller locks, so the
  locker is the seller and the other party is the buyer; price, size and
  fill stay sealed; §4.9: a named counterparty target is public by design).
- Testnet only, stated in post 11.

## Posting checklist

- [ ] Post 1→11 as one reply chain (Jan 10–15; hard buffer Jan 13)
- [ ] Post 2 already carries both source links — verify they render
- [ ] Pin post 1 to profile
- [ ] Add the thread URL to the submission form (4th link)
- [ ] Optional: pinned comment under the video → thread (the demo
      banner already carries the v4↔v8 note)
- [ ] Optional: adapt the same spine into an article (same three
      sections: failure → comparison → claim)
