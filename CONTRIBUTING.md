# Contributing

Thanks for taking a look at VN Port Kit! Issues and pull requests are welcome.

## Development setup

Requirements:

- Godot **4.7.2** (standard build; the headless binary is enough for tests)
- Python **3.11+** with [uv](https://docs.astral.sh/uv/)

```bash
# Full local verification (import, smoke, GDScript tests, Python tests, audit)
./scripts/verify.sh

# Individual commands
godot --headless --path . --import
godot --headless --path . -- --smoke
godot --headless --path . --script res://tests/run_tests.gd
uv sync --project tools
uv run --project tools pytest
uv run --project tools vnkit audit --root . --config res://game/title.tres
```

## Guidelines

- Keep `addons/vnkit/core/` free of UI and scene-tree dependencies; core code
  must stay runnable from a plain `VNContext.create(...)` in headless tests.
- Add a test for every behaviour change. Prefer tests that assert on return
  values and recorded events rather than log output. GDScript tests must be
  self-contained (synthetic `VNTestEnv` fixtures); do not depend on `game/`.
- Follow the existing style: tabs in GDScript, 4 spaces in Python, doc comments
  on classes/functions, block-level comments inside functions.
- When changing IR fields or opcodes, update `addons/vnkit/core/vn_ir.gd`,
  `tools/vnkit/ir.py`, `docs/IR_SPEC.md` and the tests together.
- When changing the data contract (config, text, manifest, UI ids), update
  `tools/vnkit/audit.py`, `AGENTS.md`, the matching doc and tests together.
- Do not commit `build/` or `.godot/`.
- By contributing you agree that your contributions are licensed under the MIT
  License (see `LICENSE`).
