# Porting Guide — From Original Game to Mac + Windows

This guide expands the workflow in [AGENTS.md](../AGENTS.md). It covers the
configuration reference, data contract details, platform notes and the release
checklist. The starter `game/` folder is a minimal one-line title with no
assets; replace it with your port.

First follow [Agent workflow](AGENT_WORKFLOW.md). It covers mode selection,
independent scenes, source evidence, reruns and packaged checks. This guide
details the shared project settings and A/B implementation. C skips IR and
default VN UI. D owns its data, saves and presentation.

## 0. Prerequisites

- Godot 4.7.2 (standard build; export templates for macOS and Windows installed
  for releases)
- Python 3.11+ and `uv` (contract tooling and per-title converters)
- Reverse-engineering tooling (REA or equivalent) to inspect the original data
- The original game's files placed by the user under `original/` (and, where
  applicable, permission to use its assets)

## 1. Repository layout

```
AGENTS.md            entry contract for the agent
original/            user-provided original game files (git/Godot-ignored input)
game/                your ported title (skeleton is present)
  main.tscn          keep: attaches VNAppRoot
  title.tres         edit in place (VNConfig)
  data/              scripts/, text/, manifest.json
  assets/            images, audio, movies, fonts
  gameplay/          game_plugins.gd + Mode B plugin scripts
  ui/                optional screen/component overrides
addons/vnkit/        keep as a library (core, contracts, default UI, devtools)
tools/vnkit/         audit, validate-ir, text CSV, XP3 tools
tools/tests/         Python tests for the tooling
tests/               headless GDScript tests (runtime/UI contracts)
```

## 2. Configure the title — `game/title.tres` (`VNConfig`)

| Field | What to set |
| --- | --- |
| `title`, `subtitle`, `version` | Shown on the title screen and stored in save metadata. |
| `base_resolution` | Metadata recording the original design resolution. Set the actual window/stretch size in `project.godot` (`window/size/viewport_*`). |
| `locales`, `default_locale` | Every locale you ship, e.g. `["ja", "ko", "en"]`. |
| `default_script`, `start_label` | Script started by "New Game" (`main` / `start`). |
| `data_root`, `asset_root` | Keep `res://game/data` and `res://game/assets` unless you reorganise. |
| `title_background` | Logical image key under `ui/`, e.g. `"title_bg"` → manifest `ui/title_bg`. |
| `title_logo` | Optional key under `ui/` (`"title_logo"` → `ui/title_logo`); the default title screen does not draw it, override `screen:title` to use it. |
| `characters` | `{id: {"ja": "...", "ko": "...", "en": "...", "color": "#rrggbb"}}` for every speaker id used in scripts. |
| `default_vars` | Fallback values for `[name]`/`[var=key]` (overridden by `__var.<name>` and flags). |
| `ui_overrides` | Logical UI ids → your scene/script paths (see `docs/UI_CONTRACTS.md`). |
| `plugins_script` | GDScript with `func register(ctx: VNContext)` for Mode B plugins. |
| `text_speed_cps`, `auto_delay_sec`, `save_slots` | Defaults for new players. |
| `enable_devtools` | F1 debug overlay in debug builds. |

Also update the title-specific project settings:

- `project.godot`: `config/name`, `config/custom_user_dir_name` (each port needs
  its own user dir so saves/profiles do not collide), window viewport/stretch.
- `export_presets.cfg`: bundle identifier, product name, output paths, icons.
  `scripts/export.sh` and `vnkit port` read target output paths directly from `export_presets.cfg`.
  (Note: `game/checks.json` is kept in default exports so packaged `--smoke` checks run; remove it
  from a separate public distribution preset if you do not want test expectations in retail packages.)

## 3. Inspect the original and write a converter

The user places the original title's files under `original/` (read-only input;
see `original/README.md`). If it is empty, ask the user to add the game files
before porting. Use reverse-engineering tooling (REA or equivalent) on
`original/` to inspect archives, scripts, text, assets, variables and gameplay.
Then write a deterministic converter under `tools/build_<title>.py` that reads
from `original/` and writes the generated `game/data/` and `game/assets/`
locally on disk (do not `git commit` or `git push` game data/assets). The
converter is the only place that knows the original engine; it must:

- decode original encodings (CP932/Shift-JIS, UTF-16, …) to UTF-8;
- emit `game/data/scripts/*.vns` IR (see `docs/IR_SPEC.md`) with **stable text
  IDs** (never renumber existing IDs when the source changes);
