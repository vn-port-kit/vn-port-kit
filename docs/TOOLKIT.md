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
  - `TextureButton` helper for slicing original multi-state UI button strips (2-, 3-, or 4-state horizontal or vertical, warning via `VNLog.warn` if dimensions are not evenly divisible by `state_count`) or arbitrary atlas rectangles into `AtlasTexture`s.
  - `apply_strip(tex, state_count = 3, horizontal = true)`, `apply_regions(tex, {normal, hover, pressed, disabled, focused})`, `VNTextureButton.make_stylebox(tex, region, margins)`.
  - `place_exact(pos, explicit_size = Vector2.ZERO, origin = Vector2.ZERO)` and `apply_layout_rect(rect)` lock anchors to top-left `(0,0,0,0)` and apply exact pixel placement (with optional engine-origin conversion such as bottom-center `Vector2(0.5, 1.0)`).
  - `bind_localized_strip(...)`, `bind_localized_regions(...)`, and `bind_tooltip(text_id, loc)` auto-refresh on `VNLocalization.locale_changed` and disconnect cleanly on `_exit_tree()`.
- **`VNText`** (`addons/vnkit/vn_text.gd`)
  - Neutral markup: `[br]`, `[w=300]` / `[w]`, `[wc]`, `[ruby=reading]base[/ruby]`, `[b]`, `[i]`, `[color=#rrggbb]`, `[size=32]`, `[name]`, `[var=key]`, `\[`/`\]`, `[lb]`/`[rb]`/`[bs]`.
  - `VNText.resolve(markup, vars)`: interpolates variables safely (escapes brackets, strips `.0` on whole JSON floats).
  - `VNText.plain_text(resolved)`, `VNText.to_bbcode(resolved)`, `VNText.typing_plan(resolved) -> {bbcode, total, pauses}`, `VNText.referenced_vars(markup)`.
- **`VNTextLabel` + `VNRubyEffect`** (`addons/vnkit/vn_text_label.gd`, `vn_ruby_effect.gd`)
  - `RichTextLabel` subclass rendering `[vrruby reading=...]base[/vrruby]` above base glyphs with per-instance isolation (`owner_id`), wrapped-span deduplication, actual `TextServer` glyph advance centering, font ascent positioning, and built-in ADV typewriter reveal.
  - Exports: `ruby_scale` (default `0.5`), `ruby_color` (alpha `0` = inherit `default_color`), `ruby_gap` (`2.0`), `chars_per_second` (`45.0`), `instant_display` (`false`), `unread_color`, `read_color`.
  - ADV helpers: `start_typing(resolved, is_read = false)`, `finish_typing()`, `resume_pause()`, `is_typing()`, `is_waiting_click()`, `set_read_state(is_read)`, `apply_text_style(font, font_size, outline_size, outline_color, shadow_offset, shadow_color)`, signals `typing_finished` & `pause_reached(kind, duration_ms)`.
  - Give the parent container top margin `label.ruby_pad()` and keep `clip_contents = false`; call `label.refresh_spacing()` after changing `normal_font_size` or `ruby_gap`. Ruby height and glyph advance follow `normal_font_size` (avoid nesting `[ruby]` inside `[size=N]` overrides).
- **`VNFonts`** (`addons/vnkit/vn_fonts.gd`)
  - `VNFonts.sans(locale, weight = 400, use_cache = true)`, `VNFonts.serif(locale, weight = 500, use_cache = true)`, `VNFonts.mono(weight = 400, use_cache = true)`.
  - `VNFonts.bundled_with_fallback(font_or_path, locale = "ja", style = "sans", weight = 400, use_cache = true)` wraps a bundled `Font`/`res://` font in a `FontVariation` with locale-aware `SystemFont` fallback.
  - Built-in cache reuses live font instances across locale switches (avoiding stale TextServer RIDs); `VNFonts.clear_cache()` releases cached fonts (called automatically by `PortKit`).
  - `VNFonts.missing_chars(font, text) -> PackedStringArray` checks runtime OS glyph coverage via `Font.has_char()`.
  - Normalizes BCP-47 locales (`ja`, `ko`, `zh`, `zh-Hant`/`zh_TW`/`zh_HK`, `en`). Bundle licensed fonts under `game/assets/fonts/` (with optional `fonts.json` scoping rules for UI-only fonts or system-font fallback locales).

### Live Settings, Viewport Layouts & Opt-in Screen Scaffolds

- **`VNSettingsBinder`** (`addons/vnkit/vn_settings_binder.gd`)
  - Connects `VNProfile.setting_changed` declaratively to `VNAudio` (`bind_audio` with volume + mute keys), `VNTextLabel` (`bind_text_label` for speed/instant/outline/shadow), and arbitrary callbacks (`bind_key`), with `apply_all()` and `reset_defaults(defaults)`.
- **`VNViewportLayout`** (`addons/vnkit/vn_viewport_layout.gd`)
  - Manages dynamic resolution & safe-rect presets (e.g. `1280×720` in-window vs `1280×900` out-of-window dialogue, or `4:3` ↔ `16:9`): `register_layout(id, size, safe_rect)`, `apply_layout(id, window, resize_window)`, `fit_control(control, use_safe_rect)`, signal `layout_changed(id, size, safe_rect)`.
- **Opt-in Scaffolds (`addons/vnkit/scaffold/`)**:
  - `VNScreenStack`: base screen & modal overlay router (`show_base`, `push_overlay`, `pop_overlay`, `clear_overlays`, `handle_cancel`, optional `on_screen_enter`/`on_screen_exit` hooks).
  - `VNGalleryCatalog`: CG groups with diff variants, scenes, BGM, and movies integrated with `VNProfile.is_unlocked()` plus progress and pagination helpers.
  - `VNSavePager`: paginated `VNSaveStore` wrapper with `slots_on_page`, `needs_overwrite_confirm`, and `quick_save`/`quick_load`.
  - `VNSettingsSchema`: multi-tab config descriptor (`toggle`, `slider`, `choice`) with `toggle_bool`, `set_slider`, `cycle_choice`, `reset_tab`, and `reset_all`.

