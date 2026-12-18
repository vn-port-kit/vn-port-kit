# Adapters & Tooling

Adapters are offline tools that turn original game data into the three runtime
inputs of a VN Port Kit project:

```
scripts/<id>.vns   compiled IR (see docs/IR_SPEC.md)
text/ja.json       source text table (text_id -> neutral markup)
manifest.json      logical asset keys -> res:// paths
```

The runtime never parses original engines, archives or script formats.

The Python package in `tools/vnkit/` ships the reference adapter and shared
helpers. Run everything through `uv`:

```bash
uv run --project tools vnkit --help
uv run --project tools pytest
```

## 1. CLI reference

| Command | Purpose |
| --- | --- |
| `vnkit build-kirikiri <src> --out <data_dir> [--translations sheet.csv] [--res-prefix res://game/assets]` | Compile a KiriKiri source tree (`scenario/*.ks` + `assets/`). |
| `vnkit build-kirikiri --xp3 archive.xp3 --out <data_dir> …` | Extract the archive to a temp folder and compile it. |
| `vnkit pack-xp3 <src_dir> <out.xp3> [--no-compress]` | Pack a directory into a standard XP3 archive (deterministic output). |
| `vnkit extract-xp3 <archive.xp3> <out_dir>` | Extract a standard XP3 archive. |
| `vnkit text export-csv --data <data_dir> --out <sheet.csv> [--locales ja,ko,en]` | Export every locale table into one translation sheet. |
| `vnkit text import-csv <sheet.csv> --data <data_dir>` | Merge edited cells back into `text/<locale>.json`. |
| `vnkit validate-ir <file-or-dir>` | Validate `.vns` documents; exit code 1 on errors. |

`build-kirikiri` prints a summary (scripts, text ids, asset counts, translation
updates) and reports warnings on stderr (unmapped asset folders, translation ids
not produced by any scenario).

## 2. XP3 archives (`vnkit.xp3`)

Reader and writer for the standard KiriKiri XP3 container:

- Header magic `XP3\r\n \n\x1a\x8bg\x01`, index offset at byte `0x0b`
- Index header types: `0` raw, `1` zlib-compressed, `0x80` indirect (v2)
- Sections `info` (UTF-16LE names, encryption flag, sizes), `segm` (raw or zlib
  segments, multi-segment files supported), `adlr` (Adler-32 checksum verified)
- Encrypted archives (per-title crypt schemes) are detected and reported with a
  clear error instead of returning garbage; plug a custom crypt scheme in front
  of `read_xp3` if a title needs it
- Writer: files sorted by path, text compressed when smaller, already-compressed
  formats (`.png`, `.jpg`, `.webp`, `.ogg`, `.wav`, `.ogv`, `.mp3`, `.zip`) stored
  raw, fixed zlib level → identical archives for identical input
- Path traversal in extracted names is rejected

## 3. KiriKiri / KAG subset (`vnkit.adapters.kirikiri`)

The adapter compiles a practical KAG3-style subset. It is intentionally small
and strictly validated: unknown commands or missing attributes fail with
`file:line` messages instead of producing broken IR.

### Scenario syntax

Scenario files are read as UTF-8 (an optional BOM is accepted); if a file is not
valid UTF-8 it is decoded as **CP932 (Shift-JIS)**. Decoding happens here, at the
adapter boundary, so the compiled IR and text tables are always Unicode.

| Syntax | Meaning |
| --- | --- |
| `; comment`, `// comment` | Ignored. |
| `*label` | Label. Duplicate labels are compile errors. |
| `#speaker` | Sets the current speaker for following text lines. The id is used directly (`#mio`); the display name comes from `VNConfig.characters`. `#` alone returns to narration. The speaker persists until changed. |
| `@command key="value" key2=value2` | Command. Values may be double-quoted (escapes `\"`, `\\`) or bare tokens. |
| any other line | Dialogue/narration line. Consecutive `[link]` lines form one choice. |
| `[link target="*label" cond="f.trust >= 1"]text[/link]` | Choice option. A line made only of links is buffered; the choice instruction is emitted when the next label, command, plain text or EOF is reached. `cond` is optional. |
| `@textid id="t_custom"` | Uses a fixed text id for the next text or link line instead of the sequential `t_0001` allocator. |
| `@define id="ch_01" text="…"` | Adds a text id without emitting an instruction (chapter titles, plugin strings). |

Text ids are allocated sequentially (`t_0001`, `t_0002`, …) across all scripts
of a title, with `main.ks` compiled first so the main story keeps the low ids.
`@define` and `@textid` entries do not consume sequential ids.

### Inline tags

| KAG | Neutral markup |
| --- | --- |
| `[voice storage="v_001"]` (anywhere in the line) | Removed from the text and stored as `say.voice = "v_001"`. |
| `[ruby text="かんじ"]漢字[/ruby]` or `[ruby text='…']` | `[ruby=かんじ]漢字[/ruby]` |
| `[l]`, `[r]` | `[br]` |
| `[p]` | `[br][wc]` |
| `[w time="500"]`, `[w time=500]`, `[w]` | `[w=500]`, `[w=300]` |
| `[em]…[/em]` | `[b]…[/b]` |
| `[b]`, `[i]`, `[color=…]`, `[name]`, `[var=…]`, `[br]`, `[lb]`, `[rb]` | Passed through. |

