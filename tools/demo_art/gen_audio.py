#!/usr/bin/env python3
"""Synthesises the demo's BGM, SE and voice assets.

Pure standard library synthesis (music-box style additive tones with a soft pad),
encoded to Ogg Vorbis with ffmpeg. On macOS a Japanese voice line is rendered with
`say -v Kyoko`; on other systems the existing voice asset is kept.

Usage: python3 tools/demo_art/gen_audio.py [--force]
Outputs: demo/assets/audio/{bgm,se,voice}/*.ogg
"""

from __future__ import annotations

import argparse
import math
import random
import shutil
import struct
import subprocess
import sys
import tempfile
import wave
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT_AUDIO = ROOT / "demo" / "assets" / "audio"
SR = 44100


def midi_to_hz(note: int) -> float:
    return 440.0 * (2.0 ** ((note - 69) / 12.0))


def add_bell(buf_l: list[float], buf_r: list[float], start: float, freq: float, dur: float, amp: float, pan: float, decay: float = 0.55) -> None:
    """Adds a music-box style tone with wrap-around so loops stay seamless."""
    total = len(buf_l)
    n0 = int(start * SR)
    count = int(dur * SR)
    left = math.sqrt(0.5 * (1.0 - pan))
    right = math.sqrt(0.5 * (1.0 + pan))
    partials = ((1.0, 1.0, 1.0), (2.0, 0.32, 1.6), (3.0, 0.12, 2.4), (4.2, 0.05, 3.4))
    for i in range(count):
        t = i / SR
        env = math.exp(-t / decay) * (1.0 - math.exp(-t / 0.004))
        if env < 1e-4 and i > 100:
            break
        s = 0.0
        for mult, pamp, pdecay in partials:
            s += pamp * math.exp(-t * (pdecay - 1.0) / decay) * math.sin(2.0 * math.pi * freq * mult * t)
        v = amp * env * s
        idx = (n0 + i) % total
        buf_l[idx] += v * left
        buf_r[idx] += v * right


def add_pad(buf_l: list[float], buf_r: list[float], start: float, dur: float, freq: float, amp: float) -> None:
    """Adds a soft, slowly breathing pad tone (not wrapped; callers keep it inside the loop)."""
    total = len(buf_l)
    n0 = int(start * SR)
    count = int(dur * SR)
    attack = 0.8
    release = 0.9
    for i in range(count):
        t = i / SR
        env = min(1.0, t / attack) * min(1.0, (dur - t) / release)
        if env <= 0.0:
            continue
        s = math.sin(2.0 * math.pi * freq * t) + 0.25 * math.sin(2.0 * math.pi * freq * 2.0 * t + 0.3)
        v = amp * env * s
        idx = (n0 + i) % total
        buf_l[idx] += v * 0.5
        buf_r[idx] += v * 0.5


def add_noise_sweep(buf_l: list[float], buf_r: list[float], start: float, dur: float, amp: float, seed: int) -> None:
    """Adds a sparkling filtered-noise sweep (used for the shooting star SE)."""
    rng = random.Random(seed)
    total = len(buf_l)
    n0 = int(start * SR)
    count = int(dur * SR)
    lp_l = 0.0
    lp_r = 0.0
    for i in range(count):
        t = i / SR
        frac = t / dur
        env = math.sin(math.pi * min(1.0, frac * 1.15)) ** 1.4
        cutoff = 0.42 * (1.0 - frac * 0.85) + 0.02
        lp_l += cutoff * (rng.uniform(-1, 1) - lp_l)
        lp_r += cutoff * (rng.uniform(-1, 1) - lp_r)
        idx = (n0 + i) % total
        buf_l[idx] += amp * env * lp_l
        buf_r[idx] += amp * env * lp_r


