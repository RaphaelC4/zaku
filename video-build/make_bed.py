#!/usr/bin/env python3
"""Zaku — original soft music bed (synthesised, zero licence risk).

84 BPM, Am9-Fmaj7-Cmaj7-G6 (2 bars each), soft pad + sparse pluck + gentle
sub pulse + air. Structure follows the film: sparse intro, build at the seal,
a real silence before the reveal, strip to pad for the end card.
Output: audio/bed_zaku.wav (48 kHz stereo, ~165 s).
"""
import numpy as np
import pathlib
import wave

SR = 48_000
BPM = 84.0
BEAT = 60.0 / BPM            # 0.714 s
BAR = BEAT * 4               # 2.857 s
CHORD_BARS = 2               # one chord per 2 bars
DUR = 146.0                  # film picture ~145.2 s + tail
N = int(DUR * SR)

# film structure (seconds, verified against take4 cut map)
T_BUILD = 24.0     # seal — pluck enters (film 24)
T_SUB = 50.0       # agent card — sub pulse enters (film 50)
T_POCKET_A = 90.2  # silence before ACCESS DENIED (hit at film 91.8)
T_POCKET_B = 91.7  # back in on the deny hit
T_ENDCARD = 133.2  # end card — strip to pad, fade to silence

def hz(n):  # midi-ish name helper: A4 = 440
    names = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}
    step = names[n[0]]
    i = 1
    if len(n) > 1 and n[1] in "#b":
        step += 1 if n[1] == "#" else -1
        i = 2
    octave = int(n[i:])
    midi = 12 * (octave + 1) + step
    return 440.0 * 2 ** ((midi - 69) / 12)

# chord loop: (pad voicing, pluck tones)
CHORDS = [
    (["A3", "C4", "E4", "B4"], ["A4", "C5", "E5", "B4"]),   # Am9
    (["F3", "A3", "C4", "E4"], ["F4", "A4", "C5", "E5"]),   # Fmaj7
    (["C3", "E4", "G4", "B4"], ["C5", "E5", "G5", "B4"]),   # Cmaj7
    (["G3", "B3", "D4", "E4"], ["G4", "B4", "D5", "E5"]),   # G6
]
CHORD_LEN = CHORD_BARS * BAR

def env_ar(n, attack, release, sustain_level=1.0):
    """attack/release ramp envelope of length n samples."""
    e = np.full(n, sustain_level, dtype=np.float64)
    a = min(int(attack * SR), n // 2)
    r = min(int(release * SR), n // 2)
    if a > 0:
        e[:a] *= np.linspace(0, 1, a)
    if r > 0:
        e[-r:] *= np.linspace(1, 0, r)
    return e

def onepole_lp(x, cutoff):
    a = np.exp(-2 * np.pi * cutoff / SR)
    y = np.empty_like(x)
    acc = 0.0
    for i in range(len(x)):          # vectorised below for long buffers
        acc = (1 - a) * x[i] + a * acc
        y[i] = acc
    return y

def lp_fast(x, cutoff):
    """IIR lowpass via frequency-domain mask (fast, zero-phase-ish)."""
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1 / SR)
    X *= 1.0 / (1.0 + (f / cutoff) ** 2)
    return np.fft.irfft(X, len(x))

def hp_fast(x, cutoff):
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1 / SR)
    g = (f / cutoff) ** 2 / (1.0 + (f / cutoff) ** 2)
    return np.fft.irfft(X * g, len(x))

rng = np.random.default_rng(42)  # reproducible bed
t = np.arange(N) / SR
mix = np.zeros((N, 2))

# --- pad: detuned sine stack per chord, crossfaded -------------------------
n_chords = int(np.ceil(DUR / CHORD_LEN)) + 1
for ci in range(n_chords):
    start = ci * CHORD_LEN
    if start >= DUR:
        break
    length = min(CHORD_LEN + 1.6, DUR - start)     # overlap into next chord
    n = int(length * SR)
    tt = np.arange(n) / SR
    voice = np.zeros(n)
    pad, _ = CHORDS[ci % len(CHORDS)]
    for note in pad:
        f = hz(note)
        for det in (-1, 0, 1):                      # slight chorus
            fd = f * (1 + det * 0.0016)
            voice += np.sin(2 * np.pi * fd * tt + rng.uniform(0, 6.28)) / 3
        voice += 0.25 * np.sin(2 * np.pi * f * 2 * tt) / 2   # octave shimmer
    voice /= len(pad) * 1.6
    e = env_ar(n, attack=1.4, release=1.6)
    seg = (voice * e)[:, None] * np.array([1.0, 0.96])       # stereo width
    i0 = int(start * SR)
    i1 = min(i0 + n, N)
    mix[i0:i1] += seg[: i1 - i0]

