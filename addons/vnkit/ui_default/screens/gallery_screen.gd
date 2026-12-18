class_name VNGalleryScreenDefault
extends VNGalleryScreen
## Bundled gallery screen: CG and music tabs listing manifest keys, showing only
## what the player unlocked in [VNProfile]. CG cards open a full-screen viewer;
## music rows play a preview through [VNAudioDirector].

var _built: bool = false
var _tab: String = "cg"
var _tab_cg: Button = null
var _tab_bgm: Button = null
var _title: Label = null
var _back_button: Button = null
var _content: VBoxContainer = null
var _empty_label: Label = null
var _viewer: Control = null
var _playing_id: String = ""


func _on_bound() -> void:
	theme = VNTheme.build(ctx.loc.get_locale())
	_build_ui()
	ctx.bus.locale_changed.connect(_on_locale_changed)
	_refresh_texts()
	_rebuild()
	_focus_default()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _viewer != null:
			_close_viewer()
		else:
			go_back()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and _viewer != null:
		_close_viewer()
		get_viewport().set_input_as_handled()
	elif (
		_viewer == null
		and (event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down")
		or event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right"))
		and is_inside_tree() and get_viewport().gui_get_focus_owner() == null
	):
		_focus_default()
		get_viewport().set_input_as_handled()


func _focus_default() -> void:
	if _viewer == null and is_inside_tree() and _back_button != null and _back_button.is_visible_in_tree():
		_back_button.grab_focus.call_deferred()


func _on_locale_changed(_locale: String) -> void:
	theme = VNTheme.build(ctx.loc.get_locale())
	_refresh_texts()
	_rebuild()


func _refresh_texts() -> void:
	_title.text = VNUiText.text(ctx, "gallery", "Gallery")
	_back_button.text = "← " + VNUiText.text(ctx, "back", "Back")
	_tab_cg.text = VNUiText.text(ctx, "gallery_cg", "CG")
	_tab_bgm.text = VNUiText.text(ctx, "gallery_music", "Music")


func _on_tab(tab: String) -> void:
	if _tab == tab:
		return
	_tab = tab
	_stop_preview()
	_rebuild()


func _rebuild() -> void:
	for child in _content.get_children():
		_content.remove_child(child)
		child.queue_free()
	_tab_cg.add_theme_color_override("font_color", VNTheme.GOLD if _tab == "cg" else VNTheme.TEXT_MUTED)
	_tab_bgm.add_theme_color_override("font_color", VNTheme.GOLD if _tab == "bgm" else VNTheme.TEXT_MUTED)
	if _tab == "cg":
		_build_cg_grid()
	else:
		_build_music_list()


func _build_cg_grid() -> void:
	var keys: PackedStringArray = cg_keys()
	_empty_label.text = VNUiText.text(ctx, "gallery_empty", "Nothing unlocked yet.")
	_empty_label.visible = keys.is_empty()
	if keys.is_empty():
		return
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 16)
	_content.add_child(grid)
	for key in keys:
		var id: String = key.substr("cg/".length())
		var unlocked: bool = is_cg_unlocked(id)
		var card := Button.new()
		card.custom_minimum_size = Vector2(250, 150)
		card.clip_contents = true
		card.disabled = not unlocked
		card.tooltip_text = id if unlocked else VNUiText.text(ctx, "locked", "Locked")
		card.pressed.connect(_open_viewer.bind(id))
		grid.add_child(card)

		var margin := MarginContainer.new()
		margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		margin.add_theme_constant_override("margin_left", 6)
		margin.add_theme_constant_override("margin_right", 6)
		margin.add_theme_constant_override("margin_top", 6)
		margin.add_theme_constant_override("margin_bottom", 6)
		card.add_child(margin)

		if unlocked:
			var tex: Texture2D = ctx.assets.image(key)
			if tex != null:
				var rect := TextureRect.new()
				rect.texture = tex
				rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
				rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
				margin.add_child(rect)
		else:
			var mark := Label.new()
			mark.text = "?"
			mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			mark.add_theme_font_size_override("font_size", 44)
			mark.add_theme_color_override("font_color", VNTheme.TEXT_DIM)
			mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
			margin.add_child(mark)