- emit `game/data/text/<source_locale>.json`;
- copy/convert assets into the conventional folders and emit
  `game/data/manifest.json` (see `docs/ADAPTERS.md` for keys and layout);
- clean stale outputs so removed scripts/text/assets do not linger;
- record assumptions, mapping decisions and known deviations in
  `game/PORT_NOTES.md`.

Validate the result while iterating:

```bash
uv run --project tools vnkit validate-ir --config game/title.tres
uv run --project tools vnkit audit --root . --config res://game/title.tres
```

`audit` cross-checks config, scripts, text tables, manifest, assets, speakers,
UI overrides and plugin registration. `validate-ir` alone only checks script
structure.

### Assets

- Images: PNG/WebP with alpha for sprites; JPEG/PNG/WebP for backgrounds, CGs
  and UI art. Godot imports them on the next `--import` / editor open.
- Audio: Ogg Vorbis (`.ogg`) or WAV. Godot 4.7 plays Ogg Vorbis, MP3 and WAV;
  convert other codecs (ADPCM, WMA, …) at import time.
- Movies: Ogg Theora (`.ogv`). Missing movies fall back to a labelled placeholder.
- Original asset **file names** never reach the runtime: only logical keys in
  the manifest. That avoids macOS Unicode normalisation and case-sensitivity
  issues; the converter can keep original names.
- Fonts: the default theme uses `SystemFont` chains. Bundle licensed fonts under
  `game/assets/fonts/` and override the theme for pixel-identical typography.
- Unmapped or missing assets do not crash: the stage shows `[missing key]`
  placeholders and `VNAssetResolver.missing_keys` lists them (also in F1).

## 4. Translations

```bash
# 1) Export everything (ja + any existing locales) to one sheet.
uv run --project tools vnkit text export-csv --data game/data --out translations.csv
# 2) Translate columns (e.g. ko, en). UI strings are the __ui.* rows.
# 3) Import edited cells back (non-empty cells only).
uv run --project tools vnkit text import-csv translations.csv --data game/data
```

- The sheet is the single source for translators. Non-empty cells overwrite;
  empty cells are skipped so partial translations do not erase existing ones.
- Add every locale to `VNConfig.locales` and create the corresponding table
  (the audit requires every configured locale file and every scenario text id).
- Keep text ids stable: never renumber existing lines; append or derive stable
  ids (e.g. source-file/line based or an explicit id map).
- `__ui.*` keys translate the bundled default UI (English fallback until
  translated; audit reports missing UI keys as warnings).
- `__var.name` localises the default player name / variable defaults.
- `VNLocalization.missing_ids()` (and the F1 overlay) reveals unresolved ids.
- Keep markup intact: `[ruby=reading]base[/ruby]`, `[br]`, `[w=N]`, `[wc]`,
  `[b]`, `[i]`, `[color=#rrggbb]`.

## 5. Play with the default skeleton first

```bash
godot --path . --import
godot --headless --path . -- --smoke     # automated playthrough of default_script
godot --path .                           # run the game interactively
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

1. **Theme tweak** — bundle fonts under `game/assets/fonts/` and assign your own
   theme to overridden screens.
2. **Component override** — subclass a default component and change only what
   you need. Example: subclass `VNTextboxView` and override
   `_create_panel_style()` / `_create_nameplate_style()`, then register it as
   `"component:textbox": "res://game/ui/textbox_view.tscn"`.
3. **Screen override** — extend the screen contract and compose components from
   the registry. Example: extend `VNTitleScreen`, lay out your own logo/menu/
   language chips and reuse the registry's `component:save_load` and
   `component:settings` overlays.
4. **Full custom ADV screen** — extend `VNAdvScreen`, subscribe to the events
   you need and send intents; see `docs/UI_CONTRACTS.md` §2.

Keep core and UI decoupled: never reach into `VNRuntime` internals from a screen
beyond the documented intents/methods, and keep per-title code under `game/`.

## 7. Mode B: gameplay, mini games and custom screens

When a title has gameplay beyond ADV (raising sims, card battles, map movement,
special menus), keep it in Godot and talk to the runtime through `plugin`
instructions:

1. In the script, emit `{"op": "plugin", "id": "my_game", "var": "result", "args": {...}}`.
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
4. For headless tests and CI, drive the real gameplay logic with deterministic
   inputs. Assert both success and failure paths. Never substitute a constant
   score just because the display server is headless.
5. **Save state:** restoring while waiting on a plugin re-invokes the handler
   with the same `args`; plugin-internal state is not saved automatically.
   Either complete before saves, or persist/restore plugin state deterministically.

## 8. Verify on the target platforms

For a port use the [release workflow](AGENT_WORKFLOW.md#iteration-and-release)
to bind the tests to the build. These lower-level kit checks alone never
create a release receipt.

```bash
./scripts/verify.sh

