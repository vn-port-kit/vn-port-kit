#!/usr/bin/env bash
# Captures real GPU-rendered PNG screenshots of the project or exported macOS app
# for visual inspection (`VERIFIED_EXPORT` / `vnkit port --verify-capture`).
#
# Usage:
#   ./scripts/capture.sh [--out build/port/captures] [--case <name>] [--exported]
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="build/port/captures"
CASE_NAME=""
USE_EXPORTED=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --out) OUT="$2"; shift 2 ;;
    --case) CASE_NAME="$2"; shift 2 ;;
    --exported) USE_EXPORTED=1; shift ;;
    *) echo "error: unknown option: $1" >&2; exit 2 ;;
  esac
done

mkdir -p "$OUT"
ABS_OUT="$(python3 -c 'import sys; from pathlib import Path; print(Path(sys.argv[1]).resolve())' "$OUT")"
ARGS=(--smoke "--capture-dir=$ABS_OUT")
if [[ -n "$CASE_NAME" ]]; then
  ARGS+=("--case=$CASE_NAME")
fi

if [[ "$USE_EXPORTED" == 1 ]]; then
  if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "error: --exported auto-unzip currently supports macOS hosts; run your exported binary directly with -- ${ARGS[*]}" >&2
    exit 1
  fi
  MAC_ZIP="$(python3 -c 'from pathlib import Path; import sys; sys.path.insert(0, "tools"); from vnkit import proof; print(proof.artifacts(Path("."))["macos"])')"
  if [[ ! -s "$MAC_ZIP" ]]; then
    echo "error: exported macOS archive not found: $MAC_ZIP" >&2
    exit 1
  fi
  TMP_DIR="$(mktemp -d)"
  trap 'rm -rf "$TMP_DIR"' EXIT
  unzip -q "$MAC_ZIP" -d "$TMP_DIR"
  python3 scripts/check_godot.py smoke "$TMP_DIR/"*.app/Contents/MacOS/* --windowed -- "${ARGS[@]}"
else
  python3 scripts/check_godot.py import godot --headless --path . --import
  python3 scripts/check_godot.py smoke godot --rendering-driver opengl3 --windowed --path . -- "${ARGS[@]}"
fi
