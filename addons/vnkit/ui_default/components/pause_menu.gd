class_name VNPauseMenu
extends Control
## In-game pause menu overlay. Emits intent signals; the ADV screen decides which
## overlay or action to run (so the menu stays reusable in custom screens).

## Emitted when the player wants to resume the game.
signal resume_requested
## Emitted when the player wants to save.
signal save_requested
## Emitted when the player wants to load.
signal load_requested
## Emitted when the player wants to open the backlog.
signal backlog_requested
## Emitted when the player wants to open settings.
signal settings_requested
## Emitted when the player wants to return to the title screen.
signal title_requested
## Emitted when the player wants to quit the application.
signal quit_requested

var _ctx: VNContext = null
var _title: Label = null
var _info: Label = null
var _buttons: Dictionary = {}     # key -> Button
var _built: bool = false


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Builds the menu and subscribes to locale changes.
func setup(ctx: VNContext) -> void:
	_ctx = ctx
	if not _built:
		_build_ui()
	ctx.bus.locale_changed.connect(_on_locale_changed)
	_refresh_texts()


## Shows the menu, refreshing the session summary.
func open() -> void:
	_refresh_texts()
	_refresh_info()
	visible = true
	modulate.a = 0.0
	if is_inside_tree():
		create_tween().tween_property(self, "modulate:a", 1.0, 0.12)
	else:
		modulate.a = 1.0
	_buttons["resume"].grab_focus.call_deferred()


## Hides the menu.
func close() -> void:
	visible = false


func _refresh_texts() -> void:
	_title.text = VNUiText.text(_ctx, "pause", "Pause")
	_buttons["resume"].text = VNUiText.text(_ctx, "resume", "Resume")
	_buttons["save"].text = VNUiText.text(_ctx, "save", "Save")
	_buttons["load"].text = VNUiText.text(_ctx, "load", "Load")
	_buttons["backlog"].text = VNUiText.text(_ctx, "backlog", "Backlog")
	_buttons["settings"].text = VNUiText.text(_ctx, "settings", "Settings")
	_buttons["title"].text = VNUiText.text(_ctx, "return_to_title", "Return to Title")
	_buttons["quit"].text = VNUiText.text(_ctx, "quit", "Quit")


func _refresh_info() -> void:
	if _ctx == null:
		return
	var parts: Array[String] = []
	var chapter: String = _ctx.state.chapter
	if chapter != "":
		parts.append(VNText.plain_text(VNText.resolve(_ctx.loc.text(chapter), _ctx.variables())))
	var seconds: int = int(_ctx.state.playtime)
	var hours: int = seconds / 3600
	var minutes: int = (seconds % 3600) / 60
	var secs: int = seconds % 60
	parts.append("%s %02d:%02d:%02d" % [VNUiText.text(_ctx, "playtime", "Play time"), hours, minutes, secs])
	_info.text = "  ·  ".join(parts)


func _on_locale_changed(_locale: String) -> void:
	_refresh_texts()
	if visible:
		_refresh_info()


func _emit_and(key: String) -> void:
	match key:
		"resume":
			resume_requested.emit()
		"save":
			save_requested.emit()
		"load":
			load_requested.emit()
		"backlog":
			backlog_requested.emit()
		"settings":
			settings_requested.emit()
		"title":
			title_requested.emit()
		"quit":
			quit_requested.emit()


func _build_ui() -> void:
	_built = true
	var dim := ColorRect.new()
	dim.color = VNTheme.OVERLAY_DIM
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(460, 0)
	center.add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	panel.add_child(column)

	_title = Label.new()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 34)
	_title.add_theme_color_override("font_color", VNTheme.GOLD_SOFT)
	column.add_child(_title)

	_info = Label.new()
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.add_theme_font_size_override("font_size", 17)
	_info.add_theme_color_override("font_color", VNTheme.TEXT_MUTED)
	column.add_child(_info)

	var sep := HSeparator.new()
	sep.modulate.a = 0.35
	column.add_child(sep)

	# Primary actions first, destructive actions last.
	for key in ["resume", "save", "load", "backlog", "settings", "title", "quit"]:
		var button := Button.new()
		button.custom_minimum_size = Vector2(0, 54)
		button.add_theme_font_size_override("font_size", 22)
		button.pressed.connect(_emit_and.bind(key))
		if key == "resume":
			VNTheme.make_primary(button)
		column.add_child(button)
		_buttons[key] = button
