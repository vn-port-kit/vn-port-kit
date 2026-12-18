class_name VNSaveLoadView
extends Control
## Save / load slot browser overlay.
##
## Shows the autosave slot (read-only) plus regular slots with thumbnails, chapter
## title, preview line, date and play time. In `save` mode clicking a slot writes
## the current session; in `load` mode clicking a valid slot restores it.
##
## Usage: `view.setup(ctx)`, `view.open("save")` or `view.open("load")`.

## Emitted when the overlay is closed (by the player or after loading).
signal closed
## Emitted after a slot was successfully saved.
signal slot_saved(slot: int)
## Emitted after a slot was successfully loaded.
signal slot_loaded(slot: int)

const _CARD_SIZE := Vector2(0, 104)
const _THUMB_SIZE := Vector2(128, 72)

var _ctx: VNContext = null
var _mode: String = "load"
var _title: Label = null
var _hint: Label = null
var _auto_button: Button = null
var _grid: GridContainer = null
var _confirm: VNConfirmDialog = null
var _built: bool = false


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Builds the overlay and subscribes to locale changes.
func setup(ctx: VNContext) -> void:
	_ctx = ctx
	if not _built:
		_build_ui()
	ctx.bus.locale_changed.connect(_on_locale_changed)


## Opens the overlay in [param mode] (`"save"` or `"load"`).
func open(mode: String = "load") -> void:
	_mode = "save" if mode == "save" else "load"
	refresh()
	visible = true
	modulate.a = 0.0
	if is_inside_tree():
		create_tween().tween_property(self, "modulate:a", 1.0, 0.14)
	else:
		modulate.a = 1.0


## Hides the overlay and emits [signal closed].
func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


## Returns the mode the overlay is currently showing.
func mode() -> String:
	return _mode


## Rebuilds all slot cards from the save service.
func refresh() -> void:
	_title.text = VNUiText.text(_ctx, "save", "Save") if _mode == "save" else VNUiText.text(_ctx, "load", "Load")
	_hint.text = VNUiText.text(_ctx, "save_load_hint_save", "Choose a slot to save into.") if _mode == "save" else VNUiText.text(_ctx, "save_load_hint_load", "Choose a save to continue from.")
	_rebuild_auto()
	_rebuild_cards()


# --- Events -----------------------------------------------------------------------

func _on_locale_changed(_locale: String) -> void:
	if visible:
		refresh()


func _on_slot_pressed(slot: int) -> void:
	var info: Dictionary = _ctx.save.slot_info(slot)
	if _mode == "save":
		if slot == 0:
			return
		var status: String = str(info.get("status", "empty"))
		if status in ["incompatible", "corrupt"]:
			_confirm_overwrite_preserved(slot, info)
			return
		_perform_save(slot)
	else:
		if not bool(info.get("valid", false)):
			return
		if _ctx.flow.load_slot(slot):
			slot_loaded.emit(slot)
			close()


func _perform_save(slot: int) -> void:
	if _ctx.flow.save_slot(slot):
		slot_saved.emit(slot)
		refresh()
		_hint.text = "%s: %s" % [VNUiText.text(_ctx, "saved", "Saved"), _slot_name(slot)]
		if _ctx.bus != null:
			_ctx.bus.notify.emit(_hint.text)


func _confirm_overwrite_preserved(slot: int, info: Dictionary) -> void:
	if _confirm == null:
		_confirm = VNConfirmDialog.new()
		add_child(_confirm)
		_confirm.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_confirm.z_index = 10
		_confirm.setup(_ctx)
	var detail: String = _unusable_label(info)
	var prompt: String = VNUiText.text(
		_ctx,
		"confirm_overwrite_incompatible",
		"Overwrite existing incompatible or corrupt save?"
	)
	_confirm.ask(
		"%s (%s)" % [prompt, detail],
		func(): _perform_save(slot),
		VNUiText.text(_ctx, "save", "Save"),
		VNUiText.text(_ctx, "cancel", "Cancel")
	)


