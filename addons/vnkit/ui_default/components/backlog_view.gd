class_name VNBacklogView
extends Control
## Full-screen backlog overlay listing recent dialogue lines.
##
## Self-subscribing overlay component: call [method setup], then [method open] /
## [method close]. Lines are stored in [VNGameState.backlog] as text ids, so the
## backlog is localised on display and follows language switches.

## Emitted when the player closes the backlog.
signal closed

var _ctx: VNContext = null
var _title: Label = null
var _close_button: Button = null
var _scroll: ScrollContainer = null
var _list: VBoxContainer = null
var _empty: Label = null
var _built: bool = false


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Builds the UI and subscribes to locale changes.
func setup(ctx: VNContext) -> void:
	_ctx = ctx
	if not _built:
		_build_ui()
	ctx.bus.locale_changed.connect(_on_locale_changed)


## Shows the overlay with the current backlog.
func open() -> void:
	refresh()
	visible = true
	modulate.a = 0.0
	if is_inside_tree():
		create_tween().tween_property(self, "modulate:a", 1.0, 0.14)
	else:
		modulate.a = 1.0
	_scroll_to_bottom.call_deferred()


## Hides the overlay and emits [signal closed].
func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


## Rebuilds the line list from [member VNGameState.backlog].
func refresh() -> void:
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_title.text = VNUiText.text(_ctx, "backlog", "Backlog")
	_empty.text = VNUiText.text(_ctx, "backlog_empty", "No dialogue yet.")
	var entries: Array = _ctx.state.backlog
	_empty.visible = entries.is_empty()
	for entry in entries:
		_add_entry(str(entry.get("speaker", "")), str(entry.get("text", "")))


func _add_entry(speaker_id: String, text_id: String) -> void:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	var speaker_name: String = _ctx.loc.speaker_name(speaker_id) if speaker_id != "" else ""
	if speaker_name != "":
		var who := Label.new()
		who.text = speaker_name
		who.add_theme_font_size_override("font_size", 19)
		who.add_theme_color_override("font_color", _ctx.loc.speaker_color(speaker_id).lightened(0.2))
		row.add_child(who)
	var body := Label.new()
	body.text = VNText.plain_text(VNText.resolve(_ctx.loc.text(text_id), _ctx.variables()))
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_font_size_override("font_size", 22)
	body.add_theme_color_override("font_color", VNTheme.TEXT if speaker_name != "" else Color(0.86, 0.84, 0.96))
	row.add_child(body)
	_list.add_child(row)
	var sep := HSeparator.new()
	sep.modulate.a = 0.25
	_list.add_child(sep)


func _scroll_to_bottom() -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if is_instance_valid(_scroll):
		_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)


func _on_locale_changed(_locale: String) -> void:
	if visible:
		refresh()


func _build_ui() -> void:
	_built = true
	var dim := ColorRect.new()
	dim.color = VNTheme.OVERLAY_DIM
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -540.0
	panel.offset_right = 540.0
	panel.offset_top = -312.0
	panel.offset_bottom = 312.0
	add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	panel.add_child(column)

	var header := HBoxContainer.new()
	column.add_child(header)
	_title = Label.new()
	_title.text = "Backlog"
	_title.add_theme_font_size_override("font_size", 30)
	_title.add_theme_color_override("font_color", VNTheme.GOLD_SOFT)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	_close_button = Button.new()
	_close_button.text = "✕"
	VNTheme.make_chip(_close_button, 20)
	_close_button.pressed.connect(close)
	header.add_child(_close_button)

	var sep := HSeparator.new()
	sep.modulate.a = 0.4
	column.add_child(sep)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = false
	column.add_child(_scroll)

	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 10)
	_scroll.add_child(_list)

	_empty = Label.new()
	_empty.text = "No dialogue yet."
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.add_theme_color_override("font_color", VNTheme.TEXT_MUTED)
	column.add_child(_empty)
