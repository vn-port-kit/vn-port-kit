#!/usr/bin/env bash
# Captures real GPU-rendered PNG screenshots of the project or exported macOS app
# by running `port_smoke(runner)` in a windowed OpenGL3 Godot process.
#
# Usage:
#   ./scripts/capture.sh [--out build/captures] [--case <name>] [--exported]
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="build/captures"
CASE_NAME=""
USE_EXPORTED=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --out)
      [[ $# -ge 2 ]] || { echo "error: --out requires a path" >&2; exit 2; }
      OUT="$2"; shift 2 ;;
    --case)
      [[ $# -ge 2 ]] || { echo "error: --case requires a name" >&2; exit 2; }
      CASE_NAME="$2"; shift 2 ;;
    --exported) USE_EXPORTED=1; shift ;;
    *) echo "error: unknown option: $1" >&2; exit 2 ;;
  esac
done

resolve_macos_export() {
  python3 - <<'PY'
from pathlib import Path
import sys

presets = Path("export_presets.cfg")
if presets.is_file():
    section = name = path = ""
    for raw in presets.read_text(encoding="utf-8", errors="replace").splitlines():
        line = raw.strip()
        if line.startswith("[") and line.endswith("]"):
            if section.startswith("[preset.") and not section.endswith(".options]") and name == "macOS" and path:
                print(path)
                sys.exit(0)
            section, name, path = line, "", ""
            continue
        if not (section.startswith("[preset.") and not section.endswith(".options]")):
            continue
        k, sep, v = line.partition("=")
        if not sep:
            continue
        k, v = k.strip(), v.strip().strip('"')
        if k == "name":
            name = v
        elif k == "export_path":
            path = v
    if section.startswith("[preset.") and not section.endswith(".options]") and name == "macOS" and path:
        print(path)
        sys.exit(0)
print("build/macos/VNPortKit.zip")
PY
}

mkdir -p "$OUT"
touch "$OUT/.gdignore"
ABS_OUT="$(python3 -c 'import sys; from pathlib import Path; print(Path(sys.argv[1]).resolve())' "$OUT")"
ARGS=(--smoke "--capture-dir=$ABS_OUT")
if [[ -n "$CASE_NAME" ]]; then
  ARGS+=("--case=$CASE_NAME")
fi

if [[ "$USE_EXPORTED" == 1 ]]; then
  if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "error: --exported auto-unzip supports macOS hosts; run your exported binary directly with -- ${ARGS[*]}" >&2
    exit 1
  fi
  MAC_ZIP="$(resolve_macos_export)"
  if [[ ! -s "$MAC_ZIP" ]]; then
    echo "error: exported macOS archive not found: $MAC_ZIP" >&2
    exit 1
  fi
  TMP_DIR="$(mktemp -d)"
  trap 'rm -rf "$TMP_DIR"' EXIT
  unzip -q "$MAC_ZIP" -d "$TMP_DIR"
  CHECKER="$PWD/scripts/check_godot.py"
  (cd "$TMP_DIR" && python3 "$CHECKER" smoke "$TMP_DIR/"*.app/Contents/MacOS/* --rendering-driver opengl3 --windowed -- "${ARGS[@]}")
else
  python3 scripts/check_godot.py import godot --headless --path . --import
  python3 scripts/check_godot.py smoke godot --rendering-driver opengl3 --windowed --path . -- "${ARGS[@]}"
fi
