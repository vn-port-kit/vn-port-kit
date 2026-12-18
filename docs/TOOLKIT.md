# Toolkit Reference

Reference for the opt-in GDScript primitives in `addons/vnkit/`, the Python
helper CLI in `tools/vnkit/`, and the verification/export scripts in `scripts/`.

---

## 1. Opt-in GDScript primitives (`addons/vnkit/`)

Every class is globally registered via `class_name` and can be used standalone
from any scene under `game/`.

### Text, Ruby & Localization

- **`VNLocalization`** (`addons/vnkit/vn_loc.gd`)
  - `setup(text_dir, locales = PackedStringArray(), default_locale = "")`: loads `<text_dir>/<locale>.json` flat `{id: string}` maps. Empty `locales` auto-discovers `*.json`.
  - `set_locale(loc) -> bool`, `get_locale()`, `available_locales()`, `default_locale()`, signal `locale_changed(locale)`.
  - `text(id, loc = "") -> String`, `has(id, loc = "") -> bool`, `var_defaults() -> Dictionary` (`__var.<key>` entries), `missing_ids() -> PackedStringArray`.
- **`VNText`** (`addons/vnkit/vn_text.gd`)
  - Neutral markup: `[br]`, `[w=300]` / `[w]`, `[wc]`, `[ruby=reading]base[/ruby]`, `[b]`, `[i]`, `[color=#rrggbb]`, `[size=32]`, `[name]`, `[var=key]`, `\[`/`\]`, `[lb]`/`[rb]`/`[bs]`.
  - `VNText.resolve(markup, vars)`: interpolates variables safely (escapes brackets, strips `.0` on whole JSON floats).
  - `VNText.plain_text(resolved)`, `VNText.to_bbcode(resolved)`, `VNText.typing_plan(resolved) -> {bbcode, total, pauses}`, `VNText.referenced_vars(markup)`.
- **`VNTextLabel` + `VNRubyEffect`** (`addons/vnkit/vn_text_label.gd`, `vn_ruby_effect.gd`)
  - `RichTextLabel` subclass rendering `[vrruby reading=...]base[/vrruby]` above base glyphs with per-instance isolation (`owner_id`), wrapped-span deduplication, actual `TextServer` glyph advance centering, font ascent positioning, and typewriter reveal via `set_visible_chars(n)`.
  - Exports: `ruby_scale` (default `0.5`), `ruby_color` (alpha `0` = inherit `default_color`), `ruby_gap` (`2.0`).
  - Give the parent container top margin `label.ruby_pad()` and keep `clip_contents = false`; call `label.refresh_spacing()` after changing `normal_font_size` or `ruby_gap`. Ruby height and glyph advance follow `normal_font_size` (avoid nesting `[ruby]` inside `[size=N]` overrides).
- **`VNFonts`** (`addons/vnkit/vn_fonts.gd`)
  - `VNFonts.sans(locale, weight = 400)`, `VNFonts.serif(locale, weight = 500)`, `VNFonts.mono(weight = 400)`.
  - Normalizes BCP-47 locales (`ja`, `ko`, `zh`, `zh-Hant`/`zh_TW`/`zh_HK`, `en`). Bundle licensed fonts under `game/assets/fonts/` for pixel-identical typography.

### Storage, Saves & Profile

- **`VNStorage`** (`addons/vnkit/vn_storage.gd`)
  - Atomic `.tmp` → rename I/O: `write_json(path, data, pretty)`, `read_json(path)`, `write_text(path, text)`, `read_text(path, fallback)`, `ensure_dir(path)`, `remove_file(path)`, `remove_dir(path)`.
- **`VNSaveStore`** (`addons/vnkit/vn_save.gd`)
  - `setup(user_dir, max_slots = 100, version = "", strict_version = false)`.
  - Numbered slots `0..max_slots`: `save_slot`, `load_slot`, `delete_slot`, `slot_info`, `list_slots(start, end)`, `latest_slot()`, `has_any()`, `load_thumbnail` / `load_thumbnail_texture`.
  - Named slots (quick saves, clear data, checkpoints, stored under `named_<key>.json` so they never collide with numbered slots): `save_named(name, state, meta, thumb)`, `load_named(name)`, `delete_named(name)`, `named_info(name)`.
  - Stores arbitrary title-owned `state` and `meta` dictionaries with corrupt-slot isolation.
- **`VNProfile`** (`addons/vnkit/vn_profile.gd`)
  - Persistent `<user_dir>/profile.json` separated from save slots.
  - Freeform settings: `get_setting(key, fallback)`, `set_setting(key, value)`, signal `setting_changed(key, value)`.
  - Read tracking: `mark_read(id)`, `is_read(id)`, `read_count()`, `tick(delta)` (batched 2s flush), `flush_reads()`, `reset_read()`.
  - Generic unlocks: `unlock(category, id)`, `is_unlocked(category, id)`, `unlocked(category)` (works for `"cg"`, `"bgm"`, `"scene"`, `"ending"`, etc.).
  - Global system flags (`sf.*`): `get_flag(key, default)`, `set_flag(key, value)`, `has_flag(key)`, `erase_flag(key)`.

### Audio, RNG & Logging

