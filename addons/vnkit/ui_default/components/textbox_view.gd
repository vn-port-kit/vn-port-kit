class_name VNTextboxView
extends Control
## ADV message window: nameplate, typewriter text with ruby support and the
## "click to continue" indicator.
##
## Self-subscribing component: call [method setup] with the context. It reacts to
## `say_shown` / `text_cleared` and exposes [method advance_or_complete] for the
## screen's input handler:
## - while a line is typing, the first click completes it,
## - once the line is fully shown, the next click returns `false` so the caller
##   sends the `advance` intent to [VNRuntime].
##
## Styling is delegated to [method _create_panel_style] and
## [method _create_nameplate_style] so per-title overrides can subclass and change
## the look without rebuilding the component.

## Emitted whenever a new line starts being displayed.
signal line_shown(line: VNSayLine)
## Emitted when the textbox is cleared.
signal line_cleared

const PANEL_MARGIN_H: float = 44.0
const PANEL_MARGIN_BOTTOM: float = 24.0
const PANEL_HEIGHT: float = 240.0
const TEXT_FONT_SIZE: int = 27
const NAME_FONT_SIZE: int = 21

var _ctx: VNContext = null
var _panel: PanelContainer = null
var _nameplate: PanelContainer = null
var _name_label: Label = null
var _text: VNTextLabel = null
var _indicator: Label = null
var _built: bool = false

var _line: VNSayLine = null
var _typing: bool = false
var _wait_click: bool = false
var _done: bool = false
var _revealed: float = 0.0
var _total: int = 0
var _pauses: Array = []
var _next_pause: int = 0
var _pause_timer: float = 0.0
var _time: float = 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Builds the UI and subscribes to dialogue events. Call once after instantiation.
func setup(ctx: VNContext) -> void:
	_ctx = ctx
	if not _built:
		_build_ui()
	ctx.bus.say_shown.connect(_on_say_shown)
	ctx.bus.text_cleared.connect(clear)
	ctx.bus.locale_changed.connect(_on_locale_changed)


## Displays [param line] with the typewriter effect.
func show_line(line: VNSayLine) -> void:
	_line = line
	_name_label.text = line.speaker_name
	if line.speaker_name != "":
		_nameplate.visible = true
		_name_label.add_theme_color_override("font_color", line.speaker_color.lightened(0.25))
		_nameplate.add_theme_stylebox_override("panel", _create_nameplate_style(line.speaker_color))
	else:
		_nameplate.visible = false
	_text.set_bbcode(line.bbcode)
	_text.refresh_spacing()
	_total = int(line.typing.get("total", 0))
	_pauses = line.typing.get("pauses", [])
	_next_pause = 0
	_revealed = 0.0
	_pause_timer = 0.0
	_wait_click = false
	_done = false
	_typing = true
	_indicator.visible = false
	_text.set_visible_chars(0)

	# Instant text speed skips the typewriter entirely.
	var cps: float = float(_ctx.settings.get_value("text_speed", 45.0))
	if cps <= 0.0 or _total <= 0:
		complete()
	else:
		_update_visible()
		if _advance_pauses():
			_handle_pause_state()
	line_shown.emit(line)


## Hides the textbox and drops the current line.
func clear() -> void:
	if _line == null and _text.text == "":
		return
	_line = null
	_typing = false
	_wait_click = false
	_done = false
	_pause_timer = 0.0
	_text.set_bbcode("")
	_text.set_visible_chars(0)
	_nameplate.visible = false
	_indicator.visible = false
	line_cleared.emit()


## Handles a click / confirm press. Returns `true` when the press was consumed by
## the typewriter (resuming from a `[wc]` click-wait, fast-forwarding to the next
## `[wc]`, or completing the line); returns `false` when the line is already
## complete and the caller should send the `advance` intent.
func advance_or_complete() -> bool:
	if _line == null:
		return false
	if _wait_click:
		_resume_from_click_wait()
		return true
	if _typing:
		var next_wc: int = _find_next_click_wait()
		if next_wc >= 0:
			var target_at: int = int(_pauses[next_wc].get("at", _total))
			_revealed = float(mini(target_at, _total))
			_pause_timer = 0.0
			_next_pause = next_wc + 1
			_update_visible()
			_wait_click = true
			_indicator.visible = true
			return true
		complete()
		return true
	return false


func _resume_from_click_wait() -> void:
	_wait_click = false
	_pause_timer = 0.0
	_indicator.visible = false
	if _advance_pauses():
		_handle_pause_state()
		return
	if _revealed >= float(_total):
		_finish_typing()


func _find_next_click_wait() -> int:
	for idx in range(_next_pause, _pauses.size()):
		if int(_pauses[idx].get("ms", 0)) < 0:
			return idx
	return -1


## Reveals the whole line immediately.
func complete() -> void:
	_revealed = float(_total)
	_pause_timer = 0.0
	_wait_click = false
	_next_pause = _pauses.size()
	_text.set_visible_chars(-1)
	_finish_typing()


## Returns `true` while a line is displayed.
func has_active_line() -> bool:
	return _line != null


## Returns `true` while the typewriter is still revealing characters.
func is_typing() -> bool:
	return _typing


## Returns `true` when the line is fully shown and waits for the next advance.
func is_done() -> bool:
	return _line != null and _done


## The line currently displayed, or `null`.
func current_line() -> VNSayLine:
	return _line


