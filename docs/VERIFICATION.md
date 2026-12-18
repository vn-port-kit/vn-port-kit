# Verification Log

Evidence for the current revision. All commands are run from the repository root.

**Environment used for this log**

| Tool | Version |
| --- | --- |
| OS | macOS 27.2.1 (arm64) |
| Godot | 4.7.2.stable.official.ed1daf0bf |
| Python | 3.15.2 via `uv` (tools require 3.11+) |
| ffmpeg | system build with native Vorbis encoder (art/audio generation only) |

## 1. GDScript test suite (headless)

```bash
godot --headless --path . --import
godot --headless --path . --script res://tests/run_tests.gd
```

Result: **116 tests, 116 passed, 0 failed** (~0.6 s), no engine errors/warnings,
no leaked objects at exit.

| File | Tests | Covers |
| --- | --- | --- |
| `tests/test_condition.gd` | 7 | literals, flags, comparisons, logic, precedence, errors |
| `tests/test_rng.gd` | 8 | determinism, state round-trip, ranges, 32-bit bounds |
| `tests/test_text.gd` | 9 | variable resolution/escaping, BBCode, ruby, waits, plain text, typing plans |
| `tests/test_ir_script.gd` | 9 | IR validation, labels/targets, error reporting, library cache, version strictness |
| `tests/test_localization.gd` | 6 | locale switching, per-key fallback, speakers, `__var.*` variables and precedence, settings sync |
| `tests/test_runtime.gd` | 16 | say/advance, read tracking, choices, set/if/jump/call/ret, cross-script jumps & call-stack reset, timers, plugins (sync/async/missing), stage/audio events, re-entrant intents |
| `tests/test_save_restore.gd` | 9 | snapshot/restore at say/choice/timer/plugin, empty-option choice recovery, slot listing, latest, corruption, thumbnails, JSON round-trip |
| `tests/test_flow.gd` | 8 | title/adv/title transitions, autosave on chapter & choice, manual save/load, continue, gallery, quit, thumbnails |
| `tests/test_profile_settings.gd` | 7 | clamping, persistence, config defaults, read DB, gallery unlocks, reset (incl. locale reconciliation), storage helpers |
| `tests/test_assets.gd` | 3 | manifest resolution, missing keys, reload |
| `tests/test_audio.gd` | 4 | category buses (BGM/SE/Voice), volume→bus dB/mute, playback API with missing assets, runtime audio commands & restore sync |
| `tests/test_ui_registry.gd` | 5 | default scene table, overrides, script/scene instantiation, contracts |
| `tests/test_ui_components.gd` | 18 | textbox typewriter/wait tags/locale refresh, ruby label metrics, choices, stage events/rebuild/crossfade cleanup/placeholder upgrade, backlog, pause menu, confirm dialog, save/load view, settings view, default title/ADV screens, auto/skip modes, gallery, trace recorder |
| `tests/test_demo_e2e.gd` | 7 | demo config/data consistency, UI overrides, both branches, golden trace, save/load round-trip, language switching, ruby/wait normalisation |

Golden trace: `tests/golden/demo_trace.json` (53 semantic events for the
"help" playthrough with the default headless plugin score). Regenerate with
`tests/update_golden.gd` only on intentional scenario changes.

## 2. Python tooling tests

```bash
uv sync --project tools
uv run --project tools pytest -q
```

Result: **76 passed** (~0.2 s).

| File | Tests | Covers |
| --- | --- | --- |
| `tools/tests/test_xp3.py` | 10 | pack/read round-trip, metadata/compression, determinism, directory pack/extract, compressed index, v2 indirect index, encrypted detection, corruption, unsafe paths |
| `tools/tests/test_texttable.py` | 8 | sorted tables, CSV export layout, non-empty import, BOM/reserved columns, fresh tables, round-trip |
| `tools/tests/test_kirikiri.py` | 19 | dialogue/speakers/voice, inline markup, all commands, aliases, jump/call/set, if/elsif/else nesting, choices/conditions, multi-link lines, plugins/chapters/ids, `@textid` counter behaviour, volume percentage normalisation, CP932 decoding & undecodable input, expression conversion, compile errors with line numbers, directory & XP3 builds, manifest scanning |
| `tools/tests/test_ir.py` | 29 | condition grammar parity with `VNCondition` (valid/invalid cases), `if`/choice condition validation, `bgm.fade`/`wait`/`set`/`char_show` field checks, `ir_version` strictness, label/target errors |
| `tools/tests/test_cli.py` | 6 | `build-kirikiri`, XP3 pack/extract, error exit codes, `text export-csv`/`import-csv`, `validate-ir`, `python -m vnkit` |
| `tools/tests/test_demo_build.py` | 4 | demo data freshness, IR validity, translation coverage (ja/ko/en incl. all `__ui.*`), manifest ↔ asset consistency |

Demo freshness and IR validation:

```
$ uv run --project tools python tools/build_demo.py --check
demo/data is up to date (31 text ids, scripts: main, epilogue)

$ uv run --project tools vnkit validate-ir demo/data/scripts
ok   demo/data/scripts/epilogue.vns
ok   demo/data/scripts/main.vns
```

