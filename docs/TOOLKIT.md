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
  - Localized UI/asset resolution (uses `ResourceLoader.exists()` for exported `.pck` safety): `setup_ui_assets(ui_dir)`, `resolve_asset(rel_path, loc = "", base_dir = "")`, `has_asset(...)`, `load_texture(...)` — checks `<ui_dir>/<locale>/<rel>` → `<ui_dir>/<default_locale>/<rel>` → `<ui_dir>/<rel>`.
- **`VNTextureButton`** (`addons/vnkit/vn_texture_button.gd`)
  - `TextureButton` helper for slicing original multi-state UI button strips (2-, 3-, or 4-state horizontal or vertical) into `AtlasTexture`s (`texture_normal`, `texture_hover`, `texture_pressed`, optional `texture_disabled`).
  - `apply_strip(tex, state_count = 3, horizontal = true)`: slices `tex` into state frames, keeps native texture sizing (`ignore_texture_size = false`), and clears stale textures safely when `tex == null`.
  - `bind_localized_strip(asset_path, state_count = 3, horizontal = true, loc = null)`: resolves and loads `asset_path` via `VNLocalization`, applies the strip, and reconnects cleanly to `locale_changed` (auto-disconnects on `_exit_tree()`).
- **`VNText`** (`addons/vnkit/vn_text.gd`)
  - Neutral markup: `[br]`, `[w=300]` / `[w]`, `[wc]`, `[ruby=reading]base[/ruby]`, `[b]`, `[i]`, `[color=#rrggbb]`, `[size=32]`, `[name]`, `[var=key]`, `\[`/`\]`, `[lb]`/`[rb]`/`[bs]`.
  - `VNText.resolve(markup, vars)`: interpolates variables safely (escapes brackets, strips `.0` on whole JSON floats).
  - `VNText.plain_text(resolved)`, `VNText.to_bbcode(resolved)`, `VNText.typing_plan(resolved) -> {bbcode, total, pauses}`, `VNText.referenced_vars(markup)`.
- **`VNTextLabel` + `VNRubyEffect`** (`addons/vnkit/vn_text_label.gd`, `vn_ruby_effect.gd`)
  - `RichTextLabel` subclass rendering `[vrruby reading=...]base[/vrruby]` above base glyphs with per-instance isolation (`owner_id`), wrapped-span deduplication, actual `TextServer` glyph advance centering, font ascent positioning, and typewriter reveal via `set_visible_chars(n)`.
  - Exports: `ruby_scale` (default `0.5`), `ruby_color` (alpha `0` = inherit `default_color`), `ruby_gap` (`2.0`).
  - Give the parent container top margin `label.ruby_pad()` and keep `clip_contents = false`; call `label.refresh_spacing()` after changing `normal_font_size` or `ruby_gap`. Ruby height and glyph advance follow `normal_font_size` (avoid nesting `[ruby]` inside `[size=N]` overrides).
- **`VNFonts`** (`addons/vnkit/vn_fonts.gd`)
  - `VNFonts.sans(locale, weight = 400, use_cache = true)`, `VNFonts.serif(locale, weight = 500, use_cache = true)`, `VNFonts.mono(weight = 400, use_cache = true)`.
  - Built-in cache reuses live `SystemFont` instances across locale switches (avoiding stale TextServer RIDs); `VNFonts.clear_cache()` releases cached fonts (called automatically by `PortKit._exit_tree()`).
  - `VNFonts.missing_chars(font, text) -> PackedStringArray` checks runtime OS glyph coverage via `Font.has_char()`.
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
  - Add as a child node; creates `BGM`, `BGS`, `SE`, `Voice` buses under `Master`. Cleans up active tweens, players and stream references automatically on `_exit_tree()` / `cleanup()`.
  - `set_bus_volume(bus_name, linear_0_to_1)` / `get_bus_volume(bus_name)`.
  - `play_bgm(stream, id = "", loop = true, fade = 0.5, vol = 1.0, loop_offset = 0.0, from_position = 0.0)`, `fade_bgm(vol, fade)`, `stop_bgm(fade = 0.5)`, `current_bgm()`, `is_bgm_playing()`, `bgm_position()`.
  - `play_bgs(stream, id = "", fade = 0.5, vol = 1.0, loop_offset = 0.0, from_position = 0.0)`, `fade_bgs(vol, fade)`, `stop_bgs(fade = 0.5)`, `current_bgs()`, `is_bgs_playing()`, `bgs_position()`.
  - One-shot SE pool: `play_se(stream, vol = 1.0, pitch = 1.0) -> AudioStreamPlayer`, `stop_all_se(fade = 0.0)`.
  - Managed buffer/channel SE: `play_se_channel(channel, stream, id = "", loop = false, fade = 0.0, vol = 1.0, pitch = 1.0, loop_offset = 0.0, from_position = 0.0, bus = "SE")`, `set_se_channel_volume(channel, vol, fade)`, `set_se_channel_pitch(channel, pitch)`, `stop_se_channel(channel, fade)`, `is_se_channel_playing(channel = "")`, `se_channel_id(channel)`, `se_channel_position(channel)`, `active_se_channels()`.
  - `play_voice(stream, channel = "default", vol = 1.0)`, `stop_voice(channel = "")`, `is_voice_playing(channel = "")`. Pass distinct channel names for simultaneous/chorus voices and `vol` for per-character voice volume multipliers.
  - Full state snapshot/restore: `export_state() -> Dictionary` (includes BGM/BGS/SE channel positions & loop settings), `restore_state(state, resolver, fade = 0.0, restore_position = true)` where `resolver(kind, id) -> AudioStream`, `stop_all()`, `cleanup()`.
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
- `await runner.wait_frames(n := 1)`, `await runner.wait_seconds(sec)`, `await runner.wait_until(predicate, timeout_sec := 5.0, message := "") -> bool`
- `await runner.press_action(action)`, `await runner.press_key(keycode)`, `await runner.click(pos)`
- `await runner.capture(name, settle_sec := 0.12)` — captures GPU viewport PNG when `--capture-dir` is active (no-op in headless `--smoke`)
- `await runner.capture_when(name, predicate, timeout_sec := 5.0, settle_sec := 0.12)` — waits for `predicate` in both headless and GPU runs, then captures

