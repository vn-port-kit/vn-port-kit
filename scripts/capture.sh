#!/usr/bin/env bash
# Captures real GPU-rendered PNG screenshots of the project or exported macOS app
# by running `port_smoke(runner)` in a windowed OpenGL3 Godot process.
#
# Usage:
#   ./scripts/capture.sh [--out build/captures] [--case <name>] [--fast|--capture-only] [--exported]
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="build/captures"
CASE_NAME=""
USE_EXPORTED=0
CAPTURE_ONLY=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --out)
      [[ $# -ge 2 ]] || { echo "error: --out requires a path" >&2; exit 2; }
      OUT="$2"; shift 2 ;;
    --case)
      [[ $# -ge 2 ]] || { echo "error: --case requires a name" >&2; exit 2; }
      CASE_NAME="$2"; shift 2 ;;
    --fast|--capture-only) CAPTURE_ONLY=1; shift ;;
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
print("build/macos/VNPortKit.app")
PY
}

mkdir -p "$OUT"
touch "$OUT/.gdignore"
ABS_OUT="$(python3 -c 'import sys; from pathlib import Path; print(Path(sys.argv[1]).resolve())' "$OUT")"
ARGS=(--smoke "--capture-dir=$ABS_OUT")
if [[ "$CAPTURE_ONLY" == 1 ]]; then
  ARGS+=("--capture-only")
fi
if [[ -n "$CASE_NAME" ]]; then
  ARGS+=("--case=$CASE_NAME")
fi

resolve_macos_exe() {
  python3 - "$1" <<'PY'
import plistlib
import sys
from pathlib import Path

app_path = Path(sys.argv[1])
plist_path = app_path / "Contents" / "Info.plist"
if plist_path.is_file():
    try:
        info = plistlib.loads(plist_path.read_bytes())
        exe_name = str(info.get("CFBundleExecutable", ""))
        if exe_name and (app_path / "Contents" / "MacOS" / exe_name).is_file():
            print(app_path / "Contents" / "MacOS" / exe_name)
            sys.exit(0)
    except Exception:
        pass
macos_dir = app_path / "Contents" / "MacOS"
if macos_dir.is_dir():
    for candidate in sorted(macos_dir.iterdir()):
        if candidate.is_file():
            print(candidate)
            sys.exit(0)
print(f"error: could not locate executable inside {app_path}", file=sys.stderr)
sys.exit(1)
PY
}

if [[ "$USE_EXPORTED" == 1 ]]; then
  if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "error: --exported auto-launch supports macOS hosts; run your exported binary directly with -- ${ARGS[*]}" >&2
    exit 1
  fi
  MAC_EXPORT="$(resolve_macos_export)"
  if [[ ! -e "$MAC_EXPORT" ]]; then
    if [[ "$MAC_EXPORT" == *.app && -s "${MAC_EXPORT%.app}.zip" ]]; then
      MAC_EXPORT="${MAC_EXPORT%.app}.zip"
    elif [[ "$MAC_EXPORT" == *.zip && -d "${MAC_EXPORT%.zip}.app" ]]; then
      MAC_EXPORT="${MAC_EXPORT%.zip}.app"
    fi
  fi
  if [[ ! -d "$MAC_EXPORT" && ! -s "$MAC_EXPORT" ]]; then
    echo "error: exported macOS build not found: $MAC_EXPORT" >&2
    exit 1
  fi
  TMP_DIR="$(mktemp -d)"
  trap 'rm -rf "$TMP_DIR"' EXIT
  if [[ -d "$MAC_EXPORT" && "$MAC_EXPORT" == *.app ]]; then
    APP_NAME="$(basename "$MAC_EXPORT")"
    ditto "$MAC_EXPORT" "$TMP_DIR/$APP_NAME"
    APP_BUNDLE="$TMP_DIR/$APP_NAME"
  else
    unzip -q "$MAC_EXPORT" -d "$TMP_DIR"
    APP_BUNDLE="$(find "$TMP_DIR" -maxdepth 1 -name '*.app' -print | head -n 1)"
  fi
  if [[ -z "$APP_BUNDLE" || ! -d "$APP_BUNDLE" ]]; then
    echo "error: exported macOS .app bundle not found in $TMP_DIR" >&2
    exit 1
  fi
  APP_EXE="$(resolve_macos_exe "$APP_BUNDLE")"
  CHECKER="$PWD/scripts/check_godot.py"
  (cd "$TMP_DIR" && python3 "$CHECKER" smoke "$APP_EXE" --rendering-driver opengl3 --windowed -- "${ARGS[@]}")
else
  python3 scripts/check_godot.py import godot --headless --path . --import
  python3 scripts/check_godot.py smoke godot --rendering-driver opengl3 --windowed --path . -- "${ARGS[@]}"
fi
