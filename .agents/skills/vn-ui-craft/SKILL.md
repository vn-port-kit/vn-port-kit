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

- **Multi-state button strips & arbitrary atlas rects (`VNTextureButton`)**: Use
  `VNTextureButton` (`addons/vnkit/vn_texture_button.gd`) to avoid `AtlasTexture`
  boilerplate:
  - `apply_strip(tex, state_count = 3, horizontal = true)` / `bind_localized_strip(...)`
    for uniform 2/3/4-state strips.
  - `apply_regions(tex, {normal, hover, pressed, disabled, focused})` /
    `bind_localized_regions(...)` for non-uniform UI atlases (choice chips,
    config tabs, irregular button sheets).
  - `VNTextureButton.make_stylebox(tex, region, margins)` for `StyleBoxTexture`
    frames/panels, and `bind_tooltip(text_id, loc)` for auto-localized tooltips.
  - Set `texture_click_mask` when original buttons have irregular shapes.
- **ADV dialogue box (`VNTextLabel`) & live settings (`VNSettingsBinder`)**:
  - Use `VNTextLabel.start_typing(resolved, is_read)` / `finish_typing()` /
    `resume_pause()` / `apply_text_style(...)` for typewriter reveal, `[w]`/`[wc]`
    pauses, read/unread colors, outline, and drop shadow without wrapping a raw
    `RichTextLabel`.
  - Bind `VNProfile` settings to `VNAudio`, `VNTextLabel`, and custom UI controls
    via `VNSettingsBinder` so config sliders/toggles apply immediately.
  - For dynamic viewport switching (e.g. in-window `1280×720` ↔ out-of-window
    dialogue `1280×900`), use `VNViewportLayout` so overlays/dialogs stay framed.
- **AI UI Asset Generation & Localization (`image-cli` always, NSFW-free)**:
  - **Always use `image-cli`** whenever creating missing UI icons, port-added
    buttons/plates, or replacing baked text in original UI atlases. Use
    PIL/code strictly for mechanical pre/post-processing (cropping, resizing,
    alpha-mask restoration, atlas reassembly).
  - Use the deterministic crop/reassemble pipeline around `image-cli`:
    1. `vnkit ui slice-regions` to isolate clean UI-only label/button crops
       from the original atlas.
    2. Visually inspect every crop with `read_file` before calling `image-cli`
       to guarantee zero NSFW or sensitive artwork leaks into provider requests.
    3. Generate/edit localized crops or icons via `image-cli` (keep prompts and
       inputs reproducible).
    4. `vnkit ui reassemble` (with `preserve_alpha_mask: true` where needed) to
       paste crops back at exact original atlas dimensions.
    5. Verify with `vnkit ui check` and `vnkit ui sheet --include-diff`.
  - Keep converter-extracted originals under `game/assets/ui/`, localized
    overrides under `game/assets/ui/<locale>/`, and custom AI-generated UI
    assets under `game/assets/ui_custom/` so re-running the converter never
    overwrites custom artwork.
- **Typography & layout resilience**:
  - Use `VNFonts.bundled_with_fallback(path, locale, style, weight)` when
    bundling a stylized UI font (e.g. Hangul display font) so CJK/Latin glyphs
    fall back cleanly, and declare UI-only/locale-scoped rules in
    `game/assets/fonts/fonts.json` so `vnkit check-fonts` stays accurate.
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
