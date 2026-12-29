// Guided homepage preview + purpose tabs. Kept separate from wallet/protocol
// wiring so the story can autoplay without touching on-chain actions.
const steps = [
  { title: "Seal offers", caption: "Both offers stay hidden.", amina: "Oya — sealing my rate.", bola: "My own is sealed too.", rate: "••••••", amount: "••••••" },
  { title: "Match privately", caption: "Checked, not opened.", amina: "Market no see my hand.", bola: "Zaku is checking quietly.", rate: "••••••", amount: "••••••" },
  { title: "Reveal to traders", caption: "Only Amina and Bola see this.", amina: "Match don land!", bola: "₦1,548 · 500 USDT. Good.", rate: "₦1,548", amount: "500 USDT" },
  { title: "Lock escrow", caption: "Crypto waits for naira confirmation.", amina: "USDT locked. Send naira.", bola: "Receipt checked. Sending ₦774,000.", rate: "₦1,548", amount: "500 USDT" },
  { title: "Release", caption: "Both confirmed. Trade complete.", amina: "Naira received ✓", bola: "Done and dusted ✓", rate: "₦1,548", amount: "500 USDT" },
] as const;

type TabName = "home" | "trade" | "privacy" | "proof";
const tabHashes: Record<TabName, string> = {
  home: "#home",
  trade: "#trade-room",
  privacy: "#story",
  proof: "#proof",
};

function tabFromHash(hash: string): TabName {
  if (hash === "#trade-room" || hash === "#composerPanel" || hash === "#matchPanel" || hash === "#quotesPanel" || hash === "#tapePanel" || hash === "#agentPanel") return "trade";
  if (hash === "#story" || hash === "#observerPanel" || hash === "#privacy") return "privacy";
  if (hash === "#proof") return "proof";
  return "home";
}

