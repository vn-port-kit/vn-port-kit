extends Control
## Minimal runnable starter scene. Replace `game/` with your ported title.
##
## Demonstrates the opt-in primitives in `addons/vnkit/` (`VNLocalization`,
## `VNText`, `VNTextLabel` with ruby, `VNFonts`, `VNProfile`, `VNSaveStore`)
## and the `port_smoke(runner)` hook used by `scripts/verify.sh` and `scripts/capture.sh`.

var loc := VNLocalization.new()
var profile := VNProfile.new()
var saves := VNSaveStore.new()

var _title_label: Label
var _body_label: VNTextLabel


func _ready() -> void:
	loc.setup("res://game/data/text", PackedStringArray(["ja"]), "ja")
	profile.setup(PortKit.user_dir, {"locale": "ja"})
	saves.setup(PortKit.user_dir, 12, "0.1.0")
	_build_starter_ui()
	_render_starter()


func _build_starter_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#111524")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(760, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#1b2138")
	style.border_color = Color("#6f7ca8")
	style.set_border_width_all(1)
	style.set_corner_radius_all(12)
	style.set_content_margin_all(28)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	panel.add_child(col)

	_title_label = Label.new()
	_title_label.add_theme_font_override("font", VNFonts.serif("ja", 600))
	_title_label.add_theme_font_size_override("font_size", 36)
	_title_label.add_theme_color_override("font_color", Color("#f3d796"))
	col.add_child(_title_label)

	_body_label = VNTextLabel.new()
	_body_label.add_theme_font_override("normal_font", VNFonts.sans("ja", 400))
	_body_label.add_theme_font_override("bold_font", VNFonts.sans("ja", 700))
	_body_label.add_theme_font_size_override("normal_font_size", 24)
	_body_label.add_theme_font_size_override("bold_font_size", 24)
	_body_label.add_theme_color_override("default_color", Color("#edf0fb"))
	_body_label.refresh_spacing()
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_top", _body_label.ruby_pad())
	margin.add_child(_body_label)
	col.add_child(margin)


func _render_starter() -> void:
	_title_label.text = loc.text("starter_title")
	var resolved: String = VNText.resolve(loc.text("starter_body"), loc.var_defaults())
	_body_label.set_bbcode(VNText.to_bbcode(resolved))
	_body_label.set_visible_chars(-1)


## Automated smoke & GPU capture entrypoint invoked by `PortKit` (`--smoke` / `scripts/capture.sh`).
func port_smoke(runner: PortSmokeRunner) -> void:
	if runner.wants_case("starter"):
		runner.assert_true(loc.missing_ids().is_empty(), "starter text IDs must resolve")
		var resolved: String = VNText.resolve(loc.text("starter_body"), loc.var_defaults())
		runner.assert_true(VNText.plain_text(resolved).length() > 0, "starter body must be non-empty")

		# Verify isolated save/load & profile persistence inside runner.user_dir.
		runner.assert_true(saves.save_slot(1, {"step": 1}, {"label": "starter"}), "save_slot must succeed")
		var loaded: Dictionary = saves.load_slot(1)
		runner.assert_eq(int(loaded.get("state", {}).get("step", 0)), 1, "save/load round-trip")
		profile.set_flag("starter_seen", true)
		runner.assert_true(bool(profile.get_flag("starter_seen", false)), "profile flag persists")

		await runner.capture("starter")
		runner.pass_case("starter")