func _resolve_chapter_label(meta: Dictionary) -> String:
	var chapter_id: String = str(meta.get("chapter", ""))
	if chapter_id != "" and _ctx != null and _ctx.loc != null and _ctx.loc.has(chapter_id):
		return VNText.plain_text(VNText.resolve(_ctx.loc.text(chapter_id), _ctx.variables()))
	return str(meta.get("chapter_title", ""))


func _resolve_preview_text(meta: Dictionary) -> String:
	var text_id: String = str(meta.get("preview_text_id", ""))
	var speaker_id: String = str(meta.get("preview_speaker_id", ""))
	var preview: String = str(meta.get("preview", ""))
	var speaker: String = str(meta.get("speaker_name", ""))
	if text_id != "" and _ctx != null and _ctx.loc != null and _ctx.loc.has(text_id):
		var preview_vars: Dictionary = meta.get("preview_vars", {}) if meta.get("preview_vars") is Dictionary else {}
		preview = VNText.plain_text(VNText.resolve(_ctx.loc.text(text_id), _ctx.variables(preview_vars)))
		speaker = _ctx.loc.speaker_name(speaker_id) if speaker_id != "" else ""
	return ("%s「%s」" % [speaker, preview]) if speaker != "" and preview != "" else (preview if preview != "" else "—")


func _unusable_label(info: Dictionary) -> String:
	var status: String = str(info.get("status", "empty"))
	if status == "incompatible":
		var base: String = VNUiText.text(_ctx, "incompatible_slot", "Incompatible save")
		var ver: String = str(info.get("saved_version", ""))
		return "%s (v%s)" % [base, ver] if ver != "" else base
	if status == "corrupt":
		return VNUiText.text(_ctx, "corrupt_slot", "Corrupt save")
	return VNUiText.text(_ctx, "empty_slot", "Empty slot")


func _rebuild_auto() -> void:
	var info: Dictionary = _ctx.save.slot_info(0)
	_style_slot_button(_auto_button, info, 0, true)


func _rebuild_cards() -> void:
	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	for slot in range(1, _ctx.save.max_slots + 1):
		var info: Dictionary = _ctx.save.slot_info(slot)
		var button := Button.new()
		button.custom_minimum_size = _CARD_SIZE
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.focus_mode = Control.FOCUS_ALL
		button.clip_contents = true
		button.pressed.connect(_on_slot_pressed.bind(slot))
		_grid.add_child(button)
		_style_slot_button(button, info, slot, false)


func _style_slot_button(button: Button, info: Dictionary, slot: int, is_auto: bool) -> void:
	# Clear previous custom content.
	for child in button.get_children():
		button.remove_child(child)
		child.queue_free()
	var valid: bool = bool(info.get("valid", false))
	var meta: Dictionary = info.get("meta", {})
	var clickable: bool = valid if _mode == "load" else (not is_auto)
	button.disabled = not clickable
	if is_auto:
		button.custom_minimum_size = Vector2(0, 84)
		button.clip_contents = true

	# Card layout: thumbnail on the left, text column on the right.
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.clip_contents = true
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	button.add_child(margin)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 14)
	margin.add_child(row)

	# Thumbnail or placeholder.
	var thumb: TextureRect = null
	if valid and bool(meta.get("has_thumbnail", false)):
		var tex: Texture2D = _ctx.save.load_thumbnail_texture(slot)
		if tex != null:
			thumb = TextureRect.new()
			thumb.texture = tex
			thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			thumb.custom_minimum_size = _THUMB_SIZE if not is_auto else Vector2(96, 54)
			thumb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if thumb == null:
		var holder := PanelContainer.new()
		holder.custom_minimum_size = _THUMB_SIZE if not is_auto else Vector2(96, 54)
		holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_theme_stylebox_override("panel", VNTheme.flat(Color(0.06, 0.07, 0.17, 0.85), Color(0.61, 0.55, 1.0, 0.2), 8, 1))
		var mark := Label.new()
		mark.text = "✦" if valid else "—"
		mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		mark.add_theme_color_override("font_color", VNTheme.TEXT_DIM)
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(mark)
		row.add_child(holder)
	else:
		row.add_child(thumb)

	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	column.add_theme_constant_override("separation", 2)
	row.add_child(column)

	var name_label := _make_clipped_label(_slot_name(slot), 15, VNTheme.GOLD)
	column.add_child(name_label)

	if valid:
		var chapter: String = _resolve_chapter_label(meta)
		if chapter != "":
			column.add_child(_make_clipped_label(chapter, 17, VNTheme.TEXT))
		var preview_text: String = _resolve_preview_text(meta)
		column.add_child(_make_clipped_label(preview_text, 14, VNTheme.TEXT_MUTED))
		var footer_text: String = "%s  ·  %s" % [_format_date(float(info.get("saved_at", 0.0))), _format_playtime(float(meta.get("playtime", 0.0)))]
		column.add_child(_make_clipped_label(footer_text, 12, VNTheme.TEXT_DIM))
	else:
		var status: String = str(info.get("status", "empty"))
		var color: Color = VNTheme.DANGER if status in ["incompatible", "corrupt"] else VNTheme.TEXT_DIM
		column.add_child(_make_clipped_label(_unusable_label(info), 16, color))

	# Highlight the currently active card style slightly for the autosave row.
	if is_auto:
		button.add_theme_stylebox_override("normal", VNTheme.flat(Color(0.12, 0.11, 0.26, 0.85), Color(0.61, 0.55, 1.0, 0.3), 12, 1, Vector4(0, 0, 0, 0)))
		button.add_theme_stylebox_override("hover", VNTheme.flat(Color(0.12, 0.11, 0.26, 0.85), Color(0.61, 0.55, 1.0, 0.3), 12, 1, Vector4(0, 0, 0, 0)))
		button.add_theme_stylebox_override("disabled", VNTheme.flat(Color(0.12, 0.11, 0.26, 0.85), Color(0.61, 0.55, 1.0, 0.3), 12, 1, Vector4(0, 0, 0, 0)))


