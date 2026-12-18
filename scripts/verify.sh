#!/usr/bin/env bash
# Runs the full local verification suite: import, GDScript tests, Python tests,
# demo freshness and IR validation. Exits on the first failure.
set -euo pipefail
cd "$(dirname "$0")/.."

echo "==> Godot import"
godot --headless --path . --import

echo "==> GDScript test suite"
godot --headless --path . --script res://tests/run_tests.gd

echo "==> Python tooling tests"
uv sync --project tools --quiet
uv run --project tools pytest -q

echo "==> Demo data freshness"
uv run --project tools python tools/build_demo.py --check

echo "==> IR validation"
uv run --project tools vnkit validate-ir demo/data/scripts

echo "All checks passed."
