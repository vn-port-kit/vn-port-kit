class_name VNRuntime
extends RefCounted
## Executes compiled VN scripts (IR v1) and exposes semantic events via [VNEventBus].
##
## The runtime is completely UI-agnostic: it mutates [VNGameState], emits events on
## [member ctx.bus] and waits for intents (`advance`, `choice_selected`) or plugin
## completions. Presentation layers decide how a line is typed out, how long auto
## mode waits, what transitions look like, and so on.
##
## Execution is re-entrancy safe: intent methods may be called synchronously from
## inside event handlers (for example an immediate-skip UI) without double-stepping.

enum State { IDLE, RUNNING, WAIT_INPUT, WAIT_CHOICE, WAIT_TIMER, WAIT_PLUGIN, FINISHED, FAILED }

const _EMPTY_WAIT: Dictionary = {"kind": "", "pc": -1, "remaining": 0.0}

## Shared context (services and event bus).
var ctx: VNContext
## Live game state owned by [member ctx].
var state: VNGameState
## Currently loaded script (null while idle).
var current_script: VNScript = null
## Current execution state, one of [enum State].
var state_id: int = State.IDLE
## Options of the currently displayed choice (empty unless waiting for a choice).
var choice_items: Array[VNChoiceItem] = []

## Unique targets reached by the current strict smoke case, including visible choices.
var hits: Dictionary = {}

var _stepping: bool = false
var _waiting_pc: int = -1
var _timer_remaining: float = 0.0
var _plugin_id: String = ""
var _plugin_var: String = ""


func _init(p_ctx: VNContext) -> void:
	ctx = p_ctx
	state = p_ctx.state
	ctx.bus.movie_stopped.connect(_on_movie_stopped)


## Disconnects bus subscriptions and stops execution. Called by [method VNContext.dispose].
func dispose() -> void:
	stop()
	if ctx != null and ctx.bus != null and ctx.bus.movie_stopped.is_connected(_on_movie_stopped):
		ctx.bus.movie_stopped.disconnect(_on_movie_stopped)


## Returns `true` while a script is loaded (including waiting states).
func is_active() -> bool:
	return state_id not in [State.IDLE, State.FINISHED, State.FAILED]


## Returns `true` when the runtime waits for an `advance` intent.
func is_waiting_input() -> bool:
	return state_id == State.WAIT_INPUT


## Returns `true` when the runtime waits for a `choice_selected` intent.
func is_waiting_choice() -> bool:
	return state_id == State.WAIT_CHOICE


## Starts [param script_id] at [param label], resetting the game state.
## Returns `false` when the script or label does not exist.
func start(script_id: String = "", label: String = "") -> bool:
	if script_id == "":
		script_id = ctx.config.default_script
	if label == "":
		label = ctx.config.start_label
	var s: VNScript = ctx.scripts.load_script(script_id)
	if s == null:
		VNLog.error("VNRuntime: cannot start unknown or invalid script '%s'" % script_id)
		return false
	var start_pc: int = s.label_index(label)
	if start_pc < 0:
		VNLog.error("VNRuntime: label '%s' not found in script '%s'" % [label, script_id])
		return false

	# Reset state and RNG so every new game starts from an identical baseline.
	ctx.state.reset(script_id)
	ctx.rng.seed_rng(ctx.initial_seed)
	ctx.state.rng_state = ctx.rng.state
	current_script = s
	state.pc = start_pc
	choice_items = []
	_waiting_pc = -1
	state_id = State.RUNNING
	ctx.bus.script_started.emit(StringName(script_id), StringName(label))
	_run()
	return state_id != State.FAILED


## Stops execution and unloads the current script.
func stop() -> void:
	state_id = State.IDLE
	current_script = null
	choice_items = []
	_waiting_pc = -1
	state.wait = _EMPTY_WAIT.duplicate()


