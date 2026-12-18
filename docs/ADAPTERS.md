# Data Contract & Per-Title Converters

For all modes read [Agent workflow](AGENT_WORKFLOW.md) for the source
inventory, named behavioral checks and converter coverage contract. This
page describes A/B. C reuses the text and manifest layout. D can define
its own data format.

VN Port Kit has no bundled engine adapter. The user places the original game
files under `original/` (git/Godot-ignored, read-only input). Each port ships a
deterministic converter script under `tools/` that turns that input into the
three runtime inputs of a VN Port Kit project:

```
scripts/<id>.vns   compiled IR (see docs/IR_SPEC.md)
text/<locale>.json source/localised text table (text_id -> neutral markup)
manifest.json      logical asset keys -> res:// paths
```

The runtime never parses original engines, archives or script formats. The
converter is the only engine-specific code; investigation can be interactive
(REA or equivalent), but the converter must be reproducible and saved locally on
disk (never auto-commit or push title files to a remote repository).

## 1. CLI contract tooling

The Python package in `tools/vnkit/` ships shared contract helpers. Run
everything through `uv`:

```bash
uv run --project tools vnkit --help
uv run --project tools pytest
```

| Command | Purpose |
| --- | --- |
| `vnkit port --status` | Print a read-only progress dashboard with `host_capabilities`, `adopted_ui`, `hints` and `next_action`. |
| `vnkit port --init-index [--targets macos,windows]` | Scaffold `game/source_index.json` directly from `original/` with exact SHA-256 revision and file map. |
| `vnkit port --sync-files` | Reconcile added/removed `original/` files into an existing `game/source_index.json` without wiping units. |
| `vnkit port [--converter tools/build_title.py] [--preview] [--export] [--full-verify]` | Inspect source or run the port workflow (draft/strict preview, scoped `--port-only` verify, or full verify + export). |
| `vnkit port --verify-capture --unit U --source-spec S --actual P --checkpoint C --platform T --preserved "..." --depends ...` | Inspect a real GPU capture (`imagediff.inspect_png`) and record `VERIFIED_EXPORT` in one step. |
| `vnkit port --compare --unit U --reference R --ref-image REF --actual ACT --checkpoint C --platform T --depends ...` | Diff original vs exported PNG and record `VERIFIED_DIRECT` in one step. |
| `vnkit port --record-platform <macos\|windows> --log <path>` | Bind a native isolated platform run log to the current export artifact SHA-256. |
| `vnkit port --record build/port/batch.json` | Register a [bulk JSON batch of research or evidence](AGENT_WORKFLOW.md#record-research-and-comparisons-in-batches). |
| `vnkit audit --fidelity --json` | Check the local port export, coverage and verification status of each source unit. |
| `vnkit audit --root . --config res://game/title.tres` | Cross-check config, IR, text, manifest, assets, speakers, UI overrides and plugin registration. Exit code 1 on errors. |
| `vnkit validate-ir <file-or-dir>` | Validate `.vns` documents structurally; exit code 1 on errors. |
| `vnkit text export-csv --data <data_dir> --out <sheet.csv> [--locales ja,ko,en]` | Export every locale table into one translation sheet. |
| `vnkit text import-csv <sheet.csv> --data <data_dir>` | Merge edited cells back into `text/<locale>.json`. |
| `vnkit pack-xp3 <src_dir> <out.xp3> [--no-compress]` | Pack a directory into a standard XP3 archive (deterministic output). |
| `vnkit extract-xp3 <archive.xp3> <out_dir>` | Stream-extract a standard XP3 archive entry-by-entry without loading the whole file into memory. |
| `vnkit compare-images <ref.png> <actual.png> [--max-mae N] [--diff-out diff.png] [--json]` | Decode two PNG screenshots (stdlib only) and compute dimensions, MAE, RMSE, diff pixel ratio and similarity. |

`vnkit.xp3` is a reusable helper for the standard KiriKiri XP3 container (raw +
zlib segments/indexes, v1/v2 indirect index, Adler-32 verification, path
traversal rejection, encrypted-archive detection). `vnkit.ir` mirrors the
GDScript IR validator for converters and tests.

## 2. Manifest keys and asset layout

Put converted assets under `game/assets/` (or your `asset_root`) using the
conventional folders, then emit `game/data/manifest.json`:

| Asset path | Manifest section | Logical key |
| --- | --- | --- |
| `assets/bg/<name>.<ext>` | `images` | `bg/<name>` |
| `assets/chars/<char>/<pose>.<ext>` | `images` | `char/<char>/<pose>` |
| `assets/cg/<name>.<ext>` | `images` | `cg/<name>` |
| `assets/ui/<name>.<ext>` | `images` | `ui/<name>` |
| `assets/audio/bgm/<name>.<ext>` | `audio` | `bgm/<name>` |
| `assets/audio/se/<name>.<ext>` | `audio` | `se/<name>` |
| `assets/audio/voice/<name>.<ext>` | `audio` | `voice/<name>` |
| `assets/movies/<name>.<ext>` | `movies` | `movie/<name>` |

Manifest shape:

```json
{
  "version": 1,
  "images": {"bg/room": "res://game/assets/bg/room.png"},
  "audio": {"bgm/theme": "res://game/assets/audio/bgm/theme.ogg"},
  "movies": {}
}
```

- Paths are `res://<asset_root>/<relative path>`.
- Ignore Godot sidecar files (`.import`, `.uid`, `.tmp`) and hidden files.
- Fonts live under `assets/fonts/` and are not part of the manifest; the
  default theme uses `SystemFont` chains (override the theme to bundle fonts).
- Runtime lookups: `bg/<id>`, `char/<char>/<pose>`, `cg/<id>`, `ui/<key>`,
  `bgm/<id>`, `se/<id>`, `voice/<id>`, `movie/<id>`. `VNConfig.title_background`
  and `title_logo` are keys under `ui/` (`"title_bg"` → `ui/title_bg`).
- Missing assets resolve to `null`, are listed in
  `VNAssetResolver.missing_keys`, and show labelled placeholders. `vnkit audit`
  catches unresolved references statically.

## 3. Writing a per-title converter

See [examples/minimal_port/](../examples/minimal_port/README.md) for a runnable
reference converter (`build_sample.py`), Mode B plugin (`sample_plugin.gd`) and
textbox override (`custom_textbox.gd`).

Create `tools/build_<title>.py` (Python 3.11+, standard library preferred) and
run it with `uv run --project tools python tools/build_<title>.py`. It should:

1. Read the original files from `original/` (loose files, extracted archive, or
   archive via `vnkit.xp3`/custom extractor). Decode legacy encodings at this
   boundary and write UTF-8 everywhere downstream. Do not modify `original/`.
2. Compile the original script language into IR v1 (see `docs/IR_SPEC.md`):
   - map dialogue/narration/choices/branches/flags/stage/audio/timers/chapters;
   - use **stable text IDs** (source-based or an explicit persistent map) —
     never sequential IDs that shift when a line is inserted;
   - normalise inline markup to the neutral markup in `docs/IR_SPEC.md`
     (`[ruby=reading]base[/ruby]`, `[br]`, `[w=N]`, `[wc]`, formatting,
     `[name]`, `[var=key]`);
   - report or record unsupported tags/commands/expressions in
     `game/PORT_NOTES.md` instead of letting them silently leak into text.
3. Convert/copy assets into the conventional folders and write `manifest.json`.
   Keep original filenames out of the runtime; use ASCII logical keys.
4. Write `game/data/text/<source_locale>.json`.
5. Clean stale outputs (scripts, text tables, assets) so removed source items
   do not linger.
6. Be deterministic: identical inputs produce identical bytes.
7. Finish by running `vnkit validate-ir` and `vnkit audit`.

Keep engine-specific runtime behaviour behind `plugin` instructions rather than
extending the IR; extend IR only when a feature is reusable across titles.

## 4. Translation workbench

The audit rejects duplicate JSON keys and validates neutral markup syntax and
nesting in every locale. Variable placeholder counts (`[name]`, `[var=key]`)
must match the default locale (order may change). Locale-specific typography
(`[ruby=...]`, `[br]`, `[b]`, `[i]`, `[color=...]`) may differ freely across
languages so Japanese furigana and line breaks never block Korean or English
translations; pause tag differences (`[w=...]`, `[wc]`) are reported as
warnings. C checks all nonempty default table entries against every locale. D
owns equivalent title-specific checks.
In every mode, exercise language switching, inspect fallback text and validate
image labels separately. Review changed source strings even if the ID stayed
the same.

`text export-csv` writes one sheet containing every key of every locale table:

```csv
id,ja,en,ko,note
t_0001,こんにちは、[name]！,Hello [name]!,안녕, [name]!,
```

- `ja` comes first; other locale columns follow alphabetically (or pass
  `--locales`).
- Columns whose header looks like a locale code (`en`, `ko`, `zh-Hant`, …) are
  imported back; `id`, `note`, `context`, `speaker` are reserved.
- `import-csv` writes non-empty cells only: an empty cell never erases an
  existing translation, and keys missing from the sheet are kept.
- `__ui.*` UI strings and `__var.*` defaults are ordinary keys in the sheet.
- Keep markup intact and keep text IDs stable across builds.

## 5. KiriKiri / KAG notes (for per-title converters)

These are conventions and pitfalls observed when converting KiriKiri/KAG3
titles; implement them in your converter as needed, and record deviations.

- Scenario files are commonly UTF-8 (optional BOM) or CP932/Shift-JIS; decode
  CP932 at the boundary.
- KAG3 commands typically map as: `@bg`, `@bgm`/`@playbgm`, `@stopbgm`, `@se`,
  `@show`, `@hide`, `@hideall`, `@cg`, `@cg_hide`, `@fx`, `@transition`,
  `@movie`, `@wait` (ms → seconds), `@jump`/`@call`/`@return`, `@if`/`@elsif`/
  `@else`/`@endif`, `@set`, `@chapter`, `@textclear`, `@end`. Map inline tags:
  `[voice storage="…"]` → `say.voice`; `[ruby text="reading"]base[/ruby]` →
  `[ruby=reading]base[/ruby]`; `[l]`/`[r]`/`[p]` → `[br]`/`[br][wc]`;
  `[w time=500]` → `[w=500]`; `[em]…[/em]` → `[b]…[/b]`.
- **Variable namespaces:** KAG `f.`, `sf.`, `tf.` have different lifetimes.
  Map KAG `sf.*` directly to `sf.*` in IR `set` and conditions (persisted in
  `profile.json` across playthroughs). Strip `f.` / `tf.` consistently or
  namespace them so session flags never collide with `sf.*`.
- **Expressions:** the IR condition language is small (`== != >= <= > <`,
  `&& || !`, `and or not`, numbers, strings, booleans, parentheses, flags).
  Convert original expressions explicitly; move side effects/complex TJS
  expressions into `set` sequences or plugins. Unknown inline tags and
  unsupported expressions should be reported, not silently passed through.
- **Asset storage names:** original `storage="…"` values often include folders
  or extensions (`bg/room.png`, `se_click.wav`). Normalise them to manifest keys
  (`bg/room`, `se/se_click`) consistently; `vnkit audit` catches mismatches.
- **XP3 archives:** standard unencrypted archives work with `vnkit.xp3`;
  per-title encryption/compression schemes need a custom extractor in your
  converter.
