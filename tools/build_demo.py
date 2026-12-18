#!/usr/bin/env python3
"""Builds the demo title's data files from tools/demo_source + demo/assets.

Pipeline (the same one a real port follows):

1. Assemble a KiriKiri-style source tree (scenario/ + assets/).
2. Pack it into an XP3 archive (proves the archive path end to end).
3. Run the KiriKiri adapter on the archive: compile scenario/*.ks to `.vns` IR,
   generate `text/ja.json` and `manifest.json`.
4. Merge `tools/demo_source/translations.csv` (ko/en + UI strings) into the tables.
5. Write the results to `demo/data/` (or compare in `--check` mode for CI).

Usage:
    uv run --project tools python tools/build_demo.py
    uv run --project tools python tools/build_demo.py --check
"""

from __future__ import annotations

import argparse
import shutil
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))

from vnkit.adapters import kirikiri  # noqa: E402
from vnkit.xp3 import pack_directory  # noqa: E402

SOURCE = ROOT / "tools" / "demo_source"
DATA = ROOT / "demo" / "data"
ASSETS = ROOT / "demo" / "assets"
RES_PREFIX = "res://demo/assets"
DEFAULT_XP3 = ROOT / "build" / "demo_source.xp3"


def build_into(out_dir: Path, xp3_path: Path) -> kirikiri.BuildReport:
    """Runs the full demo pipeline and writes data files into [out_dir]."""
    with tempfile.TemporaryDirectory(prefix="vnkit_demo_") as tmp:
        src = Path(tmp) / "src"
        shutil.copytree(SOURCE / "scenario", src / "scenario")
        shutil.copytree(ASSETS, src / "assets")
        pack_directory(src, xp3_path)
    return kirikiri.build(None, out_dir, translations=SOURCE / "translations.csv", res_prefix=RES_PREFIX, xp3=xp3_path)


def compare_dirs(expected: Path, actual: Path) -> list[str]:
    """Returns human-readable differences between two data folders."""
    diffs: list[str] = []
    rel_files: set[str] = set()
    for base in (expected, actual):
        if base.is_dir():
            for path in base.rglob("*"):
                if path.is_file():
                    rel_files.add(path.relative_to(base).as_posix())
    for rel in sorted(rel_files):
        a = expected / rel
        b = actual / rel
        if not a.exists():
            diffs.append(f"missing in demo/data: {rel}")
        elif not b.exists():
            diffs.append(f"stale file in demo/data: {rel}")
        elif a.read_bytes() != b.read_bytes():
            diffs.append(f"content differs: {rel}")
    return diffs


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Build demo data from the KiriKiri demo source.")
    parser.add_argument("--check", action="store_true", help="Build into a temp folder and verify demo/data is up to date.")
    parser.add_argument("--xp3-out", default=str(DEFAULT_XP3), help="Where to write the packed demo XP3 archive.")
    args = parser.parse_args(argv)
    xp3_path = Path(args.xp3_out)

    if args.check:
        with tempfile.TemporaryDirectory(prefix="vnkit_demo_check_") as tmp:
            out = Path(tmp) / "data"
            report = build_into(out, xp3_path)
            diffs = compare_dirs(out, DATA)
        if diffs:
            print("demo/data is out of date; run: uv run --project tools python tools/build_demo.py", file=sys.stderr)
            for diff in diffs:
                print("  - " + diff, file=sys.stderr)
            return 1
        print(f"demo/data is up to date ({report.text_count} text ids, scripts: {', '.join(report.scripts)})")
        return 0

    report = build_into(DATA, xp3_path)
    print(f"scripts: {', '.join(report.scripts)}")
    print(f"text ids: {report.text_count}")
    print("assets: " + ", ".join(f"{k}={v}" for k, v in report.assets.items()))
    print("translations: " + ", ".join(f"{k}={v} updated" for k, v in report.translations.items()))
    for warning in report.warnings:
        print("warning: " + warning, file=sys.stderr)
    print(f"xp3 archive: {xp3_path.relative_to(ROOT)} ({xp3_path.stat().st_size} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
