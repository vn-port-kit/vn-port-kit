class_name VNChoiceListView
extends Control
## Presents `choices_requested` options as a centred vertical button list and sends
## the `choice_selected` intent back to the runtime.
##
## Self-subscribing component: call [method setup] with the context. Re-renders the
## visible options when the locale changes. Override `component:choice_list` to
## replace the presentation of choices.

var _ctx: VNContext = null
var _scrim: ColorRect = null
var _prompt: Label = null
var _box: VBoxContainer = null
var _items: Array[VNChoiceItem] = []
var _prompt_text: String = ""
var _locked: bool = false
var _built: bool = false


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Builds the UI and subscribes to choice events.
func setup(ctx: VNContext) -> void:
	_ctx = ctx
	if not _built:
		_build_ui()
	ctx.bus.choices_requested.connect(_on_choices_requested)
	ctx.bus.choice_resolved.connect(_on_choice_resolved)
	ctx.bus.locale_changed.connect(_on_locale_changed)


## Returns `true` while options are on screen.
func is_showing() -> bool:
	return visible


## Number of options currently displayed.
func option_count() -> int:
	return _items.size()


## Programmatically picks option [param index] (used by tests and dev tools).
func select(index: int) -> void:
	_select(index)


# --- Events ---------------------------------------------------------------------

func _on_choices_requested(prompt: String, items: Array[VNChoiceItem]) -> void:
	_prompt_text = prompt
	_items = items.duplicate()
	_locked = false
	_render()
	visible = true
	modulate.a = 0.0
	if is_inside_tree():
		create_tween().tween_property(self, "modulate:a", 1.0, 0.16)
	else:
		modulate.a = 1.0
	# Focus the first option for keyboard / gamepad navigation.
	_focus_first_option.call_deferred()


func _focus_first_option() -> void:
	# Deferred: the choice may already be resolved by the time this runs.
	if not visible or not is_inside_tree() or _box.get_child_count() == 0:
		return
	var first: Button = _box.get_child(0) as Button
	if first != null and first.is_inside_tree() and not first.disabled:
		first.grab_focus()


func _on_choice_resolved(_index: int, _target: String) -> void:
	_hide_list()


func _on_locale_changed(_locale: String) -> void:
	if visible and not _locked:
		# Re-resolve the prompt text from the waiting instruction so it follows the
		# language switch together with the option buttons.
		if _ctx != null and _ctx.runtime != null and _ctx.runtime.is_waiting_choice():
			var ins: Dictionary = _ctx.runtime.waiting_instruction()
			var prompt_id: String = str(ins.get("prompt", ""))
			_prompt_text = "" if prompt_id == "" else VNText.plain_text(VNText.resolve(_ctx.loc.text(prompt_id), _ctx.variables()))
		_render()


func _select(index: int) -> void:
	if _locked or _ctx == null:
		return
	_locked = true
	for child in _box.get_children():
		if child is Button:
			(child as Button).disabled = true
	var accepted: bool = _ctx.runtime.send_intent(&"choice_selected", {"index": index})
	if not accepted:
		_locked = false
		for child in _box.get_children():
			if child is Button:
				(child as Button).disabled = false


func _hide_list() -> void:
	visible = false
	_locked = false
	_items = []
	_prompt_text = ""
	for child in _box.get_children():
		child.queue_free()


# --- UI ---------------------------------------------------------------------------

func _build_ui() -> void:
	_built = true
	_scrim = ColorRect.new()
	_scrim.name = "Scrim"
	_scrim.color = Color(0.02, 0.025, 0.08, 0.45)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_scrim)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var column := VBoxContainer.new()
	column.name = "Column"
	column.custom_minimum_size = Vector2(620, 0)
	column.add_theme_constant_override("separation", 16)
	center.add_child(column)

	_prompt = Label.new()
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_prompt.add_theme_font_size_override("font_size", 26)
	_prompt.add_theme_color_override("font_color", VNTheme.GOLD_SOFT)
	_prompt.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	_prompt.add_theme_constant_override("shadow_offset_y", 2)
	_prompt.visible = false
	column.add_child(_prompt)

	_box = VBoxContainer.new()
	_box.name = "Options"
	_box.add_theme_constant_override("separation", 12)
	column.add_child(_box)


func _render() -> void:
	_prompt.text = _prompt_text
	_prompt.visible = _prompt_text != ""
	for child in _box.get_children():
		_box.remove_child(child)
		child.queue_free()
	for item in _items:
		var button := Button.new()
		button.custom_minimum_size = Vector2(0, 62)
		button.focus_mode = Control.FOCUS_ALL
		button.add_theme_font_size_override("font_size", 24)
		button.text = _localized_option(item)
		button.pressed.connect(_select.bind(item.index))
		_box.add_child(button)


func _localized_option(item: VNChoiceItem) -> String:
	var resolved: String = VNText.resolve(_ctx.loc.text(item.text_id), _ctx.variables())
	return VNText.plain_text(resolved)
