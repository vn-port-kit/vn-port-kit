# VN Port Kit

[English](README.md) | [한국어](README.ko.md)

[![CI](../../actions/workflows/ci.yml/badge.svg)](../../actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Godot 4.7.2](https://img.shields.io/badge/Godot-4.7.2-478cbf.svg)](https://godotengine.org)
[![Python 3.11+](https://img.shields.io/badge/python-3.11%2B-3776ab.svg)](tools/pyproject.toml)

**Put the original game in [original/](original/README.md) and ask the AI agent to port it.**
Include platform and language preferences. The agent handles the code, configuration, testing and packaging.

The agent investigates the source and writes a title-specific converter. Story-driven games can use VN scripts (A) and plugins (B). Simulations, RPGs and action games can run a Godot scene with shared services (C) or their own runtime (D). The agent records behavior from the original, compares observations, fixes failures and repeats the checks. Support depends on the source formats and available evidence. The kit includes no universal converter.

The agent indexes the source in bulk, preserves core content, rules and distinctive screens/menus without flattening them to generic defaults, and verifies rendered builds with real GPU captures. The final audit distinguishes GPU export inspections (`VERIFIED_EXPORT`), optional original comparisons (`VERIFIED_DIRECT`), automated checks and results inferred from tested variants. The exported game must run without the original executable or Wine.

[Agent rules](AGENTS.md) · [Mode selection and checks](docs/AGENT_WORKFLOW.md)

## What is in the kit

- **Shared IR for A/B.** Original scripts compile to
  `.vns` JSON (26 opcodes: flow, dialogue, stage, audio, timers, chapters,
  plugin hooks). The runtime only executes IR; the per-title converter is the
  only place that knows the original engine. See [docs/IR_SPEC.md](docs/IR_SPEC.md)
  and [docs/ADAPTERS.md](docs/ADAPTERS.md).
- **UI skeleton, not UI framework.** Every screen and component is addressed by
  a logical id (`screen:title`, `component:textbox`, …) and overridden per title
  with a `.tscn` or `.gd`. See [docs/UI_CONTRACTS.md](docs/UI_CONTRACTS.md).
- **Unicode end-to-end.** Text is UTF-8/Unicode everywhere; legacy encodings
  (CP932/Shift-JIS, …) are decoded only at the converter boundary. Assets are
  addressed by ASCII manifest keys, so macOS NFC/NFD and Windows code pages never
  matter.
- **Ruby that renders.** Godot 4.7's `RichTextLabel` has no ruby tag, so the kit
  ships `VNTextLabel` + `VNRubyEffect` (pure GDScript): readings drawn above base
  glyphs, clamped, revealed with the typewriter, including wrapped lines.
- **Saves that restore instantly.** State includes script cursor, call stack,
  flags, RNG state, stage, audio, backlog and the pending wait; loading re-syncs
  stage/audio and the pending line/choice/timer/plugin without replaying.
  Autosave, 12 manual slots, PNG thumbnails, schema field and corrupt-slot
  isolation. Note: saves store instruction indices, so re-rendering scripts can
  invalidate old saves (see `AGENTS.md`).
- **Mode B without fighting the runtime.** Gameplay-heavy titles keep mini-games
  and menus as ordinary Godot scenes behind `plugin` instructions, resuming the
  script with a result.
- **Contract tooling for agents.** `vnkit audit` cross-checks config, IR, text
  tables, manifest, assets, speakers, UI overrides and plugin registration;
  `validate-ir`, the CSV translation workbench and XP3 archive tools cover the
  rest. `scripts/verify.sh` is the single definition-of-done command.

## Agent quick start

Requirements: [Godot 4.7.2](https://godotengine.org/download) (standard build)
and [uv](https://docs.astral.sh/uv/) for the Python tools.

The repository ships a minimal runnable `game/` skeleton (one line of dialogue,
no assets) so the project boots and the audit passes out of the box. Replace it
with your ported title following [AGENTS.md](AGENTS.md).

```bash
# 1. Check the starter skeleton (import, smoke playthrough, tests, audit)
./scripts/verify.sh

# 2. Run the starter title
godot --path .

# 3. While porting: audit the title contract
uv run --project tools vnkit audit --root . --config res://game/title.tres

# 4. Export macOS + Windows builds
./scripts/export.sh
```

In-game controls: click / `Enter` / `Space` advance (first press completes the
typewriter), `A` auto mode, `S` or hold `Ctrl` skip (read-only aware),
`PageUp` / mouse wheel up backlog, `Esc` / right click menu, `F1` debug overlay
in debug builds.

## How it works

```
original data ──(per-title converter, written by the agent)──▶ scripts/*.vns
                                                               text/<locale>.json
                                                               manifest.json
                                                    │
┌────────────── VN Core (no UI, no scene tree required) ──────────────┐
│ VNRuntime · VNFlow · VNText · VNLocalization · VNSaveService        │
│ VNProfile · VNSettings · VNAssetResolver · VNAudioDirector · VNRNG  │
└───────────────┬─────────────────────────────────────▲───────────────┘
      events on VNEventBus                            │ intents / flow calls
                ▼                                     │
┌────────────── UI layer (title-owned, replaceable) ─────────────────┐
│ VNAppRoot · VNRegistry overrides · VNScreenBase contracts          │
│ default screens/components · VNTheme · game/ui/* · game/gameplay/* │
└────────────────────────────────────────────────────────────────────┘
```

### Repository layout

```
AGENTS.md            AI entry contract: workflow, decisions, done criteria
original/            user-provided original game files (git/Godot-ignored input)
game/                ported title (skeleton): title.tres, main.tscn, data/, assets/, gameplay/, ui/
addons/vnkit/
  core/              VNRuntime, VNFlow, VNText, VNLocalization, VNSaveService, …
  contracts/         VNRegistry, VNScreenBase, VNTitleScreen, VNAdvScreen, VNGalleryScreen, VNUiIds
  ui_default/        theme, components, screens, app root
  devtools/          VNDebugOverlay, VNTraceRecorder
tools/
  vnkit/             audit, ir, imagediff, texttable, xp3, cli
  tests/             Python tests for the contract tooling
examples/            minimal Mode A/B converter, plugin & UI override reference (excluded from exports)
tests/               headless GDScript test suite (runtime, UI contracts)
docs/                DESIGN.md, PORTING_GUIDE.md, IR_SPEC.md, ADAPTERS.md, UI_CONTRACTS.md
scripts/             verify.sh, capture.sh, export.sh
.github/workflows/   CI: GDScript tests on Linux/macOS/Windows, Python tests + audit, exports
```

## Documentation

| Document | Contents |
| --- | --- |
| [AGENTS.md](AGENTS.md) | Entry contract for AI agents: rules, workflow, data contract, definition of done, reporting |
| [docs/PORTING_GUIDE.md](docs/PORTING_GUIDE.md) | Detailed porting workflow, config reference, platform notes, release checklist |
| [docs/DESIGN.md](docs/DESIGN.md) | Architecture, design decisions, limits and future work |
| [docs/IR_SPEC.md](docs/IR_SPEC.md) | IR v1 opcodes, condition language, text markup, save state schema |
| [docs/ADAPTERS.md](docs/ADAPTERS.md) | Data contract, manifest keys, per-title converter guide, KiriKiri notes, translation workbench |
| [docs/UI_CONTRACTS.md](docs/UI_CONTRACTS.md) | Logical UI ids, screen/component contracts, ruby rendering, theming, plugin UI |
| [docs/VERIFICATION.md](docs/VERIFICATION.md) | Test/export evidence log for the current revision |
| [CHANGELOG.md](CHANGELOG.md) | Release history |

## Verification

Local starter and fixture checks are described in
[docs/VERIFICATION.md](docs/VERIFICATION.md).

- `godot --headless --path . -- --smoke` → **OK** (plays the starter title)
- `godot --headless --path . --script res://tests/run_tests.gd` → **123 tests,
  123 passed** (core, audio, UI components, registry/contracts)
- `uv run --project tools pytest -q` → **116 passed** (IR/condition parity, XP3,
  PNG inspect/diff, text tables, CLI, audit, port workflow/evidence, reference converter)
- `uv run --project tools vnkit audit --root . --config res://game/title.tres`
  → `audit ok`
- Exports: macOS universal `.zip` (x86_64 + arm64, ad-hoc signed) and Windows
  x64 `.exe`; the exported macOS app launches headlessly with `--smoke`

## Limits and roadmap

- No bundled engine adapter: encrypted archives and proprietary
  image/audio/script formats are the converter's responsibility per title.
- The user must place the original game files in `original/`; the kit does not
  download or include any original game data.
- Horizontal text only; vertical writing and full kinsoku are future work.
- Fonts are resolved from OS `SystemFont` chains (no font files bundled). Bundle
  licensed fonts under `game/assets/fonts/` and override the theme for
  pixel-identical typography.
- Saves are instruction-index based; a released port must handle script edits
  carefully.
- macOS builds are ad-hoc signed by default; configure Developer ID +
  notarization in `export_presets.cfg` for distribution outside the repo.

## Credits & license

MIT — see [LICENSE](LICENSE). Built with
[Godot Engine](https://godotengine.org) 4.7.2.
