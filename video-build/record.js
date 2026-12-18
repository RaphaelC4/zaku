// Zaku — demo footage recorder.
// Drives the real flow on the real chain in headless Edge, records video,
// and screenshots each money shot. One context = one continuous take.
//
// Sync strategy: quote ids come from the CHAIN (quoteCount via RPC), never
// from a possibly-stale client table; the UI row is then waited on for
// framing only. Buttons are waited on for :not([disabled]) before clicking.
//
//   node record.js [takeName]
const { chromium } = require("playwright-core");
const path = require("path");
const fs = require("fs");

const EDGE = "C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe";
const BASE = "http://localhost:5173";
const OUT = path.join(__dirname, "out");
const TAKES = path.join(OUT, "takes");
const SHOTS = path.join(OUT, "shots");
const take = process.argv[2] || `take-${Date.now()}`;

const { createPublicClient, http } = require(path.join(__dirname, "..", "demo", "node_modules", "viem"));
const ZAKU = fs
  .readFileSync(path.join(__dirname, "..", "demo", ".env"), "utf8")
  .match(/VITE_ZAKU_ADDRESS=(0x[0-9a-fA-F]{40})/)[1];
const RPC = "https://bsc-testnet-rpc.publicnode.com";
const client = createPublicClient({ transport: http(RPC) });
const ABI = [
  { name: "quoteCount", inputs: [], outputs: [{ type: "uint256" }], stateMutability: "view", type: "function" },
  { name: "matchCount", inputs: [], outputs: [{ type: "uint256" }], stateMutability: "view", type: "function" },
];

async function chainMatchCount(attempt = 0) {
  try {
    const n = await client.readContract({ address: ZAKU, abi: ABI, functionName: "matchCount" });
    return Number(n);
  } catch (e) {
    if (attempt < 3) return chainMatchCount(attempt + 1);
    throw e;
  }
}

async function waitChainMatchCountAtLeast(n, timeoutMs = 120000) {
  const t0 = Date.now();
  for (;;) {
    if ((await chainMatchCount()) >= n) return;
    if (Date.now() - t0 > timeoutMs) throw new Error(`chain matchCount never reached ${n}`);
    await HOLD(3000);
  }
}

async function chainQuoteCount(attempt = 0) {
  try {
    const n = await client.readContract({ address: ZAKU, abi: ABI, functionName: "quoteCount" });
    return Number(n);
  } catch (e) {
    if (attempt < 3) return chainQuoteCount(attempt + 1);
    throw e;
  }
}

async function waitChainCountAtLeast(n, timeoutMs = 120000) {
  const t0 = Date.now();
  for (;;) {
    if ((await chainQuoteCount()) >= n) return;
    if (Date.now() - t0 > timeoutMs) throw new Error(`chain count never reached ${n}`);
    await HOLD(3000);
  }
}

const HOLD = (ms) => new Promise((r) => setTimeout(r, ms));

async function waitText(page, text, timeout = 120000) {
  await page.waitForFunction((t) => document.body.innerText.includes(t), text, { timeout });
}

async function waitEnabled(page, sel, timeout = 60000) {
  await page.waitForFunction(
    (s) => {
      const el = document.querySelector(s);
      return el && !el.disabled;
    },
    sel,
    { timeout }
  );
}

async function waitRow(page, id, timeout = 40000) {
  await page.waitForFunction(
    (want) =>
      [...document.querySelectorAll("#quoteList tr")].some(
        (r) => r.querySelector("td")?.textContent?.trim() === `#${want}`
      ),
    id,
    { timeout }
  );
}

async function install(page, which) {
  await page.evaluate(async (w) => {
    await import("/harness/inject.js");
    await window.__zakuInstall(w);
  }, which);
}

async function connect(page) {
  await page.evaluate(() => document.querySelector("#connectBtn").click());
  await waitText(page, "· connected", 30000);
}

async function scrollTo(page, sel) {
  await page.evaluate((s) => document.querySelector(s)?.scrollIntoView({ behavior: "smooth", block: "start" }), sel);
  await HOLD(900);
}

