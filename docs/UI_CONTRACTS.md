# UI Contracts, Skinning & Replacing Screens

A/B use the screen registry. Pause, confirmation and slot overlays may extend
Control directly when they implement the methods and signals below. C/D
instantiate the independent world via `port_setup` before entering the tree.
See [Agent workflow](AGENT_WORKFLOW.md) for the C/D scene and smoke contract.

The core never references a concrete UI scene. Presentation talks to the core
only through:

- **events** on `VNEventBus` (core → UI)
- **intents** on `VNRuntime` (`advance`, `choice_selected`) and methods on
  `VNFlow` (`new_game`, `load_slot`, `save_slot`, `to_title`, `open_gallery`,
  `quit_game`) (UI → core)

The bundled UI is a *skeleton*: a set of small, replaceable components plus
default screen assemblies.

## 1. Logical UI ids and `VNRegistry`

`VNUiIds` (`addons/vnkit/contracts/vn_ui_ids.gd`) defines every replaceable id:

| Id | Bundled default | Contract / expected API |
| --- | --- | --- |
| `screen:title` | `ui_default/screens/title_screen.tscn` | extends `VNTitleScreen` |
| `screen:adv` | `ui_default/screens/adv_screen.tscn` | extends `VNAdvScreen` |
| `screen:gallery` | `ui_default/screens/gallery_screen.tscn` | extends `VNGalleryScreen` |
| `component:stage` | `ui_default/components/stage_view.tscn` | `setup(ctx)`, stage event handling |
| `component:textbox` | `ui_default/components/textbox_view.tscn` | `setup(ctx)`, `advance_or_complete() -> bool`, `has_active_line()`, `is_typing()`, `is_done()`, `complete()`, `current_line()` |
| `component:choice_list` | `ui_default/components/choice_list_view.tscn` | `setup(ctx)`, `is_showing()`, `select(index)` |
| `component:backlog` | `ui_default/components/backlog_view.tscn` | `setup(ctx)`, `open()`, `close()`, signal `closed` |
| `component:save_load` | `ui_default/components/save_load_view.tscn` | `setup(ctx)`, `open(mode)`, `close()`, signals `closed`, `slot_saved(slot)`, `slot_loaded(slot)` |
| `component:settings` | `ui_default/components/settings_view.tscn` | `setup(ctx)`, `open()`, `close()`, signal `closed` |
| `component:pause_menu` | `ui_default/components/pause_menu.tscn` | `setup(ctx)`, `open()`, `close()`, intent signals |
| `component:confirm` | `ui_default/components/confirm_dialog.tscn` | `setup(ctx)`, `ask(message, on_yes, yes_text, no_text)` |

`VNRegistry.setup(config, VNUiIds.default_scenes())` applies
`VNConfig.ui_overrides`:

```gdscript
# game/title.tres (excerpt)
ui_overrides = {
    "screen:title": "res://game/ui/title_screen.tscn",
    "component:textbox": "res://game/ui/textbox_view.tscn",
}
```

- An override may point to a `.tscn` **or** a `.gd` script (`script.new()`).
- Resolution order: override → default. Unknown ids resolve to `""`.
- A missing override path is logged, listed in `missing_overrides()` and ignored
  (the default UI is used instead of crashing).
- `registry.instantiate(id)` creates the scene/script; screens receive
  `ctx`, `flow` and `registry` via `VNScreenBase.bind(ctx, flow, registry)`.

## 2. Screens

`VNAppRoot` (`addons/vnkit/ui_default/app_root.gd`, attached to
`game/main.tscn`) swaps the active base screen
whenever `VNFlow.screen` changes
(`bus.screen_changed`). Screens are full-rect `Control`s.

### `VNScreenBase`

- `bind(ctx, flow, registry)` stores the services and calls the virtual
  `_on_bound()` (override that, not `bind`).
- Helpers: `make_component(id)` (registry instantiation) and
  `add_full_rect(node)`.

### `VNTitleScreen` (contract for `screen:title`)

Signals: `new_game_requested`, `continue_requested`, `gallery_requested`,
`quit_requested`.

Helpers: `can_continue()`, `latest_slot()`, `do_new_game()`, `do_continue()`,
`do_gallery()`, `do_quit()`. A custom title screen extends `VNTitleScreen`,
builds its own layout and calls these helpers from its buttons. Save/load and
settings overlays are reused via `make_component(VNUiIds.COMP_SAVE_LOAD)` /
`make_component(VNUiIds.COMP_SETTINGS)` and their `open()` / `closed` API.