def write_wav(path: Path, buf_l: list[float], buf_r: list[float], peak: float = 0.82) -> None:
    top = max(1e-9, max(max(abs(v) for v in buf_l), max(abs(v) for v in buf_r)))
    gain = peak / top
    frames = bytearray()
    for l, r in zip(buf_l, buf_r):
        frames += struct.pack("<hh", int(max(-1.0, min(1.0, l * gain)) * 32767), int(max(-1.0, min(1.0, r * gain)) * 32767))
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as wav:
        wav.setnchannels(2)
        wav.setsampwidth(2)
        wav.setframerate(SR)
        wav.writeframes(bytes(frames))


def encode_ogg(wav_path: Path, ogg_path: Path, bitrate: str = "128k") -> None:
    ogg_path.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        ["ffmpeg", "-y", "-hide_banner", "-loglevel", "error", "-i", str(wav_path),
         "-ac", "2", "-ar", str(SR), "-c:a", "vorbis", "-strict", "-2", "-b:a", bitrate, str(ogg_path)],
        check=True,
    )


def render_starlight() -> tuple[list[float], list[float]]:
    """Music-box waltz in F major, 8 bars of 3/4 at 80 BPM (18 s seamless loop)."""
    beat = 0.75
    bar = beat * 3
    bars = 8
    total = int(bar * bars * SR)
    left = [0.0] * total
    right = [0.0] * total
    # Chords as MIDI notes: bass note + arpeggio tones.
    chords = [
        (41, [53, 57, 60, 64, 65]),   # Fmaj7
        (40, [52, 55, 60, 64, 67]),   # C/E
        (38, [50, 53, 57, 60, 64]),   # Dm7
        (45, [57, 60, 64, 67, 72]),   # Am
        (46, [58, 62, 65, 69, 72]),   # Bb
        (45, [57, 60, 65, 69, 72]),   # F/A
        (43, [55, 58, 62, 65, 70]),   # Gm7
        (48, [55, 60, 64, 67, 70]),   # C7sus4
    ]
    melody = [
        [77, 72, 69, 72, 77, 81],
        [79, 76, 72, 76, 79, 84],
        [81, 77, 74, 77, 81, 86],
        [84, 81, 76, 81, 84, 88],
        [82, 77, 74, 77, 82, 86],
        [81, 77, 72, 77, 81, 84],
        [79, 74, 70, 74, 79, 82],
        [79, 76, 72, 76, 79, 84],
    ]
    rng = random.Random(7)
    for b in range(bars):
        start = b * bar
        bass, tones = chords[b]
        # Soft pad bed.
        add_pad(left, right, start, bar + 0.6, midi_to_hz(bass), 0.055)
        add_pad(left, right, start, bar + 0.6, midi_to_hz(bass + 12), 0.03)
        # Bass note on beat 1.
        add_bell(left, right, start, midi_to_hz(bass), 2.2, 0.16, 0.0, 1.4)
        # Arpeggio: six eighth notes per bar.
        for k in range(6):
            note = tones[k % len(tones)] + 12
            pan = -0.35 + 0.14 * k
            add_bell(left, right, start + k * beat * 0.5, midi_to_hz(note), 1.4, 0.12 + rng.uniform(-0.01, 0.01), pan, 0.7)
        # Melody on beats 1 and 2.5 with sparkling upper octave.
        for k, note in enumerate(melody[b]):
            t = start + k * beat * 0.5
            vel = 0.20 if k % 3 == 0 else 0.14
            add_bell(left, right, t, midi_to_hz(note), 2.0, vel, 0.25 if k % 2 == 0 else -0.15, 0.85)
    return left, right


