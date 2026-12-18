# Porting Guide — From Original Game to Mac + Windows

This guide walks through porting a new title with VN Port Kit. The bundled demo
("星降るアトリエ") follows exactly the same steps; its sources live in
`tools/demo_source/`, `demo/` and `tools/build_demo.py`.

## 0. Prerequisites

- Godot 4.7.2 (export templates for macOS and Windows installed for releases)
- Python 3.11+ and `uv` (adapter tooling)
- The original game's files (and, where applicable, permission to use its assets)

## 1. Start from the template

Copy or fork this repository. The bundled demo lives in `demo/`; **your** ported
title goes in `game/` — the kit's defaults (`VNConfig`, the adapter's
`--res-prefix`, the `VN` autoload fallback) already assume `res://game/...`.

```
addons/vnkit/     keep as-is (or update as a submodule)
demo/             bundled demo title (reference example; safe to delete later)
game/             your title lives here (created by the scaffold script)
tools/            adapter CLI + your title's build script
tests/            keep the kit tests; add title-specific tests
```

Scaffold `game/` from the demo — it copies `demo/` to `game/` and rewrites
`res://demo/` → `res://game/` in `project.godot` and the copied files:

```bash
./scripts/new_title.sh
```

Then replace the demo content with your own title. `demo/ui/*.gd` and
`demo/gameplay/*.gd` deliberately avoid `class_name`, so `demo/` and `game/` can
coexist while you keep the demo around as a reference (the test suite passes in
both states).

Remove demo-specific files when you no longer need them:

- `tools/demo_source/`, `tools/demo_art/`, `tools/build_demo.py`
- `demo/` (the whole folder), `tests/test_demo_e2e.gd`, `tests/golden/demo_trace.json`
- `docs/images/*` (replace with your own screenshots)

If you delete `demo/`, also repoint the `res://demo/...` paths in
`tests/helpers.gd`, `tests/visual_tour.gd` and `tests/test_ui_registry.gd` to
`res://game/...` (or replace those tests with your own fixtures).

Keep `game/main.tscn` (it only attaches `VNAppRoot`) and `game/title.tres`
(edit it in place).

## 2. Configure the title — `game/title.tres` (`VNConfig`)

| Field | What to set |
| --- | --- |
| `title`, `subtitle`, `version` | Shown on the title screen and stored in save metadata. |
| `base_resolution` | Design resolution of the original (the project stretch mode letterboxes it). |
| `locales`, `default_locale` | Every locale you ship, e.g. `["ja", "ko", "en"]`. |
| `default_script`, `start_label` | Script started by "New Game" (`main` / `start`). |
| `data_root`, `asset_root` | Keep `res://game/data` and `res://game/assets` unless you reorganise. |
| `title_background` | Logical image key under `ui/`, e.g. `"title_bg"` → manifest `ui/title_bg`. |
| `characters` | `{id: {"ja": "...", "ko": "...", "en": "...", "color": "#rrggbb"}}` for nameplates. |
| `default_vars` | Fallback values for `[name]`-style variables (overridden by `__var.<name>` and flags). |
| `ui_overrides` | Logical UI ids → your scene/script paths (see `docs/UI_CONTRACTS.md`). |
| `plugins_script` | GDScript with `func register(ctx: VNContext)` for Mode B plugins. |
| `text_speed_cps`, `auto_delay_sec`, `save_slots` | Defaults for new players. |
| `enable_devtools` | F1 debug overlay in debug builds. |

## 3. Convert the game data with an adapter

For KiriKiri/KAG titles, use the bundled adapter; for other engines write one
(`docs/ADAPTERS.md` §5).

```bash
# Loose files:
uv run --project tools vnkit build-kirikiri path/to/kirikiri_project --out game/data

# Or straight from an .xp3 archive:
uv run --project tools vnkit build-kirikiri --xp3 game.xp3 --out game/data

# Merge a translation sheet (id,ja,ko,en,...) in the same step:
uv run --project tools vnkit build-kirikiri path/to/src --out game/data --translations translations.csv

uv run --project tools vnkit validate-ir game/data/scripts
```

Outputs: `game/data/scripts/*.vns`, `game/data/text/ja.json`,
`game/data/manifest.json`. Scenario files may be UTF-8 or CP932 (Shift-JIS);
both are decoded to Unicode at this boundary. See `docs/IR_SPEC.md` for the IR
and `docs/ADAPTERS.md` for the supported KAG subset, manifest key conventions
and the asset folder layout (`assets/bg`, `assets/chars/<id>/<pose>`,
`assets/cg`, `assets/ui`, `assets/audio/{bgm,se,voice}`, `assets/movies`).