### `VNAdvScreen` (contract for `screen:adv`)

Free-form. A custom screen must:

- render `say_shown` lines (or embed `component:textbox`) and send the
  `advance` intent when a line is finished,
- render `choices_requested` and send `choice_selected` with the option index,
- send `advance` only while `VNRuntime.is_waiting_input()`,
- call `flow.to_title()` to leave the session.

The bundled `VNAdvScreenDefault` composes registry components so titles can
replace only `component:textbox` or `component:stage` while keeping the rest.
It also implements: auto mode (`A`), skip mode (`S`, hold `Ctrl`), read-only
skipping, quick bar, pause menu (`Esc` / right click), backlog (`PageUp` / wheel
up), overlay stack, chapter title card, toasts and save thumbnail capture.
Components use z-indexes up to 30 and overlays 50–60; keep custom plugin
overlays above them (for example `z_index = 100`).

### `VNGalleryScreen` (contract for `screen:gallery`)

Helpers: `cg_keys()`, `bgm_keys()`, `is_cg_unlocked(id)`, `is_bgm_unlocked(id)`,
`go_back()`. Unlocks come from `VNProfile` (written automatically by `cg_show`
and `bgm` instructions).

## 3. Components and styling

### `VNStageView` (`component:stage`)

Subscribes to `bg_changed`, `char_shown`, `char_hidden`, `chars_hidden_all`,
`cg_shown`, `cg_hidden`, `fx_requested`, `transition_requested`,
`movie_requested`, `stage_resynced`. Methods: `show_bg`, `show_char`,
`hide_char`, `hide_all_chars`, `show_cg`, `hide_cg`, `play_transition`,
`play_fx`, `play_movie`, `rebuild(stage)`.

- Missing textures/movies become labelled placeholders.
- Built-in transitions: `fade_out`, `fade_in`, `flash`, `cut`.
- Built-in FX: `shake` (`strength`, `dur`), `flash` (`dur`), `fade_out`,
  `fade_in`, `clear`. Unknown FX are logged and re-emitted through the `fx_played`
  signal for title-specific effects. Persistent `fade_out` and custom FX in
  `stage.fx` are restored by `rebuild()`.
- Movies emit `movie_stopped` when playback or a missing-movie placeholder ends
  (or via `stop_movie()`), clearing `stage.movie` so later saves do not replay
  finished movies.
- Character positions: `far_left` (0.12), `left` (0.26), `center` (0.5),
  `right` (0.74), `far_right` (0.88), or a float `0.0–1.0`.

### `VNTextboxView` (`component:textbox`)

- Subscribes to `say_shown` / `text_cleared` / `locale_changed`.
- Typewriter driven by `settings.text_speed` (characters per second, `0` =
  instant) and the typing plan pauses (`[w=N]`, `[wc]`).
- Input contract: `advance_or_complete()` returns `true` while the typewriter
  consumed the press — resuming typing from an active `[wc]` click-wait,
  fast-forwarding to the next `[wc]` if one remains, or completing the line;
  once the line is complete it returns `false` so the screen sends the `advance`
  intent. `complete()` (used by instant speed and skip mode) reveals the entire
  line immediately. The continue indicator is also shown while waiting at `[wc]`.
- Style hooks for subclasses: `_create_panel_style() -> StyleBox` and
  `_create_nameplate_style(accent: Color) -> StyleBox`. A title override under
  `game/ui/` can subclass `VNTextboxView` and override only these hooks.

### `VNTextLabel` and ruby

Godot 4.7's `RichTextLabel` has no built-in ruby tag, so the kit ships its own:

- `VNText.typing_plan()` emits `[vrruby reading=…]base[/vrruby]`.
- `VNRubyEffect` (a `RichTextEffect`) records per-instance glyph positions
  keyed by `owner_id`, plus `relative_index` and glyph font/index, so multiple
  `VNTextLabel` instances render concurrently without clobbering each other.
- `VNTextLabel._draw()` separates adjacent identical readings via
  `relative_index`, draws wrapped ruby spans once over their widest line segment,
  centres using actual `TextServer` glyph advances, clamps to the label width,
  and reveals a reading when the first base glyph becomes visible (`set_visible_chars(n)`).
- Give the label top padding of `ruby_pad()` (the textbox does this) and keep
  `clip_contents = false`. `refresh_spacing()` sets `line_separation` so
  readings on wrapped lines never collide with the previous line.
