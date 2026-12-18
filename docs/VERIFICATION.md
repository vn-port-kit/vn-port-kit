# Verification Log

Evidence for the current revision (agent workflow and standalone scenes). All commands are run
from the repository root.

**Environment used for this log**

| Tool | Version |
| --- | --- |
| OS | macOS 27.2.1 (arm64) |
| Godot | 4.7.2.stable.official.ed1daf0bf |
| Python | 3.14 via `uv` (tools require 3.11+) |

## 1. Full local verification

```bash
./scripts/verify.sh             # full kit + port verification (CI & release default)
./scripts/verify.sh --port-only # fast title-only check (import, smoke, validate-ir, audit)
```

Full mode runs, in order: Godot import, headless smoke playthrough of `game/title.tres`,
GDScript tests, Python tooling tests, IR validation and the project audit.

Result: **all checks passed** (both full and `--port-only`).

GPU screenshot capture verification:

```bash
./scripts/capture.sh --out build/port/captures
```

Runs windowed OpenGL3 (`--rendering-driver opengl3 --windowed`) with `--smoke --capture-dir=...`, saving `title.png`, `starter_line_t_0001.png` (1280×720, non-blank) and `captures.json`. Combining `--headless` and `--capture-dir` fails fast with exit 1.

## 2. Headless smoke playthrough

```bash
godot --headless --path . -- --smoke
```

```
VNKit smoke test: OK (1 cases)
```

Runs the configured starter case, compares line IDs, flags and final script, and returns to title. See [Agent workflow](AGENT_WORKFLOW.md) for custom cases.

## 3. GDScript test suite (headless)

```bash
godot --headless --path . --import
godot --headless --path . --script res://tests/run_tests.gd
```

Result: **123 tests, 123 passed, 0 failed**. Tests are self-contained
synthetic fixtures (`tests/helpers.gd`); none depend on a demo title.

| File | Covers |
| --- | --- |
| `tests/test_condition.gd` | literals, flags, comparisons, logic, precedence, errors |
| `tests/test_rng.gd` | determinism, state round-trip, ranges, 32-bit bounds |
| `tests/test_text.gd` | variable resolution/escaping, BBCode, ruby, waits, plain text, typing plans |
| `tests/test_ir_script.gd` | IR validation, labels/targets, error reporting, library cache, version strictness |
| `tests/test_localization.gd` | locale switching, per-key fallback, speakers, `__var.*` variables and precedence, settings sync |
| `tests/test_runtime.gd` | say/advance, read tracking, choices, set/if/jump/call/ret, cross-script jumps & call-stack reset, timers, plugins (sync/async/missing), stage/audio events, re-entrant intents |
| `tests/test_save_restore.gd` | snapshot/restore at say/choice/timer/plugin, empty-option choice recovery, slot listing, latest, corruption, thumbnails, JSON round-trip |
| `tests/test_flow.gd` | title/adv/title transitions, autosave on chapter & choice, manual save/load, continue, gallery, quit, thumbnails |
| `tests/test_profile_settings.gd` | clamping, persistence, config defaults, read DB, gallery unlocks, reset (incl. locale reconciliation), storage helpers |
| `tests/test_assets.gd` | manifest resolution, missing keys, reload |
| `tests/test_audio.gd` | category buses (BGM/SE/Voice), volume→bus dB/mute, playback API with missing assets, runtime audio commands & restore sync |
| `tests/test_ui_registry.gd` | default scene table, overrides, script/scene instantiation, contracts |
| `tests/test_ui_components.gd` | textbox typewriter/wait tags/locale refresh, ruby label metrics, choices, stage events/rebuild/crossfade cleanup/placeholder upgrade, backlog, pause menu, confirm dialog, save/load view, settings view, default title/ADV screens, auto/skip modes, gallery, trace recorder |

## 4. Python contract tooling tests

```bash
uv sync --project tools
uv run --project tools pytest -q
```

Result: **116 passed** with Godot on PATH. This includes temporary projects for A–D,
negative smoke cases, a two-route plugin story, shop save/load checks with Mode C/D
`obs:`/`hit:` coverage targets, `VERIFIED_EXPORT` + `adopted_ui` governance, draft
preview, one-shot `vnkit port` CLIs, PNG inspection/comparison metrics, and the
minimal reference port converter.
Without Godot the eight engine fixtures are skipped in the Python job.
The Linux Godot job runs these fixtures separately.