async function seal(page, side, rate, size) {
  await scrollTo(page, "#composerPanel");
  await waitEnabled(page, "#sealBtn");
  await page.evaluate(
    ({ side, rate, size }) => {
      document.querySelector(side === "BUY" ? "#sideBuy" : "#sideSell").click();
      document.querySelector("#rateInput").value = rate;
      document.querySelector("#sizeInput").value = size;
      document.querySelector("#sealBtn").click();
    },
    { side, rate, size }
  );
  await waitText(page, "encrypting quote in your browser", 30000);
}

async function shot(page, name) {
  await page.screenshot({ path: path.join(SHOTS, `${name}.png`) });
  console.log(`shot: ${name}`);
}

async function dump(page, label) {
  const log = await page.evaluate(() => document.querySelector("#log")?.innerText.slice(-600));
  console.log(`--- log after ${label} ---\n${log}`);
}

(async () => {
  fs.mkdirSync(TAKES, { recursive: true });
  fs.mkdirSync(SHOTS, { recursive: true });

  const browser = await chromium.launch({
    executablePath: EDGE,
    headless: true,
    args: ["--window-size=1920,1080"],
  });
  const ctx = await browser.newContext({
    viewport: { width: 1920, height: 1080 },
    deviceScaleFactor: 1,
    recordVideo: { dir: TAKES, size: { width: 1920, height: 1080 } },
  });
  const page = await ctx.newPage();
  page.on("console", (m) => {
    if (m.type() === "error" && !m.text().includes("404")) console.log("[page error]", m.text().slice(0, 200));
  });

  try {
    console.log(`== take ${take} ==  pool ${ZAKU}`);

    // 1 — hero
    await page.goto(BASE, { waitUntil: "load" });
    await waitText(page, "stays yours");
    await HOLD(3000);
    await shot(page, "01-hero");

    // 2 — wallet A connects and seals BUY
    await install(page, "A");
    await connect(page);
    await waitEnabled(page, "#sealBtn");
    await HOLD(1500);
    await shot(page, "02-connected");
    const countBeforeA = await chainQuoteCount();
    console.log(`chain quoteCount before A: ${countBeforeA}`);
    await seal(page, "BUY", "1612.40", "100");
    await waitChainCountAtLeast(countBeforeA + 1);
    const idA = countBeforeA;
    await waitText(page, "quote sealed on-chain");
    await waitRow(page, idA);
    console.log(`sealed A as Q${idA}`);
    await scrollTo(page, "#quotesPanel");
    await HOLD(3000);
    await shot(page, "03-sealed-A");

    // 3 — wallet B connects (fresh reload) and seals SELL
    await page.reload({ waitUntil: "load" });
    await install(page, "B");
    await connect(page);
    await waitEnabled(page, "#sealBtn");
    const countBeforeB = await chainQuoteCount();
    console.log(`chain quoteCount before B: ${countBeforeB}`);
    await seal(page, "SELL", "1612.40", "100");
    await waitChainCountAtLeast(countBeforeB + 1);
    const idB = countBeforeB;
    await waitText(page, "quote sealed on-chain");
    await waitRow(page, idB);
    console.log(`sealed B as Q${idB}`);
    await scrollTo(page, "#quotesPanel");
    await HOLD(3000);
    await shot(page, "04-sealed-B");

    // 4 — permissionless match (the two quotes sealed in THIS take)
    const matchBefore = await chainMatchCount();
    console.log(`chain matchCount before match: ${matchBefore}`);
    console.log(`matching Q${idA} x Q${idB}`);
    await scrollTo(page, "#matchPanel");
    await waitEnabled(page, "#matchBtn");
    await page.evaluate(
      ({ a, b }) => {
        document.querySelector("#matchA").value = String(a);
        document.querySelector("#matchB").value = String(b);
        document.querySelector("#matchBtn").click();
      },
      { a: idA, b: idB }
    );
    const matchOutcome = await page
      .waitForFunction(
        () => {
          const t = document.body.innerText;
          if (t.includes("match attempt recorded")) return "ok";
          if (t.includes("match failed")) return "fail";
          return false;
        },
        null,
        { timeout: 90000 }
      )
      .then((h) => h.jsonValue())
      .catch(() => "timeout");
    if (matchOutcome !== "ok") {
      await dump(page, `match(${idA},${idB}) -> ${matchOutcome}`);
      throw new Error(`match ${matchOutcome}`);
    }
    await waitChainMatchCountAtLeast(matchBefore + 1);
    const idM = matchBefore;
    console.log(`sealed match M${idM}`);
    await scrollTo(page, "#tapePanel");
    await HOLD(3500);
    await shot(page, "05-match");

    // 4b — seller OPEN (consent-to-open, step 1 of 2, wallet B)
    await page.reload({ waitUntil: "load" });
    await install(page, "B");
    await connect(page);
    await waitText(page, "OPEN MATCH", 40000);
    await scrollTo(page, "#tapePanel");
    await page.waitForFunction(
      (m) => document.querySelector(`[data-open="${m}"]`) !== null,
      idM,
      { timeout: 30000 }
    );
    await page.evaluate(
      (m) => document.querySelector(`[data-open="${m}"]`).click(),
      idM
    );
    await waitText(page, "open requested", 30000);
    console.log("B opened the match (consent #1)");

    // 5 — buyer OPEN then reveal (wallet A) — the match created in THIS take
    await page.reload({ waitUntil: "load" });
    await install(page, "A");
    await connect(page);
    await waitText(page, "OPEN MATCH", 40000);
    await scrollTo(page, "#tapePanel");
    await page.waitForFunction(
      (m) => document.querySelector(`[data-open="${m}"]`) !== null,
      idM,
      { timeout: 30000 }
    );
    await page.evaluate(
      (m) => document.querySelector(`[data-open="${m}"]`).click(),
      idM
    );
    await waitText(page, "open requested", 30000);
    // A's open completes the consent (B opened in 4b) → reveal appears
    await page.waitForFunction(
      (m) => document.querySelector(`[data-reveal="${m}"]`) !== null,
      idM,
      { timeout: 40000 }
    );
    await page.evaluate(
      (m) => document.querySelector(`[data-reveal="${m}"]`).click(),
      idM
    );
    await waitText(page, "FILLED @");
    await HOLD(4500);
    await shot(page, "06-filled");

    // 6 — observer: public decrypt attempt (the money shot)
    await scrollTo(page, "#observerPanel");
    await waitEnabled(page, "#observerBtn");
    await page.evaluate(() => document.querySelector("#observerBtn").click());
    await waitText(page, "ACCESS DENIED", 60000);
    await HOLD(5000);
    await shot(page, "07-denied");

    // 7 — seller settlement (wallet B), same match
    await page.reload({ waitUntil: "load" });
    await install(page, "B");
    await connect(page);
    await waitText(page, "REVEAL FILL", 40000);
    await scrollTo(page, "#tapePanel");
    await page.waitForFunction(
      (m) => document.querySelector(`[data-reveal="${m}"]`) !== null,
      idM,
      { timeout: 30000 }
    );
    await page.evaluate(
      (m) => document.querySelector(`[data-reveal="${m}"]`).click(),
      idM
    );
    await waitText(page, "FILLED @");
    await HOLD(2000);
    await page.waitForFunction(
      (m) => document.querySelector(`[data-settle="${m}"]`) !== null,
      idM,
      { timeout: 30000 }
    );
    await page.evaluate(
      (m) => document.querySelector(`[data-settle="${m}"]`).click(),
      idM
    );
    await waitText(page, "settled — confidentialTransfer");
    await HOLD(4500);
    await shot(page, "08-settled");

    const video = page.video();
    await ctx.close();
    const file = await video.path();
    const dest = path.join(TAKES, `${take}.webm`);
    fs.renameSync(file, dest);
    console.log(`VIDEO: ${dest}`);
  } catch (e) {
    await dump(page, "failure").catch(() => {});
    await page.screenshot({ path: path.join(SHOTS, "fail.png") }).catch(() => {});
    console.error("FAILED:", e.message.slice(0, 500));
    await ctx.close().catch(() => {});
    process.exitCode = 1;
  } finally {
    await browser.close();
  }
})();
