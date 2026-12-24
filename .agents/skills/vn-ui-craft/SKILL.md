---
name: vn-ui-craft
description: >-
  Reconstruct pixel-faithful Godot 4 UI for visual novel and game ports:
  extract original UI coordinates/offsets, rebuild original bitmaps and
  state-strip buttons without redesigning them, and run mechanical layout
  audits, annotated bounding-box overlays, and zoomed crop verification. Use
  when implementing, localizing, or visually verifying screens, menus,
  textboxes, choices, or HUDs under `game/`. Skip archive extraction, data
  converters, and pure script-logic work.
---

# VN UI Fidelity & Verification

Reproduce the original game's UI **as it actually is** — pixel placement,
assets, frames, button strips, and typography. Porting is **faithful
reconstruction, not modern redesign**.

## 1. Core Stance: Strict Original Fidelity, Zero Redesign

- **Reproduce, do not redesign or "improve".** Keep the original's exact
  layout, proportions, density, borders, colors, and button order — even if a
  classic 2000s VN screen looks compact or dated by modern web/app standards.
  - **Forbidden**: adding unrequested decorative panels, rounded cards,
    drop-shadow boxes, extra breathing-room margins, reordered menu items,
    modern tab bars, or "cleaner" layouts that do not exist in the original.
  - **Forbidden**: applying generic modern UI design skills (`frontend-design`,
    `impeccable`, `ui-ux-pro-max`, `visual-audit`) to restyle or "polish"
    original game UI.
  - **Forbidden**: replacing existing original UI bitmaps with Godot
    `Panel`/`Button`/`StyleBoxFlat` widgets or `image-cli` redraws to avoid
    parsing original UI scripts/tables.
- **Port-added UI only when genuinely absent.** Only create custom UI elements
  for controls the original literally lacks (for example, a port-added language
  switcher). Keep them minimal, unobtrusive, visually consistent with the
  original palette/borders, and list every file in `game/assets/ui_custom/`
  with its justification in `game/PORT_NOTES.md`.

## 2. Extract the Layout Spec Before Writing Scenes

Never build Godot UI scenes from memory or eye-balled guesses. Before coding
scenes under `game/`, produce a machine-readable UI layout spec
(`game/data/ui_layout.json` or per-screen equivalent) directly from the
original's scripts, binary layout tables, and image headers:

- **Canvas & coordinates**: exact design resolution (`640×480`, `800×600`,
  `1280×720`, etc.) and exact `(x, y, w, h)` for every screen element (Title,
  Stage/Textbox, Nameplate, Choices, Save/Load, Config, Backlog, Gallery).
- **Image-embedded offsets & origins**: preserve per-image `offset_x`/`offset_y`
  (common in TLG/SPR/diff sprites and cropped UI overlays) and note each
  engine's anchor/origin rule (`top-left`, `center`, `bottom-center`) before
  converting to Godot top-left coordinates.
- **Background-baked UI seams**: many VNs draw button frames onto the screen
  background and overlay hover/pressed bitmaps at exact pixel coordinates where
  even a 1–2 px offset creates visible double-edges. Mark these explicitly and
  lock them to exact extracted coordinates.
- **Provenance on every coordinate**: tag every spec entry with
  `source: "extracted" | "measured_from_ref" | "approximated"`. Never hide
  guessed magic numbers inside GDScript; if static extraction cannot settle a
  coordinate, capture an original reference screenshot under
  `build/ref_captures/<screen>.png` (strictly local) or inspect extracted
  assets directly with `read_file`.

## 3. Godot 4 Pixel-Accurate UI Patterns

- **Lock fixed-coordinate screens to top-left pixel placement**:
  - Do **not** wrap fixed-coordinate original UI bitmaps in `VBoxContainer`,
    `HBoxContainer`, `GridContainer`, or `MarginContainer` — containers silently
    override `position` and `size`.
  - Use plain `Control` parents anchored at `(0, 0, 0, 0)` and place buttons
    with `VNTextureButton.place_exact(Vector2(x, y))` or
    `VNTextureButton.apply_layout_rect(Rect2(x, y, w, h))`.
  - Keep `TextureRect` at `expand_mode = EXPAND_KEEP_SIZE` /
    `stretch_mode = STRETCH_KEEP` unless the original explicitly scales the
    bitmap.
- **Multi-state button strips & arbitrary atlas rects (`VNTextureButton`)**:
  - `apply_strip(tex, state_count = 3, horizontal = true)` /
    `bind_localized_strip(...)` for uniform 2/3/4-state strips. Check logs for
    non-divisible strip dimension warnings (`tex_w % count != 0`), which signal
    that the strip is actually non-uniform and needs `apply_regions(...)`.
  - `apply_regions(tex, {normal, hover, pressed, disabled, focused})` /
    `bind_localized_regions(...)` for non-uniform UI atlases.
  - `VNTextureButton.make_stylebox(tex, region, margins)` for `StyleBoxTexture`
    frames/panels, and `bind_tooltip(text_id, loc)` for auto-localized tooltips.
  - Set `texture_click_mask` when original buttons have irregular shapes.
