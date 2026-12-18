extends Node
## Runs named observations against the same world and services as the exported title.
## Expected values stay outside the scene. Only the case input is given to the game.

var _trace := VNTraceRecorder.new()


func run(config: VNConfig, ctx: VNContext, world: Node) -> void:
	var cases: Variant = {"default": {"expect": {"screen": "title"}}}
	if config.checks_path != "":
		cases = VNStorage.read_json(config.checks_path)
	elif not config.uses_ir():
		_finish(false, "missing checks_path")
		return
	if not (cases is Dictionary) or cases.is_empty():
		_finish(false, "empty or invalid checks file")
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--case="):
			var selected := arg.trim_prefix("--case=")
			if not cases.has(selected):
				_finish(false, "unknown case: " + selected)
				return
			cases = {selected: cases[selected]}
	if config.uses_ir():
		_trace.attach(ctx)
	elif world == null or not world.has_method("port_smoke"):
		_finish(false, "missing port_smoke(input)")
		return
	for case_name in cases:
		get_node("/root/VN").case_timeout.start(180.0)
		if config.uses_ir():
			ctx.runtime.hits.clear()
			ctx.profile.reset_all()
			for slot in ctx.save.slot_ids():
				if FileAccess.file_exists(ctx.save.save_path(slot)):
					ctx.save.delete_slot(slot)
		await get_tree().process_frame
		var case: Variant = cases[case_name]
		if not (case is Dictionary) or not (case.get("input", {}) is Dictionary) or not (case.get("expect") is Dictionary) or case.expect.is_empty():
			_finish(false, "invalid case: " + str(case_name))
			return
		var inputs: Dictionary = case.get("input", {})
		var actual: Variant
		if config.uses_ir():
			actual = await _play(ctx, inputs, config.checks_path != "", case.expect.has("events"))
		else:
			actual = await world.call("port_smoke", inputs.duplicate(true))
		await get_tree().process_frame
		var error := compare(case.expect, actual)
		if ctx != null and (not ctx.assets.missing_keys.is_empty() or not ctx.loc.missing_ids().is_empty()):
			error = "missing resources %s or texts %s" % [ctx.assets.missing_keys, ctx.loc.missing_ids()]
		if error != "" or VNLog.error_count > 0:
			_finish(false, "%s: %s (errors=%d)" % [case_name, error, VNLog.error_count])
			return
		var hits: Array = ctx.runtime.hits.keys() if config.uses_ir() else []
		print("VNKit coverage: ", JSON.stringify({"case": case_name, "hits": hits}))
		print("VNKit case OK: ", case_name)
	if ctx != null and ctx.audio != null:
		ctx.audio.stop_all()
	await get_tree().create_timer(0.15, true, false, true).timeout
	_finish(VNLog.error_count == 0, "%d cases" % cases.size())


static func compare(expected: Dictionary, actual: Variant) -> String:
	if not (actual is Dictionary) or actual.is_empty() or expected.is_empty():
		return "no observations or expectations"
	for key in expected:
		if not actual.has(key):
			return "missing observation: " + str(key)
		# Normalise Godot integers to JSON numbers, including nested flags and traces.
		if _canonical(expected[key]) != _canonical(actual[key]):
			return "%s expected %s, got %s" % [key, expected[key], actual[key]]
	return ""


static func _canonical(value: Variant) -> String:
	return JSON.stringify(JSON.parse_string(JSON.stringify(value)))


func _play(ctx: VNContext, inputs: Dictionary, scripted: bool, record: bool) -> Dictionary:
	var choices: Variant = inputs.get("choices", [])
	if not (choices is Array) or not ctx.loc.set_locale(inputs.get("locale", ctx.config.default_locale)):
		return {}
	if record:
		_trace.start()
	if inputs.has("checkpoint"):
		var checkpoint: Variant = inputs.checkpoint
		if not (checkpoint is Dictionary) or not checkpoint.has_all(["script_id", "pc", "wait"]):
			return {}
		if not ctx.save.save_slot(1, checkpoint) or not ctx.flow.load_slot(1):
			return {}
	elif not ctx.flow.new_game():
		return {}
	var selected := 0
	var plugin_frames := 0
	var lines: Array = []
	while ctx.runtime.is_active():
		match ctx.runtime.state_id:
			VNRuntime.State.WAIT_INPUT:
				lines.append(ctx.runtime.waiting_instruction().get("text"))
				ctx.runtime.send_intent(&"advance")
			VNRuntime.State.WAIT_CHOICE:
				if scripted and selected >= choices.size():
					VNLog.error("missing choice at index %d" % selected)
					return {}
				var index := int(choices[selected]) if scripted else 0
				if not ctx.runtime.send_intent(&"choice_selected", {"index": index}):
					return {}
				selected += 1
			VNRuntime.State.WAIT_TIMER:
				ctx.runtime.tick(ctx.state.wait.remaining)
			VNRuntime.State.WAIT_PLUGIN:
				plugin_frames += 1
				if plugin_frames > 600:
					VNLog.error("plugin timeout: " + str(ctx.runtime.waiting_instruction()))
					return {}
		if ctx.runtime.state_id != VNRuntime.State.WAIT_PLUGIN:
			plugin_frames = 0
		await get_tree().process_frame
	_trace.stop()
	if ctx.runtime.state_id != VNRuntime.State.FINISHED or ctx.flow.screen != VNFlow.SCREEN_TITLE:
		return {}
	if scripted and choices.size() != selected:
		VNLog.error("unused choices: %d" % (choices.size() - selected))
		return {}
	return {"screen": str(ctx.flow.screen), "script": ctx.state.script_id, "lines": lines,
		"flags": ctx.state.flags, "events": _trace.events, "stage": ctx.state.stage}


func _finish(ok: bool, detail: String) -> void:
	print("VNKit smoke test: %s (%s)" % ["OK" if ok else "FAILED", detail])
	get_tree().quit(0 if ok else 1)
