#!/usr/bin/env python3
"""Zaku film assembly — three stages, run in order:

    python assemble.py video    # cut master video  -> out/master_video.mp4
    python assemble.py audio    # mix bed+VO+SFX    -> out/master_audio.wav
    python assemble.py final    # mux + loudnorm    -> out/zaku_submission.mp4

CUTS / cue times live in the tables below and are tuned against picture
after each recording pass. All times are seconds on the FILM timeline.
"""
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).parent
OUT = ROOT / "out"
VO = ROOT / "audio" / "vo_wav"      # loudnormed 48k takes
BED = ROOT / "audio" / "bed_zaku.wav"
SFX = ROOT / "audio" / "sfx"                             # 12 wavs, 48k stereo
TAKE = OUT / "takes" / "take4.webm"

# ---------------------------------------------------------------------------
# 1. PICTURE — film timeline segments (hard cuts, terminal aesthetic)
#    (source, in_point, out_point) — source: "take4" | path-like key
#    take4 event anchors -> film time (verified by frame probes):
#      SEAL press 29 · sealed A 42 · stamp 54.4 · sealed B 64 · match click 70
#      executed 73 · reveal 79.3 · FILLED 84.3 · ACCESS DENIED 91.8
#      settle press 96.9 · settled 116.9
# ---------------------------------------------------------------------------
SEGMENTS = [
    # beat 1 — hook (designed card, skip load/blank frames)
    ("card-hook",     0.8,  12.8),
    # beat 2 — problem (graded b-roll under VO)
    ("keyboard",      0.0,   6.0),
    ("cables",        0.0,   6.0),
    # beat 3 — seal (demo: connect -> SEAL press -> encrypting)
    ("take4:A",       6.0,  18.0),
    # ...jump over the encryption wait -> quote lands, quotes table
    ("take4:A",      52.0,  66.0),
    # beat 4 — agent (designed card, SIGNATURE VOID at film 54.4)
    ("card-agent",    0.8,  12.8),
    # beat 5 — match (Q7 lands -> match press -> executed -> tape M2)
    ("take4:B",      30.8,  46.1),
    # beat 6 — observer (reveal -> FILLED -> observer press -> ACCESS DENIED)
    ("take4:C",       4.7,  22.3),
    # beat 7 — settle (SETTLE press -> shield -> grant -> settled @ film 116.5)
    ("take4:D",      12.4,  38.9),
    # beat 8 — honesty (designed card)
    ("card-honesty",  0.8,  12.6),
    # beat 9 — end card (15 s hold re-record)
    ("card-end",      0.8,  12.8),
]

SOURCES = {
    "card-hook":   OUT / "takes" / "card-hook.webm",
    "card-agent":  OUT / "takes" / "card-agent.webm",
    "card-honesty": OUT / "takes" / "card-honesty.webm",
    "card-end":    OUT / "takes" / "card-end.webm",
    "keyboard":    OUT / "broll" / "keyboard-graded.mp4",
    "cables":      OUT / "broll" / "cables-graded.mp4",
}

# take4 phase boundaries (scene-change reloads), verified by probe:
#   A 0–71.2 hero + wallet A seal (Q6) | B 71.2–117.3 wallet B seal (Q7) + match M2
#   C 117.3–139.6 reveal FILLED + ACCESS DENIED | D 139.6–179.2 settle 0x8794f9
# event anchors (abs): SEAL 10.5 · sealed 58 · match click 108 / exec 112
#                      reveal 124 / FILLED 129 · denied 136 · settle 155/169/174
TAKE_CUTS = {
    "A": (0.0, 71.2),
    "B": (71.2, 117.3),
    "C": (117.3, 139.6),
    "D": (139.6, 179.2),
}

# ---------------------------------------------------------------------------
# 2. SOUND — VO placement, SFX cues, bed automation
# ---------------------------------------------------------------------------
# Film event map (verified frame probes → film seconds):
#   connect 25 · SEAL press 28.7 · sealed A 42 · card stamp 54.4 · sealed B 64
#   match press 69.8 · executed 73 · reveal 79.3 · FILLED 84.3 · DENIED 91.8
#   settle press 97.9 · settled 116.5 · end card 133.2 · picture ends 145.2
VO_CUES = [  # (take, start_seconds)
    ("01-hook",      1.0),   # 1.0–7.0    over hook card
    ("02-problem",  13.0),   # 13.0–20.2  over b-roll
    ("03-seal",     25.0),   # 25.0–36.2  over seal (press at 28.7)
    ("04-agent",    50.5),   # 50.5–60.6  over agent card (stamp 54.4)
    ("05-match",    62.5),   # 62.5–70.8  over match, ends before exec hit
    ("06-observer", 77.5),   # 77.5–88.6  "Denied." lands ~88, silence 90.2–91.7
    ("07-settle",   95.0),   # 95.0–104.6 over settle press
    ("08-honesty", 121.5),   # 121.5–131.1 over honesty card
    ("09-end",     134.0),   # 134.0–142.6 over end card, bed fading to silence
]

