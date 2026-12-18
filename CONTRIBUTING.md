# Contributing

Thanks for taking a look at VN Port Kit!

## Development setup

Requirements:
- Godot **4.7.2** (standard build)
- Python **3.11+** with [uv](https://docs.astral.sh/uv/)

```bash
# Full local verification (import, smoke, GDScript tests, Python tests, vnkit check)
./scripts/verify.sh

# Real GPU screenshot capture
./scripts/capture.sh --out build/captures
```

## Guidelines

- Keep `addons/vnkit/` minimal, decoupled and opt-in — avoid re-introducing a
  monolithic VN VM, fixed opcode IR or opinionated UI skeleton.
- Add a self-contained test under `tests/` (GDScript) or `tools/tests/` (Python)
  for every toolkit change.
- Follow the existing style: tabs in GDScript, 4 spaces in Python.
- Do not commit `build/`, `.godot/`, or copyrighted game files under `original/`
  or `game/`.
- By contributing you agree that your contributions are licensed under the MIT
  License (see `LICENSE`).