## Advances play time and timers. Called every frame by the `VN` autoload.
func tick(delta: float) -> void:
	if delta <= 0.0 or not is_active():
		return
	state.playtime += delta
	if state_id == State.WAIT_TIMER:
		_timer_remaining -= delta
		state.wait["remaining"] = maxf(_timer_remaining, 0.0)
		if _timer_remaining <= 0.0:
			_timer_remaining = 0.0
			state.wait = _EMPTY_WAIT.duplicate()
			state_id = State.RUNNING
			_run()


## Sends a player intent to the runtime.
##
## Supported intents:
## - `advance` (no args): finish the current line (marks it as read and continues).
## - `choice_selected` (`{"index": int}`): pick a visible choice option.
##
## Returns `true` when the intent was accepted.
func send_intent(intent: StringName, args: Dictionary = {}) -> bool:
	match intent:
		&"advance":
			return _on_advance()
		&"choice_selected":
			return _on_choice_selected(int(args.get("index", -1)))
	VNLog.warn("VNRuntime: unknown intent '%s'" % str(intent))
	return false


## Completes a pending `plugin` instruction. [param result] is stored in the
## instruction's `var` flag when one is declared (and the result is not null).
func complete_plugin(result: Variant = null) -> bool:
	if state_id != State.WAIT_PLUGIN:
		VNLog.warn("VNRuntime: complete_plugin() called while not waiting for a plugin")
		return false
	if _plugin_var != "" and result != null:
		apply_set(_plugin_var, "=", result)
	var pid: String = _plugin_id
	_plugin_id = ""
	_plugin_var = ""
	state.wait = _EMPTY_WAIT.duplicate()
	state_id = State.RUNNING
	ctx.bus.plugin_completed.emit(pid, result)
	_run()
	return true


## Returns a deep copy of the state ready to be written to a save slot.
func snapshot() -> Dictionary:
	state.rng_state = ctx.rng.state
	return state.to_dict()


## Restores a session from a save dictionary and resynchronises presentation.
##
## Emits `stage_resynced` (so the stage can be rebuilt without replaying the
## script), syncs audio and re-emits the pending line, choice, timer or plugin.
func restore(state_dict: Dictionary) -> bool:
	ctx.state.from_dict(state_dict)
	state = ctx.state
	var s: VNScript = ctx.scripts.load_script(state.script_id)
	if s == null:
		VNLog.error("VNRuntime: save references unknown or invalid script '%s'" % state.script_id)
		return false
	current_script = s
	if state.rng_state != 0:
		ctx.rng.state = state.rng_state
	else:
		ctx.rng.seed_rng(ctx.initial_seed)
	choice_items = []
	_plugin_id = ""
	_plugin_var = ""
	_waiting_pc = int(state.wait.get("pc", -1))
	var kind: String = str(state.wait.get("kind", ""))

	# Rebuild presentation state from the snapshot first.
	ctx.bus.stage_resynced.emit(state.stage.duplicate(true))
	if ctx.audio != null:
		ctx.audio.sync_from_state(state.audio)

	match kind:
		"input":
			var ins: Dictionary = current_script.instruction_at(_waiting_pc)
			if ins.is_empty() or str(ins.get("op", "")) != "say":
				VNLog.error("VNRuntime: save points at invalid say instruction %d" % _waiting_pc)
				state.wait = _EMPTY_WAIT.duplicate()
				state_id = State.RUNNING
				ctx.bus.state_restored.emit()
				_run()
				return true
			state_id = State.WAIT_INPUT
			ctx.bus.state_restored.emit()
			var line: VNSayLine = build_say_line(ins)
			_play_voice(line)
			ctx.bus.say_shown.emit(line)
		"choice":
			var ins: Dictionary = current_script.instruction_at(_waiting_pc)
			if ins.is_empty() or str(ins.get("op", "")) != "choice":
				VNLog.error("VNRuntime: save points at invalid choice instruction %d" % _waiting_pc)
				state.wait = _EMPTY_WAIT.duplicate()
				state_id = State.RUNNING
				ctx.bus.state_restored.emit()
				_run()
				return true
			ctx.bus.state_restored.emit()
			# If no option is visible any more (flags changed since saving), the
			# choice is skipped and execution continues from the saved pc.
			state_id = State.RUNNING
			_begin_choice(ins, _waiting_pc)
			if state_id == State.RUNNING:
				_run()
		"timer":
			_timer_remaining = maxf(float(state.wait.get("remaining", 0.0)), 0.0)
			state_id = State.WAIT_TIMER
			ctx.bus.state_restored.emit()
		"plugin":
			var ins: Dictionary = current_script.instruction_at(_waiting_pc)
			if ins.is_empty() or str(ins.get("op", "")) != "plugin":
				VNLog.error("VNRuntime: save points at invalid plugin instruction %d" % _waiting_pc)
				state.wait = _EMPTY_WAIT.duplicate()
				state_id = State.RUNNING
				ctx.bus.state_restored.emit()
				_run()
				return true
			state_id = State.WAIT_PLUGIN
			_plugin_id = str(ins.get("id", ""))
			_plugin_var = str(ins.get("var", ""))
			ctx.bus.state_restored.emit()
			_dispatch_plugin(_plugin_id, _plugin_args(ins), _plugin_var)
		_:
			state_id = State.RUNNING
			ctx.bus.state_restored.emit()
			_run()
	return true