# Exports
godot --headless --path . --export-release "macOS" build/macos/VNPortKit.zip
godot --headless --path . --export-release "Windows Desktop" build/windows/VNPortKit.exe
```

`scripts/verify.sh` runs import, the headless smoke playthrough of the
configured title, the GDScript suite, the Python tests, IR validation and the
project audit. The bundled `export_presets.cfg` builds a macOS universal app
(x86_64 + arm64, ad-hoc signed) and a Windows x64 executable with an embedded
PCK. Both include `*.vns` and `*.json` and exclude `tests/`, `docs/`, `tools/`,
`build/`, `scripts/`.

Release checklist:

- [ ] `./scripts/verify.sh` passes (audit 0 errors; warnings resolved or noted)
- [ ] macOS export runs: unzip, launch the `.app`, complete a playthrough
      (`"…/Contents/MacOS/VN Port Kit" --headless -- --smoke` automates a full
      playthrough of `default_script`)
- [ ] Windows export runs on a non-Japanese locale (ko-KR / en-US) with and
      without "Beta: Use Unicode UTF-8 for worldwide language support"
- [ ] `VNLocalization.missing_ids()` is empty; no `[missing …]` placeholders
- [ ] Save / load / autosave / continue work across app restarts (including plugin waits)
- [ ] Language switch updates textbox, backlog, UI strings and save previews
- [ ] F1 overlay shows no missing assets; no script errors in the log
- [ ] Fonts: check bundled/system fonts on both OSes
- [ ] Licences for original assets, fonts and audio are cleared for release
- [ ] `game/PORT_NOTES.md` records converter command, deviations and risks

### macOS notes

- `VNTheme` uses `SystemFont` chains (Hiragino Sans/Mincho, Apple SD Gothic
  Neo, …).
- `user://` maps to `~/Library/Application Support/Godot/app_userdata/<project name>`
  by default. With `application/config/use_custom_user_dir=true` it maps to
  `~/Library/Application Support/<custom name>`. The skeleton uses
  `custom_user_dir_name="vn-port-kit"`; change it per title.
- For distribution outside ad-hoc signing, configure `codesign/*` and
  `notarization/*` in `export_presets.cfg`.
- Retina/HiDPI works through Godot's stretch settings; `display/high_res=true`.

### Windows notes

- The game uses Godot's Unicode APIs and `user://`: `%APPDATA%\Godot\app_userdata\<project name>`
  by default, or `%APPDATA%\<custom name>` with `use_custom_user_dir=true`.
- Test with the system locale set to Korean/English and toggling "Beta: Use
  Unicode UTF-8 for worldwide language support" — behaviour must be identical.
- `application/modify_resources=false` avoids needing `rcedit` during export;
  set an icon with `rcedit` on a Windows machine if desired.

## 9. Common issues

| Symptom | Likely cause / fix |
| --- | --- |
| `audit` reports missing text id | Add the id to every locale table or fix the IR reference. |
| `audit` reports missing asset key | Add the manifest key/path or fix the IR id/storage naming. |
| `[missing bg/...]` placeholder | Asset not in `game/assets` or manifest key mismatch; re-run converter and `--import`. |
| `[t_0042]` shown as text | Text id missing from every locale table; check `text/ja.json` and translations. |
| `[vrruby reading=…]` shown literally | A plain `RichTextLabel` was used instead of `VNTextLabel`. |
| Ruby clipped at the top | Label needs top padding `ruby_pad()` and `clip_contents = false`. |
| Ruby reading overlaps the previous line | Call `refresh_spacing()` after changing the font size. |
| Click does nothing on a line | The textbox consumed the click to finish typing; the next click advances. |
| Choice index out of range | Options are indexed after `cond` filtering; use `VNChoiceItem.index`. |
| `complete_plugin()` warns | Called while not in `WAIT_PLUGIN`, or twice for one plugin. |
| Save file ignored | Corrupt JSON or unsupported schema; `VNSaveService.slot_info()` reports `valid: false`. |
| `VN: VNConfig not found` | `vnkit/config_path` in `project.godot` or `game/title.tres` was moved. |