`tools/build_demo.py` packs `scenario/` + `demo/assets/` into an XP3 archive
(`build/demo_source.xp3`, ~4.2 MB), compiles from the archive, and merges
`tools/demo_source/translations.csv` (80 rows: 31 scenario ids, `__var.name`,
48 `__ui.*` strings).

## 3. Demo data summary

- Scripts: `main` (48 instructions), `epilogue` (20 instructions) — IR v1
- Text ids: 31 scenario ids + 48 `__ui.*` + `__var.name`, complete in ja, ko, en
- Manifest: 7 images (`bg` ×2, `chars` ×3, `cg` ×1, `ui` ×1), 4 audio
  (`bgm` ×2, `se` ×1, `voice` ×1), 0 movies
- Assets: 4.0 MB total (AI-generated illustrations + synthesised music/SE/voice)

## 4. Exports

```bash
godot --headless --path . --export-release "macOS" build/macos/VNPortKitDemo.zip
godot --headless --path . --export-release "Windows Desktop" build/windows/VNPortKitDemo.exe
```

| Artifact | Size | Details |
| --- | --- | --- |
| `build/macos/VNPortKitDemo.zip` | 67.8 MB | `VN Port Kit Demo.app`, universal (`x86_64 arm64`), ad-hoc signed (`Identifier=dev.vnportkit.demo`) |
| `build/windows/VNPortKitDemo.exe` | 116.1 MB | PE32+ x86-64 GUI executable with embedded PCK |

Exported macOS app smoke test (plays the demo headlessly inside the exported
build — exercising compiled scripts, text tables, manifest assets, overrides and
the plugin registry):

```bash
unzip -q build/macos/VNPortKitDemo.zip -d build/macos/app
"build/macos/app/VN Port Kit Demo.app/Contents/MacOS/VN Port Kit Demo" --headless -- --smoke
# VNKit smoke test: OK (frames=113, lines=18)   exit code 0, 0 ERROR/WARNING lines
```

The same smoke mode works from the editor binary:
`godot --headless --path . -- --smoke`. In exported builds, user arguments must
follow `--`.

Both presets include `*.vns` and `*.json` and exclude `tests/`, `docs/`,
`tools/`, `build/`, `scripts/`. The Windows executable was cross-exported on
macOS and verified structurally (`file`); runtime testing on Windows is done by
CI's Windows test job and should be repeated locally with `wine` or a Windows
machine for release builds.

## 5. Visual verification

```bash
godot --path . --script res://tests/visual_tour.gd
```

The tour boots the real windowed game with a clean profile, plays through
title → narration → voiced line → ruby line → choice → plugin mini game → CG →
pause → backlog → save → settings → Korean language switch → ending → gallery,
and saves 16 screenshots to `docs/images/`:

`title`, `adv_narration`, `adv_dialogue`, `adv_ruby`, `choice`, `minigame`,
`cg`, `pause`, `backlog`, `save_load`, `settings`, `settings_ko`, `adv_ko`,
`title_continue`, `gallery`, `gallery_music` (all 1280×720 PNG).

The tour was run repeatedly (16+ consecutive successful runs) after making the
window stay frontmost (`always_on_top`) so macOS does not throttle drawing for
occluded windows. Every screenshot was inspected for layout, localisation,
ruby rendering, z-order and clipping.

## 6. Continuous integration

`.github/workflows/ci.yml` runs on every push to `main` and on pull requests:

- **GDScript tests** on `ubuntu-latest`, `macos-latest`, `windows-latest`
  (Godot 4.7.2 downloaded per OS, headless import + suite)
- **Python tests** on `ubuntu-latest`: `uv sync`, `pytest`, `build_demo.py --check`,
  `vnkit validate-ir`
- **Export** on `macos-latest`: installs Godot 4.7.2 + export templates, exports
  macOS and Windows builds, smoke-tests the exported macOS app headlessly
  (`--headless -- --smoke`) and uploads both artifacts

Verified CI run on the organization repository:
[run 50231390348](https://github.com/vn-port-kit/vn-port-kit/actions/runs/50231390348)
on `main` — **success**: GDScript tests on Ubuntu, macOS and Windows; Python
tooling tests & demo freshness; macOS + Windows export with exported-app smoke
test. The repository is owned by the [vn-port-kit](https://github.com/vn-port-kit)
organization.

## 7. Review pass

An independent read-only review of the first pushed revision found 17 issues
across core, UI, adapter and docs (for example players not routed to the BGM/SE/
Voice buses, interrupted CG crossfades leaving stale nodes, `__var.*` only
honoured for `name`, stale call stacks after cross-script jumps, missing CP932
decoding, and a Python validator that skipped conditions). All were fixed and
covered by new tests in `tests/test_audio.gd`, `tests/test_ui_components.gd`,
`tests/test_runtime.gd`, `tests/test_save_restore.gd`,
`tests/test_localization.gd`, `tests/test_profile_settings.gd`,
`tools/tests/test_ir.py` and `tools/tests/test_kirikiri.py`.

## 8. Known limitations verified

- Encrypted XP3 archives raise a clear error (covered by a Python test).
- KAG support is a strict subset; unsupported commands fail with `file:line`.
- Headless plugin execution uses `args.fallback`; interactive picking is
  exercised by the visual tour and UI component tests.
- Vertical text and kinsoku line-breaking are not implemented.