export function initHomePreview(): void {
  const reduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  // --- Purpose tabs: one job per screen, especially on mobile. ---
  const panels = [...document.querySelectorAll<HTMLElement>("[data-tab-panel]")];
  const tabButtons = [...document.querySelectorAll<HTMLButtonElement>("[data-tab-target]")];
  let activeTab: TabName = tabFromHash(window.location.hash);

  const setTab = (tab: TabName, opts: { scroll?: boolean; pushHash?: boolean } = {}) => {
    activeTab = tab;
    document.body.dataset.activeTab = tab;
    panels.forEach((panel) => {
      const on = panel.dataset.tabPanel === tab;
      panel.hidden = !on;
      panel.classList.toggle("tab-active", on);
    });
    tabButtons.forEach((btn) => {
      const on = btn.dataset.tabTarget === tab;
      btn.classList.toggle("active", on);
      btn.setAttribute("aria-selected", String(on));
    });
    if (opts.pushHash) history.replaceState(null, "", tabHashes[tab]);
    if (opts.scroll) window.scrollTo({ top: 0, behavior: reduced ? "auto" : "smooth" });
    document.dispatchEvent(new CustomEvent("zaku:tab", { detail: tab }));
  };

  tabButtons.forEach((btn) => btn.addEventListener("click", () => {
    setTab((btn.dataset.tabTarget as TabName) || "home", { scroll: true, pushHash: true });
  }));
  document.querySelectorAll<HTMLElement>("[data-tab-link]").forEach((el) => {
    el.addEventListener("click", (event) => {
      event.preventDefault();
      setTab((el.dataset.tabLink as TabName) || "home", { scroll: true, pushHash: true });
    });
  });
  document.querySelectorAll<HTMLElement>("[data-scroll-target]").forEach((el) => {
    el.addEventListener("click", (event) => {
      event.preventDefault();
      const target = document.getElementById(el.dataset.scrollTarget || "");
      target?.scrollIntoView({ behavior: reduced ? "auto" : "smooth", block: "start" });
    });
  });
  window.addEventListener("hashchange", () => setTab(tabFromHash(window.location.hash)));
  setTab(activeTab);

  // --- Hero sealed-market loop: the prototype-feel animation. ---
  const hero = document.querySelector<HTMLElement>("#heroStage");
  const heroStatus = document.querySelector<HTMLElement>("#heroStatus");
  const heroStatusSub = document.querySelector<HTMLElement>("#heroStatusSub");
  const heroAmina = document.querySelector<HTMLElement>("#heroAminaSpeech");
  const heroBola = document.querySelector<HTMLElement>("#heroBolaSpeech");
  const heroTitles = ["Sealing offers", "Checking privately", "Match found", "Escrow locked", "Released"];
  const heroSubs = ["Rate + amount hidden", "Checked, not opened", "Only traders see terms", "Waiting for naira", "Both confirmed ✓"];
  let heroStep = 0;
  let heroVisible = false;
  let heroTimer: number | undefined;

  const renderHero = () => {
    if (!hero) return;
    const s = steps[heroStep];
    hero.dataset.step = String(heroStep);
    if (heroStatus) heroStatus.textContent = heroTitles[heroStep];
    if (heroStatusSub) heroStatusSub.textContent = heroSubs[heroStep];
    if (heroAmina) heroAmina.textContent = s.amina;
    if (heroBola) heroBola.textContent = s.bola;
    hero.querySelectorAll<HTMLElement>('[data-hero-term="rate"]').forEach((el) => (el.textContent = s.rate));
    hero.querySelectorAll<HTMLElement>('[data-hero-term="amount"]').forEach((el) => (el.textContent = s.amount));
  };
  const stopHero = () => { if (heroTimer !== undefined) window.clearInterval(heroTimer); heroTimer = undefined; };
  const startHero = () => {
    stopHero();
    if (!hero || reduced || !heroVisible || document.hidden || activeTab !== "home") return;
    heroTimer = window.setInterval(() => { heroStep = (heroStep + 1) % steps.length; renderHero(); }, 2400);
  };
  if (hero) {
    renderHero();
    new IntersectionObserver((entries) => {
      heroVisible = entries.some((e) => e.isIntersecting);
      startHero();
    }, { threshold: 0.2 }).observe(hero);
  }

  // --- Undercutting reaction loop (Privacy tab). ---
  const reaction = document.querySelector<HTMLElement>(".reaction");
  const reactions = ["“Ah — dem don see my price!”", "“Another one again?!”", "“Na so public P2P be.”", "“With Zaku? Sealed.”"];
  let reactionIdx = 0;
  if (reaction && !reduced) {
    window.setInterval(() => {
      if (activeTab !== "privacy" || document.hidden) return;
      reactionIdx = (reactionIdx + 1) % reactions.length;
      reaction.textContent = reactions[reactionIdx];
      reaction.classList.remove("reaction-pop");
      void reaction.offsetWidth;
      reaction.classList.add("reaction-pop");
    }, 1750);
  }

  // --- Guided trade preview: autoplay + manual control. ---
  const shell = document.querySelector<HTMLElement>("#tradeSim");
  if (!shell) return;
  const title = document.querySelector<HTMLElement>("#simTitle");
  const caption = document.querySelector<HTMLElement>("#simCaption");
  const amina = document.querySelector<HTMLElement>("#aminaSpeech");
  const bola = document.querySelector<HTMLElement>("#bolaSpeech");
  const status = document.querySelector<HTMLElement>("#simStatus");
  const progress = document.querySelector<HTMLElement>("#simProgress");
  const pauseBtn = document.querySelector<HTMLButtonElement>("#simPause");
  const replayBtn = document.querySelector<HTMLButtonElement>("#simReplay");
  const stepBtns = [...document.querySelectorAll<HTMLButtonElement>("[data-sim-step]")];
  const traderBtn = document.querySelector<HTMLButtonElement>("#viewTrader");
  const strangerBtn = document.querySelector<HTMLButtonElement>("#viewStranger");

  let step = 0;
  let playing = !reduced;
  let visible = false;
  let timer: number | undefined;

  const render = () => {
    const s = steps[step];
    shell.dataset.step = String(step);
    if (title) title.textContent = s.title;
    if (caption) caption.textContent = s.caption;
    if (amina) amina.textContent = s.amina;
    if (bola) bola.textContent = s.bola;
    shell.querySelectorAll<HTMLElement>('[data-term="rate"]').forEach((el) => (el.textContent = s.rate));
    shell.querySelectorAll<HTMLElement>('[data-term="amount"]').forEach((el) => (el.textContent = s.amount));
    stepBtns.forEach((btn, i) => {
      btn.classList.toggle("active", i === step);
      btn.setAttribute("aria-selected", String(i === step));
    });
    if (progress) progress.style.width = `${((step + 1) / steps.length) * 100}%`;
    if (status) status.textContent = reduced ? "Manual preview" : playing ? "Auto-playing" : "Paused";
    if (pauseBtn) pauseBtn.textContent = playing ? "Pause" : "Play";
  };

  const stopTimer = () => {
    if (timer !== undefined) window.clearInterval(timer);
    timer = undefined;
  };
  const startTimer = () => {
    stopTimer();
    if (!playing || !visible || document.hidden || reduced || activeTab !== "home") return;
    timer = window.setInterval(() => {
      step = (step + 1) % steps.length;
      render();
    }, 2600);
  };

  stepBtns.forEach((btn) => btn.addEventListener("click", () => {
    step = Number(btn.dataset.simStep ?? 0);
    playing = false;
    render();
    startTimer();
  }));
  pauseBtn?.addEventListener("click", () => {
    playing = !playing;
    render();
    startTimer();
  });
  replayBtn?.addEventListener("click", () => {
    step = 0;
    playing = !reduced;
    render();
    startTimer();
  });

  const setView = (view: "trader" | "stranger") => {
    shell.dataset.view = view;
    traderBtn?.classList.toggle("active", view === "trader");
    strangerBtn?.classList.toggle("active", view === "stranger");
  };
  traderBtn?.addEventListener("click", () => setView("trader"));
  strangerBtn?.addEventListener("click", () => setView("stranger"));

  new IntersectionObserver((entries) => {
    visible = entries.some((e) => e.isIntersecting);
    startTimer();
  }, { threshold: 0.25 }).observe(shell);
  document.addEventListener("visibilitychange", () => { startTimer(); startHero(); });
  document.addEventListener("zaku:tab", () => { startTimer(); startHero(); });

  render();
}
