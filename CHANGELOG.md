# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- **VN Core (`addons/vnkit/core/`)**
  - Normalised IR v1 (`VNScript`, `VNIr`) with validation and caching (`VNScriptLibrary`).
  - Re-entrancy safe `VNRuntime` supporting dialogue, choices (conditions and
    `set` clauses), jumps, cross-script jumps, calls/returns, timers, chapters,
    stage/audio commands and Mode B `plugin` instructions.
  - Deterministic, serialisable `VNRNG` and a side-effect-free `VNCondition`
    expression evaluator.
  - Neutral text markup pipeline (`VNText`): variable interpolation with safe
    escaping, ruby, wait/click-wait tags, Godot BBCode conversion, plain text and
    typing plans.
  - Localisation (`VNLocalization`) with per-key fallback chains and localised
    speaker names/colours.
  - Save slots (`VNSaveService`) with metadata, PNG thumbnails, atomic writes,
    schema field and corrupt-slot isolation; profile (`VNProfile`) with settings,
    read-text database and gallery unlocks.
  - Settings (`VNSettings`) with clamping and persistence.
  - Audio director (`VNAudioDirector`): BGM crossfade/looping, SE pool, voice,
    gallery preview, bus volumes from settings.
  - High-level flow (`VNFlow`): title ↔ game ↔ gallery, autosave on chapter and
    choice prompts, continue, save/load, quit; screens are created before runtime
    events so fresh UI receives every event.
  - Asset resolver (`VNAssetResolver`) using logical manifest keys.
- **Contracts (`addons/vnkit/contracts/`)**
  - `VNRegistry` with per-title scene/script overrides and safe fallback.
  - `VNScreenBase`, `VNTitleScreen`, `VNAdvScreen`, `VNGalleryScreen` contracts
    and logical ids (`VNUiIds`).
- **Default UI (`addons/vnkit/ui_default/`)**
  - Locale-aware system-font theme (`VNTheme`).
  - `VNTextLabel` with built-in ruby (furigana) rendering via `VNRubyEffect`
    (no third-party addon; works with typewriter reveal and line wrapping).
  - Components: `VNStageView`, `VNTextboxView`, `VNChoiceListView`,
    `VNBacklogView`, `VNSaveLoadView`, `VNSettingsView`, `VNPauseMenu`,
    `VNConfirmDialog`, `VNStarfield`.
  - Screens: default title, ADV (auto/skip modes, read-only skipping, quick bar,
    chapter card, thumbnail capture, overlay stack) and gallery (CG viewer +
    music preview).
  - `VNAppRoot` scene controller.
- **Devtools (`addons/vnkit/devtools/`)**
  - F1 `VNDebugOverlay` (runtime state, flags, stage/audio, missing assets, event log).
  - `VNTraceRecorder` for deterministic golden traces.
- **Adapters & tooling (`tools/`)**
  - Python package `vnkit` (standard library runtime): KiriKiri/KAG-subset
    compiler, XP3 reader/writer (raw + zlib, v1/v2 index, multi-segment,
    checksums), text table CSV export/import, CLI (`vnkit build-kirikiri`,
    `pack-xp3`, `extract-xp3`, `text export-csv|import-csv`, `validate-ir`).
  - Demo pipeline (`tools/build_demo.py`) that packs the demo source into an XP3
    archive and compiles it into `game/data`.
- **Demo title "星降るアトリエ" (`game/`)**
  - Three locales (ja/ko/en) including localised UI strings, ruby, voice,
    choices, branches, Mode B mini game plugin, CG ending, autosave/manual save,
    custom title screen and custom textbox overrides.
  - Generated illustration, music, SE and voice assets.
- **Tests**
  - 109 headless GDScript tests (`tests/run_tests.gd`) including demo end-to-end
    golden trace and UI component behaviour.
  - 43 Python tests (`tools/tests/`) covering XP3, text tables, KAG compiler,
    CLI and demo data freshness.
- **Docs & CI**
  - README, design, porting guide, IR spec, adapter guide, UI contract guide,
    verification log; GitHub Actions workflow for tests and macOS/Windows exports.