## Builds the resolved [VNSayLine] for a `say` instruction in the active locale.
func build_say_line(ins: Dictionary) -> VNSayLine:
	var line := VNSayLine.new()
	line.text_id = str(ins.get("text", ""))
	line.speaker_id = str(ins.get("speaker", ""))
	line.voice_id = str(ins.get("voice", ""))
	var loc: VNLocalization = ctx.loc
	line.locale = loc.get_locale()
	line.speaker_name = loc.speaker_name(line.speaker_id) if line.speaker_id != "" else ""
	line.speaker_color = loc.speaker_color(line.speaker_id)
	var resolved: String = VNText.resolve(loc.text(line.text_id), ctx.variables())
	line.markup = resolved
	line.bbcode = VNText.to_bbcode(resolved)
	line.plain = VNText.plain_text(resolved)
	line.typing = VNText.typing_plan(resolved)
	line.was_read = ctx.profile.is_read(line.text_id)
	return line


## Returns the instruction the runtime is currently waiting on (empty when running).
func waiting_instruction() -> Dictionary:
	if current_script == null or _waiting_pc < 0:
		return {}
	return current_script.instruction_at(_waiting_pc)


# --- Execution loop ----------------------------------------------------------

func _run() -> void:
	# Nested resume requests (intents sent from inside event handlers) are picked up
	# by the outer loop, which keeps stepping while the state is RUNNING.
	if _stepping:
		return
	_stepping = true
	var guard: int = 0
	while state_id == State.RUNNING:
		guard += 1
		if guard > 1000000:
			_fail("instruction guard exceeded (infinite loop without waits?)")
			break
		if current_script == null or state.pc < 0 or state.pc >= current_script.instructions.size():
			if ctx.strict_checks:
				_fail("no explicit ending at instruction %d" % state.pc)
			else:
				_finish()
			break
		var pc: int = state.pc
		var ins: Dictionary = current_script.instructions[pc]
		state.pc = pc + 1
		if ctx.strict_checks:
			hits["ir:%s:%d" % [state.script_id, pc]] = true
		_execute(ins, pc)
	_stepping = false


