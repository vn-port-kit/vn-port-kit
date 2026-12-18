class_name VNSettingsView
extends Control
## Settings overlay: language, text speed, auto delay, volumes, skip behaviour and
## fullscreen. Every change is written immediately to [VNSettings] (persisted in
## the profile) and takes effect live.

## Emitted when the overlay is closed.
signal closed

const LOCALE_NAMES: Dictionary = {"ja": "日本語", "ko": "한국어", "en": "English", "zh": "中文"}

var _ctx: VNContext = null
var _title: Label = null
var _language_row: HBoxContainer = null
var _language_option: OptionButton = null
var _speed_slider: HSlider = null
var _speed_value: Label = null
var _auto_slider: HSlider = null
var _auto_value: Label = null
var _volume_sliders: Dictionary = {}     # setting key -> HSlider
var _volume_values: Dictionary = {}      # setting key -> Label
var _checks: Dictionary = {}             # setting key -> CheckBox
var _labels: Dictionary = {}             # label key -> Label
var _close_button: Button = null
var _syncing: bool = false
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


## Shows the overlay and loads current values.
func open() -> void:
	_refresh_texts()
	_refresh_values()
	visible = true
	modulate.a = 0.0
	if is_inside_tree():
		create_tween().tween_property(self, "modulate:a", 1.0, 0.14)
	else:
		modulate.a = 1.0
	_close_button.grab_focus.call_deferred()


## Hides the overlay and emits [signal closed].
func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


# --- Events -----------------------------------------------------------------------

func _on_locale_changed(_locale: String) -> void:
	_refresh_texts()
	if visible:
		_refresh_values()


func _on_language_selected(index: int) -> void:
	if _syncing or _ctx == null:
		return
	var locales: PackedStringArray = _ctx.loc.available_locales()
	if index < 0 or index >= locales.size():
		return
	_ctx.settings.set_value("locale", locales[index])


func _on_speed_changed(value: float) -> void:
	if _syncing:
		return
	_ctx.settings.set_value("text_speed", value)
	_refresh_values()


func _on_auto_changed(value: float) -> void:
	if _syncing:
		return
	_ctx.settings.set_value("auto_delay", value)
	_refresh_values()


func _on_volume_changed(value: float, key: String) -> void:
	if _syncing:
		return
	_ctx.settings.set_value(key, value / 100.0)
	_refresh_values()


func _on_check_toggled(pressed: bool, key: String) -> void:
	if _syncing:
		return
	_ctx.settings.set_value(key, pressed)
	if key == "fullscreen":
		apply_fullscreen(pressed)


## Applies the window mode to the OS window (no-op in headless mode).
static func apply_fullscreen(enabled: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if enabled else DisplayServer.WINDOW_MODE_WINDOWED)


func _refresh_values() -> void:
	if _ctx == null:
		return
	_syncing = true
	var s: VNSettings = _ctx.settings
	# Language.
	var locales: PackedStringArray = _ctx.loc.available_locales()
	_language_row.visible = locales.size() > 1
	_language_option.clear()
	for loc in locales:
		_language_option.add_item(_locale_name(loc))
	var active: String = _ctx.loc.get_locale()
	var active_index: int = 0
	for i in range(locales.size()):
		if locales[i] == active:
			active_index = i
	_language_option.select(active_index)
	# Sliders.
	var speed: float = float(s.get_value("text_speed", 45.0))
	_speed_slider.set_value_no_signal(speed)
	_speed_value.text = VNUiText.text(_ctx, "instant", "Instant") if speed <= 0.0 else "%d cps" % int(speed)
	var auto_delay: float = float(s.get_value("auto_delay", 1.4))
	_auto_slider.set_value_no_signal(auto_delay)
	_auto_value.text = "%.1f s" % auto_delay
	for key in _volume_sliders:
		var v: float = float(s.get_value(key, 0.8))
		(_volume_sliders[key] as HSlider).set_value_no_signal(v * 100.0)
		(_volume_values[key] as Label).text = "%d%%" % int(round(v * 100.0))
	for key in _checks:
		(_checks[key] as CheckBox).set_pressed_no_signal(bool(s.get_value(key, false)))
	_syncing = false