func _process(delta: float) -> void:
	_time += delta
	if _indicator.visible:
		_indicator.modulate.a = 0.55 + 0.45 * sin(_time * 5.5)
	if not _typing or _line == null or _ctx == null:
		return
	if _wait_click:
		return
	if _pause_timer > 0.0:
		if delta < _pause_timer:
			_pause_timer -= delta
			return
		delta -= _pause_timer
		_pause_timer = 0.0

	# Reveal characters according to the configured speed without overshooting a pending pause.
	var cps: float = float(_ctx.settings.get_value("text_speed", 45.0))
	if cps <= 0.0:
		complete()
		return
	var cap: float = float(_total)
	if _next_pause < _pauses.size():
		cap = minf(cap, float(int(_pauses[_next_pause].get("at", _total))))
	_revealed = minf(_revealed + cps * delta, cap)
	_update_visible()
	if _advance_pauses():
		_handle_pause_state()
		return
	if _revealed >= float(_total):
		_finish_typing()


# --- Styling hooks -------------------------------------------------------------

## Style of the message panel. Override in a subclass to restyle the textbox.
func _create_panel_style() -> StyleBox:
	return VNTheme.flat(Color(0.045, 0.052, 0.13, 0.88), Color(1.0, 0.824, 0.49, 0.32), 20, 1, Vector4(34, 18, 34, 14))


## Style of the speaker nameplate for [param accent].
func _create_nameplate_style(accent: Color) -> StyleBox:
	return VNTheme.flat(Color(accent.r * 0.22, accent.g * 0.22, accent.b * 0.30, 0.94), Color(accent, 0.8), 10, 1, Vector4(18, 5, 18, 5))


# --- UI construction -------------------------------------------------------------

func _build_ui() -> void:
	_built = true
	_panel = PanelContainer.new()
	_panel.name = "Panel"
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.anchor_left = 0.0
	_panel.anchor_right = 1.0
	_panel.anchor_top = 1.0
	_panel.anchor_bottom = 1.0
	_panel.offset_left = PANEL_MARGIN_H
	_panel.offset_right = -PANEL_MARGIN_H
	_panel.offset_top = -(PANEL_HEIGHT + PANEL_MARGIN_BOTTOM)
	_panel.offset_bottom = -PANEL_MARGIN_BOTTOM
	_panel.add_theme_stylebox_override("panel", _create_panel_style())
	add_child(_panel)

	var column := VBoxContainer.new()
	column.name = "Column"
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 6)
	_panel.add_child(column)

	# Nameplate row.
	var name_row := HBoxContainer.new()
	name_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(name_row)
	_nameplate = PanelContainer.new()
	_nameplate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_nameplate.visible = false
	name_row.add_child(_nameplate)
	_name_label = Label.new()
	_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name_label.add_theme_font_size_override("font_size", NAME_FONT_SIZE)
	_name_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.45))
	_nameplate.add_child(_name_label)

	# Text area with top padding for ruby readings on the first line.
	_text = VNTextLabel.new()
	_text.name = "Text"
	_text.add_theme_font_size_override("normal_font_size", TEXT_FONT_SIZE)
	_text.add_theme_color_override("default_color", VNTheme.TEXT)
	_text.add_theme_color_override("font_shadow_color", Color(0.02, 0.02, 0.08, 0.55))
	_text.add_theme_constant_override("shadow_offset_y", 2)
	_text.refresh_spacing()
	var text_margin := MarginContainer.new()
	text_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text_margin.add_theme_constant_override("margin_top", _text.ruby_pad())
	text_margin.add_child(_text)
	column.add_child(text_margin)

	# Click-to-continue indicator row.
	var indicator_row := HBoxContainer.new()
	indicator_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(indicator_row)
	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	indicator_row.add_child(spacer)
	_indicator = Label.new()
	_indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_indicator.text = "▼"
	_indicator.visible = false
	_indicator.add_theme_font_size_override("font_size", 18)
	_indicator.add_theme_color_override("font_color", VNTheme.GOLD)
	indicator_row.add_child(_indicator)


# --- Typewriter internals ----------------------------------------------------------

func _update_visible() -> void:
	if _revealed >= float(_total):
		_text.set_visible_chars(-1)
	else:
		_text.set_visible_chars(int(floor(_revealed)))


func _advance_pauses() -> bool:
	var revealed_int: int = int(floor(_revealed))
	while _next_pause < _pauses.size():
		var pause: Dictionary = _pauses[_next_pause]
		if int(pause.get("at", 0)) > revealed_int:
			break
		_next_pause += 1
		var ms: int = int(pause.get("ms", 0))
		if ms < 0:
			_wait_click = true
			_indicator.visible = true
			return true
		if ms > 0:
			_pause_timer = float(ms) / 1000.0
			return true
	return false


func _handle_pause_state() -> void:
	if _wait_click:
		return
	if _pause_timer > 0.0:
		return
	# A pause with zero duration: continue immediately.
	_update_visible()
	if _revealed >= float(_total):
		_finish_typing()


func _finish_typing() -> void:
	_typing = false
	_wait_click = false
	_pause_timer = 0.0
	_done = true
	_indicator.visible = true


func _on_say_shown(line: VNSayLine) -> void:
	show_line(line)


func _on_locale_changed(_locale: String) -> void:
	# Re-resolve the visible line so language switches apply immediately.
	if _line == null or _ctx == null:
		return
	var rt: VNRuntime = _ctx.runtime
	if rt != null and rt.is_waiting_input():
		var ins: Dictionary = rt.waiting_instruction()
		if not ins.is_empty():
			show_line(rt.build_say_line(ins))
			complete()
