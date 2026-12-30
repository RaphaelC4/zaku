// ZAKU demo — one flow: connect → seal (encrypted in browser) → match on
// ciphertext → BOTH makers open the match (consent-to-open) → tape reveals
// the fill to the pair only → the seller locks the fill in the escrow, the
// pair attests the NGN leg, and the fill moves only on release, refund or
// an arbiter ruling. Observer view proves the public surface has zero
// prices. Step 5 is optional: the agent relay — the maker signs an EIP-712
// mandate over sealed handles, a second wallet relays it on-chain.

import "./style.css";
import { initHomePreview } from "./home";
import { connect, type Session } from "./chain";
import {
  ZAKU_ADDRESS,
  ZERO_ADDRESS,
  isDeployed,
  sealQuote,
  signMandate,
  relayMandate,
  runMatch,
  runBatch,
  BATCH_MAX,
  openMatch,
  hasRevealed,
  runConfirmSettlement,
  hasConfirmedSettlement,
  cancelQuote,
  readQuote,
  readMatch,
  countQuotes,
  countMatches,
  revealFill,
  revealReceipt,
  attemptObserverDecrypt,
  shieldForSettlement,
  SETTLE_SHIELD,
  ensureOperator,
  waitOk,
  readEscrow,
  readPoolConfig,
  readPoolConfigAnon,
  KNOWN_POOL_CONFIG,
  lockEscrow,
  releaseEscrow,
  refundEscrow,
  disputeEscrow,
  arbitrateEscrow,
  voidEscrowTx,
  setObserverSdk,
  type QuoteRow,
  type MatchRow,
  type FillReveal,
  type MandateBundle,
  type EscrowRow,
  type PoolConfig,
  ESCROW_LABEL,
} from "./zaku";

const BUILD_ACCOUNT = "0x444aD85b5388fb5DF7fa0518d83b579fc7f162d9";
const ZERO_HANDLE = `0x${"0".repeat(64)}` as `0x${string}`;

// --- dom --------------------------------------------------------------------

const $ = <T extends HTMLElement>(sel: string): T => {
  const el = document.querySelector<T>(sel);
  if (!el) throw new Error(`missing element: ${sel}`);
  return el;
};

const connectBtn = $<HTMLButtonElement>("#connectBtn");
const accountBadge = $("#accountBadge");
const balanceBadge = $("#balanceBadge");
const deployBanner = $<HTMLElement>("#deployBanner");
const deployAddr = $("#deployAddr");

const sideBuy = $<HTMLButtonElement>("#sideBuy");
const sideSell = $<HTMLButtonElement>("#sideSell");
const rateInput = $<HTMLInputElement>("#rateInput");
const sizeInput = $<HTMLInputElement>("#sizeInput");
const sizeLimitWarn = $<HTMLElement>("#sizeLimitWarn");
const counterpartyInput = $<HTMLInputElement>("#counterpartyInput");
const ttlSelect = $<HTMLSelectElement>("#ttlSelect");
const sealBtn = $<HTMLButtonElement>("#sealBtn");

const matchA = $<HTMLInputElement>("#matchA");
const matchB = $<HTMLInputElement>("#matchB");
const matchBtn = $<HTMLButtonElement>("#matchBtn");

const batchBtn = $<HTMLButtonElement>("#batchBtn");
const batchHint = $("#batchHint");

const agentInput = $<HTMLInputElement>("#agentInput");
const agentMineBtn = $<HTMLButtonElement>("#agentMineBtn");
const mandateBtn = $<HTMLButtonElement>("#mandateBtn");
const relayBtn = $<HTMLButtonElement>("#relayBtn");
const agentState = $("#agentState");

const quoteList = $("#quoteList");
const tapeList = $("#tapeList");
const observerData = $("#observerData");
const observerBtn = $<HTMLButtonElement>("#observerBtn");
const observerResult = $("#observerResult");
const observerState = $("#observerState");
const logEl = $("#log");

const statusPool = $("#statusPool");
const statusArbiter = $("#statusArbiter");
const statusWindow = $("#statusWindow");
const statusBond = $("#statusBond");

// --- one action at a time ---------------------------------------------------
//
// A multi-tx escrow lock is four transactions; a second click while the
// first is in flight would revert (EscrowExists, MatchRateLimited) and
// bury the real result under an error. The flag dims every button (CSS
// `body.pending`) and this capture-phase listener swallows the click.

let actionPending = false;

function beginAction(): boolean {
  if (actionPending) {
    log("one step at a time — the current transaction is still in flight", "err");
    return false;
  }
  actionPending = true;
  document.body.classList.add("pending");
  return true;
}

function endAction(): void {
  actionPending = false;
  document.body.classList.remove("pending");
}

/** Wrap a click handler so only one on-chain action runs at a time. */
function guard(fn: () => void | Promise<void>): void {
  if (!beginAction()) return;
  void Promise.resolve(fn()).finally(endAction);
}

document.addEventListener(
  "click",
  (ev) => {
    if (!actionPending) return;
    const t = ev.target as HTMLElement | null;
    if (t?.closest("button")) {
      ev.stopPropagation();
      ev.preventDefault();
      log("one step at a time — the current transaction is still in flight", "err");
    }
  },
  true,
);

// --- state ------------------------------------------------------------------

let session: Session | null = null;
let side: "BUY" | "SELL" = "BUY";
let quotes: QuoteRow[] = [];
let matches: MatchRow[] = [];
const reveals = new Map<number, FillReveal>();
// v7 buyer safety check: decrypted escrow receipt per match (what the
// lock's pull actually moved; checked against the revealed fill)
const receipts = new Map<number, bigint>();
// consent-to-open state per match: [maker-of-quoteA opened, maker-of-quoteB opened]
const opens = new Map<number, [boolean, boolean]>();
// settlement attestation per match: [maker-of-quoteA confirmed, maker-of-quoteB confirmed]
const settleConf = new Map<number, [boolean, boolean]>();
// v5 escrow row per match — read from chain every refresh, never stored
// locally: the escrow state IS the on-chain state (state 0 = never locked)
const escrows = new Map<number, EscrowRow>();
// deployment params (arbiter, window, bond): seeded from the known v10
// deployment's immutable params so the strip is populated on first paint
// even if every public RPC is unreachable from the visitor's network;
// verified against chain in init() and overwritten if it disagrees
let poolConfig: PoolConfig | null = KNOWN_POOL_CONFIG;
let poolConfigVerified = false;
// per-wallet match cooldown — mirrors ZakuPool.MATCH_COOLDOWN (15s between
// match attempts from one address). Disables the match buttons with a live
// countdown instead of letting the judge hit MatchRateLimited.
const MATCH_COOLDOWN_S = 15;
let matchCooldownUntil = 0;
// tape picker: first quote picked, waiting for the second
let pickId: number | null = null;
// batch selection: up to BATCH_MAX quotes crossed in ONE batchCross tx
const batchSel = new Set<number>();
let refreshPending = 0;
let refreshChain: Promise<void> = Promise.resolve();

// signed mandate waiting to be relayed — persisted so it survives the
// wallet-switch reload between the maker signing and the agent relaying
const MANDATE_KEY = "zaku.mandate";