func _refresh_texts() -> void:
	_title.text = VNUiText.text(_ctx, "settings", "Settings")
	_labels["language"].text = VNUiText.text(_ctx, "language", "Language")
	_labels["text_speed"].text = VNUiText.text(_ctx, "text_speed", "Text speed")
	_labels["auto_delay"].text = VNUiText.text(_ctx, "auto_delay", "Auto mode delay")
	_labels["master_volume"].text = VNUiText.text(_ctx, "master_volume", "Master volume")
	_labels["bgm_volume"].text = VNUiText.text(_ctx, "bgm_volume", "Music volume")
	_labels["se_volume"].text = VNUiText.text(_ctx, "se_volume", "Sound volume")
	_labels["voice_volume"].text = VNUiText.text(_ctx, "voice_volume", "Voice volume")
	(_checks["skip_unread"] as CheckBox).text = VNUiText.text(_ctx, "skip_unread", "Skip unread lines")
	(_checks["stop_voice_on_advance"] as CheckBox).text = VNUiText.text(_ctx, "stop_voice_on_advance", "Stop voice when advancing")
	(_checks["fullscreen"] as CheckBox).text = VNUiText.text(_ctx, "fullscreen", "Fullscreen")
	_close_button.text = VNUiText.text(_ctx, "close", "Close")


static func _locale_name(loc: String) -> String:
	return str(LOCALE_NAMES.get(loc, loc))


# --- UI ---------------------------------------------------------------------------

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
	panel.custom_minimum_size = Vector2(760, 0)
	center.add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	panel.add_child(column)

	var header := HBoxContainer.new()
	column.add_child(header)
	_title = Label.new()
	_title.text = "Settings"
	_title.add_theme_font_size_override("font_size", 30)
	_title.add_theme_color_override("font_color", VNTheme.GOLD_SOFT)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	var header_close := Button.new()
	header_close.text = "✕"
	VNTheme.make_chip(header_close, 20)
	header_close.pressed.connect(close)
	header.add_child(header_close)

	var sep := HSeparator.new()
	sep.modulate.a = 0.35
	column.add_child(sep)

	# Language selector.
	_language_row = _make_row("language", "Language", column)
	_language_option = OptionButton.new()
	_language_option.custom_minimum_size = Vector2(240, 0)
	_language_option.item_selected.connect(_on_language_selected)
	_language_row.add_child(_language_option)

	# Text speed and auto delay.
	# Slider ranges mirror the settings model so saved values are never pinned.
	var speed_ref: Array = [null]
	_speed_slider = _make_slider_row("text_speed", "Text speed", column, 0.0, VNSettings.TEXT_SPEED_MAX, 1.0, _on_speed_changed, speed_ref)
	_speed_value = speed_ref[0]
	var auto_ref: Array = [null]
	_auto_slider = _make_slider_row("auto_delay", "Auto mode delay", column, 0.0, VNSettings.AUTO_DELAY_MAX, 0.1, _on_auto_changed, auto_ref)
	_auto_value = auto_ref[0]

	# Volume sliders.
	for key in ["master_volume", "bgm_volume", "se_volume", "voice_volume"]:
		var value_ref: Array = [null]
		var slider: HSlider = _make_slider_row(key, key, column, 0.0, 100.0, 1.0, func(v: float): _on_volume_changed(v, key), value_ref)
		_volume_sliders[key] = slider
		_volume_values[key] = value_ref[0]

	var sep2 := HSeparator.new()
	sep2.modulate.a = 0.2
	column.add_child(sep2)

	# Toggles.
	for key in ["skip_unread", "stop_voice_on_advance", "fullscreen"]:
		var check := CheckBox.new()
		check.text = key
		check.toggled.connect(func(pressed: bool): _on_check_toggled(pressed, key))
		column.add_child(check)
		_checks[key] = check

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(footer)
	_close_button = Button.new()
	_close_button.custom_minimum_size = Vector2(180, 48)
	_close_button.text = "Close"
	_close_button.pressed.connect(close)
	footer.add_child(_close_button)


func _make_row(label_key: String, label_text: String, parent: VBoxContainer) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	parent.add_child(row)
	var label := Label.new()
	label.text = label_text
	label.custom_minimum_size = Vector2(250, 0)
	label.add_theme_font_size_override("font_size", 21)
	label.add_theme_color_override("font_color", VNTheme.TEXT)
	row.add_child(label)
	_labels[label_key] = label
	return row


func _make_slider_row(label_key: String, label_text: String, parent: VBoxContainer, min_v: float, max_v: float, step: float, callback: Callable, value_ref: Array) -> HSlider:
	var row: HBoxContainer = _make_row(label_key, label_text, parent)
	var slider := HSlider.new()
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.custom_minimum_size = Vector2(260, 24)
	slider.value_changed.connect(callback)
	row.add_child(slider)
	var value_label := Label.new()
	value_label.custom_minimum_size = Vector2(110, 0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.add_theme_font_size_override("font_size", 19)
	value_label.add_theme_color_override("font_color", VNTheme.GOLD_SOFT)
	row.add_child(value_label)
	value_ref[0] = value_label
	return slider
