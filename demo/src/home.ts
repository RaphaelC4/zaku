// Guided homepage preview. Kept separate from wallet/protocol wiring so the
// story can autoplay without touching on-chain actions.
const steps = [
  { title: "Seal offers", caption: "Both offers stay hidden.", amina: "Oya — sealing my rate.", bola: "My own is sealed too.", rate: "••••••", amount: "••••••" },
  { title: "Match privately", caption: "Checked, not opened.", amina: "Market no see my hand.", bola: "Zaku is checking quietly.", rate: "••••••", amount: "••••••" },
  { title: "Reveal to traders", caption: "Only Amina and Bola see this.", amina: "Match don land!", bola: "₦1,548 · 500 USDT. Good.", rate: "₦1,548", amount: "500 USDT" },
  { title: "Lock escrow", caption: "Crypto waits for naira confirmation.", amina: "USDT locked. Send naira.", bola: "Receipt checked. Sending ₦774,000.", rate: "₦1,548", amount: "500 USDT" },
  { title: "Release", caption: "Both confirmed. Trade complete.", amina: "Naira received ✓", bola: "Done and dusted ✓", rate: "₦1,548", amount: "500 USDT" },
] as const;

export function initHomePreview(): void {
  const shell = document.querySelector<HTMLElement>("#tradeSim");
  if (!shell) return;
  const title = document.querySelector<HTMLElement>("#simTitle");
  const caption = document.querySelector<HTMLElement>("#simCaption");
  const amina = document.querySelector<HTMLElement>("#aminaSpeech");
  const bola = document.querySelector<HTMLElement>("#bolaSpeech");
  const status = document.querySelector<HTMLElement>("#simStatus");
  const pauseBtn = document.querySelector<HTMLButtonElement>("#simPause");
  const replayBtn = document.querySelector<HTMLButtonElement>("#simReplay");
  const stepBtns = [...document.querySelectorAll<HTMLButtonElement>("[data-sim-step]")];
  const traderBtn = document.querySelector<HTMLButtonElement>("#viewTrader");
  const strangerBtn = document.querySelector<HTMLButtonElement>("#viewStranger");
  const reduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches;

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
    stepBtns.forEach((btn, i) => btn.classList.toggle("active", i === step));
    if (status) status.textContent = reduced ? "Manual preview" : playing ? "Auto-playing" : "Paused";
    if (pauseBtn) pauseBtn.textContent = playing ? "Pause" : "Play";
  };

  const stopTimer = () => {
    if (timer !== undefined) window.clearInterval(timer);
    timer = undefined;
  };
  const startTimer = () => {
    stopTimer();
    if (!playing || !visible || document.hidden || reduced) return;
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
  document.addEventListener("visibilitychange", startTimer);

  render();
}
