// Purpose tabs + last-prototype animation ported faithfully (hero particle
// field, scramble masks, 6-step Amina/Bola sim, escrow timeline).
// Prototype ids are pz-prefixed in markup; timings/copy match the prototype.
type TabName = "home" | "trade" | "privacy" | "proof";
const tabHashes: Record<TabName, string> = { home: "#home", trade: "#trade-room", privacy: "#story", proof: "#proof" };
function tabFromHash(hash: string): TabName {
  if (["#trade-room", "#composerPanel", "#matchPanel", "#quotesPanel", "#tapePanel", "#agentPanel", "#activityPanel"].includes(hash)) return "trade";
  if (["#story", "#observerPanel", "#privacy"].includes(hash)) return "privacy";
  if (hash === "#proof") return "proof";
  return "home";
}
const $ = <T extends HTMLElement = HTMLElement>(id: string) => document.getElementById(id) as T | null;

export function initHomePreview(): void {
  const reduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  const panels = [...document.querySelectorAll<HTMLElement>("[data-tab-panel]")];
  const tabButtons = [...document.querySelectorAll<HTMLButtonElement>("[data-tab-target]")];
  let activeTab: TabName = tabFromHash(window.location.hash);
  const setTab = (tab: TabName, opts: { scroll?: boolean; pushHash?: boolean } = {}) => {
    activeTab = tab;
    document.body.dataset.activeTab = tab;
    panels.forEach((p) => { const on = p.dataset.tabPanel === tab; p.hidden = !on; p.classList.toggle("tab-active", on); });
    tabButtons.forEach((b) => { const on = b.dataset.tabTarget === tab; b.classList.toggle("active", on); b.setAttribute("aria-selected", String(on)); });
    document.querySelectorAll<HTMLElement>(".nav-links [data-tab-link]").forEach((a) => { const on = a.dataset.tabLink === tab; a.classList.toggle("active", on); if (on) a.setAttribute("aria-current", "page"); else a.removeAttribute("aria-current"); });
    if (opts.pushHash) history.replaceState(null, "", tabHashes[tab]);
    if (opts.scroll) window.scrollTo({ top: 0, behavior: reduced ? "auto" : "smooth" });
    document.dispatchEvent(new CustomEvent("zaku:tab", { detail: tab }));
  };
  tabButtons.forEach((b) => b.addEventListener("click", () => setTab((b.dataset.tabTarget as TabName) || "home", { scroll: true, pushHash: true })));
  document.querySelectorAll<HTMLElement>("[data-tab-link]").forEach((el) => el.addEventListener("click", (e) => { e.preventDefault(); setTab((el.dataset.tabLink as TabName) || "home", { scroll: true, pushHash: true }); }));
  document.querySelectorAll<HTMLElement>("[data-scroll-target]").forEach((el) => el.addEventListener("click", (e) => {
    e.preventDefault();
    $(el.dataset.scrollTarget || "")?.scrollIntoView({ behavior: reduced ? "auto" : "smooth", block: "start" });
  }));
  window.addEventListener("hashchange", () => setTab(tabFromHash(window.location.hash)));
  setTab(activeTab);

  /* entrance reveals (prototype inview) */
  const inview = new IntersectionObserver((es) => es.forEach((e) => { if (e.isIntersecting) { e.target.classList.add("inview"); inview.unobserve(e.target); } }), { threshold: 0.12 });
  document.querySelectorAll(".pz section, .pz header").forEach((s) => inview.observe(s));

  /* hero canvas: encrypted particle field (prototype, 46 desktop / 20 mobile) */
  const canvas = $<HTMLCanvasElement>("pz-field");
  if (canvas && !reduced) {
    const ctx = canvas.getContext("2d")!;
    let W = 0, H = 0, pts: any[] = []; const mouse = { x: -9999, y: -9999 };
    const glyphs = "01₦$#%&*+=<>/?";
    const resize = () => {
      const r = canvas.parentElement!.getBoundingClientRect();
      W = canvas.width = Math.min(r.width, 1600); H = canvas.height = r.height;
      const n = W < 640 ? 20 : 46; pts = [];
      for (let i = 0; i < n; i++) pts.push({ x: Math.random() * W, y: Math.random() * H, vx: (Math.random() - .5) * .32, vy: (Math.random() - .5) * .32, r: Math.random() * 1.7 + .8, g: glyphs[Math.floor(Math.random() * glyphs.length)], glyph: Math.random() < .16, a: Math.random() * .26 + .16 });
    };
    resize(); window.addEventListener("resize", resize);
    canvas.parentElement!.addEventListener("pointermove", (e) => { const r = canvas.getBoundingClientRect(); mouse.x = (e.clientX - r.left) * (W / r.width); mouse.y = e.clientY - r.top; });
    canvas.parentElement!.addEventListener("pointerleave", () => { mouse.x = -9999; });
    let running = true;
    new IntersectionObserver((en) => { running = en[0].isIntersecting; }).observe(canvas);
    const loop = () => {
      requestAnimationFrame(loop);
      if (!running || document.hidden) return;
      ctx.clearRect(0, 0, W, H);
      for (const p of pts) {
        const dx = p.x - mouse.x, dy = p.y - mouse.y, d2 = dx * dx + dy * dy;
        if (d2 < 13000) { const d = Math.sqrt(d2) || 1; p.x += dx / d * 1.4; p.y += dy / d * 1.4; }
        p.x += p.vx; p.y += p.vy;
        if (p.x < 0 || p.x > W) p.vx *= -1;
        if (p.y < 0 || p.y > H) p.vy *= -1;
        p.x = Math.max(0, Math.min(W, p.x)); p.y = Math.max(0, Math.min(H, p.y));
        if (p.glyph) { ctx.font = "12px 'IBM Plex Mono',monospace"; ctx.fillStyle = `rgba(240,185,11,${p.a})`; ctx.fillText(p.g, p.x, p.y); if (Math.random() < .004) p.g = glyphs[Math.floor(Math.random() * glyphs.length)]; }
        else { ctx.beginPath(); ctx.arc(p.x, p.y, p.r, 0, 6.283); ctx.fillStyle = `rgba(245,242,233,${p.a})`; ctx.fill(); }
      }
    };
    loop();
  }

  /* scramble masked values (prototype) */
  const CHARS = "₦$#%&*+=<>?/01";
  const scrambleEl = (el: HTMLElement, finalText: string, dur: number) => {
    if (reduced) { el.textContent = finalText; return; }
    let start: number | null = null;
    const frame = (ts: number) => {
      if (!start) start = ts;
      const t = Math.min(1, (ts - start) / dur); let out = "";
      for (let i = 0; i < finalText.length; i++) { const c = finalText[i]; out += (c === " " || c === "," || c === "." || c === "₦" || t > (i + 1) / finalText.length) ? c : CHARS[Math.floor(Math.random() * CHARS.length)]; }
      el.textContent = out;
      if (t < 1) requestAnimationFrame(frame); else el.textContent = finalText;
    };
    requestAnimationFrame(frame);
  };
  if (!reduced) document.querySelectorAll<HTMLElement>(".pz .scramble").forEach((el, i) => setTimeout(() => scrambleEl(el, el.dataset.text || "", 750), 500 + i * 180));

  /* trade simulation (prototype steps, bubbles, dwell) */
  const sim = $("pz-sim"); if (!sim) return;
  const capStep = $("pz-capStep")!, capText = $("pz-capText")!, coreLabel = $("pz-coreLabel")!;
  const trackFill = $("pz-trackFill")!, playBtn = $<HTMLButtonElement>("pz-playBtn")!;
  const playLabel = $("pz-playLabel")!, playIcon = $("pz-playIcon")!;
  const stepBtns = [...document.querySelectorAll<HTMLButtonElement>("#pz-stepBtns button")];
  const termRate = $("pz-termRate")!, termAmt = $("pz-termAmt")!, termTotal = $("pz-termTotal")!;
  const revealLabel = $("pz-revealLabel")!, revealStatus = $("pz-revealStatus")!, viewBadge = $("pz-viewBadge")!;
  const cardTerms = [...document.querySelectorAll<HTMLElement>(".pz [data-term]")];
  const sealTags = [...document.querySelectorAll<HTMLElement>(".pz [data-sealtag]")];
  const bubbleA = $("pz-bubbleA"), bubbleB = $("pz-bubbleB");
  const BUBBLES = [["Ready when you are", "Looking to buy"], ["Oya — sealing my rate", "Sealing mine too"], ["Watching the match…", "Any match yet?"], ["Match don land!", "₦1,548 — agreed"], ["USDT locked, no shaking", "Lock checked · naira sent"], ["Done and dusted ✓", "500 USDT received"]];
  const STEPS = [
    { k: "Ready", core: "Waiting to seal", cap: "Two sealed envelopes.", status: "Not matched yet" },
    { k: "Step 1 · Seal", core: "Sealing offers", cap: "Sealed. <b>No numbers.</b>", status: "Offers sealed" },
    { k: "Step 2 · Match", core: "Checking, not opening", cap: "Checked — <b>not opened.</b>", status: "Checking privately" },
    { k: "Step 3 · Reveal", core: "Match found", cap: "Match! <b>500 USDT · ₦1,548</b>", status: "Matched — traders only" },
    { k: "Step 4 · Escrow", core: "Crypto locked", cap: "<b>Locked.</b> Bola sends <b>₦774,000</b>.", status: "Locked · naira sent" },
    { k: "Step 5 · Release", core: "Settled", cap: "<b>Released.</b> Done.", status: "Released · complete" },
  ];
  const DWELL = [1500, 2700, 3000, 2900, 2900, 4000];
  let step = 0, playing = false, timer: number | undefined;
  let autoMode = !reduced, manualHold = false, inView = false;
  const autoState = $("pz-autoState");
  const isObserver = () => document.querySelector(".pz")?.getAttribute("data-view") === "observer";

  const renderTerms = (animate: boolean) => {
    const revealed = step >= 3 && !isObserver();
    const vals = revealed ? { rate: "₦1,548", amt: "500 USDT", total: "₦774,000" } : { rate: "₦ •,•••", amt: "••• USDT", total: "₦ •••,•••" };
    ([[termRate, vals.rate], [termAmt, vals.amt], [termTotal, vals.total]] as [HTMLElement, string][]).forEach(([el, v]) => {
      el.classList.toggle("masked", !revealed);
      if (animate) scrambleEl(el, v, 800); else el.textContent = v;
    });
    cardTerms.forEach((el) => {
      const kind = el.dataset.term;
      const txt = kind === "amt" ? (revealed ? "500 USDT" : "••• USDT") : kind === "rate-a" ? (revealed ? "≤ ₦1,548" : "₦ •,•••") : (revealed ? "≥ ₦1,548" : "₦ •,•••");
      el.classList.toggle("masked", !revealed);
      if (animate) scrambleEl(el, txt, 700); else el.textContent = txt;
    });
    sealTags.forEach((t) => { t.textContent = step >= 3 ? (isObserver() ? "Sealed to you" : "Opened for traders") : "Sealed"; });
    revealLabel.textContent = isObserver() ? "Visible to strangers" : "Visible to Amina & Bola only";
    revealStatus.innerHTML = "Status<br><b>" + (isObserver() && step >= 3 ? "Sealed — cannot decrypt" : STEPS[step].status) + "</b>";
    viewBadge.textContent = isObserver() ? "You: a stranger" : "You: Amina & Bola";
    if (bubbleA && bubbleB) { bubbleA.textContent = BUBBLES[step][0]; bubbleB.textContent = BUBBLES[step][1]; }
  };
  const syncControls = () => {
    playLabel.textContent = playing ? "Pause" : step >= 5 ? "Replay" : step === 0 ? "Play" : "Resume";
    playIcon.innerHTML = playing
      ? '<rect x="6" y="5" width="4.5" height="14" rx="1.2"/><rect x="13.5" y="5" width="4.5" height="14" rx="1.2"/>'
      : '<path d="M7 4.8v14.4c0 .9 1 1.5 1.8 1L20 13a1.2 1.2 0 0 0 0-2L8.8 3.8C8 3.3 7 3.9 7 4.8Z"/>';
    if (autoState) {
      autoState.textContent = reduced ? "Manual" : playing ? "Auto" : manualHold ? "Paused" : "Ready";
      autoState.classList.toggle("is-auto", playing && !reduced);
    }
    sim.dataset.auto = playing ? "on" : "off";
  };
  const goTo = (n: number, animate = true) => {
    step = Math.max(0, Math.min(5, n));
    sim.dataset.step = String(step);
    capStep.textContent = STEPS[step].k;
    capText.innerHTML = STEPS[step].cap;
    coreLabel.textContent = STEPS[step].core;
    trackFill.style.width = (step / 5 * 100) + "%";
    stepBtns.forEach((b) => { const g = +(b.dataset.goto || 0); b.classList.toggle("on", g === step); b.classList.toggle("done", g < step); });
    renderTerms(animate);
    capText.classList.remove("cap-in"); void capText.offsetWidth; capText.classList.add("cap-in");
    syncControls();
  };
  const clearTimer = () => { if (timer) clearTimeout(timer); timer = undefined; };
  const stopPlay = () => { playing = false; clearTimer(); syncControls(); };
  const schedule = (ms: number) => { clearTimer(); timer = window.setTimeout(advance, ms); };
  const advance = () => {
    if (!playing) return;
    if (step >= 5) { if (!autoMode || reduced) { stopPlay(); return; } goTo(0); schedule(DWELL[0]); return; }
    goTo(step + 1); schedule(reduced ? 1900 : DWELL[step]);
  };
  const startPlay = (fromStep?: number) => {
    if (typeof fromStep === "number") goTo(fromStep, false); else if (step >= 5) goTo(0, false);
    playing = true; syncControls(); schedule(step === 0 ? 350 : reduced ? 900 : 1400);
  };
  playBtn.addEventListener("click", () => {
    if (playing) { autoMode = false; manualHold = true; stopPlay(); return; }
    autoMode = !reduced; manualHold = false; startPlay(step >= 5 ? 0 : undefined);
  });
  stepBtns.forEach((b) => b.addEventListener("click", () => { autoMode = false; manualHold = true; stopPlay(); goTo(+(b.dataset.goto || 0)); syncControls(); }));
  $("pz-watchBtn")?.addEventListener("click", () => {
    autoMode = !reduced; manualHold = false;
    setTimeout(() => { if (!playing) startPlay(step >= 5 ? 0 : undefined); }, reduced ? 50 : 800);
  });
  new IntersectionObserver((en) => {
    inView = en[0].isIntersecting;
    if (inView) { if (autoMode && !playing && !document.hidden) setTimeout(() => { if (inView && autoMode && !playing) startPlay(); }, 250); }
    else if (playing) { playing = false; clearTimer(); syncControls(); }
  }, { threshold: 0.08, rootMargin: "0px 0px -4% 0px" }).observe(sim);
  document.addEventListener("visibilitychange", () => {
    if (document.hidden && playing) { playing = false; clearTimer(); syncControls(); }
    else if (inView && autoMode && !playing) startPlay();
  });
  const vT = $("pz-viewTrader")!, vO = $("pz-viewObserver")!;
  const setView = (v: string) => {
    document.querySelectorAll(".pz").forEach((el) => el.setAttribute("data-view", v));
    vT.setAttribute("aria-pressed", String(v === "trader"));
    vO.setAttribute("aria-pressed", String(v === "observer"));
    renderTerms(true);
  };
  vT.addEventListener("click", () => setView("trader"));
  vO.addEventListener("click", () => setView("observer"));
  /* converging pulses (prototype premium pass) */
  const simDuel = document.querySelector(".pz .sim-duel");
  if (simDuel) {
    ["beam beam-l", "beam beam-r"].forEach((cls) => { const b = document.createElement("div"); b.className = cls; b.setAttribute("aria-hidden", "true"); simDuel.insertBefore(b, simDuel.firstChild); });
    ["pulse-dot pulse-l", "pulse-dot pulse-r"].forEach((cls) => { const d = document.createElement("span"); d.className = cls; d.setAttribute("aria-hidden", "true"); simDuel.appendChild(d); });
  }
  goTo(0, false); syncControls();

  /* escrow timeline (prototype) */
  const ESCROW = [
    { t: "Locked", d: "Locked first." }, { t: "Checked", d: "On-chain check." },
    { t: "Sent", d: "₦774,000 by bank." }, { t: "Confirmed", d: "Both confirm." },
    { t: "Released", d: "To Bola. Or refund." },
  ];
  const icons = [
    '<rect x="5" y="11" width="14" height="9" rx="2"/><path d="M8 11V8a4 4 0 0 1 8 0v3"/>',
    '<circle cx="11" cy="11" r="6.5"/><path d="m16 16 4.5 4.5"/>',
    '<path d="M4 7h13M13 3.5 16.5 7 13 10.5M20 17H7M11 13.5 7.5 17 11 20.5"/>',
    '<path d="m4.5 12.5 5 5L19.5 7"/>',
    '<path d="M12 3v10M7.5 9 12 13.5 16.5 9"/><path d="M4 17v2.5A1.5 1.5 0 0 0 5.5 21h13A1.5 1.5 0 0 0 20 19.5V17"/>',
  ];
  const nodesEl = $("pz-escrowNodes"), fill = $("pz-escrowFill");
  if (nodesEl && fill) {
    ESCROW.forEach((s, i) => {
      const b = document.createElement("button");
      b.type = "button"; b.className = "enode"; b.setAttribute("aria-label", `Stage ${i + 1}: ${s.t}`);
      b.innerHTML = `<span class="ball"><svg width="23" height="23" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${icons[i]}</svg></span><span class="lbl">${s.t}</span>`;
      b.addEventListener("click", () => selectEscrow(i));
      nodesEl.appendChild(b);
    });
    const enodes = [...nodesEl.children] as HTMLElement[];
    const selectEscrow = (i: number) => {
      enodes.forEach((n, j) => { n.classList.toggle("lit", j <= i); n.classList.toggle("sel", j === i); });
      fill.style.width = (i / (ESCROW.length - 1)) * 100 + "%"; fill.style.height = "100%";
      $("pz-dNum")!.textContent = "0" + (i + 1);
      $("pz-dTitle")!.textContent = ESCROW[i].t;
      $("pz-dText")!.textContent = ESCROW[i].d;
    };
    selectEscrow(0);
    let escrowSeen = false;
    const line = $("pz-escrowLine");
    if (line) new IntersectionObserver((en, obs) => {
      if (en[0].isIntersecting && !escrowSeen) {
        escrowSeen = true; obs.disconnect();
        if (reduced) { selectEscrow(4); return; }
        let i = 0; const next = () => { selectEscrow(i); if (i < 4) { i++; setTimeout(next, 850); } }; next();
      }
    }, { threshold: 0.4 }).observe(line);
  }
}