SFX_CUES = [  # (file, start_seconds, gain_db)
    ("tick_soft.wav",   6.0,  -22),   # hook card counter ticks
    ("whoosh.wav",      9.5,  -14),   # scan line sweeps public book
    ("click.wav",      25.0,  -16),   # CONNECT press
    ("click.wav",      28.7,  -16),   # SEAL press
    ("lowhit.wav",     42.0,   -8),   # quote sealed on-chain
    ("click.wav",      51.0,  -16),   # agent card beat
    ("lowhit.wav",     54.4,  -10),   # signature void stamp
    ("click.wav",      69.8,  -16),   # MATCH press
    ("hit.wav",        73.0,   -7),   # match executed on ciphertext
    ("swell.wav",      73.4,  -14),
    ("click.wav",      79.3,  -16),   # REVEAL press
    ("chime.wav",      84.3,  -12),   # FILLED @ reveal payoff
    ("lowhit.wav",     91.8,   -6),   # ACCESS DENIED (bed silent 90.2–91.7)
    ("whoosh.wav",     91.9,  -16),
    ("click.wav",      97.9,  -16),   # SETTLE press
    ("hit.wav",       116.5,   -8),   # settled — ciphertext moved
    ("whoosh.wav",    116.6,  -16),
    ("lowhit.wav",    138.5,  -14),   # end-card stamp (dry)
    ("swell.wav",     143.0,  -16),   # tail into silence
]

BED_DB = -6.0          # bed base level before ducking
VO_DB = 0.0            # VO normalized to -17 LUFS, unity here
DUCK_DB = -7.0         # sidechain duck amount under VO
FILM_DUR = 145.2       # picture length (sum of SEGMENTS)


def run(cmd, **kw):
    print(">>", " ".join(str(c) for c in cmd))
    return subprocess.run([str(c) for c in cmd], check=True, cwd=ROOT, **kw)


def resolve(src_key, tin, tout):
    if src_key.startswith("take4:"):
        phase = src_key.split(":")[1]
        p0, p1 = TAKE_CUTS[phase]
        return TAKE, p0 + tin, p0 + tout
    return SOURCES[src_key], tin, tout


def stage_video():
    """Normalize every segment to 1920x1080/30/film-fade, then concat."""
    norm_dir = OUT / "segments"
    norm_dir.mkdir(parents=True, exist_ok=True)
    list_lines = []
    for i, (key, tin, tout) in enumerate(SEGMENTS):
        src, a, b = resolve(key, tin, tout)
        seg = norm_dir / f"seg{i:02d}.mp4"
        run([
            "ffmpeg", "-hide_banner", "-y",
            "-ss", f"{a:.3f}", "-to", f"{b:.3f}", "-i", src,
            "-vf", "scale=1920:1080:force_original_aspect_ratio=increase,"
                   "crop=1920:1080,fps=30,format=yuv420p",
            "-an", "-c:v", "libx264", "-crf", "17", "-preset", "medium",
            "-video_track_timescale", "15360",
            seg,
        ])
        list_lines.append(f"file '{seg.as_posix()}'")
    concat_list = OUT / "concat.txt"
    concat_list.write_text("\n".join(list_lines), encoding="utf-8")
    run([
        "ffmpeg", "-hide_banner", "-y", "-f", "concat", "-safe", "0",
        "-i", concat_list, "-c", "copy", OUT / "master_video.mp4",
    ])
    d = subprocess.run(
        ["ffprobe", "-v", "error", "-show_entries", "format=duration",
         "-of", "csv=p=0", OUT / "master_video.mp4"],
        capture_output=True, text=True, check=True,
    ).stdout.strip()
    print(f"MASTER_VIDEO {OUT / 'master_video.mp4'}  {d}s")