### Assets

- Images: PNG/WebP with alpha for sprites; JPEG/PNG/WebP for backgrounds, CGs
  and UI art. Godot imports them on the next `--import` / editor open.
- Audio: Ogg Vorbis (`.ogg`) or WAV. Godot 4.7 plays Ogg Vorbis, MP3 and WAV;
  convert other codecs (ADPCM, WMA, …) at import time.
- Movies: Ogg Theora (`.ogv`). Missing movies fall back to a labelled placeholder.
- Original asset **file names** never reach the runtime: only logical keys in
  the manifest. That avoids macOS Unicode normalisation and case-sensitivity
  issues; the extractor can keep original names.
- Unmapped or missing assets do not crash: the stage shows `[missing key]`
  placeholders and `VNAssetResolver.missing_keys` lists them (also shown in the
  F1 overlay).

## 4. Translations

```bash
# 1) Export everything (ja + any existing locales) to one sheet.
uv run --project tools vnkit text export-csv --data game/data --out translations.csv
# 2) Translate columns (e.g. ko, en). UI strings are the __ui.* rows.
# 3) Import edited cells back (non-empty cells only).
uv run --project tools vnkit text import-csv translations.csv --data game/data
```

- The sheet is the single source for translators; `--translations` on
  `build-kirikiri` performs the import as part of the build.
- Add every locale to `VNConfig.locales`; missing keys fall back to the default
  locale and then `ja`, so partially translated titles still boot.
- Keep text ids stable: adapters should support fixed ids (`@textid` in KAG) or
  append new lines at the end. Reordering lines shifts sequential ids.
- `__ui.*` keys translate the bundled default UI; `__var.name` localises the
  default player name.
- `VNLocalization.missing_ids()` (and the F1 overlay) reveals unresolved ids.

## 5. Play with the default skeleton first

```bash
godot --path . --import
godot --path . --script res://tests/run_tests.gd   # kit + your tests
godot --path .                                      # run the game
```

The default UI gives you a working title screen, ADV textbox with ruby and
typewriter, choices, backlog, 12 save slots + autosave with thumbnails,
settings (language, text speed, auto delay, four volumes, skip behaviour,
fullscreen), pause menu, gallery and confirm dialogs — with English fallbacks
if you have not translated `__ui.*` yet.

Useful keys in-game: click / Enter / Space advance; `A` auto; `S` or hold `Ctrl`
skip; `PageUp` / wheel up backlog; `Esc` / right click menu; `F1` debug overlay
(debug builds).

Validate the flow before writing UI code: a full playthrough with the default
skin proves the IR, text tables, manifest and save states are sound.

## 6. Shape the UI/UX

Pick the level of customisation you need (all via `ui_overrides`):

1. **Theme tweak** — replace `VNTheme.build` usage by assigning your own theme to
   overridden screens, or bundle fonts under `game/assets/fonts/`.
2. **Component override** — subclass a default component and change only what
   you need. Example: the demo's `demo/ui/textbox_view.gd` (copied to
   `game/ui/textbox_view.gd` by `new_title.sh`) overrides
   `_create_panel_style()` and `_create_nameplate_style()`; it is registered as
   `"component:textbox": "res://game/ui/textbox_view.tscn"`.
3. **Screen override** — extend the screen contract and compose components from
   the registry. Example: `demo/ui/title_screen.gd` (copied to
   `game/ui/title_screen.gd`) extends `VNTitleScreen`, lays out its own
   logo/menu/language chips and reuses the registry's `component:save_load` and
   `component:settings` overlays.
4. **Full custom ADV screen** — extend `VNAdvScreen`, subscribe to the events
   you need and send intents; see `docs/UI_CONTRACTS.md` §2.

Keep core and UI decoupled: never reach into `VNRuntime` internals from a screen
beyond the documented intents/methods, and keep per-title code under `game/`.

## 7. Mode B: gameplay, mini games and custom screens

When a title has gameplay beyond ADV (raising sims, card battles, map movement,
special menus), keep it in Godot and talk to the runtime through `plugin`
instructions:

1. In the script, emit `{"op": "plugin", "id": "my_game", "var": "result", "args": {...}}`
   (KAG: `@plugin id="my_game" var="result" ...`).
2. Register a handler in `game/gameplay/game_plugins.gd`:

```gdscript
func register(ctx: VNContext) -> void:
    var game := MyGame.new()
    game.ctx = ctx
    ctx.set_meta("plugin_my_game", game)   # keep the RefCounted handler alive
    ctx.register_plugin("my_game", game.run)
```

