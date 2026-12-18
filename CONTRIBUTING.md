# Contributing

Thanks for taking a look at VN Port Kit! Issues and pull requests are welcome.

## Development setup

Requirements:

- Godot **4.7.2** (standard build; the headless binary is enough for tests)
- Python **3.11+** with [uv](https://docs.astral.sh/uv/)
- Optional: `ffmpeg` (only when regenerating demo audio/art)

```bash
# GDScript test suite (headless)
godot --headless --path . --import
godot --headless --path . --script res://tests/run_tests.gd

# Python tests + demo data freshness check
uv sync --project tools
uv run --project tools pytest
uv run --project tools python tools/build_demo.py --check
```

## Changing the demo

`game/data/` is generated from `tools/demo_source/` and `game/assets/`. After
editing the scenario (`tools/demo_source/scenario/*.ks`), translations
(`tools/demo_source/translations.csv`) or assets, rebuild and commit the result:

```bash
uv run --project tools python tools/build_demo.py
```

If the scenario changed intentionally, refresh the golden trace and review its diff:

```bash
godot --headless --path . --script res://tests/update_golden.gd
```

Regenerating screenshots (needs a display, not `--headless`):

```bash
godot --path . --script res://tests/visual_tour.gd
```

## Guidelines

- Keep `addons/vnkit/core/` free of UI and scene-tree dependencies; core code
  must stay runnable from a plain `VNContext.create(...)` in headless tests.
- Add a test for every behaviour change. Prefer tests that assert on return
  values and recorded events rather than log output.
- Follow the existing style: tabs in GDScript, 4 spaces in Python, doc comments
  on classes/functions, block-level comments inside functions.
- When changing IR fields or opcodes, update `addons/vnkit/core/vn_ir.gd`,
  `tools/vnkit/ir.py`, `docs/IR_SPEC.md` and the tests together.
- Do not commit `build/` or `.godot/`.
- By contributing you agree that your contributions are licensed under the MIT
  License (see `LICENSE`).