def stage_audio():
    """bed (ducked by VO via sidechain) + VO + SFX -> master_audio.wav"""
    n_vo = len(VO_CUES)
    n_sfx = len(SFX_CUES)
    parts = []
    inputs = ["-i", str(BED)]
    for name, _ in VO_CUES:
        inputs += ["-i", str(VO / f"{name}.wav")]
    for name, _, _ in SFX_CUES:
        inputs += ["-i", str(SFX / name)]

    # bed: trim to film, base gain, sidechain-ducked by the VO bus
    fc = [
        f"[0:a]atrim=0:{FILM_DUR},asetpts=N/SR/TB,"
        f"volume={BED_DB}dB,highpass=f=35[bed]",
    ]
    # VO bus: delay each take, concatenate via mix (voices never overlap)
    vo_terms = []
    for i, (_, t) in enumerate(VO_CUES):
        ch = i + 1
        vo_terms.append(f"[{ch}:a]volume={VO_DB}dB,adelay={int(t * 1000)}|{int(t * 1000)}[v{i}]")
    vo_mix = "".join(f"[v{i}]" for i in range(n_vo))
    fc.extend(vo_terms)
    fc.append(f"{vo_mix}amix=inputs={n_vo}:normalize=0,atrim=0:{FILM_DUR},"
              f"asplit=2[vo_duck][vo_out]")

    # duck bed under VO
    fc.append("[bed][vo_duck]sidechaincompress=threshold=0.015:ratio=8:"
              "attack=40:release=600:makeup=1[bed_duck]")

    # SFX bus
    sfx_terms = []
    for i, (_, t, g) in enumerate(SFX_CUES):
        ch = n_vo + 1 + i
        sfx_terms.append(
            f"[{ch}:a]volume={g}dB,adelay={int(t * 1000)}|{int(t * 1000)}[s{i}]"
        )
    sfx_mix = "".join(f"[s{i}]" for i in range(n_sfx))
    fc.extend(sfx_terms)
    fc.append(f"{sfx_mix}amix=inputs={n_sfx}:normalize=0,atrim=0:{FILM_DUR}[sfx]")

    # master: sum, loudnorm to target, then true-peak limit as the last stage
    fc.append("[bed_duck][vo_out][sfx]amix=inputs=3:normalize=0,"
              "loudnorm=I=-15:TP=-1.5:LRA=11,"
              "alimiter=limit=0.80:level=false,"
              "aresample=48000[out]")

    cmd = ["ffmpeg", "-hide_banner", "-y", *inputs,
           "-filter_complex", ";".join(x for x in fc if x),
           "-map", "[out]", "-t", f"{FILM_DUR}", "-ac", "2",
           OUT / "master_audio.wav"]
    run(cmd)
    print(f"MASTER_AUDIO {OUT / 'master_audio.wav'}")


def srt_time(t: str) -> str:
    """SRT 00:00:01,000 -> ASS 0:00:01.00"""
    h, m, rest = t.split(":")
    s, ms = rest.split(",")
    return f"{int(h)}:{m}:{s}.{ms[:2]}"


def build_ass() -> pathlib.Path:
    """Convert subtitles.srt to a styled ASS (terminal look, 1080p PlayRes)."""
    srt = (ROOT / "subtitles.srt").read_text(encoding="utf-8").strip()
    header = (
        "[Script Info]\n"
        "ScriptType: v4.00+\n"
        "PlayResX: 1920\n"
        "PlayResY: 1080\n"
        "WrapStyle: 0\n"
        "ScaledBorderAndShadow: yes\n\n"
        "[V4+ Styles]\n"
        "Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, "
        "OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, "
        "ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, "
        "Alignment, MarginL, MarginR, MarginV, Encoding\n"
        # white text, hard black outline, bottom-center, mono to match UI
        "Style: Default,Consolas,46,&H00F2F2F2,&H000000FF,&H00000000,"
        "&H96000000,0,0,0,0,100,100,0,0,1,2.5,0,2,160,160,80,1\n\n"
        "[Events]\n"
        "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, "
        "Effect, Text\n"
    )
    events = []
    for block in srt.split("\n\n"):
        lines = block.splitlines()
        if len(lines) < 3:
            continue
        t0, t1 = lines[1].split(" --> ")
        text = "\\N".join(lines[2:])
        events.append(
            f"Dialogue: 0,{srt_time(t0)},{srt_time(t1)},Default,,0,0,0,,{text}"
        )
    ass = OUT / "subtitles.ass"
    ass.write_text(header + "\n".join(events) + "\n", encoding="utf-8")
    print(f"ASS {ass}  ({len(events)} cues)")
    return ass


def stage_final():
    ass = build_ass()
    run([
        "ffmpeg", "-hide_banner", "-y",
        "-i", OUT / "master_video.mp4",
        "-i", OUT / "master_audio.wav",
        "-vf", f"ass={ass.relative_to(ROOT).as_posix()}",
        "-c:v", "libx264", "-crf", "18", "-preset", "slow",
        "-pix_fmt", "yuv420p", "-r", "30",
        "-c:a", "aac", "-b:a", "192k", "-ar", "48000",
        "-shortest", "-movflags", "+faststart",
        OUT / "zaku_submission.mp4",
    ])
    run([
        "ffmpeg", "-hide_banner", "-i", OUT / "zaku_submission.mp4",
        "-af", "ebur128=peak=true", "-f", "null", "-",
    ])
    print(f"FINAL {OUT / 'zaku_submission.mp4'}")


if __name__ == "__main__":
    stage = sys.argv[1] if len(sys.argv) > 1 else "video"
    {"video": stage_video, "audio": stage_audio, "final": stage_final}[stage]()
