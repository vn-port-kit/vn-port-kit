#!/usr/bin/env bash
# Runs verification:
#   ./scripts/verify.sh             -> import, smoke, GDScript tests, Python tests, vnkit check
#   ./scripts/verify.sh --port-only -> fast title-only checks (import, smoke, vnkit check)
set -euo pipefail
cd "$(dirname "$0")/.."

PORT_ONLY=0
for arg in "$@"; do
  case "$arg" in
    --port-only|--game-only) PORT_ONLY=1 ;;
    *) echo "error: unknown option: $arg" >&2; exit 2 ;;
  esac
done

EXPECTED_GODOT="${VN_GODOT_VERSION:-4.7.2}"
GODOT_VERSION="$(godot --version 2>/dev/null || true)"
case "$GODOT_VERSION" in
  "$EXPECTED_GODOT"|"$EXPECTED_GODOT".*) ;;
  *) echo "error: expected Godot ${EXPECTED_GODOT}, found: ${GODOT_VERSION:-not found}" >&2; exit 1 ;;
esac

echo "==> Godot import"
python3 scripts/check_godot.py import godot --headless --path . --import

echo "==> Headless smoke test (port_smoke)"
python3 scripts/check_godot.py smoke godot --headless --path . -- --smoke

if [[ "$PORT_ONLY" == 0 ]]; then
  echo "==> GDScript toolkit tests"
  python3 scripts/check_godot.py suite godot --headless --path . --script res://tests/run_tests.gd

  echo "==> Python helper tests"
  uv sync --project tools --quiet
  uv run --project tools pytest -q
fi

echo "==> Project integrity check"
uv run --project tools vnkit check --root .

echo "All checks passed."
