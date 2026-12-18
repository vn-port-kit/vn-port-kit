#!/usr/bin/env python3
"""Converts the raw demo illustrations in tools/demo_art/raw into game assets.

- Backgrounds, CG and title art are cropped to 16:9 (1280x720) and saved as JPEG.
- Character sprites keep their alpha channel, are scaled to 960 px height and
  saved as PNG.

Requires ffmpeg. The processed files are committed to demo/assets, so this script
only needs to be re-run when the raw art changes.
"""

from __future__ import annotations

import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
RAW = ROOT / "tools" / "demo_art" / "raw"
ASSETS = ROOT / "demo" / "assets"

# (raw file, output file relative to demo/assets, mode)
JOBS: list[tuple[str, str, str]] = [
    ("title_bg.jpeg", "ui/title_bg.jpg", "wide"),
    ("bg_atelier_night.jpeg", "bg/bg_atelier_night.jpg", "wide"),
    ("bg_atelier_morning.jpeg", "bg/bg_atelier_morning.jpg", "wide"),
    ("cg_ending.jpeg", "cg/cg_ending.jpg", "wide"),
    ("mio_smile.png", "chars/mio/smile.png", "sprite"),
    ("mio_surprised.png", "chars/mio/surprised.png", "sprite"),
    ("shiori_calm.png", "chars/shiori/calm.png", "sprite"),
]


def convert(src: Path, dst: Path, mode: str) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    if mode == "wide":
        vf = "scale=1280:720:force_original_aspect_ratio=increase:flags=lanczos,crop=1280:720"
        cmd = ["ffmpeg", "-y", "-hide_banner", "-loglevel", "error", "-i", str(src), "-vf", vf, "-q:v", "2", str(dst)]
    else:
        vf = "scale=-1:960:flags=lanczos"
        cmd = ["ffmpeg", "-y", "-hide_banner", "-loglevel", "error", "-i", str(src), "-vf", vf, "-pix_fmt", "rgba", str(dst)]
    subprocess.run(cmd, check=True)


def main() -> int:
    if shutil.which("ffmpeg") is None:
        print("ffmpeg not found", file=sys.stderr)
        return 1
    missing = [src for src, _, _ in JOBS if not (RAW / src).exists()]
    for src in missing:
        print(f"warning: raw art missing: tools/demo_art/raw/{src}", file=sys.stderr)
    for src_name, dst_rel, mode in JOBS:
        src = RAW / src_name
        if not src.exists():
            continue
        dst = ASSETS / dst_rel
        convert(src, dst, mode)
        print(f"wrote demo/assets/{dst_rel} ({dst.stat().st_size} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
