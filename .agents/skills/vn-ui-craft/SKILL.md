---
name: vn-ui-craft
description: >-
  Craft faithful, visually polished Godot 4 UI/UX for visual novel and game
  ports: reconstruct original UI bitmaps, state-strip buttons, layouts, and
  typography, and run a capture-based visual self-critique loop. Use when
  designing, implementing, localizing, or visually reviewing screens, menus,
  textboxes, choices, or HUDs under `game/`. Skip archive extraction, data
  converters, and pure script-logic work.
---

# VN UI Craft

Build UI that looks and feels like the original game — not a generic Godot
prototype wrapped around working script logic. Keep the process lightweight and
visual rather than bureaucratic.

## 1. Core Stance: Original Fidelity First, Visual Craft Always

- **Reconstruct, don't flatten.** When the original ships UI bitmaps, window
  frames, button state strips, cursors, gauges, or layout coordinates, use them
  directly (`TextureButton`, `VNTextureButton`, `TextureRect`, `NinePatchRect`,
  `AtlasTexture`) at their real design coordinates. Do not replace existing
  original UI artwork with generic Godot `Button`, `Panel`, or `StyleBoxFlat`
  widgets just to get a prototype running.
- **Blend port-added UI into the original.** When an element genuinely has no
  original asset (for example, a port-added language selector or a plain-text
  menu), match the original's palette, typography, border weight, corner style,
  opacity, and spacing — never ship default Godot gray/dark themes.

## 2. Quick Screen Map Before Coding

Before building scenes in `game/`, inspect the extracted UI textures directly
with `read_file` (and original reference screenshots when available) and sketch
a short mental or `PORT_NOTES.md` map for each screen (Title, Stage/Textbox,
Choices, Save/Load, Config, Backlog, Gallery/Extras):

- **Canvas & coordinates**: design resolution (4:3 vs 16:9), exact anchor/pixel
  placement, z-order, and safe margins.
- **Button states & hit areas**: strip layout (`normal` / `hover` / `pressed` /
  `disabled`) and any non-rectangular hit silhouettes.
- **Typography**: font style (serif/sans), base size, line spacing, nameplate
  position, and outline/drop-shadow contrast over bright and dark CGs.
- **Interactive feel**: hover highlights, click SE, fades/transitions, keyboard
  focus, right-click menu/hide-UI, and scroll-wheel backlog conventions.

## 3. Godot 4 VN UI Craft Patterns

- **Multi-state button strips (`VNTextureButton`)**: Use `VNTextureButton`
  (`addons/vnkit/vn_texture_button.gd`) to slice 2-, 3-, or 4-state horizontal
  or vertical strips into `AtlasTexture` states without boilerplate:
  - `apply_strip(tex, state_count = 3, horizontal = true)` — slices a loaded
    strip texture into `normal`, `hover`, `pressed`, and optional `disabled`.
  - `bind_localized_strip(asset_path, state_count = 3, horizontal = true, loc = null)`
    — loads the localized strip via `VNLocalization` and refreshes automatically
    on `locale_changed`.
  - Set `texture_click_mask` when original buttons have irregular shapes.
- **Localized UI textures**: Resolve static UI graphics through
  `VNLocalization.load_texture(...)` and update them on `locale_changed` so
  translated builds keep original-quality artwork instead of falling back to
  plain `Button.text`.
- **Typography & layout resilience**:
  - Give `VNTextLabel` containers top margin `label.ruby_pad()` and keep
    `clip_contents = false` so first-line furigana never clips.
  - Tune outline/drop-shadow and textbox backing opacity so dialogue stays
    effortlessly readable over both bright sky CGs and dark night scenes.
  - Leave generous padding in textboxes, nameplates, choice bars, and save slot
    labels so Korean/English translations wrap cleanly without truncation or
    frame collisions.

## 4. Capture-Based Visual Self-Critique Loop

Passing headless smoke tests only proves the game runs — not that it looks
right. Capture real GPU screenshots with `./scripts/capture.sh --out build/captures`
and inspect every PNG directly via `read_file` across all distinctive screens
and locales (plus `vnkit ui sheet` when reviewing localized UI images). When
doing a deeper aesthetic pass, pair this loop with perception/critique skills
such as `screenshot-surgery` or `visual-audit`.

Evaluate each capture against six quick checks:

1. **Identity**: Does this screen unmistakably feel like the original game, or
   like a generic Godot demo?
2. **Framing & breathing room**: Are sprites, title logo, textbox, and controls
   balanced at the original aspect ratio without crowding?
3. **Alignment & zero clipping**: Clean pixel alignment on frames and icons;
   zero truncated text, overflowing buttons, or ruby/nameplate overlaps.
4. **Typography & contrast**: Comfortable font scale, line height, and crisp
   legibility against real scenes (light and dark).
5. **States & transitions**: Distinct hover/pressed/disabled feedback, clean
   focus cues, and smooth fades rather than abrupt snaps.
6. **Cross-locale parity**: Every target locale (`ja`, `ko`, `en`, …) fits
   cleanly with harmonious fonts and localized UI textures.

If a capture looks off, adjust the scene, coordinates, styling, or assets and
re-capture until every screen passes the eye test.
