#!/usr/bin/env bash
# Scaffolds the folder for your ported title: copies the bundled demo/ to game/
# and repoints res://demo/ references to res://game/ in project.godot and the
# copied files. Refuses to overwrite an existing game/ folder.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ -e game ]; then
  echo "game/ already exists; remove or rename it first." >&2
  exit 1
fi

cp -R demo game
python3 - <<'PY'
"""Rewrites res://demo/ -> res://game/ in project.godot and the copied title."""
from pathlib import Path

suffixes = {".godot", ".tres", ".tscn", ".gd", ".json", ".vns", ".cfg", ".txt", ".csv", ".md"}
targets = [Path("project.godot")]
targets += [
    p for p in Path("game").rglob("*")
    if p.is_file() and p.suffix in suffixes and not p.name.endswith((".import", ".uid"))
]
changed = 0
for path in targets:
    try:
        text = path.read_text(encoding="utf-8")
    except UnicodeDecodeError:
        continue
    if "res://demo/" not in text:
        continue
    path.write_text(text.replace("res://demo/", "res://game/"), encoding="utf-8")
    changed += 1
print(f"rewrote res://demo/ -> res://game/ in {changed} files")
PY

echo "game/ is ready:"
echo "  - edit game/title.tres (title, locales, characters, UI overrides)"
echo "  - rebuild data with: uv run --project tools vnkit build-kirikiri <src> --out game/data"
echo "  - keep or delete demo/ (demo-only tests: tests/test_demo_e2e.gd, tests/golden/)"
