# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Changed — macOS `.app` export default & ASCII codesign safeguards

- Switched the default macOS export target in `export_presets.cfg`, `scripts/export.sh`, `scripts/capture.sh`, and CI from `.zip` to an uncompressed `.app` bundle (`build/macos/VNPortKit.app`), avoiding Archive Utility/zip filename normalization issues while keeping `.zip` opt-in (`PORT_MACOS_FORMAT=zip`).
- Added non-ASCII `project.godot` `config/name` warnings in `vnkit check`, non-ASCII `.pck` checks and actionable `codesign --verify --deep --strict` failure hints in `scripts/export.sh`, and macOS bundle naming / Gatekeeper / notarization guidance in `AGENTS.md` and `docs/TOOLKIT.md`.

### Changed — Slim library + verification harness (high AI autonomy)

- **Replaced the monolithic VN framework with thin, opt-in Godot 4 primitives** (`addons/vnkit/`):
  - Removed the fixed 26-opcode IR VM (`VNIr`, `VNRuntime`, `VNCondition`, `VNScript`), `VNFlow`, `VNRegistry` / `VNUiIds` indirection, `VNConfig`, and the hardcoded 1280×720 night-sky `ui_default/` skeleton so AI agents can design each port natively around the original game's real layout, resolution, scripting model and mechanics.
  - Consolidated reusable low-level modules directly under `addons/vnkit/`: `VNTextLabel` + `VNRubyEffect` (with font-ascent positioning and `default_color` inheritance), `VNText` (added `[size=N]` support), `VNLocalization`, `VNStorage`, `VNSaveStore` (numbered + named slots, paginated listing, opt-in strict version check), `VNProfile` (freeform settings, batched read DB, generic unlock categories, global `sf.*` flags), `VNAudio` (added `BGS` bus, BGM/BGS intro `loop_offset`, multi-channel chorus voices with per-character linear volume), `VNFonts` (added BCP-47 `zh-Hant` support), `VNRNG`, and `VNLog`.
  - Replaced `VN` + `port_smoke.gd` with the non-intrusive `PortKit` autoload + `PortSmokeRunner`, allowing any Godot scene (`Control`, `Node2D`, `Node3D`) to implement `port_smoke(runner)` with isolated storage, watchdog heartbeats, assertions and real GPU `runner.capture(name)` screenshots.
- **Simplified Python tooling (`tools/vnkit/`)**:
  - Removed rigid IR validation and bureaucratic evidence/governance pipelines (`ir.py`, `audit.py`, `port.py`, `evidence.py`, `proof.py`).
  - Added lightweight `vnkit check` (project main scene, `res://original/` isolation, duplicate-key JSON check, neutral markup + locale completeness, optional manifest asset check) and `vnkit inspect-image`, while retaining `vnkit text export-csv`/`import-csv`, `vnkit compare-images`, and streaming `vnkit extract-xp3`/`pack-xp3`.
- **Streamlined starter `game/`, scripts, CI and documentation**:
  - Replaced `game/` with a minimal runnable starter scene demonstrating ruby rendering, localisation, isolated save/load and `port_smoke(runner)`.
  - Consolidated documentation into `AGENTS.md`, `docs/TOOLKIT.md`, `docs/DESIGN.md` and `docs/VERIFICATION.md`.