---

## 2. Python helper CLI (`tools/vnkit/`)

Standard library only at runtime (Python 3.11+, run via `uv run --project tools vnkit ...`):

| Command | Purpose |
| --- | --- |
| `vnkit check [--root .] [--default-locale ja] [--check-fonts] [--fonts <path>] [--json]` | Checks `project.godot` (`run/main_scene` & ASCII `config/name` for macOS codesign), macOS `export_presets.cfg` non-ASCII risks, `res://original/` isolation, duplicate-key-free JSON in `game/data/`, neutral markup, suspicious chars (`U+FFFD`/PUA) & locale completeness in `game/data/text/`, optional `manifest.json`, localized UI PNG overrides under `game/assets/ui/`, and optional bundled font `cmap` coverage under `game/assets/fonts/`. |
| `vnkit text export-csv --data game/data --out sheet.csv [--locales ja,ko,en] [--meta game/data/text_meta.json]` | Exports all locale JSON tables into one translation CSV (auto-includes `source,speaker,context` columns when `text_meta.json` or `--meta` is present). |
| `vnkit text import-csv sheet.csv --data game/data [--strict] [--check-pauses]` | Atomically validates duplicate IDs and markup syntax, then merges non-empty CSV cells back into `text/<locale>.json` (`--strict` also enforces known IDs and placeholder parity). |
| `vnkit ui check --ui game/assets/ui [--default-locale ja] [--grid 1x3] [--json]` | Checks localized UI PNGs (`ui/<locale>/...` or `ui/<base> + ui/<locale>/...`) for exact dimensions, non-blank output, alpha-flattening regressions, and optional grid frames. |
| `vnkit ui sheet --ui game/assets/ui --locale ko --out sheet.png [--include-diff] [--json]` | Renders a checkerboard-backed `[original \| localized \| diff]` contact sheet PNG for visual review. |
| `vnkit check-fonts --data game/data --fonts game/assets/fonts [--locales ja,ko] [--json]` | Inspects bundled TTF/OTF/TTC `cmap` coverage against rendered text (including ruby readings) in `text/<locale>.json`. |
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
- **Large full-voice titles (>1.5 GB)**: Windows already defaults to
  `binary_format/embed_pck=false` in `export_presets.cfg` so Godot writes an
  external `.pck` beside the `.exe` instead of exceeding PE executable limits.
- **Custom data file extensions**: add extensions read directly from `res://`
  (e.g. `*.csv`, `*.txt`, `*.dat`, `*.ks`) to `include_filter` in
  `export_presets.cfg`.
- **Audio & Video formats**: Godot 4 plays Ogg Vorbis (`.ogg`), MP3 and WAV
  natively (transcode WMA/ADPCM/HCA/Opus in your converter). Stock Godot 4
  `VideoStreamPlayer` plays Ogg Theora (`.ogv`).
- **macOS & Windows exports (`./scripts/export.sh`)**: reads export paths from
  `export_presets.cfg`, exports macOS directly to an uncompressed universal
  `.app` bundle by default (`export_path="build/macos/<Title>.app"`, reducing
  zip/Archive Utility filename normalization risks; `.zip` remains supported via
  `export_path` or `PORT_MACOS_FORMAT=zip`), and builds Windows x64 `.exe` +
  external `.pck` (set
  `PORT_TARGETS="macos"` or `PORT_TARGETS="windows"` to build one target). On
  macOS hosts, checks ASCII bundle/executable/`.pck`/`CFBundleIdentifier` names
  (`PORT_STRICT_EXPORT=1` turns warnings into errors), runs
  `codesign --verify --deep --strict`, and smoke-tests the app in isolation.
- **macOS bundle naming & code signing**: keep `project.godot` `config/name`,
  macOS `export_path`, and `bundle_identifier` **ASCII**, and localize the
  visible window title at runtime via `get_window().title`. Godot derives the
  macOS `.app`, `CFBundleExecutable`, and `.pck` filenames from `config/name`;
  non-ASCII names can mismatch APFS NFD filenames against NFC `CodeResources`
  seals and fail `codesign --verify --deep --strict` (`a sealed resource is
  missing or invalid`), causing Finder/Gatekeeper to reject the app even when
  running the binary directly works. Ad-hoc signing (`codesign/codesign=1`) is
  sufficient locally; downloaded apps carry `com.apple.quarantine` (bypass
  locally via Right-click → Open or `xattr -dr com.apple.quarantine <App>.app`;
  warning-free distribution requires Developer ID signing + notarization). If a
  non-ASCII `.app` name is unavoidable, re-sign after export with
  `codesign --force --deep --sign - <App>.app` and verify with
  `codesign --verify --deep --strict`.
