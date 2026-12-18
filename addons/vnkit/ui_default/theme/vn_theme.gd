class_name VNTheme
extends RefCounted
## Visual identity of the bundled default UI: palette, locale-aware system fonts
## and a Godot [Theme] built in code.
##
## The default UI uses [SystemFont] chains so no font files need to be bundled:
## each locale lists the preferred families for macOS, Windows and Linux, followed
## by a broad fallback chain and Godot's automatic system fallback. Titles that
## need exact typography can bundle their own licensed fonts and replace
## [method build] usage by setting a custom theme on their overridden screens.

# --- Palette -----------------------------------------------------------------
const BG_DEEP: Color = Color("#0b0e22")
const BG_NIGHT: Color = Color("#141a3a")
const BG_PLUM: Color = Color("#2a1a45")
const PANEL_BG: Color = Color(0.055, 0.065, 0.16, 0.90)
const PANEL_SOLID: Color = Color("#12152e")
const PANEL_BORDER: Color = Color(1.0, 0.824, 0.49, 0.28)
const CARD_BG: Color = Color(0.10, 0.115, 0.25, 0.86)
const CARD_BORDER: Color = Color(0.61, 0.55, 1.0, 0.26)
const GOLD: Color = Color("#ffd27d")
const GOLD_SOFT: Color = Color("#ffe6a6")
const PINK: Color = Color("#ff9ec4")
const VIOLET: Color = Color("#9d8cff")
const TEXT: Color = Color("#f5f2ff")
const TEXT_MUTED: Color = Color("#a6a0c8")
const TEXT_DIM: Color = Color("#6f6a92")
const DANGER: Color = Color("#ff6b81")
const OVERLAY_DIM: Color = Color(0.02, 0.025, 0.08, 0.72)

const SANS_PRIMARY: Dictionary = {
	"ja": ["Hiragino Sans", "Hiragino Kaku Gothic ProN", "Yu Gothic UI", "Meiryo UI", "Noto Sans CJK JP", "Noto Sans JP"],
	"ko": ["Apple SD Gothic Neo", "Malgun Gothic", "Noto Sans CJK KR", "Noto Sans KR", "Hiragino Sans", "Yu Gothic UI"],
	"en": ["Segoe UI", "Helvetica Neue", "Noto Sans", "Arial"],
	"zh": ["PingFang SC", "Microsoft YaHei UI", "Noto Sans CJK SC", "Noto Sans SC"],
}
const SANS_FALLBACK: Array = [
	"Apple SD Gothic Neo", "Malgun Gothic", "Noto Sans CJK KR", "Noto Sans KR",
	"Hiragino Sans", "Hiragino Kaku Gothic ProN", "Yu Gothic UI", "Meiryo UI",
	"Noto Sans CJK JP", "Noto Sans JP", "PingFang SC", "Microsoft YaHei UI",
	"Noto Sans CJK SC", "Segoe UI", "Helvetica Neue", "Arial", "sans-serif",
]
const SERIF_PRIMARY: Dictionary = {
	"ja": ["Hiragino Mincho ProN", "Yu Mincho", "Noto Serif CJK JP", "Noto Serif JP"],
	"ko": ["AppleMyungjo", "Batang", "Noto Serif CJK KR", "Noto Serif KR"],
	"en": ["Georgia", "Times New Roman", "Noto Serif"],
	"zh": ["Songti SC", "SimSun", "Noto Serif CJK SC", "Noto Serif SC"],
}
const MONO_NAMES: Array = ["SF Mono", "Menlo", "Consolas", "DejaVu Sans Mono", "Noto Sans Mono", "monospace"]


## Returns the sans-serif system font for [param locale] at [param weight].
static func sans(locale: String = "ja", weight: int = 400) -> SystemFont:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(_chain(SANS_PRIMARY, locale, SANS_FALLBACK))
	font.font_weight = weight
	font.allow_system_fallback = true
	return font


## Returns the serif system font for [param locale] (used for titles and logos).
static func serif(locale: String = "ja", weight: int = 500) -> SystemFont:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(_chain(SERIF_PRIMARY, locale, SANS_FALLBACK))
	font.font_weight = weight
	font.allow_system_fallback = true
	return font


## Returns a monospace system font (debug overlay, metadata).
static func mono(weight: int = 400) -> SystemFont:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(MONO_NAMES)
	font.font_weight = weight
	font.allow_system_fallback = true
	return font