- **`VNAudio`** (`addons/vnkit/vn_audio.gd`)
  - Add as a child node; creates `BGM`, `BGS`, `SE`, `Voice` buses under `Master`.
  - `set_bus_volume(bus_name, linear_0_to_1)` / `get_bus_volume(bus_name)`.
  - `play_bgm(stream, id = "", loop = true, fade = 0.5, vol = 1.0, loop_offset = 0.0)`, `stop_bgm(fade = 0.5)`, `current_bgm()`.
  - `play_bgs(stream, id = "", fade = 0.5, vol = 1.0, loop_offset = 0.0)`, `stop_bgs(fade = 0.5)`, `current_bgs()`.
  - `play_se(stream, vol = 1.0, pitch = 1.0) -> AudioStreamPlayer`, `stop_all_se()`.
  - `play_voice(stream, channel = "default", vol = 1.0)`, `stop_voice(channel = "")`, `is_voice_playing(channel = "")`. Pass distinct channel names for simultaneous/chorus voices and `vol` for per-character voice volume multipliers.
  - `export_state() -> Dictionary`, `stop_all()`.
- **`VNRNG`** (`addons/vnkit/vn_rng.gd`): `seed_rng`, `next_u32`, `randf`, `range_int`, `chance`, `pick`, serialisable `state`.
- **`VNLog`** (`addons/vnkit/vn_log.gd`): `info`, `warn`, `error`, `error_count`, `reset_errors`.

### Smoke & GPU Capture Harness (`PortKit`)

Autoload `PortKit` (`addons/vnkit/port_kit.gd`) stays silent during normal play
(exposing `PortKit.user_dir == "user://"`). Under `--smoke` or `--capture-dir`,
it isolates `PortKit.user_dir` in a temporary directory and calls
`port_smoke(runner: PortSmokeRunner)` on `get_tree().current_scene`:

```gdscript
func port_smoke(runner: PortSmokeRunner) -> void:
    if runner.wants_case("title_and_route_a"):
        # Drive real game logic, set sf.* flags, open menus, test save/load:
        await runner.capture("title")
        runner.assert_true(true, "route A reached ending")
        runner.pass_case("title_and_route_a")
```

`PortSmokeRunner` API:
- `user_dir`, `capture_dir`, `case_filter`
- `wants_case(name) -> bool`
- `heartbeat(timeout_sec := 180.0)` — extends watchdog during long runs
- `assert_true`, `assert_false`, `assert_eq`, `fail`, `pass_case(name)`
- `await runner.capture(name, settle_sec := 0.12)` — captures GPU viewport PNG when `--capture-dir` is active (no-op in headless `--smoke`)

---

## 2. Python helper CLI (`tools/vnkit/`)

Standard library only at runtime (Python 3.11+, run via `uv run --project tools vnkit ...`):

| Command | Purpose |
| --- | --- |
| `vnkit check [--root .] [--default-locale ja] [--json]` | Checks `project.godot` main scene, `res://original/` isolation, duplicate-key-free JSON in `game/data/`, neutral markup & locale completeness in `game/data/text/`, and optional `manifest.json` files. |
| `vnkit text export-csv --data game/data --out sheet.csv [--locales ja,ko,en]` | Exports all locale JSON tables into one translation CSV. |
| `vnkit text import-csv sheet.csv --data game/data` | Merges non-empty CSV cells back into `text/<locale>.json` (empty cells never erase existing translations). |
| `vnkit inspect-image <png> [--allow-uniform] [--json]` | Decodes PNG (stdlib only) and verifies non-blank rendered dimensions. |
| `vnkit compare-images <ref.png> <actual.png> [--max-mae N] [--diff-out diff.png] [--json]` | Computes pixel MAE, RMSE, diff ratio, similarity and optional diff PNG. |
| `vnkit extract-xp3 <archive.xp3> <out_dir>` | Stream-extracts a standard unencrypted KiriKiri XP3 archive. |
| `vnkit pack-xp3 <src_dir> <out.xp3> [--no-compress]` | Packs a directory into a deterministic standard XP3 archive. |

---

## 3. Practical porting notes

- **Aspect ratios (4:3 vs 16:9)**: set `window/size/viewport_width` and
  `viewport_height` in `project.godot` to the original's design resolution
  (e.g. `800×600`, `1024×768`, `1280×720`, `1920×1080`). `canvas_items` stretch
  with `keep` aspect preserves crisp framing on any monitor.
- **Large full-voice titles (>1.5 GB)**: in `export_presets.cfg`, set
  `binary_format/embed_pck=false` for Windows so Godot writes an external `.pck`
  beside the `.exe` instead of exceeding PE executable limits.
- **Custom data file extensions**: add extensions read directly from `res://`
  (e.g. `*.csv`, `*.txt`, `*.dat`, `*.ks`) to `include_filter` in
  `export_presets.cfg`.
- **Audio & Video formats**: Godot 4 plays Ogg Vorbis (`.ogg`), MP3 and WAV
  natively (transcode WMA/ADPCM/HCA/Opus in your converter). Stock Godot 4
  `VideoStreamPlayer` plays Ogg Theora (`.ogv`).
- **macOS & Windows exports**: `./scripts/export.sh` reads export paths from
  `export_presets.cfg` and builds universal macOS `.zip` + x64 Windows `.exe`
  (set `PORT_TARGETS="macos"` or `PORT_TARGETS="windows"` to build one target).