- Ruby works with wrapping and typewriter reveal; vertical text is out of scope.

### `VNChoiceListView` (`component:choice_list`)

- Renders `choices_requested` as a centred button list; stores the prompt id so
  a language switch re-renders prompt and options.
- Selecting an option sends `choice_selected`; buttons are locked until the
  runtime resolves the choice. `select(index)` exists for tests and tools.

### Overlays

`VNBacklogView`, `VNSaveLoadView`, `VNSettingsView`, `VNPauseMenu`,
`VNConfirmDialog` are self-contained full-rect `Control`s with `setup(ctx)` and
`open(...)` / `close()`. They are instantiated through the registry so a title
can replace any of them. All strings come from `VNUiText` (`__ui.<key>` keys,
English fallback when missing).

| Component | Key API | Signals |
| --- | --- | --- |
| `VNBacklogView` | `open()`, `close()`, `refresh()` (renders ruby/BBCode via `VNTextLabel`, keeps snapshotted flag vars and replays voices) | `closed`, `voice_replay_requested(voice_id)` |
| `VNSaveLoadView` | `open("save"\|"load")`, `close()`, `refresh()`, `mode()` (re-localises previews/chapters and confirms before overwriting incompatible/corrupt slots) | `closed`, `slot_saved(slot)`, `slot_loaded(slot)` |
| `VNSettingsView` | `open()`, `close()`, static `apply_fullscreen(enabled)` | `closed` |
| `VNPauseMenu` | `open()`, `close()` | `resume_requested`, `save_requested`, `load_requested`, `backlog_requested`, `settings_requested`, `title_requested`, `quit_requested` |
| `VNConfirmDialog` | `ask(message, on_yes, yes_text, no_text)`, `cancel()`, `dismiss()` | `answered(yes)` |

## 4. Default UI strings (`__ui.*`)

The default UI looks up these keys through `VNUiText.text(ctx, key, fallback)`;
missing keys fall back to English, so a title can adopt the UI incrementally.
Add the translations to every locale table in `game/data/text/`; `vnkit audit`
reports missing `__ui.*` keys as warnings.

`auto`, `auto_delay`, `autosave`, `back`, `backlog`, `backlog_empty`,
`bgm_volume`, `cancel`, `close`, `confirm_overwrite_incompatible`,
`confirm_quit`, `confirm_title`, `continue`, `corrupt_slot`, `empty_slot`,
`fullscreen`, `gallery`, `gallery_cg`, `gallery_empty`, `gallery_music`,
`incompatible_slot`, `instant`, `language`, `load`, `locked`, `log`,
`master_volume`, `new_game`, `no`, `pause`, `play`, `playtime`, `quit`,
`replay_voice`, `resume`, `return_to_title`, `save`, `save_load_hint_load`,
`save_load_hint_save`, `saved`, `se_volume`, `settings`, `skip`, `skip_unread`,
`slot_n`, `stop`, `stop_voice_on_advance`, `text_speed`, `title`,
`voice_volume`, `yes`.

## 5. Theme and fonts

`VNTheme` (`ui_default/theme/vn_theme.gd`) builds a `Theme` in code with a
night-sky palette and **locale-aware `SystemFont` chains**:

- `ja`: Hiragino Sans / Yu Gothic UI / Meiryo UI / Noto Sans CJK JP …
- `ko`: Apple SD Gothic Neo / Malgun Gothic / Noto Sans CJK KR …
- `en`: Segoe UI / Helvetica Neue / Noto Sans / Arial
- serif variants for titles (Hiragino Mincho ProN / Yu Mincho / AppleMyungjo …)

`VNAppRoot` rebuilds and reassigns the theme when the locale changes, so every
default screen follows the new language's typography. To ship custom fonts,
place licensed font files under `game/assets/fonts/` and override the theme on
your custom screens (or replace `VNTheme.build`).

## 6. Mode B plugin UI

`VNAppRoot` sets `ctx.ui_host = self`. Plugin handlers can add any `Control`
under it (full-rect, `z_index >= 100`, localised from text ids passed in
`plugin.args`). While the runtime is in `WAIT_PLUGIN`, the default ADV screen
ignores its own input so the plugin UI owns the screen until it calls
`ctx.runtime.complete_plugin(result)`. Restoring a save that is waiting on a
plugin re-invokes the handler with the same `args`; plugin state is not saved
automatically.