## Builds the default [Theme] for [param locale].
static func build(locale: String = "ja") -> Theme:
	var theme := Theme.new()
	theme.default_font = sans(locale)
	theme.default_font_size = 22

	# Labels.
	theme.set_color("font_color", "Label", TEXT)
	theme.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.35))
	theme.set_constant("shadow_offset_x", "Label", 0)
	theme.set_constant("shadow_offset_y", "Label", 2)

	# Buttons.
	theme.set_stylebox("normal", "Button", flat(Color(0.11, 0.125, 0.27, 0.88), Color(1.0, 0.824, 0.49, 0.22), 12, 1, Vector4(22, 12, 22, 12)))
	theme.set_stylebox("hover", "Button", flat(Color(0.18, 0.16, 0.36, 0.95), Color(1.0, 0.824, 0.49, 0.75), 12, 1, Vector4(22, 12, 22, 12)))
	theme.set_stylebox("pressed", "Button", flat(Color(0.09, 0.10, 0.22, 0.98), GOLD, 12, 1, Vector4(22, 12, 22, 12)))
	theme.set_stylebox("focus", "Button", flat(Color(0, 0, 0, 0), Color(1.0, 0.824, 0.49, 0.85), 12, 2))
	theme.set_stylebox("disabled", "Button", flat(Color(0.08, 0.09, 0.18, 0.55), Color(0.6, 0.58, 0.75, 0.15), 12, 1, Vector4(22, 12, 22, 12)))
	theme.set_color("font_color", "Button", TEXT)
	theme.set_color("font_hover_color", "Button", GOLD_SOFT)
	theme.set_color("font_focus_color", "Button", GOLD_SOFT)
	theme.set_color("font_pressed_color", "Button", GOLD)
	theme.set_color("font_hover_pressed_color", "Button", GOLD)
	theme.set_color("font_disabled_color", "Button", TEXT_DIM)
	theme.set_font_size("font_size", "Button", 22)

	# Panels and cards.
	theme.set_stylebox("panel", "PanelContainer", panel_style())
	theme.set_stylebox("panel", "Panel", panel_style())

	# Check boxes.
	theme.set_color("font_color", "CheckBox", TEXT)
	theme.set_color("font_hover_color", "CheckBox", GOLD_SOFT)
	theme.set_color("font_pressed_color", "CheckBox", TEXT)
	theme.set_color("font_focus_color", "CheckBox", GOLD_SOFT)
	theme.set_color("font_hover_pressed_color", "CheckBox", GOLD_SOFT)
	theme.set_font_size("font_size", "CheckBox", 20)

	# Sliders.
	var track := flat(Color(0.2, 0.2, 0.42, 0.9), Color.TRANSPARENT, 4, 0, Vector4(0, 0, 0, 0))
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	theme.set_stylebox("slider", "HSlider", track)
	var filled := flat(GOLD, Color.TRANSPARENT, 4, 0, Vector4(0, 0, 0, 0))
	filled.content_margin_top = 4
	filled.content_margin_bottom = 4
	theme.set_stylebox("grabber_area", "HSlider", filled)
	theme.set_stylebox("grabber_area_highlight", "HSlider", filled)

	# Option buttons and popups.
	theme.set_stylebox("normal", "OptionButton", flat(Color(0.11, 0.125, 0.27, 0.88), Color(1.0, 0.824, 0.49, 0.22), 10, 1, Vector4(16, 8, 16, 8)))
	theme.set_stylebox("hover", "OptionButton", flat(Color(0.18, 0.16, 0.36, 0.95), Color(1.0, 0.824, 0.49, 0.75), 10, 1, Vector4(16, 8, 16, 8)))
	theme.set_stylebox("pressed", "OptionButton", flat(Color(0.09, 0.10, 0.22, 0.98), GOLD, 10, 1, Vector4(16, 8, 16, 8)))
	theme.set_stylebox("focus", "OptionButton", flat(Color(0, 0, 0, 0), Color(1.0, 0.824, 0.49, 0.85), 10, 2))
	theme.set_color("font_color", "OptionButton", TEXT)
	theme.set_color("font_hover_color", "OptionButton", GOLD_SOFT)
	theme.set_color("font_pressed_color", "OptionButton", GOLD)
	theme.set_color("font_focus_color", "OptionButton", GOLD_SOFT)
	theme.set_font_size("font_size", "OptionButton", 20)
	theme.set_stylebox("panel", "PopupMenu", flat(PANEL_SOLID, PANEL_BORDER, 12, 1, Vector4(10, 10, 10, 10)))
	theme.set_color("font_color", "PopupMenu", TEXT)
	theme.set_color("font_hover_color", "PopupMenu", GOLD_SOFT)
	theme.set_font_size("font_size", "PopupMenu", 20)

	# Text edits.
	theme.set_stylebox("normal", "LineEdit", flat(Color(0.07, 0.08, 0.19, 0.9), Color(1.0, 0.824, 0.49, 0.25), 10, 1, Vector4(14, 8, 14, 8)))
	theme.set_stylebox("focus", "LineEdit", flat(Color(0.07, 0.08, 0.19, 0.95), GOLD, 10, 1, Vector4(14, 8, 14, 8)))
	theme.set_color("font_color", "LineEdit", TEXT)

	# Scroll bars.
	theme.set_stylebox("scroll", "VScrollBar", flat(Color(0.1, 0.1, 0.24, 0.5), Color.TRANSPARENT, 5, 0))
	theme.set_stylebox("grabber", "VScrollBar", flat(Color(0.6, 0.55, 1.0, 0.45), Color.TRANSPARENT, 5, 0))
	theme.set_stylebox("grabber_highlight", "VScrollBar", flat(Color(1.0, 0.824, 0.49, 0.6), Color.TRANSPARENT, 5, 0))
	theme.set_stylebox("grabber_pressed", "VScrollBar", flat(GOLD, Color.TRANSPARENT, 5, 0))
	return theme


