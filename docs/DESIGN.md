# Design — Thin Primitives + Verification Harness

VN Port Kit is a lightweight Godot 4 starter toolkit designed specifically for
AI-operated ports of visual novels, dating sims, and hybrid story games.

## Why thin primitives instead of a full VN engine?

Commercial visual novels and dating sims vary wildly in architecture:
- 4:3 classics (`640×480` / `800×600`) vs 16:9 widescreen;
- ADV bottom textboxes vs NVL full-screen scrolling pages vs vertical text;
- single-image sprites vs multi-layer composite sprites (body + outfit + face +
  blush + blink + lip-sync);
- simple linear flags vs complex expressions, cross-file subroutines, timers,
  calendars, stat screens, maps, mini-games and RPG battles;
- intro+loop-point BGMs, looping BGS ambient tracks, chorus multi-voices and
  per-character voice sliders;
- rule-based wipe shaders, camera pan/zoom, CG variation galleries and scene
  replay modes.

A fixed opcode IR and opinionated default UI framework force every unusual game
through impedance mismatches — either dropping fidelity or bypassing the
framework completely.

Instead, this repository separates two layers cleanly:

1. **Opt-in low-level primitives (`addons/vnkit/`)**: small, well-tested GDScript
   modules solving genuine Godot 4 pain points (ruby rendering on
   `RichTextLabel`, atomic UTF-8 saves, persistent profiles, locale tables,
   crossfading BGM/BGS + multi-channel voice audio, BCP-47 CJK font chains,
   deterministic RNG, and the isolated `PortKit` smoke/capture autoload).
2. **Full Godot autonomy in `game/`**: each port owns its own scene tree,
   scenario format/runner, stage layout, shaders, UI and gameplay loop directly
   in idiomatic Godot 4.

## Verification philosophy

High autonomy works best when paired with fast, objective verification:

- **`scripts/check_godot.py`**: Godot's `--headless` mode can log
  `SCRIPT ERROR:` or `ERROR:` and still exit with code `0`. Every script wraps
  Godot invocations through `check_godot.py` to fail fast on any engine/script
  error or missing completion marker.
- **`PortKit` + `port_smoke(runner)`**: any game scene implements one async
  `port_smoke(runner)` method. Under `--smoke`, `PortKit` isolates storage in a
  temporary `user://` directory, runs a watchdog timer, verifies assertions, and
  exits cleanly. Under `scripts/capture.sh` (`--capture-dir=...` in a windowed
  OpenGL3 process, rejecting `--headless`), `runner.capture(name)` saves real
  GPU-rendered PNG screenshots for visual inspection.
- **`vnkit check`**: validates universal invariants without constraining game
  architecture — `project.godot` main scene, zero `res://original/` runtime
  references, duplicate-key-free JSON under `game/data/`, neutral markup syntax
  and locale completeness under `game/data/text/`, and optional `manifest.json`
  asset existence.
- **Standalone exports (`scripts/export.sh`)**: produces uncompressed macOS
  universal `.app` bundles and Windows x64 `.exe` packages, verifies
  `codesign --verify --deep --strict`, and smoke-tests the exported macOS app in
  isolation.
