extends VNTextboxView
## Reference `component:textbox` override registered in `VNConfig.ui_overrides`.
##
## Subclass [VNTextboxView] and override only the style hooks when the layout
## already matches the original game, or replace the entire component when the
## original textbox geometry differs.


func _create_panel_style() -> StyleBox:
	return VNTheme.flat(
		Color(0.08, 0.06, 0.14, 0.92),
		Color(0.95, 0.72, 0.80, 0.55),
		12,
		2,
		Vector4(32, 18, 32, 14)
	)


func _create_nameplate_style(accent: Color) -> StyleBox:
	return VNTheme.flat(
		Color(accent.r * 0.25, accent.g * 0.2, accent.b * 0.28, 0.96),
		accent,
		8,
		2,
		Vector4(16, 4, 16, 4)
	)
