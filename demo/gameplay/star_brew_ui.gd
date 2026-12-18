extends Control
## Overlay UI for the `star_brew` Mode B plugin.
##
## Purely title-owned code: it is not part of the addon and shows how gameplay
## scenes can sit on top of the VN runtime while `plugin` instructions wait.
## Text ids come from the plugin args and are localised through [VNContext.loc].
## No `class_name` on purpose (see `star_brew.gd`); the overlay identifies itself
## with the `vnkit_plugin_ui` metadata for tools and tests.

## Emitted with the index of the picked ingredient.
signal picked(index: int)

var _ctx: VNContext = null
var _title_id: String = ""
var _prompt_id: String = ""
var _option_ids: PackedStringArray = PackedStringArray()
var _title_label: Label = null
var _prompt_label: Label = null
var _panel: PanelContainer = null
var _buttons_box: HBoxContainer = null


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Draw above the ADV screen (whose textbox/characters use z-indexes up to 30).
	z_index = 100
	set_meta("vnkit_plugin_ui", "star_brew")


## Builds the overlay from plugin args and subscribes to locale changes.
func setup(ctx: VNContext, args: Dictionary, options: PackedStringArray, _scores: PackedStringArray) -> void:
	_ctx = ctx
	_title_id = str(args.get("title", ""))
	_prompt_id = str(args.get("prompt", ""))
	_option_ids = options
	_build_ui()
	ctx.bus.locale_changed.connect(_on_locale_changed)
	_refresh_texts()
	# Pop-in animation.
	modulate.a = 0.0
	_panel.scale = Vector2(0.94, 0.94)
	if is_inside_tree():
		var tw: Tween = create_tween().set_parallel(true)
		tw.tween_property(self, "modulate:a", 1.0, 0.18)
		tw.tween_property(_panel, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		modulate.a = 1.0
		_panel.scale = Vector2.ONE


func _on_locale_changed(_locale: String) -> void:
	_refresh_texts()


func _refresh_texts() -> void:
	_title_label.text = VNText.plain_text(VNText.resolve(_ctx.loc.text(_title_id), _ctx.variables()))
	_prompt_label.text = VNText.plain_text(VNText.resolve(_ctx.loc.text(_prompt_id), _ctx.variables()))
	for i in range(_buttons_box.get_child_count()):
		var button: Button = _buttons_box.get_child(i) as Button
		if button == null or i >= _option_ids.size():
			continue
		var name: String = VNText.plain_text(VNText.resolve(_ctx.loc.text(_option_ids[i]), _ctx.variables()))
		button.text = "✦\n%s" % name


func _build_ui() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.025, 0.08, 0.74)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(820, 0)
	_panel.add_theme_stylebox_override("panel", VNTheme.flat(Color(0.06, 0.055, 0.16, 0.96), Color(1.0, 0.62, 0.77, 0.55), 26, 2, Vector4(38, 30, 38, 32)))
	_panel.pivot_offset = Vector2(410, 130)
	center.add_child(_panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	_panel.add_child(column)

	_title_label = Label.new()
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.add_theme_font_override("font", VNTheme.serif(_ctx.loc.get_locale(), 600))
	_title_label.add_theme_font_size_override("font_size", 40)
	_title_label.add_theme_color_override("font_color", VNTheme.GOLD_SOFT)
	column.add_child(_title_label)

	_prompt_label = Label.new()
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_prompt_label.add_theme_font_size_override("font_size", 22)
	_prompt_label.add_theme_color_override("font_color", VNTheme.TEXT_MUTED)
	column.add_child(_prompt_label)

	_buttons_box = HBoxContainer.new()
	_buttons_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_buttons_box.add_theme_constant_override("separation", 16)
	column.add_child(_buttons_box)

	for i in range(_option_ids.size()):
		var button := Button.new()
		button.custom_minimum_size = Vector2(232, 138)
		button.add_theme_font_size_override("font_size", 23)
		button.pressed.connect(_on_option_pressed.bind(i))
		_buttons_box.add_child(button)


func _on_option_pressed(index: int) -> void:
	for child in _buttons_box.get_children():
		if child is Button:
			(child as Button).disabled = true
	picked.emit(index)