func _execute(ins: Dictionary, pc: int) -> void:
	var op: String = str(ins.get("op", ""))
	match op:
		"nop":
			pass
		"label":
			ctx.bus.label_reached.emit(StringName(str(ins.get("name", ""))))
		"jump":
			_do_jump(ins)
		"call":
			var idx: int = current_script.label_index(str(ins.get("target", "")))
			if idx < 0:
				_fail("call target label '%s' not found" % str(ins.get("target", "")))
				return
			state.call_stack.append(state.pc)
			state.pc = idx
		"ret":
			if state.call_stack.is_empty():
				VNLog.warn("VNRuntime: 'ret' with an empty call stack; finishing script")
				_finish()
				return
			state.pc = state.call_stack.pop_back()
		"if":
			if VNCondition.evaluate(str(ins.get("cond", "")), _eval_flags()):
				var idx: int = current_script.label_index(str(ins.get("target", "")))
				if idx < 0:
					_fail("if target label '%s' not found" % str(ins.get("target", "")))
					return
				state.pc = idx
		"set":
			apply_set(str(ins.get("var", "")), str(ins.get("operator", "=")), ins.get("value", null))
		"choice":
			_begin_choice(ins, pc)
		"say":
			_begin_say(ins, pc)
		"text_clear":
			ctx.bus.text_cleared.emit()
		"wait":
			_timer_remaining = float(ins.get("sec", 0.0))
			if _timer_remaining <= 0.0:
				return
			state_id = State.WAIT_TIMER
			_waiting_pc = pc
			state.wait = {"kind": "timer", "pc": pc, "remaining": _timer_remaining}
		"chapter":
			var text_id: String = str(ins.get("text", ""))
			if ctx.strict_checks:
				hits["text:" + text_id] = true
			state.chapter = text_id
			var title: String = VNText.plain_text(VNText.resolve(ctx.loc.text(text_id), ctx.variables()))
			ctx.bus.chapter_changed.emit(text_id, title)
		"plugin":
			_begin_plugin(ins, pc)
		"end":
			_finish()
		"bg":
			var id: String = str(ins.get("id", ""))
			state.stage["bg"] = id
			ctx.bus.bg_changed.emit(id, str(ins.get("trans", "fade")), float(ins.get("dur", 0.35)))
		"char_show":
			var cid: String = str(ins.get("char", ""))
			var pose: String = str(ins.get("pose", ""))
			var pos: Variant = ins.get("pos", "center")
			var layer: int = int(ins.get("layer", 0))
			var flip: bool = bool(ins.get("flip", false))
			state.stage["chars"][cid] = {"pose": pose, "pos": pos, "layer": layer, "flip": flip}
			ctx.bus.char_shown.emit(cid, pose, pos, layer, flip, str(ins.get("trans", "fade")), float(ins.get("dur", 0.2)))
		"char_hide":
			var cid: String = str(ins.get("char", ""))
			state.stage["chars"].erase(cid)
			ctx.bus.char_hidden.emit(cid, str(ins.get("trans", "fade")), float(ins.get("dur", 0.2)))
		"char_hide_all":
			state.stage["chars"] = {}
			ctx.bus.chars_hidden_all.emit()
		"cg_show":
			var id: String = str(ins.get("id", ""))
			state.stage["cg"] = id
			ctx.profile.unlock_cg(id)
			ctx.bus.cg_shown.emit(id, str(ins.get("trans", "fade")), float(ins.get("dur", 0.4)))
		"cg_hide":
			state.stage["cg"] = ""
			ctx.bus.cg_hidden.emit(str(ins.get("trans", "fade")), float(ins.get("dur", 0.3)))
		"fx":
			var fx_name: String = str(ins.get("name", ""))
			var params: Dictionary = {}
			if ins.get("params") is Dictionary:
				params = (ins["params"] as Dictionary).duplicate(true)
			var persist: bool = bool(params.get("persist", false))
			if fx_name == "fade_in":
				state.stage["fx"].erase("fade_out")
			elif fx_name == "clear":
				var target_fx: String = str(params.get("target", ""))
				if target_fx != "":
					state.stage["fx"].erase(target_fx)
				else:
					state.stage["fx"].clear()
			elif fx_name in ["shake", "flash"] and not persist:
				# One-shot visual effects should not stick in save snapshots forever.
				pass
			else:
				state.stage["fx"][fx_name] = params
			ctx.bus.fx_requested.emit(fx_name, params)
		"transition":
			var trans_kind: String = str(ins.get("kind", "fade"))
			var trans_dur: float = float(ins.get("dur", 0.3))
			if trans_kind == "fade_out":
				state.stage["fx"]["fade_out"] = {"dur": trans_dur}
			elif trans_kind in ["fade_in", "cut"]:
				state.stage["fx"].erase("fade_out")
			ctx.bus.transition_requested.emit(trans_kind, trans_dur)
		"movie":
			var mid: String = str(ins.get("id", ""))
			var mloop: bool = bool(ins.get("loop", false))
			state.stage["movie"] = mid
			if mloop:
				state.stage["movie_loop"] = true
			else:
				state.stage.erase("movie_loop")
			ctx.bus.movie_requested.emit(mid, mloop, bool(ins.get("skippable", true)))
		"bgm":
			var bid: String = str(ins.get("id", ""))
			var loop: bool = bool(ins.get("loop", true))
			var fade: float = float(ins.get("fade", 0.5))
			var vol: float = float(ins.get("vol", 1.0))
			state.audio = {"bgm": bid, "bgm_loop": loop, "bgm_vol": vol}
			ctx.profile.unlock_bgm(bid)
			if ctx.audio != null:
				ctx.audio.play_bgm(bid, loop, fade, vol)
			ctx.bus.bgm_changed.emit(bid, loop)
		"bgm_stop":
			var fade: float = float(ins.get("fade", 0.5))
			state.audio["bgm"] = ""
			if ctx.audio != null:
				ctx.audio.stop_bgm(fade)
			ctx.bus.bgm_changed.emit("", false)
		"se":
			var sid: String = str(ins.get("id", ""))
			if ctx.audio != null:
				ctx.audio.play_se(sid, float(ins.get("vol", 1.0)))
			ctx.bus.se_played.emit(sid)
		_:
			VNLog.warn("VNRuntime: ignoring unknown op '%s' at pc %d" % [op, pc])