def render_morning() -> tuple[list[float], list[float]]:
    """Bright celesta waltz in C major, 8 bars of 4/4 at 96 BPM (20 s seamless loop)."""
    beat = 0.625
    bar = beat * 4
    bars = 8
    total = int(bar * bars * SR)
    left = [0.0] * total
    right = [0.0] * total
    chords = [
        (48, [60, 64, 67, 72, 76]),   # C
        (43, [55, 59, 62, 67, 71]),   # G
        (45, [57, 60, 64, 69, 72]),   # Am
        (41, [53, 57, 60, 65, 69]),   # F
        (48, [60, 64, 67, 72, 76]),   # C
        (40, [52, 55, 60, 64, 67]),   # Em
        (41, [53, 57, 60, 65, 69]),   # F
        (43, [55, 59, 62, 67, 71]),   # G
    ]
    melody = [
        [76, 79, 84, 79, 76, 72, 76, 79],
        [74, 79, 83, 79, 74, 71, 74, 79],
        [72, 76, 81, 76, 72, 69, 72, 76],
        [72, 77, 81, 77, 72, 69, 72, 77],
        [76, 79, 84, 79, 76, 84, 88, 84],
        [76, 79, 83, 79, 76, 71, 76, 79],
        [77, 81, 84, 81, 77, 72, 77, 81],
        [79, 83, 86, 83, 79, 74, 79, 83],
    ]
    for b in range(bars):
        start = b * bar
        bass, tones = chords[b]
        add_pad(left, right, start, bar + 0.4, midi_to_hz(bass), 0.05)
        add_pad(left, right, start, bar + 0.4, midi_to_hz(bass + 12), 0.03)
        add_bell(left, right, start, midi_to_hz(bass), 1.8, 0.15, 0.0, 1.2)
        for k in range(8):
            note = tones[k % len(tones)] + 12
            add_bell(left, right, start + k * beat * 0.5, midi_to_hz(note), 1.1, 0.10, -0.3 + 0.09 * k, 0.55)
        for k, note in enumerate(melody[b]):
            t = start + k * beat * 0.5
            vel = 0.19 if k % 4 == 0 else 0.13
            add_bell(left, right, t, midi_to_hz(note), 1.6, vel, 0.2 if k % 2 == 0 else -0.18, 0.65)
    return left, right


def render_shooting_star() -> tuple[list[float], list[float]]:
    """Short descending sparkle for the shooting-star sound effect (1.6 s)."""
    dur = 1.6
    total = int(dur * SR)
    left = [0.0] * total
    right = [0.0] * total
    add_noise_sweep(left, right, 0.0, dur, 0.5, seed=11)
    notes = [96, 93, 91, 88, 86, 84, 81, 79, 76]
    for i, note in enumerate(notes):
        t = 0.05 + i * 0.11
        add_bell(left, right, t, midi_to_hz(note), 1.1, 0.32 - i * 0.02, -0.4 + i * 0.1, 0.45)
    return left, right


def render_voice(path: Path) -> bool:
    """Renders the demo voice line with macOS `say`; returns False when unavailable."""
    say = shutil.which("say")
    if say is None or sys.platform != "darwin":
        return False
    with tempfile.TemporaryDirectory() as tmp:
        aiff = Path(tmp) / "voice.aiff"
        subprocess.run([say, "-v", "Kyoko", "-o", str(aiff), "やっと来たね。今夜は星がよく降るよ。"], check=True)
        encode_ogg(aiff, path, "112k")
    return True


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--force", action="store_true", help="Regenerate existing files.")
    args = parser.parse_args()
    if shutil.which("ffmpeg") is None:
        print("ffmpeg not found; nothing generated", file=sys.stderr)
        return 1
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        jobs = [
            ("bgm/bgm_starlight.ogg", render_starlight),
            ("bgm/bgm_morning.ogg", render_morning),
            ("se/se_shooting_star.ogg", render_shooting_star),
        ]
        for rel, fn in jobs:
            target = OUT_AUDIO / rel
            if target.exists() and not args.force:
                print("skip", rel)
                continue
            left, right = fn()
            wav = tmp_path / (target.stem + ".wav")
            write_wav(wav, left, right, peak=0.8 if rel.startswith("bgm") else 0.85)
            encode_ogg(wav, target)
            print("wrote", rel, target.stat().st_size, "bytes")
    voice_target = OUT_AUDIO / "voice" / "v_mio_01.ogg"
    if (not voice_target.exists()) or args.force:
        voice_target.parent.mkdir(parents=True, exist_ok=True)
        if render_voice(voice_target):
            print("wrote voice/v_mio_01.ogg", voice_target.stat().st_size, "bytes")
        else:
            print("macOS `say` unavailable; keeping existing voice asset")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
