# VN Port Kit

[English](README.md) | [한국어](README.ko.md)

[![CI](../../actions/workflows/ci.yml/badge.svg)](../../actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Godot 4.7.2](https://img.shields.io/badge/Godot-4.7.2-478cbf.svg)](https://godotengine.org)
[![Python 3.11+](https://img.shields.io/badge/python-3.11%2B-3776ab.svg)](tools/pyproject.toml)

**Put the original game in [original/](original/README.md) and ask the AI agent to port it.**
Include platform and language preferences. The agent owns investigation, conversion, Godot implementation, testing and local packaging.

Instead of forcing every visual novel or dating sim through a rigid opcode VM or opinionated UI skeleton, VN Port Kit provides **thin, opt-in Godot 4 primitives** plus a **fast verification, GPU screenshot capture and standalone export harness** — leaving full architectural autonomy to the AI to faithfully recreate whatever the original game actually does (16:9 or 4:3, ADV, NVL, layered sprites, dating/raising sims, hybrid RPGs, custom shaders and menus).

[Agent rules](AGENTS.md) · [Toolkit reference](docs/TOOLKIT.md) · [Design](docs/DESIGN.md)

## Standard porting prompt

Place the original game files in `original/`, adjust the bracketed (`[...]`) fields below, and send this prompt to your AI agent:

```text
Port the game in original/ into a standalone Godot 4 build following AGENTS.md.

- Target languages: [Japanese (original), Korean] (or "Original language only")
- Target platforms: [macOS, Windows]
- Requirements:
  1. Start with static inspection and record a checklist of original screens, options, shortcuts, script commands, and endings/extras in game/PORT_NOTES.md before coding.
  2. Faithfully recreate original UI artwork, layout, options, shortcuts, save/load, and backlog with full runtime wiring.
  3. Localize baked UI text and create missing UI graphics with image-cli, visually inspecting isolated UI-only crops locally first so no NSFW or sensitive artwork is ever sent.
  4. Visually inspect legacy decoder output, localized UI, and key screens via real GPU captures (./scripts/capture.sh), and finish with ./scripts/verify.sh and ./scripts/export.sh (including isolated native smoke testing on locally runnable OSes).
  5. Never commit or push original inputs or ported game files, and clearly separate verified evidence from unverified/pending targets in the final report.
```

## What is in the kit

- **Opt-in GDScript primitives (`addons/vnkit/`):**
  - **Ruby that renders (`VNTextLabel` + `VNRubyEffect`)**: pure-GDScript furigana above base glyphs, synced with typewriter reveal and wrapped lines.
  - **Neutral text markup (`VNText`)**: `[ruby]`, `[br]`, `[w=N]`, `[wc]`, `[b]`, `[i]`, `[color]`, `[size]`, `[name]`, `[var=k]` with safe bracket escaping and typing plans.
  - **Unicode localisation (`VNLocalization`)**: flat `text/<locale>.json` tables, live locale switching, fallback chain and `__var.*` defaults.
  - **Atomic saves & persistent profiles (`VNStorage`, `VNSaveStore`, `VNProfile`)**: `.tmp`→rename writes, arbitrary title-defined save states, numbered + named slots (autosave, quick-save, paginated grids), PNG thumbnails, corrupt-slot isolation, freeform settings, read-text tracking, generic unlocks (`cg`, `bgm`, `scene`, `ending`) and global `sf.*` flags.
  - **Flexible VN audio (`VNAudio`)**: `BGM`, `BGS`, `SE`, `Voice` buses, crossfading BGM/BGS with intro `loop_offset`, SE pool, and multi-channel voice playback (chorus + per-character volume multipliers).
  - **CJK-aware system font chains (`VNFonts`)** and **deterministic RNG (`VNRNG`)**.
- **Non-intrusive verification & GPU capture harness (`PortKit` + `scripts/`):**
  - `scripts/check_godot.py` catches Godot `SCRIPT ERROR:` / `ERROR:` even when `--headless` exits 0.
  - `PortKit` isolates storage during `--smoke`, calls `port_smoke(runner)` on `game/main.tscn`, and captures real OpenGL3 GPU PNG screenshots via `./scripts/capture.sh`.
  - `./scripts/export.sh` builds standalone macOS universal `.app` bundles and Windows x64 `.exe` packages, verifies `codesign --verify --deep --strict`, and smoke-tests the exported macOS app in isolation.
- **Zero-dependency Python helper CLI (`tools/vnkit/`):**
  - `vnkit check` (project sanity, duplicate-key-free JSON, locale completeness, markup validation, optional manifest check)
  - `vnkit text export-csv` / `import-csv` (translation CSV workbench)
  - `vnkit inspect-image` / `compare-images` (stdlib PNG non-blank check and pixel diff)
  - `vnkit extract-xp3` / `pack-xp3` (streaming standard unencrypted XP3 archives)

## Quick start

Requirements: [Godot 4.7.2](https://godotengine.org/download) (standard build) and [uv](https://docs.astral.sh/uv/).

```bash
# 1. Verify the starter scene + toolkit self-tests + project check
./scripts/verify.sh

# 2. Fast title-only verify while porting
./scripts/verify.sh --port-only

# 3. Capture real GPU PNG screenshots (windowed OpenGL3)
./scripts/capture.sh --out build/captures

# 4. Run interactively
godot --path .

# 5. Export standalone macOS + Windows builds
./scripts/export.sh
```

## Repository layout

```
AGENTS.md            AI entry contract: rules, workflow, autonomy & done criteria
original/            user-provided original game files (git/Godot-ignored input)
game/                the ported game (minimal runnable starter; replace freely)
addons/vnkit/        opt-in GDScript primitives + PortKit smoke/capture autoload
tools/
  vnkit/             check, texttable (CSV), markup, imagediff, xp3, cli
  tests/             Python helper tests
tests/               headless GDScript tests for addons/vnkit/
docs/                DESIGN.md, TOOLKIT.md, VERIFICATION.md
scripts/             verify.sh, capture.sh, export.sh, check_godot.py
.github/workflows/   CI: Linux/macOS/Windows GDScript tests, Python tests, exports
```

## License

MIT — see [LICENSE](LICENSE). Built with [Godot Engine](https://godotengine.org) 4.7.2.