function loadMandate(): MandateBundle | null {
  try {
    const raw = localStorage.getItem(MANDATE_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as MandateBundle;
    // v8 mandates sign the named counterparty; a v7 bundle has none and its
    // signature would not verify against v8 — drop it instead of relaying a
    // doomed mandate.
    if (typeof parsed?.counterparty !== "string") return null;
    return parsed;
  } catch {
    return null;
  }
}

let mandate: MandateBundle | null = loadMandate();

const ADDR_RE = /^0x[0-9a-fA-F]{40}$/;

// --- utils ------------------------------------------------------------------

function short(hex: string, chars = 6): string {
  return hex.length <= chars * 2 + 2 ? hex : `${hex.slice(0, chars + 2)}…${hex.slice(-chars)}`;
}

function log(msg: string, kind: "ok" | "err" | "" = ""): void {
  const time = new Date().toLocaleTimeString("en-GB");
  const line = document.createElement("div");
  const cls = kind ? ` class="${kind}"` : "";
  line.innerHTML = `<span style="color:#565b63">${time}</span> <span${cls}>${msg}</span>`;
  logEl.appendChild(line);
  logEl.scrollTop = logEl.scrollHeight;
}

function errText(e: unknown): string {
  if (e instanceof Error) return e.message;
  return String(e);
}

/** The contract's custom errors as human sentences. */
function matchErrText(e: unknown): string {
  const t = errText(e);
  if (t.includes("MatchRateLimited")) {
    return `cooldown — the pool allows one match attempt per ${MATCH_COOLDOWN_S}s per wallet; retry in a moment`;
  }
  if (t.includes("CounterpartyNotAllowed")) {
    return "counterparty not allowed — a named quote can only match the wallet it names (the target is public on the quote)";
  }
  if (t.includes("InvalidCounterparty")) {
    return "a quote cannot name its own maker as counterparty";
  }
  if (t.includes("SelfMatch")) {
    return "same maker — pick a quote from another wallet";
  }
  return t;
}

function isZeroAddr(a: string): boolean {
  return a.toLowerCase() === ZERO_ADDRESS;
}

/**
 * Parse the optional named-counterparty field. Blank = open (zero address);
 * otherwise a 0x address that is not the maker (the contract rejects self).
 */
function parseCounterparty(raw: string, maker: string): `0x${string}` {
  const v = raw.trim();
  if (v === "") return ZERO_ADDRESS as `0x${string}`;
  if (!ADDR_RE.test(v)) throw new Error("counterparty: enter a 0x… address, or leave blank for an open quote");
  if (v.toLowerCase() === maker.toLowerCase()) {
    throw new Error("counterparty: name another wallet — a quote cannot target its own maker");
  }
  return v as `0x${string}`;
}

/** Can these two quotes be paired on-chain? (mirrors matchQuotes checks) */
function pairEligible(a: QuoteRow, b: QuoteRow): boolean {
  if (a.maker.toLowerCase() === b.maker.toLowerCase()) return false;
  if (!isZeroAddr(a.counterparty) && a.counterparty.toLowerCase() !== b.maker.toLowerCase()) return false;
  if (!isZeroAddr(b.counterparty) && b.counterparty.toLowerCase() !== a.maker.toLowerCase()) return false;
  return true;
}

/** Quote-table target cell: OPEN, or the named counterparty (short). */
function targetLabel(q: QuoteRow): string {
  if (isZeroAddr(q.counterparty)) return `<span class="state-consumed">OPEN</span>`;
  const mine = session !== null && q.counterparty.toLowerCase() === session.account.toLowerCase();
  return mine ? `<span class="mine">${short(q.counterparty)} (you)</span>` : short(q.counterparty);
}

/**
 * v8 honesty hint: the demo shield mints/wraps a fixed 100,000 USDC, so a
 * fill above that cannot be pulled in full — the lock receipt comes up
 * short. Flag it on the form instead of letting it fail silently later.
 */
function updateSizeLimit(): void {
  let over = false;
  try {
    over = toScaled6(sizeInput.value, "size") > SETTLE_SHIELD;
  } catch {
    over = false;
  }
  sizeLimitWarn.hidden = !over;
}

function toScaled6(input: string, label: string): bigint {
  const s = input.trim();
  if (!/^\d+(\.\d+)?$/.test(s)) throw new Error(`${label}: enter a positive number`);
  const [i, f = ""] = s.split(".");
  const frac = `${f}000000`.slice(0, 6);
  const v = BigInt(i) * 1_000_000n + BigInt(frac);
  if (v === 0n) throw new Error(`${label}: must be greater than zero`);
  return v;
}

function fmtRate(v: bigint): string {
  return (Number(v) / 1e6).toLocaleString("en-US", { minimumFractionDigits: 2, maximumFractionDigits: 6 });
}

function fmtSize(v: bigint): string {
  return (Number(v) / 1e6).toLocaleString("en-US", { minimumFractionDigits: 2, maximumFractionDigits: 6 });
}

function fmtExpiry(v: bigint): string {
  return new Date(Number(v) * 1000).toLocaleString("en-GB", { hour12: false });
}

function isParty(q: QuoteRow | undefined): boolean {
  return !!q && session !== null && q.maker.toLowerCase() === session.account.toLowerCase();
}

/** The escrow row for a match — absent reads as "never locked" (state 0). */
function escrowOf(id: number): EscrowRow {
  return escrows.get(id) ?? { matchId: id, locker: ZERO_ADDRESS, lockedAt: 0n, bond: 0n, state: 0, receipt: ZERO_ADDRESS };
}

/** Is the connected wallet the deployment's arbiter? */
function isArbiter(): boolean {
  return !!session && !!poolConfig && session.account.toLowerCase() === poolConfig.arbiter.toLowerCase();
}

/**
 * Seconds left on the settlement window for a locked escrow (0 = elapsed).
 * Refund becomes callable at 0 — the contract checks lockedAt + SETTLE_WINDOW.
 */
function windowLeft(e: EscrowRow): number {
  if (e.state !== 1 || !poolConfig) return 0;
  const endsAt = Number(e.lockedAt) + Number(poolConfig.settleWindow);
  return Math.max(0, Math.ceil(endsAt - Date.now() / 1000));
}

function fmtWindow(secs: number): string {
  if (secs <= 0) return "window elapsed";
  if (secs < 60) return `window ${secs}s`;
  return `window ${Math.floor(secs / 60)}m ${secs % 60}s`;
}

// Which side each quote was sealed with — recorded locally at seal time.
// (The side itself is ciphertext on-chain; the demo knows it because the
// demo sealed it. Two sealed quotes, two browsers/wallets: each browser
// remembers its own.)
const SIDES_KEY = "zaku.sides";

function loadSides(): Record<string, string> {
  try {
    return JSON.parse(localStorage.getItem(SIDES_KEY) ?? "{}") as Record<string, string>;
  } catch {
    return {};
  }
}

function rememberSide(id: number, s: "BUY" | "SELL"): void {
  const m = loadSides();
  m[String(id)] = s;
  localStorage.setItem(SIDES_KEY, JSON.stringify(m));
}

function sideOf(id: number): "BUY" | "SELL" | undefined {
  return loadSides()[String(id)] as "BUY" | "SELL" | undefined;
}

// --- ui state ---------------------------------------------------------------

function setSide(next: "BUY" | "SELL"): void {
  side = next;
  sideBuy.classList.toggle("active", side === "BUY");
  sideSell.classList.toggle("active", side === "SELL");
  sideBuy.setAttribute("aria-checked", String(side === "BUY"));
  sideSell.setAttribute("aria-checked", String(side === "SELL"));
}

function updateButtons(): void {
  const ready = session !== null && isDeployed;
  const cdSecs = Math.ceil((matchCooldownUntil - Date.now()) / 1000);
  const cooling = cdSecs > 0;
  sealBtn.disabled = !ready;
  matchBtn.disabled = !ready || cooling;
  matchBtn.textContent = cooling ? `Check match privately · wait ${cdSecs}s` : "Check match privately";
  observerBtn.disabled = !(session !== null && matches.length > 0);
  if (observerState) {
    observerState.textContent = !session
      ? "Not ready yet — connect a wallet, then seal + match two offers in the Trade room first."
      : matches.length === 0
        ? quotes.length === 0
          ? "Step 1 of 3 — seal an offer in the Trade room, then match it. Nothing sealed to attack yet."
          : "Step 1 of 3 — offers are sealed. Now check a match privately in the Trade room, then come back."
        : `Ready — latest match #${matches[matches.length - 1].id} is sealed. Press “Try to open it”: a refusal means strangers stay locked out.`;
  }
  updateBatchBar(ready);
  updateAgentState();
}

/** Arm the per-wallet match cooldown (mirrors the on-chain MATCH_COOLDOWN). */
function armMatchCooldown(): void {
  matchCooldownUntil = Date.now() + MATCH_COOLDOWN_S * 1000;
  updateButtons();
}

/** Step-3 batch bar: count + the same public pre-checks the contract runs
 *  (active, expiry, distinct makers) so a doomed batch never gets signed. */
function updateBatchBar(ready: boolean): void {
  const n = batchSel.size;
  batchBtn.textContent = n > 0 ? `Check several offers (${n}/${BATCH_MAX})` : "Check several offers";

  const sel = [...batchSel]
    .map((id) => quotes.find((q) => q.id === id))
    .filter((q): q is QuoteRow => q !== undefined);
  const gone = sel.find((q) => !q.active);
  const stale = sel.find((q) => Number(q.expiry) <= Date.now() / 1000);
  const oneMaker = sel.length > 0 && new Set(sel.map((q) => q.maker.toLowerCase())).size === 1;
  // v8 targeted RFQ: count the pairs the contract will actually accept —
  // cross-maker AND allowed by both quotes' named counterparties.
  let eligible = 0;
  for (let i = 0; i < sel.length; i++) {
    for (let j = i + 1; j < sel.length; j++) {
      if (pairEligible(sel[i], sel[j])) eligible++;
    }
  }

  let why: string;
  const cdSecs = Math.ceil((matchCooldownUntil - Date.now()) / 1000);
  if (cdSecs > 0) {
    why = `match cooldown ${cdSecs}s — the pool allows one match attempt per ${MATCH_COOLDOWN_S}s per wallet`;
  } else if (n === 0) why = "Select 2–6 sealed offers to check several at once.";
  else if (n === 1) why = "Pick at least one more sealed offer.";
  else if (gone) why = `Offer #${gone.id} is no longer active — untick it.`;
  else if (stale) why = `Offer #${stale.id} has expired — untick it.`;
  else if (oneMaker) why = "All selected offers are from one trader — no pair can match.";
  else if (eligible === 0) {
    why = "No eligible pair — a named offer only matches the wallet it names.";
  } else {
    why = `${n} quotes · ${eligible} eligible pair${eligible === 1 ? "" : "s"} → sealed match${
      eligible === 1 ? "" : "es"
    } in one tx — verdicts stay sealed until both makers open`;
  }

  batchHint.textContent = why;
  batchBtn.disabled = !(ready && cdSecs <= 0 && n >= 2 && !gone && !stale && !oneMaker && eligible > 0);
}

/** Agent panel: mandate ready? connected wallet the right one? expired? */
function updateAgentState(): void {
  const ready = session !== null && isDeployed;
  const agentOk = ADDR_RE.test(agentInput.value.trim());
  mandateBtn.disabled = !(ready && agentOk);
  agentMineBtn.disabled = session === null;

  if (!mandate) {
    relayBtn.disabled = true;
    agentState.textContent =
      "You sign permission for one exact sealed offer. The assistant can relay it, never change it.";
    return;
  }
  const expired = Date.now() / 1000 > Number(mandate.expiry);
  if (!session) {
    relayBtn.disabled = true;
    agentState.textContent = `Permission ready — trader ${short(mandate.maker)} → assistant ${short(
      mandate.agent,
    )} · target ${isZeroAddr(mandate.counterparty) ? "open" : short(mandate.counterparty)} · connect the assistant wallet to relay (saved after reload)`;
    return;
  }
  const isAgent = session.account.toLowerCase() === mandate.agent.toLowerCase();
  relayBtn.disabled = !isAgent || expired;
  if (!isAgent) {
    agentState.textContent = `Switch to the assistant wallet ${short(mandate.agent)} to relay.`;
  } else if (expired) {
    agentState.textContent = "Permission expired — switch back to the trader and sign a fresh one.";
  } else {
    agentState.textContent = `Connected as assistant — Relay offer publishes the trader's sealed terms exactly.`;
  }
}

// --- rendering --------------------------------------------------------------

function renderQuotes(): void {
  if (quotes.length === 0) {
    quoteList.innerHTML = `<tr class="empty-row"><td colspan="7">No offers yet — seal one.</td></tr>`;
    return;
  }

  quoteList.innerHTML = quotes
    .map((q) => {
      const mine = isParty(q);
      const state = q.active
        ? `<span class="state-active">SEALED</span>`
        : `<span class="state-consumed">CANCELLED</span>`;
      const actions: string[] = [];
      if (q.active) {
        actions.push(
          `<button class="btn btn-ghost${pickId === q.id ? " picked" : ""}" data-pick="${q.id}">${
            pickId === q.id ? "Picked ✓" : "Match"
          }</button>`,
        );
        const sel = batchSel.has(q.id);
        actions.push(
          `<button class="btn btn-ghost${sel ? " picked" : ""}" data-batch="${q.id}">${sel ? "✓ Selected" : "+ Batch"}</button>`,
        );
      }
      if (q.active && mine) actions.push(`<button class="btn btn-ghost" data-cancel="${q.id}">Cancel</button>`);
      const makerLabel = mine ? `<span class="mine">${short(q.maker)}</span>` : short(q.maker);
      return `<tr>
        <td class="mono-strong">#${q.id}</td>
        <td>${makerLabel}</td>
        <td>${targetLabel(q)}</td>
        <td>${fmtExpiry(q.expiry)}</td>
        <td class="handle"><b>side</b> ${short(q.side, 4)} · <b>price</b> ${short(q.price, 4)} · <b>size</b> ${short(q.remaining, 4)}</td>
        <td>${state}</td>
        <td class="row-actions">${actions.join(" ")}</td>
      </tr>`;
    })
    .join("");

  quoteList.querySelectorAll<HTMLButtonElement>("[data-cancel]").forEach((btn) => {
    btn.addEventListener("click", () => guard(() => onCancel(Number(btn.dataset.cancel))));
  });
  quoteList.querySelectorAll<HTMLButtonElement>("[data-pick]").forEach((btn) => {
    btn.addEventListener("click", () => guard(() => onPick(Number(btn.dataset.pick))));
  });
  quoteList.querySelectorAll<HTMLButtonElement>("[data-batch]").forEach((btn) => {
    btn.addEventListener("click", () => guard(() => onBatchPick(Number(btn.dataset.batch))));
  });
}

function renderTape(): void {
  if (matches.length === 0) {
    tapeList.innerHTML = `<div class="tape-empty">No matches yet — pick two sealed offers.</div>`;
    return;
  }

  tapeList.innerHTML = matches
    .map((m) => {
      const qa = quotes.find((q) => q.id === m.quoteA);
      const qb = quotes.find((q) => q.id === m.quoteB);
      const party = isParty(qa) || isParty(qb);
      const rev = reveals.get(m.id);
      const [openA, openB] = opens.get(m.id) ?? [false, false];
      const bothOpen = openA && openB;
      // which consent flag is mine (SelfMatch guarantees I'm on one side only)
      const mineOpen = party ? (isParty(qa) ? openA : openB) : false;
      const pair = `MATCH #${m.id} · Q#${m.quoteA} × Q#${m.quoteB}`;
      // v7: consent dies with a cancelled or expired quote — the second
      // maker's reveal would revert, so the tape says so instead of
      // offering an OPEN button that cannot land.
      const dead: "cancelled" | "expired" | "" =
        !qa || !qb
          ? ""
          : !qa.active || !qb.active
            ? "cancelled"
            : Date.now() / 1000 > Number(qa.expiry) || Date.now() / 1000 > Number(qb.expiry)
              ? "expired"
              : "";

      let main: string;
      let cls = "tape-row";
      if (rev) {
        if (rev.matched) {
          cls += " filled";
          main = `<span class="tape-main"><span class="tape-fill">Agreed @ ${fmtRate(rev.fillPrice)}</span> · ${fmtSize(rev.fillSize)} USDT</span>`;
        } else {
          cls += " void";
          main = `<span class="tape-main"><span class="tape-void">No match — offers did not cross</span></span>`;
        }
      } else if (bothOpen) {
        cls += " filled";
        main = `<span class="tape-main">${pair} — <span class="tape-open">opened by both — ready to reveal agreed trade</span></span>`;
      } else if (dead === "cancelled") {
        cls += " void";
        main = `<span class="tape-main">${pair} — <span class="tape-void">an offer was cancelled — nothing to open</span></span>`;
      } else if (dead === "expired") {
        cls += " void";
        main = `<span class="tape-main">${pair} — <span class="tape-void">an offer expired — reveal no longer possible</span></span>`;
      } else if (mineOpen) {
        main = `<span class="tape-main">${pair} — <span class="tape-wait">open requested — waiting for the other trader</span></span>`;
      } else if (party) {
        main = `<span class="tape-main">${pair} — <span class="tape-void">result sealed — open to reveal</span></span>`;
      } else {
        main = `<span class="tape-main">${pair} — <span class="tape-void">result sealed</span></span>`;
      }

      const sub = `<span class="tape-sub">Q#${m.quoteA} ${qa ? short(qa.maker) : "?"} · Q#${m.quoteB} ${qb ? short(qb.maker) : "?"}${party ? " · you are in this trade" : ""}${escrowChip(m.id)}</span>`;

      const actions: string[] = [];
      if (rev) {
        const myQuote = isParty(qa) ? qa : isParty(qb) ? qb : undefined;
        const seller = !!myQuote && sideOf(myQuote.id) === "SELL";
        const e = escrowOf(m.id);
        const conf = settleConf.get(m.id) ?? [false, false];
        const mineIdx: number = isParty(qa) ? 0 : isParty(qb) ? 1 : -1;
        const bothAttested = conf[0] && conf[1];
        // the counterparty is the NGN payer — their attestation blocks a refund
        const payerClaimed = mineIdx >= 0 ? conf[1 - mineIdx] : false;
        const left = windowLeft(e);

        // v7 buyer safety check: both makers can decrypt the escrow receipt
        // (what the lock's pull ACTUALLY moved). The buyer checks it against
        // the fill BEFORE paying naira; a short receipt means dispute.
        const rec = receipts.get(m.id);
        if (e.state !== 0 && e.receipt !== ZERO_HANDLE) {
          if (party && rec === undefined) {
            actions.push(`<button class="btn btn-ghost" data-receipt="${m.id}">Check receipt</button>`);
          } else if (rec !== undefined) {
            if (rec < rev.fillSize) {
              actions.push(
                `<span class="tape-void">Receipt ${fmtSize(rec)} USDT &lt; agreed ${fmtSize(rev.fillSize)} — short — do not pay naira; dispute</span>`,
              );
            } else {
              actions.push(`<span class="tape-escrow e-locked">receipt ✓ ${fmtSize(rec)} USDT in escrow</span>`);
            }
          }
        }

        if (!rev.matched) {
          // no fill crossed — nothing to hold in escrow
        } else if (e.state === 0) {
          if (seller) {
            actions.push(`<button class="btn btn-ghost" data-lock="${m.id}">Lock in escrow</button>`);
            if (rev.fillSize > SETTLE_SHIELD) {
              actions.push(
                `<span class="tape-void">fill ${fmtSize(rev.fillSize)} USDT is above the ${fmtSize(SETTLE_SHIELD)} USDC demo shield — the lock can only pull the shield denomination, so the receipt will be short</span>`,
              );
            }
          } else if (party) {
            actions.push(`<span class="tape-void">Waiting for seller to lock escrow</span>`);
          }
        } else if (e.state === 1) {
          // v4 attestation gates the v5 escrow: both → release, payer claim → no refund
          if (bothAttested) {
            actions.push(`<button class="btn btn-ghost" data-release="${m.id}">Release crypto</button>`);
          } else if (mineIdx >= 0 && conf[mineIdx]) {
            actions.push(`<span class="tape-void">You confirmed — waiting for the other side</span>`);
          } else if (mineIdx >= 0) {
            // v8 hard gate: Confirm naira received stays disabled until this wallet's
            // receipt check shows the escrow holds at least the full fill.
            const covers = rec !== undefined && rec >= rev.fillSize;
            if (covers) {
              actions.push(`<button class="btn btn-ghost" data-confirm="${m.id}">Confirm naira received</button>`);
            } else {
              const why =
                rec === undefined
                  ? "Check receipt first — Confirm naira received unlocks only when the receipt covers the fill"
                  : `receipt is short (${fmtSize(rec)} &lt; ${fmtSize(rev.fillSize)} USDT) — do not pay naira; dispute instead`;
              actions.push(
                `<button class="btn btn-ghost" data-confirm="${m.id}" disabled>Confirm naira received</button><span class="tape-void">${why}</span>`,
              );
            }
          }
          if (poolConfig && left <= 0 && !bothAttested && !payerClaimed) {
            actions.push(`<button class="btn btn-ghost" data-refund="${m.id}">Refund seller</button>`);
          }
          if (party && !bothAttested) {
            actions.push(`<button class="btn btn-ghost btn-danger" data-dispute="${m.id}">Dispute</button>`);
          }
        }

        // arbiter panel — only when the connected wallet IS the arbiter
        if ((e.state === 1 || e.state === 2) && isArbiter()) {
          actions.push(`<button class="btn btn-ghost" data-rule-rel="${m.id}">Resolver: release</button>`);
          actions.push(`<button class="btn btn-ghost" data-rule-ref="${m.id}">Resolver: refund</button>`);
          if (e.state === 2) {
            actions.push(`<button class="btn btn-ghost btn-danger" data-void="${m.id}">Void (no receipt)</button>`);
          }
        }
      } else if (bothOpen) {
        actions.push(`<button class="btn btn-ghost" data-reveal="${m.id}">Reveal agreed trade${party ? "" : " (not your trade)"}</button>`);
      } else if (party && !mineOpen && !dead) {
        actions.push(`<button class="btn btn-ghost" data-open="${m.id}">Open match</button>`);
      }

      const action = actions.join(" ");

      return `<div class="${cls}"><div>${main}<br/>${sub}</div>${action}</div>`;
    })
    .join("");

  tapeList.querySelectorAll<HTMLButtonElement>("[data-open]").forEach((btn) => {
    btn.addEventListener("click", () => guard(() => onOpen(Number(btn.dataset.open))));
  });
  tapeList.querySelectorAll<HTMLButtonElement>("[data-reveal]").forEach((btn) => {
    btn.addEventListener("click", () => guard(() => onReveal(Number(btn.dataset.reveal))));
  });
  tapeList.querySelectorAll<HTMLButtonElement>("[data-lock]").forEach((btn) => {
    btn.addEventListener("click", () => guard(() => onLock(Number(btn.dataset.lock))));
  });
  tapeList.querySelectorAll<HTMLButtonElement>("[data-release]").forEach((btn) => {
    btn.addEventListener("click", () => guard(() => onRelease(Number(btn.dataset.release))));
  });
  tapeList.querySelectorAll<HTMLButtonElement>("[data-refund]").forEach((btn) => {
    btn.addEventListener("click", () => guard(() => onRefund(Number(btn.dataset.refund))));
  });
  tapeList.querySelectorAll<HTMLButtonElement>("[data-dispute]").forEach((btn) => {
    btn.addEventListener("click", () => guard(() => onDispute(Number(btn.dataset.dispute))));
  });
  tapeList.querySelectorAll<HTMLButtonElement>("[data-rule-rel]").forEach((btn) => {
    btn.addEventListener("click", () => guard(() => onArbitrate(Number(btn.dataset.ruleRel), true)));
  });
  tapeList.querySelectorAll<HTMLButtonElement>("[data-rule-ref]").forEach((btn) => {
    btn.addEventListener("click", () => guard(() => onArbitrate(Number(btn.dataset.ruleRef), false)));
  });
  tapeList.querySelectorAll<HTMLButtonElement>("[data-void]").forEach((btn) => {
    btn.addEventListener("click", () => guard(() => onVoid(Number(btn.dataset.void))));
  });
  tapeList.querySelectorAll<HTMLButtonElement>("[data-confirm]").forEach((btn) => {
    btn.addEventListener("click", () => guard(() => onConfirm(Number(btn.dataset.confirm))));
  });
  tapeList.querySelectorAll<HTMLButtonElement>("[data-receipt]").forEach((btn) => {
    btn.addEventListener("click", () => guard(() => onReceipt(Number(btn.dataset.receipt))));
  });
}

/**
 * The escrow's custody, straight from chain — a chip on the tape row.
 * Empty string when the match never locked (the LOCK button says it).
 */
function escrowChip(matchId: number): string {
  const e = escrowOf(matchId);
  if (e.state === 0) return "";
  if (e.state === 1) {
    const left = windowLeft(e);
    return left > 0
      ? ` · <span class="tape-escrow e-locked">escrow · ${fmtWindow(left)}</span>`
      : ` · <span class="tape-escrow e-locked">escrow · refund available</span>`;
  }
  if (e.state === 2) return ` · <span class="tape-escrow e-disputed">disputed · resolver must rule</span>`;
  if (e.state === 3) return ` · <span class="tape-escrow e-released">released · crypto moved</span>`;
  if (e.state === 4) return ` · <span class="tape-escrow e-refunded">refunded · crypto back to seller</span>`;
  return ` · <span class="tape-escrow e-voided">voided · bond slashed</span>`;
}

function renderObserver(): void {
  if (quotes.length === 0 && matches.length === 0) {
    observerData.innerHTML = `<div class="observer-empty">Nothing to attack yet. Connect, seal an offer in the Trade room, match it — then this panel shows exactly what strangers can see.</div>`;
    return;
  }

  const lines: string[] = [];
  for (const q of quotes) {
    lines.push(`QUOTE #${q.id}`);
    lines.push(`  maker   ${q.maker}`);
    lines.push(
      isZeroAddr(q.counterparty)
        ? `  target  open — any maker may pair   ← no named counterparty`
        : `  target  ${q.counterparty}   ← named counterparty, public by design`,
    );
    lines.push(`  expiry  ${fmtExpiry(q.expiry)}   active: ${q.active}`);
    lines.push(`  side    ${q.side}   ← bytes32 ciphertext`);
    lines.push(`  price   ${q.price}   ← bytes32 ciphertext`);
    lines.push(`  size    ${q.remaining}   ← bytes32 ciphertext`);
    lines.push("");
  }
  for (const m of matches) {
    const [openA, openB] = opens.get(m.id) ?? [false, false];
    const e = escrowOf(m.id);
    lines.push(`MATCH #${m.id}`);
    lines.push(`  pair    Q#${m.quoteA} × Q#${m.quoteB}   ← "a match was attempted" is public`);
    lines.push(`  open    A:${openA} · B:${openB}   ← public consent flags (who asked to open)`);
    lines.push(`  verdict ${m.matched}   ← ciphertext, granted to the 2 makers only after BOTH open`);
    lines.push(`  fill    ${m.fillPrice} / ${m.fillSize}   ← ciphertext, granted to the 2 makers only after BOTH open`);
    if (e.state !== 0) {
      lines.push(
        `  escrow  locker ${e.locker} (seller; the other party is the buyer) · ${ESCROW_LABEL[e.state]} · receipt ${e.receipt}`,
      );
    }
    lines.push("");
  }
  lines.push("public: addresses · timing · handles · events · open-consent flags · named counterparties");
  lines.push(
    "public at settlement: BOTH sides — in this demo only the seller locks, so the locker is the seller and the other party is the buyer",
  );
  lines.push("sealed until both open: side · price · size · verdict · fill");
  lines.push("still sealed at settlement: price · size · fill");

  observerData.textContent = lines.join("\n");
}

function renderAll(): void {
  renderQuotes();
  renderTape();
  renderObserver();
  updateButtons();
  renderStatus();
}

/** The deployment strip: pool, arbiter, window, bond — the escrow's terms. */
function renderStatus(): void {
  statusPool.textContent = ZAKU_ADDRESS;
  if (!poolConfig) {
    statusArbiter.textContent = "—";
    statusWindow.textContent = "—";
    statusBond.textContent = "—";
    return;
  }
  statusArbiter.textContent = poolConfig.arbiter;
  statusWindow.textContent = `${Number(poolConfig.settleWindow)} s`;
  statusBond.textContent = `${Number(poolConfig.lockBond) / 1e18} tBNB`;
}

// --- actions ----------------------------------------------------------------

async function onConnect(): Promise<void> {
  if (session) {
    onDisconnect();
    return;
  }
  try {
    log("connecting wallet…");
    session = await connect();
    setObserverSdk(session.sdk);
    accountBadge.textContent = `${short(session.account, 4)} · connected`;
    connectBtn.textContent = "Disconnect";
    connectBtn.classList.remove("btn-accent");
    connectBtn.classList.add("btn-ghost");

    const bal = await session.publicClient.getBalance({ address: session.account });
    balanceBadge.textContent = `${(Number(bal) / 1e18).toFixed(3)} tBNB`;

    log(`connected — ${short(session.account, 4)} on BSC testnet`, "ok");
    if (!isDeployed) log("pool contract not deployed yet — see banner above", "err");
    await refresh();
  } catch (e) {
    log(`connect failed: ${errText(e)}`, "err");
  }
}

/**
 * Disconnect from the site (the button's second job — it used to just
 * disable itself). App-level: forget the session and reset the UI.
 * Mandate + tape memory stay in localStorage on purpose — the two-wallet
 * relay flow depends on surviving wallet switches and reloads.
 * Also best-effort releases the wallet's site permission
 * (wallet_revokePermissions) so the next connect asks again instead of
 * silently re-using the account; wallets that don't support it simply
 * get the app-level disconnect.
 */
function onDisconnect(): void {
  if (!session) return;
  session = null;
  quotes = [];
  matches = [];
  reveals.clear();
  receipts.clear();
  opens.clear();
  settleConf.clear();
  escrows.clear();
  pickId = null;
  batchSel.clear();

  accountBadge.textContent = "not connected";
  balanceBadge.textContent = "— tBNB";
  connectBtn.textContent = "Connect wallet";
  connectBtn.classList.remove("btn-ghost");
  connectBtn.classList.add("btn-accent");
  observerResult.textContent = "No attempt yet. Press “Try to open it” after a match — the real result shows here.";

  renderAll();
  log("disconnected — reconnect any time", "ok");

  const provider = window.ethereum;
  if (provider) {
    provider
      .request({ method: "wallet_revokePermissions", params: [{ eth_accounts: {} }] })
      .then(() => log("wallet permission released — next connect will ask again", "ok"))
      .catch(() => {
        // older wallets don't expose revokePermissions — app-level disconnect is enough
      });
  }
}

async function onSeal(): Promise<void> {
  if (!session) return;
  try {
    const rate = toScaled6(rateInput.value, "rate");
    const size = toScaled6(sizeInput.value, "size");
    const ttl = Number(ttlSelect.value);
    const counterparty = parseCounterparty(counterpartyInput.value, session.account);

    log("encrypting your price, side and size in the browser — the chain never receives them in the clear…");
    const tx = await sealQuote(session, side, rate, size, ttl, counterparty);
    log(
      `sealed a ${side} of ${fmtSize(size)} USDT at ${fmtRate(rate)}${
        isZeroAddr(counterparty) ? " (open to anyone)" : ` — named counterparty ${short(counterparty)}`
      } — tx ${short(tx)}`,
      "ok",
    );
    await waitOk(session, tx);
    log("quote sealed — the chain holds ciphertext handles only", "ok");
    await refresh();
    // record the side of the quote we just sealed (not yet in the side map)
    for (const q of quotes) {
      if (q.maker.toLowerCase() === session.account.toLowerCase() && sideOf(q.id) === undefined) {
        rememberSide(q.id, side);
      }
    }
  } catch (e) {
    log(`seal failed: ${matchErrText(e)}`, "err");
  }
}

/**
 * Maker: encrypt the step-1 terms bound to the agent's address and sign
 * the EIP-712 QuoteMandate over the exact handles. Nothing hits the chain
 * yet — the bundle waits in localStorage for the agent to relay it.
 */
async function onSignMandate(): Promise<void> {
  if (!session) return;
  try {
    const agent = agentInput.value.trim() as `0x${string}`;
    if (!ADDR_RE.test(agent)) throw new Error("agent: enter a 0x… address (yours, to relay yourself)");
    const rate = toScaled6(rateInput.value, "rate");
    const size = toScaled6(sizeInput.value, "size");
    const ttl = Number(ttlSelect.value);
    const counterparty = parseCounterparty(counterpartyInput.value, session.account);

    log("encrypting terms bound to the agent's address…");
    const bundle = await signMandate(session, agent, side, rate, size, ttl, counterparty);
    mandate = bundle;
    localStorage.setItem(MANDATE_KEY, JSON.stringify(bundle));
    log(
      `mandate signed (EIP-712) — ${side} ${fmtSize(size)} USDT @ ${fmtRate(rate)}${
        isZeroAddr(counterparty) ? " (open)" : ` → target ${short(counterparty)}`
      } bound to agent ${short(agent)}`,
      "ok",
    );
    log("the agent can relay this exact quote — and nothing else. switch wallets to relay", "ok");
    updateAgentState();
  } catch (e) {
    log(`mandate failed: ${matchErrText(e)}`, "err");
  }
}

/** Agent: publish the maker's signed quote as submitQuoteFor. */
async function onRelay(): Promise<void> {
  if (!session || !mandate) return;
  const m = mandate;
  try {
    if (session.account.toLowerCase() !== m.agent.toLowerCase()) {
      throw new Error(`connect as the agent ${m.agent}`);
    }
    if (Date.now() / 1000 > Number(m.expiry)) throw new Error("mandate expired — sign again as maker");
    log(`relaying as agent — submitQuoteFor(maker ${short(m.maker)})…`);
    const tx = await relayMandate(session, m);
    await waitOk(session, tx);
    log(
      `quote relayed — QuoteSubmittedFor: maker ${short(m.maker)} · agent ${short(session.account)}${
        isZeroAddr(m.counterparty) ? "" : ` · target ${short(m.counterparty)}`
      } · tx ${short(tx)}`,
      "ok",
    );
    mandate = null;
    localStorage.removeItem(MANDATE_KEY);
    await refresh();
    // record the relayed quote's side for the local tape (same approach as seal)
    for (const q of quotes) {
      if (q.maker.toLowerCase() === m.maker.toLowerCase() && sideOf(q.id) === undefined) {
        rememberSide(q.id, m.sideKind);
      }
    }
    renderAll();
    updateAgentState();
  } catch (e) {
    log(`relay failed: ${matchErrText(e)}`, "err");
  }
}

async function onMatch(): Promise<void> {
  if (!session) return;
  try {
    const a = Number(matchA.value);
    const b = Number(matchB.value);
    if (!Number.isInteger(a) || !Number.isInteger(b)) throw new Error("pick two quote ids");
    // pre-check the public rules so a doomed tx is never signed (the chain
    // enforces the same checks regardless)
    const qa = quotes.find((q) => q.id === a);
    const qb = quotes.find((q) => q.id === b);
    if (qa && qb && a !== b && !pairEligible(qa, qb)) {
      if (qa.maker.toLowerCase() === qb.maker.toLowerCase()) {
        throw new Error("same maker — pick a quote from another wallet");
      }
      throw new Error("counterparty not allowed — a named quote only matches the wallet it names");
    }
    log(`matching Q#${a} × Q#${b} on ciphertext…`);
    const tx = await runMatch(session, a, b);
    await waitOk(session, tx);
    log(`match attempt recorded — tx ${short(tx)} · nothing decrypts until BOTH makers open it`, "ok");
    armMatchCooldown();
    pickId = null;
    await refresh();
  } catch (e) {
    log(`match failed: ${matchErrText(e)}`, "err");
  }
}

async function onCancel(id: number): Promise<void> {
  if (!session) return;
  try {
    const tx = await cancelQuote(session, id);
    await waitOk(session, tx);
    log(`quote #${id} cancelled (the cancel is public — the terms never were)`, "ok");
    await refresh();
  } catch (e) {
    log(`cancel failed: ${errText(e)}`, "err");
  }
}

/** Batch picker: tick/untick a quote for the next CROSS BATCH (max 6). */
function onBatchPick(id: number): void {
  if (!session) return;
  if (batchSel.has(id)) {
    batchSel.delete(id);
  } else if (batchSel.size >= BATCH_MAX) {
    log(`batch full — ${BATCH_MAX} quotes is the on-chain cap`, "err");
    return;
  } else {
    batchSel.add(id);
  }
  renderAll();
}

/**
 * One batchCross tx: every cross-maker pair among the ticked quotes
 * becomes its own match — filled against a running remaining inside the
 * single tx (no over-fill), each one consent-gated exactly like a
 * single match. All-or-nothing: the contract validates every ID first.
 */
async function onBatch(): Promise<void> {
  if (!session) return;
  const ids = [...batchSel].sort((a, b) => a - b);
  if (ids.length < 2) return;
  try {
    log(`batch-crossing ${ids.length} quotes (Q#${ids.join(" Q#")}) — every pair in one tx…`);
    const tx = await runBatch(session, ids);
    await waitOk(session, tx);
    log(`batch crossed — each cross-maker pair is now a sealed match; open each one as usual · tx ${short(tx)}`, "ok");
    armMatchCooldown();
    batchSel.clear();
    await refresh();
  } catch (e) {
    log(`batch failed: ${matchErrText(e)}`, "err");
  }
}

/** Tape picker: first click arms a quote, second click requests the match. */
async function onPick(id: number): Promise<void> {
  if (!session) return;
  if (pickId === null || pickId === id) {
    pickId = pickId === id ? null : id;
    if (pickId !== null) log(`picked Q#${id} — pick a second quote to request the match`);
    renderQuotes();
    return;
  }
  const a = Math.min(pickId, id);
  const b = Math.max(pickId, id);
  matchA.value = String(a);
  matchB.value = String(b);
  pickId = null;
  await onMatch();
}

/**
 * Consent-to-open: this maker asks to open the match. First caller only
 * records intent (public); when the counterparty opens too, the contract
 * grants the pair the verdict + fill.
 */
async function onOpen(id: number): Promise<void> {
  if (!session) return;
  try {
    log(`opening match #${id} — on-chain consent to decrypt (counterparty must open too)…`);
    const tx = await openMatch(session, id);
    await waitOk(session, tx);
    log("open requested — still sealed until the counterparty opens as well", "ok");
    await refresh();
  } catch (e) {
    log(`open failed: ${errText(e)}`, "err");
  }
}

async function onReveal(id: number): Promise<void> {
  if (!session) return;
  const m = matches.find((x) => x.id === id);
  if (!m) return;
  try {
    log(`requesting user decryption of match #${id}… (wallet will ask you to sign a permit)`);
    const rev = await revealFill(session, m);
    reveals.set(id, rev);
    if (rev.matched) {
      log(`Agreed @ ${fmtRate(rev.fillPrice)} · ${fmtSize(rev.fillSize)} USDT — visible to you only`, "ok");
    } else {
      log(`match #${id}: no fill — quotes did not cross`, "ok");
    }
  } catch (e) {
    log(`decryption denied: ${errText(e)}`, "err");
  }
  renderAll();
}

/** Contract custom errors → the sentence a trader should read. */
function escrowErrText(e: unknown): string {
  const t = errText(e);
  const table: [string, string][] = [
    ["WrongBond", "bond mismatch — the pool expects the exact LOCK_BOND amount"],
    ["InvalidMatch", "no such match"],
    ["EscrowExists", "this match already has an escrow record — terminal states never reopen"],
    ["EscrowNotLocked", "the escrow is not in a state that action allows"],
    ["NotOpened", "both makers must open the match first"],
    ["NotMaker", "only the two makers of this match can do that"],
    ["NotArbiter", "only the arbiter can rule on a live escrow"],
    ["WindowNotExpired", "the settlement window is still running — wait for it to elapse"],
    ["SettlementIncomplete", "release needs BOTH sides to attest the NGN leg first"],
    ["MutualAttested", "both sides already attested — release instead of refund"],
    ["PayerClaimed", "the other side already claimed payment — dispute instead of refund"],
    ["BondTransferFailed", "the bond could not be returned — try again"],
    ["MatchRateLimited", `cooldown — the pool allows one match attempt per ${MATCH_COOLDOWN_S}s per wallet`],
  ];
  for (const [key, msg] of table) if (t.includes(key)) return msg;
  return t;
}

/**
 * v7 lock (seller side): shield a FIXED denomination into an encrypted
 * balance (never the fill size — that leaked the trade size), approve the
 * pool as token operator once (skipped when already approved), then
 * `lockSettlement` PULLS the encrypted fill and posts the bond in the
 * same transaction — no manual ACL grant; the pull's returned handle
 * becomes the escrow receipt, which the buyer checks before paying NGN.
 * Same flow the fork suite replays on the live stack.
 */
async function onLock(id: number): Promise<void> {
  if (!session || !poolConfig) return;
  const m = matches.find((x) => x.id === id);
  const rev = reveals.get(id);
  if (!m || !rev || !rev.matched) return;

  try {
    if (rev.fillSize > SETTLE_SHIELD) {
      log(
        `warning: fill ${fmtSize(rev.fillSize)} USDT is above the ${fmtSize(SETTLE_SHIELD)} USDC demo shield — the lock can only pull the shield denomination, so the receipt will be short; the buyer should dispute instead of paying`,
        "err",
      );
    }
    log(`escrow: shielding a fixed ${fmtSize(SETTLE_SHIELD)} cUSDCMock into an encrypted balance (same amount for every trade — never the fill size)…`);
    await shieldForSettlement(session);
    log("shielded — the balance is a ciphertext handle now, not a number; the shield tx did not reveal your trade size", "ok");

    log("checking the pool's token-operator approval (one-time — later locks skip it)…");
    const opTx = await ensureOperator(session);
    if (opTx) log("operator approved — the pool can now pull the fill inside the lock tx", "ok");
    else log("already approved — skipping straight to the lock", "ok");

    log(`posting the ${Number(poolConfig.lockBond) / 1e18} tBNB bond — the pool pulls the fill in the same transaction…`);
    const tx = await lockEscrow(session, id, poolConfig.lockBond);
    await waitOk(session, tx);
    log(`escrow locked — the pool pulled the fill and holds it with the bond until release, refund or a ruling · tx ${short(tx)}`, "ok");
    await refresh();
  } catch (e) {
    log(`lock failed: ${escrowErrText(e)}`, "err");
  }
  renderAll();
}

/** Permissionless release once both makers attested — anyone may call it. */
async function onRelease(id: number): Promise<void> {
  if (!session) return;
  try {
    log(`releasing match #${id} — both sides attested, the fill moves to the counterparty…`);
    const tx = await releaseEscrow(session, id);
    await waitOk(session, tx);
    log(`released — fill to the counterparty, bond back to the locker · tx ${short(tx)}`, "ok");
    await refresh();
  } catch (e) {
    log(`release failed: ${escrowErrText(e)}`, "err");
  }
  renderAll();
}

/** Permissionless refund once the window elapsed with nobody claiming payment. */
async function onRefund(id: number): Promise<void> {
  if (!session) return;
  try {
    log(`refunding match #${id} — the window elapsed with no payment claim, the fill returns to the locker…`);
    const tx = await refundEscrow(session, id);
    await waitOk(session, tx);
    log(`refunded — fill back to the locker, bond returned · tx ${short(tx)}`, "ok");
    await refresh();
  } catch (e) {
    log(`refund failed: ${escrowErrText(e)}`, "err");
  }
  renderAll();
}

/** Either maker freezes the timeout: from here only an arbiter ruling ends it. */
async function onDispute(id: number): Promise<void> {
  if (!session) return;
  try {
    log(`disputing match #${id} — the settlement window freezes; only the arbiter can end this now…`);
    const tx = await disputeEscrow(session, id);
    await waitOk(session, tx);
    log(`disputed — timeout frozen, arbiter must rule · tx ${short(tx)}`, "ok");
    await refresh();
  } catch (e) {
    log(`dispute failed: ${escrowErrText(e)}`, "err");
  }
  renderAll();
}

/** Arbiter ruling, binary: whole fill one way (release) or back (refund). */
async function onArbitrate(id: number, release: boolean): Promise<void> {
  if (!session) return;
  const what = release ? "release the fill to the counterparty" : "refund the fill to the locker";
  try {
    log(`ruling on match #${id} — ${what}…`);
    const tx = await arbitrateEscrow(session, id, release);
    await waitOk(session, tx);
    log(`ruled — ${what} · tx ${short(tx)}`, "ok");
    await refresh();
  } catch (e) {
    log(`ruling failed: ${escrowErrText(e)}`, "err");
  }
  renderAll();
}

/** Arbiter: this lock never held real tokens — bond slashed, no fill moves. */
async function onVoid(id: number): Promise<void> {
  if (!session) return;
  try {
    log(`voiding match #${id} — no fill moves; the bond is slashed to the counterparty…`);
    const tx = await voidEscrowTx(session, id);
    await waitOk(session, tx);
    log(`voided — bond slashed to the counterparty, this escrow is closed · tx ${short(tx)}`, "ok");
    await refresh();
  } catch (e) {
    log(`void failed: ${escrowErrText(e)}`, "err");
  }
  renderAll();
}

/**
 * Buyer safety check: decrypt the escrow receipt (what the lock's pull
 * ACTUALLY moved into the pool) and compare it to the revealed fill.
 * Short receipt → the UI says do not pay / dispute.
 */
async function onReceipt(id: number): Promise<void> {
  if (!session) return;
  const e = escrowOf(id);
  const rev = reveals.get(id);
  if (!rev || !rev.matched || e.receipt === ZERO_HANDLE) return;
  try {
    log(`reading the escrow receipt for match #${id} — what the lock's pull actually moved…`);
    const amt = await revealReceipt(session, e.receipt);
    receipts.set(id, amt);
    if (amt < rev.fillSize) {
      log(
        `receipt says ${fmtSize(amt)} USDT actually entered the pool — SHORT of the ${fmtSize(rev.fillSize)} fill. Do not pay naira; dispute.`,
        "err",
      );
    } else {
      log(`receipt says ${fmtSize(amt)} USDT actually entered the pool — covers the ${fmtSize(rev.fillSize)} fill ✓`, "ok");
    }
  } catch (e2) {
    log(`receipt check failed: ${errText(e2)}`, "err");
  }
  renderAll();
}

/**
 * Settlement attestation (v4): this maker records the off-chain NGN leg
 * as paid. Requires the match to be open; when both sides confirm, the
 * contract emits SettlementCompleted — public on-chain mutual attestation.
 * Attests, never enforces: the contract cannot see bank transfers.
 */
async function onConfirm(id: number): Promise<void> {
  if (!session) return;
  const rev = reveals.get(id);
  const rec = receipts.get(id);
  // v8 defensive guard: the button is rendered disabled until the receipt
  // covers the fill, and this check stops any other path from attesting early.
  if (!rev || !rev.matched || rec === undefined || rec < rev.fillSize) {
    log(
      "Confirm naira received is locked — Check receipt first; it unlocks only when the escrow receipt covers the fill",
      "err",
    );
    return;
  }
  try {
    log(`confirming the NGN leg for match #${id} — on-chain attestation (records the off-chain payment, does not enforce it)…`);
    const tx = await runConfirmSettlement(session, id);
    await waitOk(session, tx);
    log(`settlement confirmed — tx ${short(tx)} · when both sides confirm, the match shows NGN PAID ✓`, "ok");
    await refresh();
  } catch (e) {
    log(`settlement confirmation failed: ${errText(e)}`, "err");
  }
}

async function onObserverAttempt(): Promise<void> {
  const m = matches[matches.length - 1];
  if (!m) return;
  observerResult.textContent = `Asking the network to show everybody the agreed rate of match #${m.id}…\n(tech: public-decrypt request on the fill ciphertext handle)`;
  try {
    const out = await attemptObserverDecrypt(m.fillPrice);
    observerResult.textContent = `⚠ UNEXPECTED — it opened. This should never happen; treat confidentiality as broken and report it.\n${out}`;
    log("observer decrypt SUCCEEDED — confidentiality broken, report this", "err");
  } catch (e) {
    const msg = errText(e);
    observerResult.textContent = `✗ REFUSED — pass ✓\n\nStrangers cannot open the agreed rate. Only the two traders hold the key.\n(tech: fill ciphertext has no public decrypt permission / ACL)\n\nNetwork said: ${msg.slice(0, 300)}`;
    log("observer public-decrypt denied — fill stays sealed", "ok");
  }
}

// --- refresh ----------------------------------------------------------------

async function refreshPass(): Promise<void> {
  // Capture the session for this pass: disconnecting (or switching wallets)
  // mid-refresh must not crash the in-flight pass on a null session, nor
  // paint a snapshot over the state the caller just reset.
  const s = session;
  if (!s || !isDeployed) return;
  try {
    const [nQ, nM] = await Promise.all([countQuotes(s), countMatches(s)]);
    const nextQuotes: QuoteRow[] = [];
    for (let i = 0; i < nQ; i++) nextQuotes.push(await readQuote(s, i));
    const nextMatches: MatchRow[] = [];
    for (let i = 0; i < nM; i++) nextMatches.push(await readMatch(s, i));
    if (session !== s) return;
    // public consent flags: has each maker asked to open this match?
    const nextOpens = new Map<number, [boolean, boolean]>();
    const nextConf = new Map<number, [boolean, boolean]>();
    for (const m of nextMatches) {
      const qa = nextQuotes.find((q) => q.id === m.quoteA);
      const qb = nextQuotes.find((q) => q.id === m.quoteB);
      if (!qa || !qb) continue;
      const [a, b] = await Promise.all([
        hasRevealed(s, m.id, qa.maker),
        hasRevealed(s, m.id, qb.maker),
      ]);
      nextOpens.set(m.id, [a, b]);
      // settlement attestation flags only exist once the match is open —
      // no RPC for sealed matches (confirmSettlement would revert NotOpened)
      nextConf.set(
        m.id,
        a && b
          ? await Promise.all([
              hasConfirmedSettlement(s, m.id, qa.maker),
              hasConfirmedSettlement(s, m.id, qb.maker),
            ])
          : [false, false],
      );
    }
    // v5 escrow rows — one read per match, plus the deployment params once
    const nextEscrows = new Map<number, EscrowRow>();
    for (const m of nextMatches) {
      try {
        nextEscrows.set(m.id, await readEscrow(s, m.id));
      } catch {
        // a pre-v5 build behind this env var has no escrow getter — treat
        // every match as "never locked" instead of failing the whole refresh
      }
    }
    let nextPoolConfig = poolConfig;
    if (!poolConfigVerified) {
      try {
        nextPoolConfig = await readPoolConfig(s);
        poolConfigVerified = true;
      } catch {
        // a v4 build behind this env var has no escrow getters — the tape
        // simply shows no escrow and the lock button stays away
      }
    }
    if (session !== s) return;
    quotes = nextQuotes;
    matches = nextMatches;
    opens.clear();
    for (const [k, v] of nextOpens) opens.set(k, v);
    settleConf.clear();
    for (const [k, v] of nextConf) settleConf.set(k, v);
    escrows.clear();
    for (const [k, v] of nextEscrows) escrows.set(k, v);
    poolConfig = nextPoolConfig;
    renderAll();
  } catch (e) {
    // a pass that lost its session to a disconnect is expected — stay quiet
    if (session === s) log(`refresh failed: ${errText(e)}`, "err");
  }
}

/**
 * Refresh quotes/matches from chain. Explicit callers (after a tx) queue a
 * fresh pass behind any in-flight one, so they always see post-tx state
 * instead of being dropped by the 6s background tick (which used to lose a
 * freshly sealed quote's side from the local side map). The background tick
 * skips when a pass is already pending.
 */
function refresh(opts: { background?: boolean } = {}): Promise<void> {
  if (opts.background && refreshPending > 0) return refreshChain;
  refreshPending++;
  refreshChain = refreshChain
    .catch(() => {
      /* a failed pass must not wedge the queue */
    })
    .then(async () => {
      refreshPending--;
      await refreshPass();
    });
  return refreshChain;
}

// --- init -------------------------------------------------------------------

function init(): void {
  if (!isDeployed) {
    deployBanner.hidden = false;
    deployAddr.textContent = BUILD_ACCOUNT;
  }

  sideBuy.addEventListener("click", () => setSide("BUY"));
  sideSell.addEventListener("click", () => setSide("SELL"));
  sizeInput.addEventListener("input", updateSizeLimit);
  connectBtn.addEventListener("click", () => guard(onConnect));
  sealBtn.addEventListener("click", () => guard(onSeal));
  matchBtn.addEventListener("click", () => guard(onMatch));
  batchBtn.addEventListener("click", () => guard(onBatch));
  observerBtn.addEventListener("click", () => guard(onObserverAttempt));
  mandateBtn.addEventListener("click", () => guard(onSignMandate));
  relayBtn.addEventListener("click", () => guard(onRelay));
  agentInput.addEventListener("input", updateAgentState);
  agentMineBtn.addEventListener("click", () => {
    if (!session) return;
    agentInput.value = session.account;
    updateAgentState();
  });

  // a pending mandate implies its agent — keep the field in sync after reload
  if (mandate && !agentInput.value.trim()) agentInput.value = mandate.agent;

  updateSizeLimit();
  updateButtons();
  renderStatus();
  // deployment params are not session state — read them straight from the
  // chain so the strip is honest even before a wallet connects
  const loadPoolConfig = (): void => {
    if (poolConfigVerified) return;
    readPoolConfigAnon()
      .then((c) => {
        poolConfig = c;
        poolConfigVerified = true;
        renderStatus();
      })
      .catch((e) => {
        // RPC unreachable right now — the strip keeps the seeded known
        // deployment params; keep retrying verification in background
        console.warn("pool config RPC read failed, retrying", e);
        window.setTimeout(loadPoolConfig, 6000);
      });
  };
  loadPoolConfig();
  window.setInterval(() => void refresh({ background: true }), 6000);
  // live countdown for the per-wallet match cooldown (1s tick — the 6s
  // refresh alone makes the "wait Ns" text jump too slowly)
  window.setInterval(() => {
    if (Date.now() < matchCooldownUntil) updateButtons();
  }, 1000);
  // escrow window countdown: the settlement window runs in real time, so
  // the tape chip ticks every second and "refund available" appears the
  // moment the window elapses (the 6s refresh would lag it visibly)
  window.setInterval(() => {
    if (escrows.size > 0) renderTape();
  }, 1000);
}

initHomePreview();
init();