func _build_music_list() -> void:
	var keys: PackedStringArray = bgm_keys()
	_empty_label.text = VNUiText.text(ctx, "gallery_empty", "Nothing unlocked yet.")
	_empty_label.visible = keys.is_empty()
	for key in keys:
		var id: String = key.substr("bgm/".length())
		var unlocked: bool = is_bgm_unlocked(id)
		var row := PanelContainer.new()
		row.add_theme_stylebox_override("panel", VNTheme.card_style())
		_content.add_child(row)
		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 16)
		row.add_child(hbox)
		var name_label := Label.new()
		name_label.text = ("♪  %s" % id) if unlocked else "♪  ???"
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.add_theme_font_size_override("font_size", 22)
		name_label.add_theme_color_override("font_color", VNTheme.TEXT if unlocked else VNTheme.TEXT_DIM)
		hbox.add_child(name_label)
		var play_button := Button.new()
		play_button.custom_minimum_size = Vector2(130, 44)
		play_button.disabled = not unlocked
		play_button.text = VNUiText.text(ctx, "stop", "Stop") if (_playing_id == id) else VNUiText.text(ctx, "play", "Play")
		VNTheme.make_chip(play_button, 18)
		play_button.pressed.connect(_toggle_preview.bind(id))
		hbox.add_child(play_button)


func _open_viewer(id: String) -> void:
	if _viewer != null:
		return
	var tex: Texture2D = ctx.assets.image("cg/" + id)
	if tex == null:
		return
	var overlay := Control.new()
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.025, 0.08, 0.92)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var rect := TextureRect.new()
	rect.texture = tex
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(rect)
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.offset_left = 40.0
	rect.offset_top = 32.0
	rect.offset_right = -40.0
	rect.offset_bottom = -32.0
	_viewer = overlay


func _close_viewer() -> void:
	if _viewer != null:
		_viewer.queue_free()
		_viewer = null
		_focus_default()


func _toggle_preview(id: String) -> void:
	if _playing_id == id:
		_stop_preview()
	else:
		_playing_id = id
		if ctx.audio != null:
			ctx.audio.preview_bgm(id)
	_rebuild()


func _stop_preview() -> void:
	_playing_id = ""
	if ctx != null and ctx.audio != null:
		ctx.audio.stop_preview()


func _build_ui() -> void:
	_built = true
	var base := ColorRect.new()
	base.color = VNTheme.BG_DEEP
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(base)
	base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var stars := VNStarfield.new()
	stars.modulate.a = 0.55
	add_child(stars)
	stars.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 64)
	margin.add_theme_constant_override("margin_right", 64)
	margin.add_theme_constant_override("margin_top", 44)
	margin.add_theme_constant_override("margin_bottom", 40)
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	margin.add_child(column)

	var header := HBoxContainer.new()
	column.add_child(header)
	_title = Label.new()
	_title.text = "Gallery"
	_title.add_theme_font_override("font", VNTheme.serif(ctx.loc.get_locale(), 600))
	_title.add_theme_font_size_override("font_size", 42)
	_title.add_theme_color_override("font_color", VNTheme.GOLD_SOFT)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	_back_button = Button.new()
	_back_button.custom_minimum_size = Vector2(150, 46)
	_back_button.pressed.connect(go_back)
	header.add_child(_back_button)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	column.add_child(tabs)
	_tab_cg = Button.new()
	_tab_cg.flat = true
	_tab_cg.custom_minimum_size = Vector2(140, 46)
	_tab_cg.add_theme_font_size_override("font_size", 23)
	_tab_cg.pressed.connect(_on_tab.bind("cg"))
	tabs.add_child(_tab_cg)
	_tab_bgm = Button.new()
	_tab_bgm.flat = true
	_tab_bgm.custom_minimum_size = Vector2(140, 46)
	_tab_bgm.add_theme_font_size_override("font_size", 23)
	_tab_bgm.pressed.connect(_on_tab.bind("bgm"))
	tabs.add_child(_tab_bgm)

	var sep := HSeparator.new()
	sep.modulate.a = 0.35
	column.add_child(sep)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)

	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 12)
	scroll.add_child(_content)

	_empty_label = Label.new()
	_empty_label.text = "Nothing unlocked yet."
	_empty_label.add_theme_color_override("font_color", VNTheme.TEXT_MUTED)
	column.add_child(_empty_label)
