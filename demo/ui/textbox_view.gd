extends VNTextboxView
## Demo textbox — a per-title override of `component:textbox` (see demo/title.tres).
##
## Shows component-level customisation: the bundled [VNTextboxView] handles the
## typewriter, ruby, voice and input logic; this subclass only overrides the style
## hooks to give the message window a pink "starlight glass" look and a star-shaped
## continue indicator.

const PINK_GLASS_BG: Color = Color(0.075, 0.05, 0.155, 0.86)
const PINK_GLASS_BORDER: Color = Color(1.0, 0.62, 0.77, 0.55)


func setup(ctx: VNContext) -> void:
	super.setup(ctx)
	# Replace the default triangle indicator with a pink star.
	_indicator.text = "✦"
	_indicator.add_theme_font_size_override("font_size", 21)
	_indicator.add_theme_color_override("font_color", VNTheme.PINK)


func _create_panel_style() -> StyleBox:
	var sb: StyleBoxFlat = VNTheme.flat(PINK_GLASS_BG, PINK_GLASS_BORDER, 26, 2, Vector4(38, 20, 38, 16))
	sb.shadow_color = Color(0.03, 0.02, 0.1, 0.55)
	sb.shadow_size = 14
	sb.shadow_offset = Vector2(0, 6)
	return sb


func _create_nameplate_style(accent: Color) -> StyleBox:
	return VNTheme.flat(
		Color(accent.r * 0.34, accent.g * 0.30, accent.b * 0.44, 0.96),
		Color(accent.lerp(Color.WHITE, 0.35), 0.85),
		14, 1, Vector4(20, 5, 20, 5)
	)