3. In `run(args)`, add your `Control` to `ctx.ui_host` (the app root), run your
   gameplay, then call `ctx.runtime.complete_plugin(score)`. The optional `var`
   stores the result in flags for `if` conditions.
4. For headless tests/CI, complete immediately with a deterministic value
   (the demo checks `DisplayServer.get_name() == "headless"`).

The demo's `demo/gameplay/star_brew.gd` + `star_brew_ui.gd` (copied to
`game/gameplay/` by `new_title.sh`) are a complete example: a localised overlay
mini game with three options and a score that branches the following dialogue.

## 8. Verify on the target platforms

```bash
# GDScript tests (also run on macOS/Windows runners in CI)
godot --headless --path . --import
godot --headless --path . --script res://tests/run_tests.gd

# Exports
godot --headless --path . --export-release "macOS" build/macos/VNPortKitDemo.zip
godot --headless --path . --export-release "Windows Desktop" build/windows/VNPortKitDemo.exe
```

The bundled `export_presets.cfg` builds a macOS universal app (x86_64 + arm64,
ad-hoc signed) and a Windows x64 executable with an embedded PCK. Both include
`*.vns` and `*.json` and exclude `tests/`, `docs/`, `tools/`, `build/`.

Release checklist:

- [ ] `godot --headless --path . --import` and the GDScript suite pass
- [ ] `uv run --project tools pytest` passes (adapter, demo freshness)
- [ ] macOS export runs: unzip, launch the `.app`, complete a playthrough
      (`"…/Contents/MacOS/VN Port Kit Demo" --headless -- --smoke` automates a
      full playthrough of the default script and prints `VNKit smoke test: OK`)
- [ ] Windows export runs on a non-Japanese locale (ko-KR / en-US) with and
      without "Beta: Use Unicode UTF-8 for worldwide language support"
- [ ] `VNLocalization.missing_ids()` is empty; no `[missing …]` placeholders
- [ ] Save / load / autosave / continue work across app restarts
- [ ] Language switch updates textbox, backlog, UI strings and save previews
- [ ] F1 overlay shows no missing assets; no script errors in the log
- [ ] Fonts: check bundled/system fonts on both OSes (the default theme uses
      system fonts; bundle licensed fonts if you need identical typography)
- [ ] Licences for original assets, fonts and audio are cleared for release

### macOS notes

- `VNTheme` uses `SystemFont` chains (Hiragino Sans/Mincho, Apple SD Gothic
  Neo, …).
- `user://` maps to `~/Library/Application Support/Godot/app_userdata/<project name>`
  by default. With `application/config/use_custom_user_dir=true` (as in the
  demo, `custom_user_dir_name="vn-port-kit-demo"`) it maps to
  `~/Library/Application Support/<custom name>`.
- For distribution outside ad-hoc signing, configure `codesign/*` and
  `notarization/*` in `export_presets.cfg`.
- Retina/HiDPI works through Godot's stretch settings; `display/high_res=true`.

### Windows notes

- The game uses Godot's Unicode APIs and `user://`: `%APPDATA%\Godot\app_userdata\<project name>`
  by default, or `%APPDATA%\<custom name>` with `use_custom_user_dir=true`.
  No ANSI code page, locale or registry assumptions exist in the kit.
- Test with the system locale set to Korean/English and toggling "Beta: Use
  Unicode UTF-8 for worldwide language support" — behaviour must be identical.
- `application/modify_resources=false` avoids needing `rcedit` during export;
  set an icon with `rcedit` on a Windows machine if desired.

## 9. Common issues

| Symptom | Likely cause / fix |
| --- | --- |
| `[missing bg/...]` placeholder | Asset not in `game/assets` or manifest key mismatch; re-run the adapter and `--import`. |
| `[t_0042]` shown as text | Text id missing from every locale table; check `text/ja.json` and translations. |
| `[vrruby reading=…]` shown literally | A plain `RichTextLabel` was used instead of `VNTextLabel`. |
| Ruby clipped at the top | Label needs top padding `ruby_pad()` and `clip_contents = false`. |
| Ruby reading overlaps the previous line | Call `refresh_spacing()` after changing the font size. |
| Click does nothing on a line | The textbox consumed the click to finish typing; the next click advances (see `advance_or_complete()`). |
| Choice index out of range | Options are indexed after `cond` filtering; always use the index from `VNChoiceItem.index`. |
| `complete_plugin()` warns | Called while not in `WAIT_PLUGIN`, or twice for one plugin. |
| Save file ignored | Corrupt JSON or unsupported schema; `VNSaveService.slot_info()` reports `valid: false`. |
| `VN: VNConfig not found` | `vnkit/config_path` in `project.godot` or the path in `game/main.tscn` was moved. |
