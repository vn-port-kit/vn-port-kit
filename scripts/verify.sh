#!/usr/bin/env bash
# Runs the full local verification suite: Godot import + smoke playthrough,
# GDScript tests, Python contract tests, IR validation and the project audit.
# Exits on the first failure.
set -euo pipefail
cd "$(dirname "$0")/.."

GODOT_VERSION="$(godot --version 2>/dev/null || true)"
case "$GODOT_VERSION" in
  4.7.2|4.7.2.*) ;;
  *) echo "error: expected Godot 4.7.2, found: ${GODOT_VERSION:-not found}" >&2; exit 1 ;;
esac

echo "==> Godot import"
python3 scripts/check_godot.py import godot --headless --path . --import

echo "==> Headless smoke playthrough (game/title.tres)"
python3 scripts/check_godot.py smoke godot --headless --path . -- --smoke

echo "==> GDScript test suite"
python3 scripts/check_godot.py suite godot --headless --path . --script res://tests/run_tests.gd

echo "==> Python tooling tests"
uv sync --project tools --quiet
uv run --project tools pytest -q

echo "==> IR validation"
uv run --project tools vnkit validate-ir --config game/title.tres

echo "==> Project audit"
uv run --project tools vnkit audit --root . --config res://game/title.tres

echo "All checks passed."
