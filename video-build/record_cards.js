// Records each designed scene in cards.html to webm + a still PNG.
//   node record_cards.js
const { chromium } = require("playwright-core");
const path = require("path");
const fs = require("fs");

const EDGE = "C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe";
const CARDS = "file:///" + path.join(__dirname, "cards.html").replace(/\\/g, "/");
const OUT = path.join(__dirname, "out");
const TAKES = path.join(OUT, "takes");
const SHOTS = path.join(OUT, "shots");

const SCENES = [
  { hash: "hook", dur: 9000 },
  { hash: "agent", dur: 9500 },
  { hash: "honesty", dur: 7500 },
  { hash: "end", dur: 15000 },
];

// optional: node record_cards.js <hash> [dur_ms] — record one scene only
const only = process.argv[2];
const onlyDur = process.argv[3] ? Number(process.argv[3]) : null;
const scenes = only
  ? SCENES.map((s) =>
      s.hash === only ? { ...s, dur: onlyDur ?? s.dur } : s
    ).filter((s) => s.hash === only)
  : SCENES;

const HOLD = (ms) => new Promise((r) => setTimeout(r, ms));

(async () => {
  fs.mkdirSync(TAKES, { recursive: true });
  fs.mkdirSync(SHOTS, { recursive: true });
  const browser = await chromium.launch({ executablePath: EDGE, headless: true });

  for (const s of scenes) {
    const ctx = await browser.newContext({
      viewport: { width: 1920, height: 1080 },
      deviceScaleFactor: 1,
      recordVideo: { dir: TAKES, size: { width: 1920, height: 1080 } },
    });
    const page = await ctx.newPage();
    await page.goto(`${CARDS}#${s.hash}`, { waitUntil: "load" });
    await HOLD(1200); // fonts + first frames
    await HOLD(s.dur);
    await page.screenshot({ path: path.join(SHOTS, `card-${s.hash}.png`) }); // settled state
    const v = page.video();
    await ctx.close();
    const file = await v.path();
    const dest = path.join(TAKES, `card-${s.hash}.webm`);
    fs.renameSync(file, dest);
    console.log(`card ${s.hash}: ${dest}`);
  }
  await browser.close();
  console.log("CARDS_DONE");
})().catch((e) => {
  console.error("FAILED:", e.message.slice(0, 400));
  process.exit(1);
});