func _make_clipped_label(text: String, font_size: int, color: Color) -> Label:
	# Labels inside cards must shrink to the available width instead of widening the
	# card: zero-ish minimum width + clipping + ellipsis keeps every slot aligned.
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.custom_minimum_size = Vector2(1, 0)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _slot_name(slot: int) -> String:
	if slot == 0:
		return VNUiText.text(_ctx, "autosave", "Autosave")
	return VNUiText.text(_ctx, "slot_n", "Slot %d") % slot


func _format_date(unix_time: float) -> String:
	if unix_time <= 0.0:
		return "—"
	# Saved timestamps are UTC; convert to local time for display.
	var bias_minutes: int = int(Time.get_time_zone_from_system().get("bias", 0))
	var d: Dictionary = Time.get_datetime_dict_from_unix_time(int(unix_time) + bias_minutes * 60)
	return "%04d-%02d-%02d %02d:%02d" % [int(d.get("year", 0)), int(d.get("month", 0)), int(d.get("day", 0)), int(d.get("hour", 0)), int(d.get("minute", 0))]


func _format_playtime(seconds: float) -> String:
	var total: int = int(maxf(seconds, 0.0))
	return "%02d:%02d:%02d" % [total / 3600, (total % 3600) / 60, total % 60]


# --- UI ---------------------------------------------------------------------------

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
	panel.offset_left = -570.0
	panel.offset_right = 570.0
	panel.offset_top = -348.0
	panel.offset_bottom = 348.0
	add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	panel.add_child(column)

	var header := HBoxContainer.new()
	column.add_child(header)
	_title = Label.new()
	_title.text = "Load"
	_title.add_theme_font_size_override("font_size", 30)
	_title.add_theme_color_override("font_color", VNTheme.GOLD_SOFT)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	var close_button := Button.new()
	close_button.text = "✕"
	VNTheme.make_chip(close_button, 20)
	close_button.pressed.connect(close)
	header.add_child(close_button)

	_hint = Label.new()
	_hint.text = ""
	_hint.add_theme_font_size_override("font_size", 16)
	_hint.add_theme_color_override("font_color", VNTheme.TEXT_MUTED)
	column.add_child(_hint)

	_auto_button = Button.new()
	_auto_button.custom_minimum_size = Vector2(0, 84)
	_auto_button.pressed.connect(_on_slot_pressed.bind(0))
	column.add_child(_auto_button)

	_grid = GridContainer.new()
	_grid.columns = 3
	_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	column.add_child(_grid)
