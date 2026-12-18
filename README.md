# VN Port Kit

[![CI](../../actions/workflows/ci.yml/badge.svg)](../../actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Godot 4.7.2](https://img.shields.io/badge/Godot-4.7.2-478cbf.svg)](https://godotengine.org)
[![Python 3.11+](https://img.shields.io/badge/python-3.11%2B-3776ab.svg)](tools/pyproject.toml)

A **Godot 4 starter kit for porting Japanese visual novels (미연시) to macOS and
multilingual Windows** — a UI-agnostic VN runtime, a replaceable UI skeleton, an
offline adapter toolchain, and a complete playable demo that shows how every
piece fits together.

![Demo title screen — 星降るアトリエ](docs/images/title.png)

The bundled demo, **星降るアトリエ (Atelier of Falling Stars)**, is not a mockup:
its KiriKiri/KAG sources are packed into an XP3 archive, compiled to IR by the
Python adapter, and played by the same runtime and default UI you get as a
template. It ships Japanese, Korean and English text, ruby, voice, choices,
autosave, a Mode B mini game, a CG ending and two UI overrides.

| Dialogue with custom textbox override | Ruby (furigana) rendered by `VNTextLabel` |
| --- | --- |
| ![Dialogue](docs/images/adv_dialogue.png) | ![Ruby narration](docs/images/adv_ruby.png) |
| **Choices** | **Mode B plugin mini game** |
| ![Choices](docs/images/choice.png) | ![Star brew mini game](docs/images/minigame.png) |
| **CG ending** | **Save / load with thumbnails** |
| ![CG ending](docs/images/cg.png) | ![Save slots](docs/images/save_load.png) |
| **Settings with live language switch** | **Gallery** |
| ![Korean settings](docs/images/settings_ko.png) | ![Gallery](docs/images/gallery.png) |

More screenshots (backlog, pause menu, Korean dialogue, gallery music tab) are
in [`docs/images/`](docs/images/).

## Why this kit

Porting a Japanese VN to Mac + multilingual Windows fails on the same things
every time: Shift-JIS assumptions, missing CJK fonts, per-title bespoke menus
and gameplay, and saves that break across engines. VN Port Kit addresses each
one with a small, explicit design:

- **One normalised IR, many adapters.** Original scripts compile offline to
  `.vns` JSON (26 opcodes: flow, dialogue, stage, audio, timers, chapters,
  plugin hooks). The runtime only executes IR, so adding an engine adapter never
  touches core or UI. See [docs/IR_SPEC.md](docs/IR_SPEC.md).
- **UI skeleton, not UI framework.** Every screen and component is addressed by
  a logical id (`screen:title`, `component:textbox`, …) and can be overridden
  per title with a `.tscn` or `.gd`. The demo overrides only the title screen
  and the textbox's style hooks; everything else is reused. See
  [docs/UI_CONTRACTS.md](docs/UI_CONTRACTS.md).
- **Unicode end-to-end.** Text is UTF-8/Unicode everywhere; CP932 is decoded
  only at the adapter boundary. Assets are addressed by ASCII manifest keys, so
  macOS NFC/NFD and Windows code pages never matter. No registry, no ANSI APIs,
  no OS locale calls.
- **Ruby that actually renders.** Godot 4.7's `RichTextLabel` has no ruby tag, so
  the kit ships `VNTextLabel` + `VNRubyEffect` (pure GDScript): readings are
  drawn above base glyphs, centred, clamped, and revealed with the typewriter —
  including on wrapped lines.
- **Saves that restore instantly.** Game state includes script cursor, call
  stack, flags, RNG state, stage, audio, backlog and the pending wait; loading
  re-syncs the stage, audio and pending line/choice/timer/plugin without
  replaying the script. Autosave on chapter changes and choices, 12 manual
  slots, PNG thumbnails, schema versioning and corrupt-slot isolation.
- **Mode B without fighting the runtime.** Gameplay-heavy titles keep their
  mini games/menus as ordinary Godot scenes. A `plugin` instruction hands
  control to a registered handler (via `ctx.ui_host`) and resumes the script
  with a result. The demo's `star_brew` mini game branches the story.
- **Testable by construction.** `VNContext` runs without a scene tree. The repo
  has 116 headless GDScript tests (including a golden event trace of the full
  demo playthrough), 76 Python tests, a windowed visual tour that captures the
  screenshots above, and CI exporting macOS + Windows builds.

## Quick start

Requirements: [Godot 4.7.2](https://godotengine.org/download) (standard build)
and [uv](https://docs.astral.sh/uv/) for the Python tools.

```bash
# 1. Run the demo
godot --path . --import
godot --path .

# 2. Run the test suites
godot --headless --path . --script res://tests/run_tests.gd
uv sync --project tools
uv run --project tools pytest
uv run --project tools python tools/build_demo.py --check

# 3. (Optional) Capture screenshots — needs a display, not --headless
godot --path . --script res://tests/visual_tour.gd
```

In-game controls: click / `Enter` / `Space` advance (first press completes the
typewriter), `A` auto mode, `S` or hold `Ctrl` skip (read-only aware),
`PageUp` / mouse wheel up backlog, `Esc` / right click menu, `F1` debug overlay
in debug builds.

## How it works

```
original data ──(adapter: XP3/KAG → IR)──▶ scripts/*.vns + text/*.json + manifest.json
                                                   │
┌────────────── VN Core (no UI, no scene tree required) ──────────────┐
│ VNRuntime · VNFlow · VNText · VNLocalization · VNSaveService        │
│ VNProfile · VNSettings · VNAssetResolver · VNAudioDirector · VNRNG  │
└───────────────┬─────────────────────────────────────▲───────────────┘
      events on VNEventBus                            │ intents / flow calls
                ▼                                     │
┌────────────── UI layer (title-owned, replaceable) ─────────────────┐
│ VNAppRoot · VNRegistry overrides · VNScreenBase contracts          │
│ default screens/components · VNTheme · demo/ui/* · demo/gameplay/* │
└────────────────────────────────────────────────────────────────────┘
```

- **Core** (`addons/vnkit/core/`): `VNRuntime` executes IR; `VNFlow` owns the
  title ↔ game ↔ gallery flow; services cover text, locale tables, saves,
  profile/settings, assets and audio. The `VN` autoload (`vn_game.gd`) only boots
  a `VNContext` from the configured `VNConfig` (`res://demo/title.tres` here, or
  `res://game/title.tres` for your port), registers plugins and ticks the runtime.
- **Contracts** (`addons/vnkit/contracts/`): `VNRegistry` (override resolution),
  `VNScreenBase`, `VNTitleScreen`, `VNAdvScreen`, `VNGalleryScreen`, `VNUiIds`.
- **Default UI** (`addons/vnkit/ui_default/`): theme, `VNTextLabel` (ruby),
  stage, textbox, choices, backlog, save/load, settings, pause menu, confirm
  dialog, starfield, three screens and the app root.
- **Devtools** (`addons/vnkit/devtools/`): F1 debug overlay and the event trace
  recorder used for golden tests.
- **Adapters** (`tools/vnkit/`): KiriKiri/KAG-subset compiler, XP3 reader/writer,
  text-table CSV workbench and the `vnkit` CLI.
- **Demo** (`demo/`): the bundled demo title — config (`title.tres`), generated
  data (`demo/data/`), generated assets (`demo/assets/`), UI overrides
  (`demo/ui/`) and plugins (`demo/gameplay/`).

### Repository layout

```
addons/vnkit/
  core/            VNRuntime, VNFlow, VNText, VNLocalization, VNSaveService, …
  contracts/       VNRegistry, VNScreenBase, VNTitleScreen, VNAdvScreen, VNGalleryScreen
  ui_default/      theme, components, screens, app root
  devtools/        VNDebugOverlay, VNTraceRecorder
demo/              bundled demo title: title.tres, main.tscn, data/, assets/, ui/, gameplay/
tests/             GDScript test suite, golden trace, visual tour
tools/             Python package `vnkit`, CLI, demo source, art/audio generators, tests
docs/              DESIGN.md, PORTING_GUIDE.md, IR_SPEC.md, ADAPTERS.md, UI_CONTRACTS.md, images/
.github/workflows/ CI: tests on Linux/macOS/Windows, Python tests, macOS+Windows exports
```

The kit's defaults (`VNConfig.data_root`, `asset_root`, `plugins_script`, the
adapter's `--res-prefix` and the `VN` autoload's fallback config path) assume
`res://game/...` — the folder where **your** ported title lives. The bundled demo
keeps its own `demo/` folder so it can stay as a reference or be deleted.

## Porting a title

1. Scaffold your title folder: `./scripts/new_title.sh` copies `demo/` to `game/`
   and rewrites `res://demo/` → `res://game/` in the copied files and
   `project.godot`. Edit `game/title.tres` (metadata, locales, characters, UI
   overrides, plugin script).
2. Compile the original data:
   `uv run --project tools vnkit build-kirikiri <src|--xp3 game.xp3> --out game/data`.
   For non-KiriKiri engines, implement an adapter exposing the same artefacts
   ([docs/ADAPTERS.md](docs/ADAPTERS.md)).
3. Translate with the CSV workbench:
   `vnkit text export-csv` → translate `ko`/`en`/… and `__ui.*` rows →
   `vnkit text import-csv` (or pass `--translations` to `build-kirikiri`).
4. Play through with the default skeleton to validate IR, text, manifest and
   saves before writing any UI code.
5. Replace only what your title needs via `ui_overrides`: theme, components,
   screens (see the demo's `demo/ui/title_screen.gd` and `textbox_view.gd`,
   copied to `game/ui/` by the scaffold script).
6. Put bespoke gameplay in `game/gameplay/` behind `plugin` instructions (see
   `game/gameplay/star_brew.gd`).
7. Test, export, and check the release checklist in
   [docs/PORTING_GUIDE.md](docs/PORTING_GUIDE.md).

## Documentation

| Document | Contents |
| --- | --- |
| [docs/DESIGN.md](docs/DESIGN.md) | Architecture, design decisions, limits and future work |
| [docs/PORTING_GUIDE.md](docs/PORTING_GUIDE.md) | Step-by-step porting workflow, platform notes, release checklist |
| [docs/IR_SPEC.md](docs/IR_SPEC.md) | IR v1 opcodes, condition language, text markup, save state schema |
| [docs/ADAPTERS.md](docs/ADAPTERS.md) | KAG subset, XP3 format support, manifest keys, translation workbench, adding adapters |
| [docs/UI_CONTRACTS.md](docs/UI_CONTRACTS.md) | Logical UI ids, screen/component contracts, ruby rendering, theming, plugin UI |
| [docs/VERIFICATION.md](docs/VERIFICATION.md) | Test/export/screenshot evidence log for the current revision |
| [CHANGELOG.md](CHANGELOG.md) | Release history |

## Verification

Everything below is reproducible from a clean checkout; see
[docs/VERIFICATION.md](docs/VERIFICATION.md) for the full log.

- `godot --headless --path . --script res://tests/run_tests.gd` → **116 tests,
  116 passed** (core, audio, UI components, demo end-to-end with golden trace)
- `uv run --project tools pytest` → **76 passed** (XP3, text tables, KAG
  compiler, IR/condition parity, CLI, demo freshness and translation coverage)
- `uv run --project tools python tools/build_demo.py --check` → `demo/data` is
  up to date with the demo source
- Exports: macOS universal `.zip` (x86_64 + arm64, ad-hoc signed) and Windows
  x64 `.exe`; the exported macOS app launches headlessly and exits cleanly
- `tests/visual_tour.gd` captures all screenshots in `docs/images/` from the
  real windowed game

## Limits and roadmap

- The bundled adapter targets KiriKiri/KAG (a strict, documented subset) with
  unencrypted XP3 archives; encrypted archives, other engines (System4, BGI,
  NScripter, …) and proprietary image/audio formats need adapter-side extractors.
- Horizontal text only; vertical writing and full kinsoku are future work.
- Fonts are resolved from OS `SystemFont` chains (no font files bundled). Bundle
  licensed fonts under `game/assets/fonts/` (or `demo/assets/fonts/`) for
  pixel-identical typography.
- macOS builds are ad-hoc signed by default; configure Developer ID +
  notarization in `export_presets.cfg` for distribution outside the repo.

## Credits & license

MIT — see [LICENSE](LICENSE). Demo illustrations were generated for this
repository with an AI image model; demo music, sound effect and voice line were
synthesised by `tools/demo_art/gen_audio.py` (macOS `say` voice "Kyoko").
Built with [Godot Engine](https://godotengine.org) 4.7.2.
