class_name VNDebugOverlay
extends CanvasLayer
## F1 developer overlay showing runtime state, flags, stage/audio snapshot,
## missing assets and a rolling log of semantic events.
##
## Added automatically by [VNAppRoot] in debug builds when
## [member VNConfig.enable_devtools] is true. Toggle with F1.

const MAX_EVENTS: int = 9

var _ctx: VNContext = null
var _panel: PanelContainer = null
var _label: Label = null
var _events: Array[String] = []
var _refresh_timer: float = 0.0
var _fps_smoothed: float = 60.0


func _init() -> void:
	layer = 100
	visible = false


## Builds the overlay and subscribes to the context's event bus.
func setup(ctx: VNContext) -> void:
	_ctx = ctx
	_build_ui()
	_connect_bus()


## Shows or hides the overlay.
func toggle() -> void:
	visible = not visible
	if visible:
		_refresh()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).keycode == KEY_F1:
			toggle()
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not visible or _ctx == null:
		return
	_fps_smoothed = lerpf(_fps_smoothed, 1.0 / maxf(delta, 0.0001), 0.1)
	_refresh_timer += delta
	if _refresh_timer >= 0.15:
		_refresh_timer = 0.0
		_refresh()


func _refresh() -> void:
	if _ctx == null or _label == null:
		return
	var rt: VNRuntime = _ctx.runtime
	var state: VNGameState = _ctx.state
	var state_name: String = VNRuntime.State.keys()[rt.state_id] if rt.state_id >= 0 and rt.state_id < VNRuntime.State.size() else "?"
	var flags_text: String = JSON.stringify(state.flags)
	if flags_text.length() > 90:
		flags_text = flags_text.substr(0, 87) + "..."
	var chars: Array = []
	for cid in state.stage.get("chars", {}):
		chars.append("%s:%s" % [str(cid), str(state.stage["chars"][cid].get("pose", ""))])
	var lines: Array[String] = []
	lines.append("VNKit Debug  ·  F1 to hide  ·  %.0f FPS" % _fps_smoothed)
	lines.append("script: %s   pc: %d   state: %s" % [state.script_id, state.pc, state_name])
	lines.append("wait: %s @ %d   chapter: %s" % [str(state.wait.get("kind", "")), int(state.wait.get("pc", -1)), state.chapter])
	lines.append("locale: %s   playtime: %.1fs   screen: %s" % [_ctx.loc.get_locale(), state.playtime, str(_ctx.flow.screen)])
	lines.append("flags: %s" % flags_text)
	lines.append("stage: bg=%s  cg=%s  chars=[%s]  movie=%s" % [str(state.stage.get("bg", "")), str(state.stage.get("cg", "")), ", ".join(chars), str(state.stage.get("movie", ""))])
	lines.append("audio: bgm=%s  loop=%s   missing assets: %d" % [str(state.audio.get("bgm", "")), str(state.audio.get("bgm_loop", true)), _ctx.assets.missing_keys.size()])
	var ins: Dictionary = rt.waiting_instruction()
	if not ins.is_empty():
		var summary: String = str(ins.get("op", ""))
		if ins.has("text"):
			summary += " " + str(ins.get("text", ""))
		if ins.has("id"):
			summary += " " + str(ins.get("id", ""))
		lines.append("waiting on: %s" % summary)
	lines.append("── events ──")
	var start: int = maxi(0, _events.size() - MAX_EVENTS)
	for i in range(start, _events.size()):
		lines.append(_events[i])
	_label.text = "\n".join(lines)


func _log(event: String) -> void:
	_events.append(event)
	while _events.size() > 40:
		_events.pop_front()


func _connect_bus() -> void:
	var bus: VNEventBus = _ctx.bus
	bus.script_started.connect(func(id: StringName, label: StringName): _log("start %s@%s" % [str(id), str(label)]))
	bus.script_finished.connect(func(id: StringName): _log("finish %s" % str(id)))
	bus.script_switched.connect(func(id: StringName): _log("script -> %s" % str(id)))
	bus.chapter_changed.connect(func(text_id: String, _title: String): _log("chapter %s" % text_id))
	bus.say_shown.connect(func(line: VNSayLine): _log("say %s (%s)" % [line.text_id, line.speaker_id]))
	bus.text_cleared.connect(func(): _log("text_clear"))
	bus.choices_requested.connect(func(_prompt: String, items: Array): _log("choices x%d" % items.size()))
	bus.choice_resolved.connect(func(index: int, target: String): _log("choice %d -> %s" % [index, target]))
	bus.bg_changed.connect(func(id: String, _t: String, _d: float): _log("bg %s" % id))
	bus.cg_shown.connect(func(id: String, _t: String, _d: float): _log("cg %s" % id))
	bus.bgm_changed.connect(func(id: String, _loop: bool): _log("bgm %s" % (id if id != "" else "(stop)")))
	bus.plugin_requested.connect(func(id: String, _args: Dictionary, _var: String): _log("plugin %s" % id))
	bus.plugin_completed.connect(func(id: String, result: Variant): _log("plugin done %s -> %s" % [id, str(result)]))
	bus.saved.connect(func(slot: int): _log("saved slot %d" % slot))
	bus.loaded.connect(func(slot: int): _log("loaded slot %d" % slot))
	bus.screen_changed.connect(func(screen: StringName): _log("screen -> %s" % str(screen)))
	bus.locale_changed.connect(func(locale: String): _log("locale -> %s" % locale))


func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.position = Vector2(14, 14)
	_panel.custom_minimum_size = Vector2(560, 0)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_theme_stylebox_override("panel", VNTheme.flat(Color(0.03, 0.035, 0.09, 0.86), Color(0.61, 0.55, 1.0, 0.35), 10, 1, Vector4(14, 10, 14, 10)))
	add_child(_panel)
	_label = Label.new()
	_label.add_theme_font_override("font", VNTheme.mono(400))
	_label.add_theme_font_size_override("font_size", 14)
	_label.add_theme_color_override("font_color", Color("#cfe3ff"))
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(_label)
