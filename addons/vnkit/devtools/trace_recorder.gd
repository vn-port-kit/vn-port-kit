class_name VNTraceRecorder
extends RefCounted
## Records semantic events from [VNEventBus] into a deterministic, JSON-friendly
## trace. Used by golden tests (record once, compare on every run) and handy for
## debugging adapters: the trace shows exactly which IR instructions the runtime
## executed without any UI involvement.

## Recorded events in emission order.
var events: Array[Dictionary] = []
## `true` between [method start] and [method stop].
var recording: bool = false

var _ctx_ref: WeakRef = null
var _connected: bool = false


## Attaches the recorder to [param ctx] (call [method start] to begin recording).
## The context is held weakly so the recorder never creates a reference cycle
## with the event bus it subscribes to.
func attach(ctx: VNContext) -> void:
	_ctx_ref = weakref(ctx)
	_connected = false


## Clears the trace and starts recording events.
func start() -> void:
	events.clear()
	recording = true
	if _ctx_ref != null and not _connected:
		var ctx: VNContext = _ctx_ref.get_ref() as VNContext
		if ctx != null:
			_connect_bus(ctx.bus)
			_connected = true


## Stops recording (events are kept).
func stop() -> void:
	recording = false


## Returns the recorded trace as an array of dictionaries (safe to serialise).
func to_array() -> Array:
	return events.duplicate(true)


## Serialises the trace to pretty-printed JSON.
func to_json() -> String:
	return JSON.stringify(events, "  ")


## Returns only the event type names, in order (compact golden comparison).
func types() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for e in events:
		out.append(str(e.get("type", "")))
	return out


func _push(event: Dictionary) -> void:
	if recording:
		events.append(event)


func _connect_bus(bus: VNEventBus) -> void:
	bus.script_started.connect(func(id: StringName, label: StringName): _push({"type": "script_started", "script": str(id), "label": str(label)}))
	bus.script_finished.connect(func(id: StringName): _push({"type": "script_finished", "script": str(id)}))
	bus.script_switched.connect(func(id: StringName): _push({"type": "script_switched", "script": str(id)}))
	bus.chapter_changed.connect(func(text_id: String, title: String): _push({"type": "chapter", "text": text_id, "title": title}))
	bus.say_shown.connect(func(line: VNSayLine): _push({
		"type": "say", "text": line.text_id, "speaker": line.speaker_id, "plain": line.plain,
		"voice": line.voice_id, "was_read": line.was_read, "locale": line.locale,
	}))
	bus.text_cleared.connect(func(): _push({"type": "text_clear"}))
	bus.choices_requested.connect(func(prompt: String, items: Array[VNChoiceItem]):
		var opts: Array = []
		for item in items:
			opts.append({"index": item.index, "text": item.text_id, "plain": item.plain, "target": item.target})
		_push({"type": "choices", "prompt": prompt, "options": opts})
	)
	bus.choice_resolved.connect(func(index: int, target: String): _push({"type": "choice_resolved", "index": index, "target": target}))
	bus.bg_changed.connect(func(id: String, trans: String, dur: float): _push({"type": "bg", "id": id, "trans": trans, "dur": dur}))
	bus.char_shown.connect(func(char_id: String, pose: String, pos: Variant, layer: int, flip: bool, trans: String, dur: float):
		_push({"type": "char_show", "char": char_id, "pose": pose, "pos": pos, "layer": layer, "flip": flip, "trans": trans, "dur": dur})
	)
	bus.char_hidden.connect(func(char_id: String, trans: String, dur: float): _push({"type": "char_hide", "char": char_id, "trans": trans, "dur": dur}))
	bus.chars_hidden_all.connect(func(): _push({"type": "chars_hide_all"}))
	bus.cg_shown.connect(func(id: String, trans: String, dur: float): _push({"type": "cg_show", "id": id, "trans": trans, "dur": dur}))
	bus.cg_hidden.connect(func(trans: String, dur: float): _push({"type": "cg_hide", "trans": trans, "dur": dur}))
	bus.fx_requested.connect(func(fx_name: String, params: Dictionary): _push({"type": "fx", "name": fx_name, "params": params}))
	bus.transition_requested.connect(func(kind: String, dur: float): _push({"type": "transition", "kind": kind, "dur": dur}))
	bus.movie_requested.connect(func(id: String, loop: bool, skippable: bool): _push({"type": "movie", "id": id, "loop": loop, "skippable": skippable}))
	bus.bgm_changed.connect(func(id: String, loop: bool): _push({"type": "bgm", "id": id, "loop": loop}))
	bus.se_played.connect(func(id: String): _push({"type": "se", "id": id}))
	bus.voice_played.connect(func(id: String): _push({"type": "voice", "id": id}))
	bus.plugin_requested.connect(func(id: String, args: Dictionary, var_name: String): _push({"type": "plugin_requested", "id": id, "args": args, "var": var_name}))
	bus.plugin_completed.connect(func(id: String, result: Variant): _push({"type": "plugin_completed", "id": id, "result": result}))
	bus.stage_resynced.connect(func(stage: Dictionary): _push({
		"type": "stage_resynced", "bg": str(stage.get("bg", "")), "cg": str(stage.get("cg", "")),
		"chars": (stage.get("chars", {}) as Dictionary).keys(),
	}))
	bus.state_restored.connect(func(): _push({"type": "state_restored"}))
	bus.screen_changed.connect(func(screen: StringName): _push({"type": "screen", "screen": str(screen)}))
	bus.locale_changed.connect(func(locale: String): _push({"type": "locale", "locale": locale}))
	bus.saved.connect(func(slot: int): _push({"type": "saved", "slot": slot}))
	bus.loaded.connect(func(slot: int): _push({"type": "loaded", "slot": slot}))