### Storage, Saves & Profile

- **`VNStorage`** (`addons/vnkit/vn_storage.gd`)
  - Atomic `.tmp` → rename I/O: `write_json(path, data, pretty)`, `read_json(path)`, `write_text(path, text)`, `read_text(path, fallback)`, `ensure_dir(path)`, `remove_file(path)`, `remove_dir(path)`.
- **`VNSaveStore`** (`addons/vnkit/vn_save.gd`)
  - `setup(user_dir, max_slots = 100, version = "", strict_version = false)`.
  - `set_migrator(migrator, target_state_version = 0)`: optional `func(state, from_state_version, meta) -> Variant` callback to upgrade or sanitize legacy save states on load (returning `null` or loading a newer `state_version` marks the slot `"incompatible"`).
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

`PortKit` cleanup hooks:
- `PortKit.register_cleanup(cb)` / `unregister_cleanup(cb)` / `run_cleanups()` — invoked automatically before smoke exit and on `_exit_tree()`, alongside automatic `cleanup()` on every `VNAudio` node in the scene tree and `VNFonts.clear_cache()`.

`PortSmokeRunner` API:
- `user_dir`, `capture_dir`, `capture_only`, `case_filter`
- `is_headless()`, `is_capture_mode()`, `is_capture_only()` (`scripts/capture.sh --fast`)
- `wants_case(name) -> bool`
- `heartbeat(timeout_sec := 180.0)` — extends watchdog during long runs
- `assert_true`, `assert_false`, `assert_eq`, `assert_rect(node, expected, tolerance_px := 1.0, label := "")`, `assert_in_viewport(root_or_nodes, margin_px := 0.0, label := "")`, `assert_no_overlap(nodes, tolerance_px := 1.0, label := "")`, `fail`, `pass_case(name)`
- `await runner.wait_frames(n := 1)`, `await runner.wait_seconds(sec)`, `await runner.poll_until(predicate, timeout_sec := 5.0) -> bool` (non-failing soft wait), `await runner.wait_until(predicate, timeout_sec := 5.0, message := "") -> bool`
- `await runner.press_action(action)`, `await runner.press_key(keycode)`, `await runner.click(pos)`, `await runner.click_until(pos, predicate, retries := 3, wait_sec := 1.0) -> bool`
- `runner.dump_layout(root := null) -> Dictionary` / `runner.capture_layout(name, root := null) -> String` — snapshots live visible `Control` and `Sprite2D` global rects, texture sizes, atlas regions, anchors, and interactive flags into `<capture_dir>/<name>.layout.json`
- `await runner.capture(name, settle_sec := 0.12, layout_root := null)` — captures GPU viewport PNG + matching `<name>.layout.json` when `--capture-dir` is active (no-op in headless `--smoke`)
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
| `vnkit ui slice-regions --source atlas.png --regions regions.json --out-dir crops/` | Crops named `{name, x, y, w, h}` regions from an original UI atlas PNG for visual review and `image-cli` localization. |
| `vnkit ui reassemble --source atlas.png --regions regions.json --edits-dir edits/ --out localized.png` | Pastes `image-cli` localized crops back into a copy of a UI atlas (auto-resizes mismatched resolutions and honors `preserve_alpha_mask`). |
| `vnkit layout audit <screen>.layout.json [--spec game/data/ui_layout.json] [--screen <name>] [--tolerance 2] [--json]` | Mechanically checks runtime UI node geometry against viewport bounds, interactive overlaps, texture aspect-ratio distortion, and optional extracted `ui_layout.json` coordinates (reporting exact `dx, dy, dw, dh` pixel deltas). |
| `vnkit layout annotate <screen>.png <screen>.layout.json --out annotated.png [--spec ui_layout.json] [--screen <name>]` | Renders bounding-box overlays (green = ok, red = error + delta label, amber = warning, dashed cyan = expected spec box) onto a capture PNG so subtle pixel shifts cannot be missed visually. |
| `vnkit layout crops <screen>.png <screen>.layout.json --out-dir crops/ [--ref ref.png] [--scale 2]` | Exports nearest-neighbor zoomed widget crops (or `[REF \| PORT \| OVERLAY]` 3-panel strips when `--ref` is provided) to defeat full-screen downsampling blindness during visual review. |
| `vnkit assets audit [--root .] [--top 15] [--json]` | Reports asset size breakdown by category/extension, largest files, and heuristic unreferenced asset candidates. |
| `vnkit check-fonts --data game/data --fonts game/assets/fonts [--config fonts.json] [--locales ja,ko] [--json]` | Inspects bundled TTF/OTF/TTC `cmap` coverage against rendered text (including ruby readings) in `text/<locale>.json`, honoring optional `fonts.json` (`allow_system_fallback`, per-font `locales`, `scope: "ui"`, `key_prefixes`, `ignore`). |
| `vnkit inspect-image <png> [--allow-uniform] [--check-artifacts] [--json]` | Decodes PNG (stdlib only), verifies non-blank rendered dimensions, and optionally checks for RLE streaking / horizontal stripe decoder artifacts. |
| `vnkit compare-images <ref.png> <actual.png> [--region x,y,w,h] [--max-mae N] [--diff-out diff.png] [--overlay-out overlay.png] [--json]` | Computes pixel MAE, RMSE, diff ratio, similarity (optionally scoped to `--region`), diff PNG, and red/cyan alignment overlay PNG. |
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