| File | Covers |
| --- | --- |
| `tools/tests/test_evidence.py` | Research reuse, `VERIFIED_EXPORT` inspection (non-blank PNG, `preserved_traits`, `source_spec`), `adopted_ui` allowlist/rejection, stale or missing evidence, final audit, failed reruns, invalid samples, custom export preset paths, PNG metric enforcement and a synthetic 10,000-unit batch |
| `tools/tests/test_port.py` | `--init-index`, `--sync-files`, `--status`, `--verify-capture`, `--compare`, `--record-platform`, draft `--preview`, `host_capabilities` / `remote_only_pending` handoff, and structured recovery `hints` |
| `tools/tests/test_games.py` | End-to-end Godot fixtures for Modes A–D (including `obs:`/`hit:` Mode C/D fine-grained targets, negative smoke cases, save/load, multi-route plugins, and `VERIFIED_EXPORT` completion) |
| `tools/tests/test_imagediff.py` | Stdlib PNG decoding across colour types/filters, `inspect_png` non-blank/uniform checks, pixel MAE/RMSE/diff-ratio metrics, visual diff map export and `vnkit compare-images` CLI |
| `tools/tests/test_example_converter.py` | Minimal reference port converter (`examples/minimal_port/build_sample.py`) passing `vnkit audit` with zero warnings |
| `tools/tests/test_ir.py` | condition grammar parity with `VNCondition`, IR field/condition validation, version strictness |
| `tools/tests/test_xp3.py` | XP3 pack/read/streaming round-trips, compression, determinism, directory pack/extract, indirect index, encrypted detection, corruption, unsafe paths |
| `tools/tests/test_texttable.py` | sorted tables, CSV export layout, non-empty import, BOM/reserved columns, fresh tables, round-trip |
| `tools/tests/test_cli.py` | `validate-ir`, XP3 pack/extract, `text export-csv`/`import-csv`, `audit` pass/fail output, `python -m vnkit` |
| `tools/tests/test_audit.py` | valid project, missing locale/text/asset, unknown speaker, cross-script jump target, unresolved asset key, bad/unknown UI override, plugin registration, locale-flexible markup rules, stale/UI warnings |

## 5. Project audit and IR validation (starter skeleton)

```bash
uv run --project tools vnkit validate-ir --config game/title.tres
# ok   game/data/scripts/main.vns

uv run --project tools vnkit audit --root . --config res://game/title.tres
# audit ok: 0 warning(s) (1 scripts, 3 instructions, 1 locales, 1 referenced text ids, 0 images / 0 audio / 0 movies)
```

The starter `game/` skeleton contains one line of dialogue and no assets. The Japanese table includes all default UI strings.

## 6. Exports

```bash
./scripts/export.sh
```

| Artifact | Size | Details |
| --- | --- | --- |
| `build/macos/VNPortKit.zip` | 59 MB | `VN Port Kit.app`, universal (`x86_64 arm64`), ad-hoc signed |
| `build/windows/VNPortKit.exe` | 104 MB | PE32+ x86-64 GUI executable with embedded PCK (cross-exported on macOS) |

Exported macOS app smoke test:

```bash
unzip -q build/macos/VNPortKit.zip -d build/macos/app
"build/macos/app/VN Port Kit.app/Contents/MacOS/VN Port Kit" --headless -- --smoke
# VNKit smoke test: OK (1 cases)   exit code 0
```

CI runs the exported Windows binary in a separate Windows job. Each port
still needs native platform reports for its own artifact hashes. Record
compatibility-layer observations separately.

## 7. Continuous integration

`.github/workflows/ci.yml` runs on every push to `main` and on pull requests:

- **GDScript tests** on `ubuntu-latest`, `macos-latest`, `windows-latest`:
  Godot 4.7.2 headless import, suite and `--smoke` playthrough
- **Python tests + contract audit** on `ubuntu-latest`: `uv sync`, `pytest`,
  `vnkit validate-ir --config game/title.tres`,
  `vnkit audit --root . --config res://game/title.tres`
- **Export** on `macos-latest`: installs Godot 4.7.2 + export templates, exports
  macOS and Windows builds, smoke-tests the exported macOS app headlessly and
  uploads both artifacts
- **Packaged Windows smoke** on `windows-latest` downloads the EXE and runs
  the embedded game with no game sources or editor installation required.

## 8. Known limitations verified

- No bundled engine adapter or demo title; the starter skeleton is the only
  shipped title data.
- Encrypted XP3 archives raise a clear error in `vnkit.xp3` (covered by a Python
  test); per-title converters handle extraction/conversion.
- Save state uses raw instruction indices; editing released scripts can break
  old saves (documented in `AGENTS.md` and `docs/IR_SPEC.md`).
- Plugin-internal state is not in the save schema; restore re-invokes the
  handler with the same args (covered by `test_restore_at_plugin_reinvokes_handler`).
- Vertical text and kinsoku line-breaking are not implemented.
