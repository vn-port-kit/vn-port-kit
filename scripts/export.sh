#!/usr/bin/env bash
# Builds release exports for macOS (universal zip) and Windows (x64 exe) into
# build/. Requires Godot 4.7.2 export templates to be installed.
set -euo pipefail
cd "$(dirname "$0")/.."

mkdir -p build/macos build/windows
godot --headless --path . --import
godot --headless --path . --export-release "macOS" build/macos/VNPortKitDemo.zip
godot --headless --path . --export-release "Windows Desktop" build/windows/VNPortKitDemo.exe

echo "Exports written to build/macos/VNPortKitDemo.zip and build/windows/VNPortKitDemo.exe"
