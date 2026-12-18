#!/usr/bin/env bash
# Stage new packages away from previous builds until all requested checks pass.
set -euo pipefail
cd "$(dirname "$0")/.."
dest=build
if [[ "${PORT_PREVIEW:-0}" == 1 ]]; then dest=build/preview; fi
targets="${PORT_TARGETS:-macos windows}"
mkdir -p "$dest"
stage="$(mktemp -d "$dest/.export.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
python3 scripts/check_godot.py import godot --headless --path . --import
for target in $targets; do
  case "$target" in
    macos) preset=macOS; file=VNPortKit.zip ;;
    windows) preset="Windows Desktop"; file=VNPortKit.exe ;;
    *) echo "Unsupported target $target" >&2; exit 1 ;;
  esac
  mkdir -p "$stage/$target"
  out="$stage/$target/$file"
  python3 scripts/check_godot.py export godot --headless --path . --export-release "$preset" "$out"
  test -s "$out"
  if [[ "$target" == macos && "$(uname -s)" == Darwin ]]; then
    check_dir="$(mktemp -d)"
    trap 'rm -rf "$stage" "$check_dir"' EXIT
    unzip -q "$out" -d "$check_dir"
    args=(--smoke)
    if [[ "$dest" == build/preview && -n "${PORT_CASE:-}" ]]; then args+=("--case=$PORT_CASE"); fi
    checker="$PWD/scripts/check_godot.py"
    (cd "$check_dir" && python3 "$checker" smoke "$check_dir/"*.app/Contents/MacOS/* --headless -- "${args[@]}")
  fi
done
for target in $targets; do
  mkdir -p "$dest/$target"
  mv "$stage/$target/"* "$dest/$target/"
  echo "Exported $dest/$target/"
done
