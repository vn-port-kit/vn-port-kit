# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added — Unified playable workflow, signature preservation and GPU capture

- **`VERIFIED_EXPORT` visual verification & `adopted_ui` allowlist** (`tools/vnkit/proof.py`, `evidence.py`, `imagediff.py`, `audit.py`):
  - Distinctive screens, unusual menus, HUDs and bespoke interactions in `source_index.direct` can now be verified from a static `source_spec` + real GPU screenshot capture (`VERIFIED_EXPORT`, rejecting blank/uniform PNGs via `imagediff.inspect_png`) without requiring Wine, alongside optional `VERIFIED_DIRECT` original-vs-export comparison.
  - Optional `source_index.adopted_ui` explicitly allows adopting themed `ui_default` only for genuinely generic utility screens (`component:save_load`, `component:settings`, `component:backlog`, `component:confirm`, `component:pause_menu`, `screen:gallery`), while rejecting core/distinctive screens (`screen:title`, `screen:adv`, `component:stage`, `component:textbox`, `component:choice_list`).
  - Removed hardcoded `"— VN PORT KIT —"` eyebrow text from `VNTitleScreenDefault` (now opt-in via `VNConfig.extra["title_eyebrow"]`).
- **Real GPU screenshot capture** (`scripts/capture.sh`, `addons/vnkit/core/vn_game.gd`, `addons/vnkit/devtools/port_smoke.gd`):
  - Captures real OpenGL3 windowed PNGs (`title.png`, requested `input.captures` or first dialogue line, C/D `port_capture` + case frame, and `captures.json`), supporting both project and `--exported` macOS apps; fails fast if `--capture-dir` is combined with `--headless`.
- **Mode C/D fine-grained coverage targets** (`port_smoke.gd`, `proof.py`, `port.py`):
  - Smoke traces emit `obs:<case>:<expect_key>` for all modes and `hit:<id>` from optional `_hits` in Mode C/D `port_smoke()` returns.
- **Scoped verification & one-shot `vnkit port` CLIs** (`scripts/verify.sh`, `tools/vnkit/port.py`, `cli.py`):
  - Added `scripts/verify.sh --port-only` and automatic scoped dispatch during iterative non-export `vnkit port` runs when kit files match `build/port/kit-verified.json` (`--export` and `--full-verify` always run full verification).
  - Added `--init-index`, `--sync-files`, `--status`, `--verify-capture`, `--compare`, `--record-platform`, draft `--preview`, structured recovery `hints`, and `host_capabilities` / `remote_only_pending` → `handoff_partial_pending_remote_native_runs` when only another OS's native run remains.

### Added — Hardening, global flags, visual diffing and port reference

- Persistent cross-playthrough system flags (`sf.*`) stored in `VNProfile.flags`
  and supported across IR `set`, `VNCondition`, `plugin.var`, and `[var=sf.*]`
  text interpolation.
- Zero-dependency stdlib PNG decoder and visual comparison tool
  (`vnkit.imagediff`, `vnkit compare-images`) plus mechanical PNG dimension and
  optional `max_mae`/`max_diff_ratio` enforcement in `proof.comparison()`.
- Minimal reference port under `examples/minimal_port/` (deterministic
  converter, Mode B plugin with deterministic headless path, and `VNTextboxView`
  override; ignored by Godot and excluded from exports).
- Dynamic export artifact path resolution from `export_presets.cfg` in
  `vnkit.proof`, `vnkit.evidence` and `scripts/export.sh`, plus `VN_GODOT_VERSION`
  override in `scripts/verify.sh`.
- Streaming XP3 reader/extractor (`xp3.iter_xp3`, seek-based `list_xp3`/`extract_xp3`)
  that validates paths upfront and avoids loading multi-GB archives into RAM.
- Backlog flag-variable snapshots, ruby/BBCode rendering (`VNTextLabel`), and
  voice replay buttons (`voice_replay_requested`); dynamically localised save
  previews and confirmation before overwriting incompatible or corrupt saves.

### Fixed

- Translation markup audit (`tools/vnkit/markup.py`, `audit.py`) now enforces
  strict syntax/nesting and variable parity while allowing locale-specific
  `[ruby]`, `[br]`, and formatting tags to differ freely across translations
  (reporting pause tag differences as warnings instead of errors).
- `VNStageView` now emits `movie_stopped` on movie/placeholder completion (and
  via `stop_movie()`) to clear `state.stage["movie"]`, while transient one-shot
  FX (`shake`, `flash`) no longer stick in save snapshots and persistent
  `fade_out`/custom FX restore cleanly on `rebuild()`.
- `VNRubyEffect` and `VNTextLabel` now isolate glyph buffers per label
  instance (`owner_id`), separate adjacent identical readings via
  `relative_index`, avoid duplicating readings across wrapped lines, and centre
  using actual `TextServer` glyph advances.
- `VNTextboxView` now resumes typing at `[wc]` click-waits (showing the continue
  indicator while paused), fast-forwards mid-typing clicks to the next `[wc]`,
  and caps per-frame character reveal so large deltas never overshoot pauses.
