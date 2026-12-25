# Desk validation script — run this, record what happens

Goal: measure demand **honestly**. 3–5 Nigerian P2P desks, ~15 minutes
each. Nothing is claimed as validated until this runs — README's
"Validation status" says ⏳ today and must stay truthful.

## Setup (2 min)

- Open https://zaku-bnb.vercel.app (BSC testnet, zero funds, test data)
- Two wallets ready (chain 97): wallet A = the desk, wallet B = you
- Let THEM drive the keyboard where possible — a demo you drive proves
  less than one they break

## Show (3 min) — the 60-second story

1. "Zaku is a private RFQ pool for naira/USDT P2P: your price and size are
   encrypted on-chain until **both** sides agree to open a match."
2. Run one flow live: they seal a BUY, you seal a SELL → **MATCH ON
   CIPHERTEXT** → both **OPEN** → **REVEAL** → the fill shows for the
   pair only.
3. Show the observer panel: same chain data, zero prices, public
   decrypt **denied**.
4. Optional: tick two quotes → **CROSS BATCH** (one tx, every pair).

## Ask (8 min) — verbatim, no leading

1. When you trade P2P today, what's the worst thing that happened to
   you?
2. Who can see your order size and price today — and what happens when
   they do?
3. [after the demo] Would you put a real order through something like
   this? What would stop you?
4. What's the ONE feature you'd need before using it for a week?
5. Would you pay a small fee for this privacy? (Take their number
   first — never suggest one.)
6. Anything here that feels pointless or confusing?

## Record (5 min — same day, while fresh)

- New file per session: `docs/desk-notes-YYYY-MM.md`
  - per desk: how long they've traded, role (merchant / OTC / rider /
    bot operator), answers **verbatim**, quote the blunt bits
  - one verdict line each: would use / wouldn't / maybe — in their words
- **No conversation = no claim.** Nothing gets written as validated
  without a recorded session; negative answers are kept, not buried.
- Redacted notes are the evidence for JUDGING.

## After

- JUDGING six-gaps table: desk validation `[NEXT]` → `[DONE]` with
  date + desk count
- README validation line: `desk demand ⏳` → measured, with one real
  quote
- Roadmap item 3 → done, or re-scoped by what you actually heard