func _begin_say(ins: Dictionary, pc: int) -> void:
	var line: VNSayLine = build_say_line(ins)
	if ctx.strict_checks:
		hits["text:" + line.text_id] = true
	var vars_snapshot: Dictionary = ctx.flag_variables_for(ctx.loc.text(line.text_id))
	state.add_backlog(line.speaker_id, line.text_id, line.voice_id, vars_snapshot)
	ctx.bus.backlog_changed.emit()
	state_id = State.WAIT_INPUT
	_waiting_pc = pc
	state.wait = {"kind": "input", "pc": pc, "remaining": 0.0}
	_play_voice(line)
	ctx.bus.say_shown.emit(line)


func _begin_choice(ins: Dictionary, pc: int) -> void:
	# Resolve visible options (conditions are evaluated against current flags).
	var items: Array[VNChoiceItem] = []
	var eval_flags: Dictionary = _eval_flags()
	var raw_options: Variant = ins.get("options", [])
	if raw_options is Array:
		for raw_opt in (raw_options as Array):
			if not (raw_opt is Dictionary):
				continue
			var opt: Dictionary = raw_opt
			var cond: String = str(opt.get("cond", ""))
			if cond != "" and not VNCondition.evaluate(cond, eval_flags):
				continue
			var item := VNChoiceItem.new()
			item.index = items.size()
			item.text_id = str(opt.get("text", ""))
			item.target = str(opt.get("target", ""))
			item.cond = cond
			var set_info: Variant = opt.get("set", null)
			if set_info is Dictionary:
				item.set_var = str((set_info as Dictionary).get("var", ""))
				item.set_op = str((set_info as Dictionary).get("operator", "="))
				item.set_value = (set_info as Dictionary).get("value", null)
			var resolved: String = VNText.resolve(ctx.loc.text(item.text_id), ctx.variables())
			item.markup = resolved
			item.plain = VNText.plain_text(resolved)
			items.append(item)
	if items.is_empty():
		if ctx.strict_checks:
			_fail("no selectable options at instruction %d" % pc)
			return
		VNLog.warn("VNRuntime: choice at pc %d has no selectable options; skipping" % pc)
		choice_items = []
		_waiting_pc = -1
		state.wait = _EMPTY_WAIT.duplicate()
		return
	choice_items = items
	state_id = State.WAIT_CHOICE
	_waiting_pc = pc
	state.wait = {"kind": "choice", "pc": pc, "remaining": 0.0}
	var prompt: String = ""
	var prompt_id: String = str(ins.get("prompt", ""))
	if prompt_id != "":
		prompt = VNText.plain_text(VNText.resolve(ctx.loc.text(prompt_id), ctx.variables()))
	if ctx.strict_checks:
		for item in items:
			hits["text:" + item.text_id] = true
		if prompt_id != "":
			hits["text:" + prompt_id] = true
	ctx.bus.choices_requested.emit(prompt, items.duplicate())