## Creates a flat stylebox with the given colour, border, radius and content margins
## (`margins = Vector4(left, top, right, bottom)`).
static func flat(bg: Color, border: Color = Color.TRANSPARENT, radius: int = 12, border_width: int = 1, margins: Vector4 = Vector4(0, 0, 0, 0)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = margins.x
	sb.content_margin_top = margins.y
	sb.content_margin_right = margins.z
	sb.content_margin_bottom = margins.w
	sb.anti_aliasing = true
	return sb


## Standard translucent panel style used by overlays and cards.
static func panel_style() -> StyleBoxFlat:
	return flat(PANEL_BG, PANEL_BORDER, 18, 1, Vector4(28, 22, 28, 22))


## Style for inner cards / list rows.
static func card_style() -> StyleBoxFlat:
	return flat(CARD_BG, CARD_BORDER, 14, 1, Vector4(16, 12, 16, 12))


## Makes [param button] the visually dominant action (gold fill, dark text).
static func make_primary(button: Button) -> void:
	var normal := flat(GOLD, GOLD_SOFT, 12, 1, Vector4(22, 12, 22, 12))
	var hover := flat(GOLD_SOFT, Color.WHITE, 12, 1, Vector4(22, 12, 22, 12))
	var pressed := flat(Color("#e9b85f"), GOLD_SOFT, 12, 1, Vector4(22, 12, 22, 12))
	var disabled := flat(Color(0.35, 0.33, 0.45, 0.6), Color.TRANSPARENT, 12, 1, Vector4(22, 12, 22, 12))
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("disabled", disabled)
	button.add_theme_stylebox_override("focus", flat(Color(0, 0, 0, 0), Color.WHITE, 12, 2))
	button.add_theme_color_override("font_color", Color("#1a1630"))
	button.add_theme_color_override("font_hover_color", Color("#1a1630"))
	button.add_theme_color_override("font_pressed_color", Color("#1a1630"))
	button.add_theme_color_override("font_focus_color", Color("#1a1630"))
	button.add_theme_color_override("font_hover_pressed_color", Color("#1a1630"))
	button.add_theme_color_override("font_disabled_color", Color(0.2, 0.2, 0.3, 0.7))


## Styles [param button] as a compact translucent chip (quick bar, close buttons).
static func make_chip(button: Button, font_size: int = 17) -> void:
	var base := flat(Color(0.07, 0.08, 0.19, 0.72), Color(1.0, 0.824, 0.49, 0.2), 10, 1, Vector4(14, 7, 14, 7))
	var hover := flat(Color(0.18, 0.16, 0.36, 0.92), Color(1.0, 0.824, 0.49, 0.75), 10, 1, Vector4(14, 7, 14, 7))
	button.add_theme_stylebox_override("normal", base)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", flat(Color(0.09, 0.10, 0.22, 0.95), GOLD, 10, 1, Vector4(14, 7, 14, 7)))
	button.add_theme_stylebox_override("focus", flat(Color(0, 0, 0, 0), GOLD, 10, 2))
	button.add_theme_font_size_override("font_size", font_size)


static func _chain(primary: Dictionary, locale: String, fallback: Array) -> Array:
	var out: Array = []
	var key: String = locale if primary.has(locale) else "ja"
	for name in primary.get(key, []):
		if not name in out:
			out.append(name)
	for name in fallback:
		if not name in out:
			out.append(name)
	return out
