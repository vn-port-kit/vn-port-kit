#!/usr/bin/env bash
# Fast local checks only. Never generates a release receipt.
set -euo pipefail
cd "$(dirname "$0")/.."
args=(--smoke)
if [[ -n "${PORT_CASE:-}" ]]; then args+=("--case=$PORT_CASE"); fi
python3 scripts/check_godot.py import godot --headless --path . --import
python3 scripts/check_godot.py smoke godot --headless --path . -- "${args[@]}"