mix = np.stack([lp_fast(mix[:, 0], 2600), lp_fast(mix[:, 1], 2500)], axis=1)

# --- gentle sub pulse: beat 1 of each bar, from T_SUB ----------------------
sub = np.zeros(N)
bar = 0
while bar * BAR < DUR:
    i0 = int(bar * BAR * SR)
    n = int(0.16 * SR)
    if i0 + n < N and bar * BAR >= T_SUB and not (T_POCKET_A <= bar * BAR < T_POCKET_B):
        tt = np.arange(n) / SR
        thump = np.sin(2 * np.pi * 58 * tt) * np.exp(-tt * 22)
        sub[i0 : i0 + n] += thump
    bar += 1
mix += (sub * 0.32)[:, None]

# --- sparse pluck arpeggio from T_BUILD to T_ENDCARD ----------------------
def pluck(freq, n):
    tt = np.arange(n) / SR
    tone = (np.sin(2 * np.pi * freq * tt)
            + 0.35 * np.sin(2 * np.pi * freq * 2 * tt)
            + 0.12 * np.sin(2 * np.pi * freq * 3 * tt))
    return tone * np.exp(-tt * 7.0)

pluck_bus = np.zeros(N)
step = 0
b = 0
while b * BAR < DUR:
    ch_start = b * BAR
    if T_BUILD <= ch_start < T_ENDCARD:
        _, tones = CHORDS[(b // CHORD_BARS) % len(CHORDS)]
        for beat_in_bar in (0, 2):
            on = ch_start + beat_in_bar * BEAT
            if T_POCKET_A <= on < T_POCKET_B:
                continue
            if rng.random() < 0.72:                 # sparse, humanised
                f = hz(tones[step % len(tones)])
                step += 1
                i0 = int(on * SR)
                n = int(1.1 * SR)
                if i0 + n < N:
                    pluck_bus[i0 : i0 + n] += pluck(f, n) * rng.uniform(0.5, 0.85)
    b += 1
# simple echo
echo = np.zeros(N)
d = int(0.357 * SR)                                  # dotted-ish, half beat
echo[d:] = pluck_bus[:-d] * 0.32
echo[2 * d :] += pluck_bus[: -2 * d] * 0.12
pluck_bus = pluck_bus + echo
pluck_bus = hp_fast(pluck_bus, 220)
mix += (pluck_bus * 0.16)[:, None] * np.array([1.0, 1.0])

# --- air: very quiet filtered noise ----------------------------------------
air = lp_fast(hp_fast(rng.standard_normal(N), 5000), 12000)
air_env = 0.5 + 0.5 * np.sin(2 * np.pi * t / 19.0)   # slow breathing
mix += (air * air_env * 0.010)[:, None]

# --- structure automation ---------------------------------------------------
gain = np.ones(N)
def ramp(t0, t1, g0, g1):
    i0, i1 = int(t0 * SR), int(t1 * SR)
    gain[i0:i1] *= np.linspace(g0, g1, i1 - i0)
    gain[i1:] *= g1

ramp(0.0, 6.0, 0.0, 1.0)                 # fade in
# hard quiet pocket before the reveal (score silence as an event)
i0, i1 = int(T_POCKET_A * SR), int(T_POCKET_B * SR)
fade = int(0.18 * SR)
gain[i0 : i0 + fade] *= np.linspace(1, 0, fade)
gain[i0 + fade : i1] = 0.0
gain[i1 : i1 + fade] *= np.linspace(0, 1, fade)
# end card: strip to pad, fade to silence
ramp(T_ENDCARD, T_ENDCARD + 6.0, 1.0, 0.55)
ramp(DUR - 12.0, DUR, 1.0, 0.0) if False else None
i0 = int((DUR - 12.0) * SR)
gain[i0:] *= np.linspace(1, 0, N - i0)

mix *= gain[:, None]

# --- master: gentle soft-clip, headroom -------------------------------------
peak = np.max(np.abs(mix))
mix = mix / peak * 0.72
mix = np.tanh(mix * 1.15) / np.tanh(1.15) * 0.70      # gentle glue

out = pathlib.Path(__file__).parent / "audio" / "bed_zaku.wav"
pcm = (np.clip(mix, -1, 1) * 32767).astype(np.int16)
with wave.open(str(out), "wb") as w:
    w.setnchannels(2)
    w.setsampwidth(2)
    w.setframerate(SR)
    w.writeframes(pcm.tobytes())
print(f"wrote {out}  {DUR}s  peak={np.max(np.abs(mix)):.3f}")
