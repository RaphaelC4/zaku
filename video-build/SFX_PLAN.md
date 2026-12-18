# Zaku — SFX plan (event → source)

Sound rule: every sound has a visible cause; hero actions land on the exact
frame; one real silence before the biggest reveal (ACCESS DENIED); end card
lands quiet. Sources: `audio/sfx/` (local workspace SFX kit, 48 kHz stereo),
`audio/bed_zaku.wav` (original synthesis — `make_bed.py`, 84 BPM, no licence
risk), `audio/vo/*.mp3` (edge-tts neural, `en-NG-AbeoNeural`). Final cue
times are set against picture in the assembly pass.

| On screen | Sound | Source | Notes |
|---|---|---|---|
| Hook: watch-counter ticks up | `tick_soft` per increment | kit | quiet, danger-coded |
| Hook: scan line sweeps the public book | `whoosh` (1.4 s) | kit | marks the section change |
| Hook: rows scramble / handles decode in | `tick_soft` staggered + one `click` on settle | kit | anticipation → overshoot → settle |
| Demo: CONNECT / SEAL / MATCH button press | `click` (0.16 s) | kit | dry, short, never twice identical (±pitch in mix) |
| Demo: "quote sealed on-chain" | `lowhit` (1.3 s) | kit | weight — the ciphertext exists |
| Demo: quote row appears | `tick_soft` | kit | |
| Demo: "match executed" | `hit` (0.7 s) + `swell` starts | kit | verdict built on ciphertext |
| Reveal: `FILLED @ 1,612.40` | `swell` (1.7 s) → `chime` (1.6 s) | kit | tonal payoff, lands after 0.5–1 s bed silence |
| Observer: `ACCESS DENIED` | bed drops out first (real silence), then `lowhit` + short `whoosh` | kit + bed automation | scored silence as an event |
| Settlement: `SETTLED · ciphertext moved` | `hit` + `whoosh` tail | kit | money moved, no number |
| Agent card: signature-void stamp | `lowhit` dry, no tail sweetener | kit | impact on the flip |
| End card: wordmark + hairline | `swell` → tail into near-silence | kit + bed fade | quiet pocket 29.5-style landing |
| Under everything | music bed, ducks ~45% under VO | `bed_zaku.wav` | returns between lines |

## Mix targets (premium-sound.md)

- −15 LUFS integrated, −1.5 dBFS true peak, peak-to-loudness ≈ 14–16 dB
- hero hits 12–15 dB above what preceded them; music ducks 3–6 dB around hits
- LRA in the 3.4–7.1 LU premium middle (bed alone measures 5.8)
- final check: `ffmpeg -af ebur128=peak=true` + contact sheet before hand-off

## Final cue sheet — verified against `out/zaku_submission.mp4`

Picture: **144.7 s (2:25)**, cut from `take4.webm` (Q6×Q7 → M2) + 4 cards +
graded b-roll. Assembly: `assemble.py` (video → audio → final).

**VO placement (film time):** 01-hook 1.0 · 02-problem 13.0 · 03-seal 25.0 ·
04-agent 50.5 · 05-match 62.5 · 06-observer 77.5 · 07-settle 95.0 ·
08-honesty 121.5 · 09-end 134.0 (each `adelay` on the loudnormed wav)

**SFX cues (film time, gain):**

| t | event | sound |
|---|---|---|
| 6.0 / 9.5 | hook ticks / scan sweep | tick_soft −22 · whoosh −14 |
| 25.0 / 28.7 | CONNECT / SEAL press | click −16 |
| 42.0 | quote sealed on-chain | lowhit −8 |
| 51.0 / 54.4 | agent card beat / SIGNATURE VOID | click −16 · lowhit −10 |
| 69.8 / 73.0 (+73.4) | MATCH press / executed | click −16 · hit −7 · swell −14 |
| 79.3 / 84.3 | REVEAL press / FILLED @ | click −16 · chime −12 |
| 90.2–91.7 | **bed silence pocket** (scored silence) | bed gain → 0 |
| 91.8 (+91.9) | **ACCESS DENIED** | lowhit −6 · whoosh −16 |
| 97.9 | SETTLE press | click −16 |
| 116.5 (+116.6) | settled — ciphertext moved | hit −8 · whoosh −16 |
| 133.2 | end card — bed strips to pad, fades out by 146 | bed automation |
| 138.5 / 143.0 | end-card stamp / tail | lowhit −14 · swell −16 |

**Measured on final render (ebur128):** I −15.1 LUFS · TP −1.7 dBFS ·
LRA 4.6 · silence pocket t=90.3–91.6 mean −41.7 dB → deny hit peak −1.8 dB
(>30 dB contrast) · true digital silence ~142.7–143.0 after last VO line,
tail swell lands into the fade. Chain: `loudnorm I=-15:TP=-1.5` then
`alimiter limit=0.80` as final stage.