func _begin_plugin(ins: Dictionary, pc: int) -> void:
	state_id = State.WAIT_PLUGIN
	_waiting_pc = pc
	state.wait = {"kind": "plugin", "pc": pc, "remaining": 0.0}
	_plugin_id = str(ins.get("id", ""))
	_plugin_var = str(ins.get("var", ""))
	ctx.bus.plugin_requested.emit(_plugin_id, _plugin_args(ins), _plugin_var)
	# A listener may already have completed the plugin synchronously.
	if state_id == State.WAIT_PLUGIN:
		_dispatch_plugin(_plugin_id, _plugin_args(ins), _plugin_var)


func _dispatch_plugin(id: String, args: Dictionary, _var_name: String) -> void:
	var handler: Variant = ctx.plugins.get(id, null)
	if ctx.strict_checks and (not (handler is Callable) or not handler.is_valid()):
		_fail("missing handler for plugin '%s'" % id)
		return
	if handler == null:
		VNLog.warn("VNRuntime: no handler registered for plugin '%s'; completing with null" % id)
		complete_plugin(null)
		return
	if handler is Callable:
		(handler as Callable).call(args)
	else:
		VNLog.error("VNRuntime: plugin handler for '%s' is not a Callable" % id)
		complete_plugin(null)


func _plugin_args(ins: Dictionary) -> Dictionary:
	if ins.get("args") is Dictionary:
		return (ins["args"] as Dictionary).duplicate(true)
	return {}


func _on_advance() -> bool:
	if state_id != State.WAIT_INPUT:
		return false
	var ins: Dictionary = waiting_instruction()
	if not ins.is_empty():
		ctx.profile.mark_read(str(ins.get("text", "")))
	state.wait = _EMPTY_WAIT.duplicate()
	_waiting_pc = -1
	state_id = State.RUNNING
	_run()
	return true


func _on_choice_selected(index: int) -> bool:
	if state_id != State.WAIT_CHOICE:
		return false
	var picked: VNChoiceItem = null
	for item in choice_items:
		if item.index == index:
			picked = item
			break
	if picked == null:
		VNLog.warn("VNRuntime: choice index %d is out of range" % index)
		return false
	var target: String = picked.target
	if picked.set_var != "":
		apply_set(picked.set_var, picked.set_op, picked.set_value)
	var idx: int = current_script.label_index(target)
	if idx < 0:
		_fail("choice target label '%s' not found" % target)
		return true
	choice_items = []
	_waiting_pc = -1
	state.wait = _EMPTY_WAIT.duplicate()
	state.pc = idx
	state_id = State.RUNNING
	ctx.bus.choice_resolved.emit(index, target)
	_run()
	return true


