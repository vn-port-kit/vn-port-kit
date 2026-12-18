#!/usr/bin/env bash
# Builds release exports for macOS (universal zip) and Windows (x64 exe) into
# build/. Requires Godot 4.7.2 export templates to be installed.
set -euo pipefail
cd "$(dirname "$0")/.."

mkdir -p build/macos build/windows
python3 scripts/check_godot.py import godot --headless --path . --import
python3 scripts/check_godot.py export godot --headless --path . --export-release "macOS" build/macos/VNPortKit.zip
python3 scripts/check_godot.py export godot --headless --path . --export-release "Windows Desktop" build/windows/VNPortKit.exe

echo "Exports written to build/macos/VNPortKit.zip and build/windows/VNPortKit.exe"

if [[ "$(uname -s)" == Darwin ]]; then
  check_dir="$(mktemp -d)"
  trap 'rm -rf "$check_dir"' EXIT
  unzip -q build/macos/VNPortKit.zip -d "$check_dir"
  python3 scripts/check_godot.py smoke "$check_dir/"*.app/Contents/MacOS/* --headless -- --smoke
fi