- **ADV dialogue box (`VNTextLabel`) & live settings (`VNSettingsBinder`)**:
  - Use `VNTextLabel.start_typing(resolved, is_read)` / `finish_typing()` /
    `resume_pause()` / `apply_text_style(...)` for typewriter reveal, `[w]`/`[wc]`
    pauses, read/unread colors, outline, and drop shadow.
  - Give `VNTextLabel` containers top margin `label.ruby_pad()` and keep
    `clip_contents = false` so first-line furigana never clips.
  - Bind `VNProfile` settings via `VNSettingsBinder`, and use `VNViewportLayout`
    only when the original itself switches viewport layouts (e.g., `1280×720` ↔
    `1280×900`).
- **Localized UI Text & Missing Port-Only Icons (`image-cli`, NSFW-free)**:
  - Use `image-cli` **only** to replace baked text inside cropped regions of
    existing original UI atlases or to generate genuinely absent port-only
    controls. Never use `image-cli` to redraw or restyle original art.
  - Pipeline:
    1. `vnkit ui slice-regions` to isolate clean UI-only crops.
    2. Visually inspect every crop with `read_file` before calling `image-cli`
       to guarantee zero NSFW or sensitive artwork leaks.
    3. Generate/edit localized crops via `image-cli`.
    4. `vnkit ui reassemble` (with `preserve_alpha_mask: true` where needed) to
       restore exact original atlas dimensions and alpha.
    5. Verify with `vnkit ui check` and `vnkit ui sheet --include-diff`.
  - Keep originals in `game/assets/ui/`, localized overrides in
    `game/assets/ui/<locale>/`, and justified port-only assets in
    `game/assets/ui_custom/`.
- **Typography & cross-locale fit**:
  - Use `VNFonts.bundled_with_fallback(path, locale, style, weight)` and
    `game/assets/fonts/fonts.json` so `vnkit check-fonts` stays accurate.
  - Match the original font weight, size, line spacing, and textbox bounds;
    adjust only font size or wrapping when translated text would otherwise
    overflow or clip its original frame.

## 4. Mechanical Alignment & Zoomed-Crop Verification Loop

Full-screen screenshots viewed alone suffer from downsampling and confirmation
bias — vision models routinely miss 5–30 px shifts, double-edge button seams,
and hitbox drift. **Never declare UI verified from full-screen captures alone.**

Run this 4-step mechanical + visual loop on every screen and locale:

1. **Runtime geometry assertions (`port_smoke`)**:
   - Call `await runner.capture("<screen>")`, which automatically writes both
     `<screen>.png` and `<screen>.layout.json` (actual `global_rect`,
     `texture_size`, `region_rect`, `scale`, `anchors`, `z_index`).
   - Add `runner.assert_rect(node, expected_rect, 1.0)` for key controls,
     `runner.assert_in_viewport(root)` for bounds, and
     `runner.assert_no_overlap(buttons)` for sibling hit areas.
2. **Automated layout audit (`vnkit layout audit`)**:
   ```bash
   uv run --project tools vnkit layout audit build/captures/title.layout.json \
     --spec game/data/ui_layout.json --screen title --tolerance 2 --json
   ```
   Fix every reported pixel delta (`dx`, `dy`, `dw`, `dh`), aspect-ratio
   distortion, out-of-bounds clip, or interactive-button overlap.
3. **Annotated bounding-box overlay + 2× zoomed widget crops**:
   ```bash
   uv run --project tools vnkit layout annotate build/captures/title.png \
     build/captures/title.layout.json --spec game/data/ui_layout.json \
     --screen title --out build/captures/title.annotated.png
   uv run --project tools vnkit layout crops build/captures/title.png \
     build/captures/title.layout.json --out-dir build/captures/crops_title --scale 2
   ```
   Inspect **both** the annotated overlay (green = on-spec, red = error,
   cyan = expected spec box) and the 2× zoomed crops via `read_file` to verify
   seams, hover/pressed alignment, text clipping, and ruby rendering.
4. **Reference comparison (whenever original screenshots exist)**:
   ```bash
   uv run --project tools vnkit compare-images build/ref_captures/title.png \
     build/captures/title.png --diff-out build/captures/title.diff.png \
     --overlay-out build/captures/title.overlay.png --json
   ```
   Inspect `title.overlay.png` (cyan = original, red = port; any shift shows up
   immediately as colored double edges) and re-run after every fix until
   mechanical checks pass and zoomed crops align cleanly.