func _do_jump(ins: Dictionary) -> void:
	var target: String = str(ins.get("target", ""))
	var target_script: String = str(ins.get("script", state.script_id))
	if target_script != state.script_id:
		var s: VNScript = ctx.scripts.load_script(target_script)
		if s == null:
			_fail("jump target script '%s' not found" % target_script)
			return
		current_script = s
		state.script_id = target_script
		# Return addresses belong to the previous script; a cross-script jump
		# cannot return into it.
		state.call_stack.clear()
		ctx.bus.script_switched.emit(StringName(target_script))
	var idx: int = current_script.label_index(target)
	if idx < 0:
		_fail("jump target label '%s' not found in script '%s'" % [target, state.script_id])
		return
	state.pc = idx


## Applies a `set` operation to [param var_name].
## Names prefixed with `sf.` persist in [member VNProfile.flags] across playthroughs;
## all other names mutate the session's [member VNGameState.flags].
func apply_set(var_name: String, op: String, value: Variant) -> void:
	if var_name == "":
		return
	if var_name.begins_with("sf.") and ctx != null and ctx.profile != null:
		var skey: String = var_name.substr(3)
		if skey == "":
			return
		match op:
			"=":
				ctx.profile.set_flag(skey, value)
			"+=":
				ctx.profile.set_flag(skey, _num_add(ctx.profile.get_flag(skey, 0), value))
			"-=":
				ctx.profile.set_flag(skey, _num_sub(ctx.profile.get_flag(skey, 0), value))
			_:
				VNLog.warn("VNRuntime: unknown set operator '%s'" % op)
		return
	match op:
		"=":
			state.flags[var_name] = value
		"+=":
			state.flags[var_name] = _num_add(state.flags.get(var_name, 0), value)
		"-=":
			state.flags[var_name] = _num_sub(state.flags.get(var_name, 0), value)
		_:
			VNLog.warn("VNRuntime: unknown set operator '%s'" % op)


func _eval_flags() -> Dictionary:
	if ctx == null or ctx.profile == null or ctx.profile.flags.is_empty():
		return state.flags
	var merged: Dictionary = state.flags.duplicate()
	for key in ctx.profile.flags:
		merged["sf." + str(key)] = ctx.profile.flags[key]
	return merged


func _on_movie_stopped() -> void:
	if state != null and state.stage is Dictionary:
		state.stage["movie"] = ""
		state.stage.erase("movie_loop")


func _play_voice(line: VNSayLine) -> void:
	if line.voice_id == "":
		return
	if ctx.audio != null:
		ctx.audio.play_voice(line.voice_id)
	ctx.bus.voice_played.emit(line.voice_id)


func _fail(message: String) -> void:
	VNLog.error("VNRuntime: " + message)
	state_id = State.FAILED
	choice_items = []
	_waiting_pc = -1
	state.wait = _EMPTY_WAIT.duplicate()
	ctx.bus.script_failed.emit(message)


func _finish() -> void:
	state_id = State.FINISHED
	choice_items = []
	_waiting_pc = -1
	state.wait = _EMPTY_WAIT.duplicate()
	ctx.bus.script_finished.emit(StringName(state.script_id))


static func _num_add(a: Variant, b: Variant) -> Variant:
	if (typeof(a) == TYPE_INT or typeof(a) == TYPE_FLOAT) and (typeof(b) == TYPE_INT or typeof(b) == TYPE_FLOAT):
		if typeof(a) == TYPE_INT and typeof(b) == TYPE_INT:
			return int(a) + int(b)
		return float(a) + float(b)
	if (typeof(a) == TYPE_STRING or typeof(a) == TYPE_STRING_NAME) and (typeof(b) == TYPE_STRING or typeof(b) == TYPE_STRING_NAME):
		return str(a) + str(b)
	return b


static func _num_sub(a: Variant, b: Variant) -> Variant:
	if (typeof(a) == TYPE_INT or typeof(a) == TYPE_FLOAT) and (typeof(b) == TYPE_INT or typeof(b) == TYPE_FLOAT):
		if typeof(a) == TYPE_INT and typeof(b) == TYPE_INT:
			return int(a) - int(b)
		return float(a) - float(b)
	return a
