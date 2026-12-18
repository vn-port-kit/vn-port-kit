class_name VNBacklogView
extends Control
## Full-screen backlog overlay listing recent dialogue lines.
##
## Self-subscribing overlay component: call [method setup], then [method open] /
## [method close]. Lines are stored in [VNGameState.backlog] as text ids plus
## optional voice id and flag-variable snapshots, so the backlog follows
## language switches without retroactively mutating past flag values, renders
## ruby/formatting through [VNTextLabel] and lets players replay voice lines.

## Emitted when the player closes the backlog.
signal closed
## Emitted when the player clicks a line's voice replay button.
signal voice_replay_requested(voice_id: String)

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
		var speaker_id: String = str(entry.get("speaker", ""))
		var text_id: String = str(entry.get("text", ""))
		var voice_id: String = str(entry.get("voice", ""))
		var vars_snapshot: Dictionary = entry.get("vars", {}) if entry.get("vars") is Dictionary else {}
		_add_entry(speaker_id, text_id, voice_id, vars_snapshot)


func _add_entry(speaker_id: String, text_id: String, voice_id: String = "", vars_snapshot: Dictionary = {}) -> void:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var speaker_name: String = _ctx.loc.speaker_name(speaker_id) if speaker_id != "" else ""
	if speaker_name != "" or voice_id != "":
		var header := HBoxContainer.new()
		header.add_theme_constant_override("separation", 10)
		if speaker_name != "":
			var who := Label.new()
			who.name = "Speaker"
			who.text = speaker_name
			who.add_theme_font_size_override("font_size", 19)
			who.add_theme_color_override("font_color", _ctx.loc.speaker_color(speaker_id).lightened(0.2))
			header.add_child(who)
		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header.add_child(spacer)
		if voice_id != "":
			var replay := Button.new()
			replay.name = "VoiceButton"
			replay.text = "▶ " + VNUiText.text(_ctx, "replay_voice", "Voice")
			replay.focus_mode = Control.FOCUS_ALL
			replay.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			VNTheme.make_chip(replay, 14)
			replay.pressed.connect(_replay_voice.bind(voice_id))
			header.add_child(replay)
		row.add_child(header)

	var resolved: String = VNText.resolve(_ctx.loc.text(text_id), _ctx.variables(vars_snapshot))
	var body := VNTextLabel.new()
	body.name = "Body"
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_font_size_override("normal_font_size", 22)
	body.add_theme_color_override("default_color", VNTheme.TEXT if speaker_name != "" else Color(0.86, 0.84, 0.96))
	body.set_bbcode(VNText.to_bbcode(resolved))
	body.refresh_spacing()
	body.set_visible_chars(-1)
	var body_margin := MarginContainer.new()
	body_margin.name = "BodyMargin"
	body_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_margin.add_theme_constant_override("margin_top", body.ruby_pad() if "[ruby=" in resolved else 0)
	body_margin.add_child(body)
	row.add_child(body_margin)
	_list.add_child(row)
	var sep := HSeparator.new()
	sep.modulate.a = 0.25
	_list.add_child(sep)


func _replay_voice(voice_id: String) -> void:
	if voice_id == "":
		return
	if _ctx != null and _ctx.audio != null:
		_ctx.audio.play_voice(voice_id)
	voice_replay_requested.emit(voice_id)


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