- `VNContext.variables()` renders whole-number JSON floats without `.0`.
- `VNAdvScreenDefault` captures save thumbnails on demand (before opening
  overlays or during autosave) instead of running GPU readbacks every 0.4s;
  title and gallery screens no longer poll `grab_focus()` every frame.
- `tools/vnkit/ir.py` and `addons/vnkit/core/vn_ir.gd` now match on ASCII
  identifier/digit rules, `choice.options[*].set` validation, and `bgm.fade`
  type checks.
- `evidence.build_digest()` excludes unrelated `tests/` and `tools/tests/`
  edits so test-only changes do not churn build receipts.

### Added — Agent workflow and independent scenes

- Source fingerprinting, converter coverage, JSON diagnostics and local phase history.
- Independent Godot scenes with shared services (C) or title-owned runtime (D).
- Isolated named smoke cases for all modes and synthetic multi-route integration tests.
- Runtime failure state, stricter validation, version-aware save loading, indexed
  locale variables and batched read marks.

### Changed — AI-first restructure

- Removed the bundled demo title, KiriKiri/KAG adapter, demo build/art tooling,
  `scripts/new_title.sh`, golden trace and visual tour. The kit now ships a
  minimal `game/` skeleton (one starter line, no assets) instead.
- Added `AGENTS.md`: entry contract for AI agents (rules, porting workflow,
  data contract, decision rules, definition of done, reporting format).
- Added `vnkit audit`: cross-checks `VNConfig`, IR scripts (including
  cross-script jumps), text ids per locale, manifest entries and files on disk,
  asset references, speaker ids, UI override ids/files and plugin registration.
- `vnkit` CLI: replaced `build-kirikiri` with `audit`; kept `validate-ir`,
  text CSV workbench and XP3 pack/extract helpers.
- `scripts/verify.sh` now runs Godot import, headless `--smoke` playthrough,
  GDScript tests, Python tests, IR validation and project audit.
- Tests no longer reference a demo: GDScript tests use self-contained synthetic
  fixtures; Python tests cover the audit and CLI without a bundled adapter.
- Project defaults now target `res://game/...` with generic project/user-dir/
  export names. Docs rewritten around `AGENTS.md` and the data contract.
- Added `original/` as the user-provided input folder for original game files
  (git-ignored, Godot-ignored via `.gdignore`, excluded from exports). Agents
  read from it and ask the user to populate it when empty.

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
    archive and compiles it into `demo/data`.
- **Demo title "星降るアトリエ" (`demo/`)**
  - Three locales (ja/ko/en) including localised UI strings, ruby, voice,
    choices, branches, Mode B mini game plugin, CG ending, autosave/manual save,
    custom title screen and custom textbox overrides.
  - Generated illustration, music, SE and voice assets.
- **Tests**
  - 116 headless GDScript tests (`tests/run_tests.gd`) including demo end-to-end
    golden trace, audio buses/volumes and UI component behaviour.
  - 76 Python tests (`tools/tests/`) covering XP3, text tables, KAG compiler,
    IR/condition validation parity, CLI and demo data freshness.
- **Docs & CI**
  - README, design, porting guide, IR spec, adapter guide, UI contract guide,
    verification log; GitHub Actions workflow for tests and macOS/Windows exports.

### Changed

- The bundled demo title moved from `game/` to `demo/`. `game/` is now the
  documented home for your ported title: `scripts/new_title.sh` copies `demo/`
  to `game/` and rewrites `res://demo/` → `res://game/` in `project.godot` and
  the copied files. Demo gameplay scripts no longer declare global `class_name`s,
  so `demo/` and `game/` can coexist while the demo stays as a reference.

### Fixed

- `VNAudioDirector` now routes players to the `BGM` / `SE` / `Voice` buses so the
  per-category volume settings actually apply; `stop_all()` added for clean exit.
- `VNStageView`: interrupted background/CG crossfades no longer orphan nodes,
  `cg_hide` during a crossfade removes both layers, placeholders upgrade to real
  sprites, and a missing pose followed by a valid pose restores visibility.
- `VNContext.variables()` now exposes every `__var.<key>` default (not only
  `name`), matching the documented precedence flags > locale > config.
- Cross-script `jump` clears the call stack instead of keeping stale return PCs.
- `VNRuntime.restore()` skips choices with no visible options and continues from
  the saved program counter; invalid-wait recovery emits `state_restored`.
- `VNProfile.reset_all()` reconciles the active locale with the reset settings.
- Save-slot dates are shown in local time; settings sliders share the model's
  clamping constants; gallery preview stops when leaving via the flow; `VN.boot()`
  disposes an existing context before rebooting.
- KiriKiri adapter: CP932 scenario fallback, KiriKiri 0–100 `vol` normalisation,
  `@textid` no longer consumes a sequential id.
- Python IR validator now checks conditions and `bgm.fade` like the GDScript
  runtime; `ir_version` must be exactly 1 (1.0 accepted, 1.5 rejected).