Unknown tags stay in the text and are rendered literally by the runtime.

### Commands

| KAG command | IR instruction | Notes |
| --- | --- | --- |
| `@bg storage="bg_room" trans="fade" time="700"` | `bg` | `time` is milliseconds → `dur` seconds. |
| `@bgm` / `@playbgm storage="bgm_x" loop="true" fadein="1200" vol="0.8"` | `bgm` | `fadein`/`fade` in ms → `fade` seconds. `vol` accepts linear 0–1 or KiriKiri-style 0–100 percentages (values > 1 are divided by 100 and clamped). |
| `@stopbgm fadeout="900"` | `bgm_stop` | `fadeout`/`fade` → `fade`. |
| `@se storage="se_click" vol="0.5"` | `se` | `vol` normalised like `@bgm`. |
| `@show char="mio" pose="smile" pos="center" layer="1" flip="true" trans="fade" time="300"` | `char_show` | `pose` defaults to `normal`, `pos` to `center`; numeric `pos` becomes a float. |
| `@hide char="mio" time="100"` | `char_hide` | |
| `@hideall` | `char_hide_all` | |
| `@cg storage="cg_01" time="600"` / `@cg_hide time="200"` | `cg_show` / `cg_hide` | |
| `@fx name="shake" strength="6" dur="0.25"` | `fx` | All attributes except `name` become typed `params` (int/float/bool/string). |
| `@transition kind="fade_out" time="400"` | `transition` | |
| `@movie storage="opening" loop="false" skippable="true"` | `movie` | |
| `@wait time="500"` | `wait` | ms → seconds. |
| `@jump target="*label" [storage="epilogue.ks"]` | `jump` | `storage` → `script` (extension stripped). |
| `@call target="*sub"` / `@return` | `call` / `ret` | |
| `@set var="trust" op="+=" value="1"` | `set` | `op` or `operator`; value is parsed as bool/int/float/string. |
| `@if exp="…"`, `@elsif exp="…"`, `@else`, `@endif` | `if` / `jump` / `label` | Compiled with generated labels; `f.`, `sf.` and `tf.` prefixes are stripped from expressions. |
| `@plugin id="star_brew" var="brew_score" title="t_x" scores="2,1,0"` | `plugin` | `id`/`var` reserved; other attributes become typed `args`. |
| `@chapter text="ch_01"` | `chapter` | |
| `@textclear` / `@cleartext` | `text_clear` | |
| `@end`, `@nop` | `end`, `nop` | |
| `@define`, `@textid` | – | Compile-time helpers (see above). |

Example (`tools/demo_source/scenario/main.ks`):

```kag
*brew
@chapter text="ch_02"
@show char="mio" pose="smile" pos="center" layer="1" time="220"
#mio
「このお鍋に、星のかけらを入れるんだよ。どの材料を使う？」
@plugin id="star_brew" var="brew_score" title="t_brew_title" prompt="t_brew_prompt" options="t_brew_star,t_brew_moon,t_brew_drop" scores="2,1,0" fallback="1"
@if exp="f.brew_score >= 2"
#mio
「わあ、きれい！ 完璧な星の雫だよ！」
@else
#mio
「うーん、ちょっと濁っちゃったけど……まあ、いっか！」
@endif
```

### Asset tree and manifest

`build-kirikiri` scans `assets/` and derives logical keys from the folder
layout:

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

Paths in the manifest are `<res-prefix>/<relative path>` (default
`res://game/assets` for your title; the bundled demo is built with
`res://demo/assets`). Godot sidecar files (`.import`, `.uid`, `.tmp`) and hidden
files are ignored. Folders without a mapping rule produce a warning.

Runtime lookups: `bg/<id>`, `char/<char>/<pose>`, `cg/<id>`, `ui/<key>`,
`bgm/<id>`, `se/<id>`, `voice/<id>`, `movie/<id>`. Missing assets resolve to
`null`, are listed in `VNAssetResolver.missing_keys`, and the default UI shows
labelled placeholders so a port runs before every asset is mapped.

## 4. Translation workbench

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
- `build-kirikiri --translations sheet.csv` runs the import right after writing
  the fresh `ja.json`, which is how the demo is built.

## 5. Adding a new engine adapter

1. Create `tools/vnkit/adapters/<engine>.py` exposing
   `build(src_dir, out_dir, translations=None, res_prefix=...) -> BuildReport`
   with the same artefacts (`scripts/*.vns`, `text/ja.json`, `manifest.json`).
2. Write an extractor for the original archive/image/audio formats (return
   bytes; decoding to Godot-friendly PNG/OGG can happen at import time).
3. Compile the original script language to IR v1. Keep engine-specific runtime
   behaviour behind `plugin` instructions rather than extending the IR.
4. Generate text ids (stable `@textid`-style overrides are strongly recommended)
   and neutral markup. Keep `[ruby]`/wait semantics identical to `docs/IR_SPEC.md`.
5. Emit a manifest using the logical key conventions above.
6. Add fixtures + pytest tests, then run `vnkit validate-ir` on the output and
   play the title through the default UI before writing any custom screen.

`tools/build_demo.py` is a complete end-to-end example: it packs a source tree
into XP3, compiles from the archive, merges translations and verifies freshness.
