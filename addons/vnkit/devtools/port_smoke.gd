extends Node
## Runs named observations against the same world and services as the exported title.
## Expected values stay outside the scene. Only the case input is given to the game.
##
## When launched with `--capture-dir=<dir>` (in a GPU window, not `--headless`),
## also saves deterministic PNG screenshots for the title screen and requested
## case checkpoints alongside `captures.json`.

var _trace := VNTraceRecorder.new()
var _capture_dir: String = ""
var _captures: Array[Dictionary] = []


func run(config: VNConfig, ctx: VNContext, world: Node) -> void:
	var vn: Node = get_node("/root/VN")
	_capture_dir = str(vn.get("capture_dir"))
	if _capture_dir != "":
		if DisplayServer.get_name() == "headless":
			_finish(false, "--capture-dir requires a GPU window, not --headless")
			return
		DirAccess.make_dir_recursive_absolute(_capture_dir)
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
		if _capture_dir != "":
			await _capture_png("title", "title", ctx.loc.get_locale())
	elif world == null or not world.has_method("port_smoke"):
		_finish(false, "missing port_smoke(input)")
		return
	for case_name in cases:
		vn.case_timeout.start(180.0)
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
		var custom_hits: Array[String] = []
		if config.uses_ir():
			actual = await _play(ctx, str(case_name), inputs, config.checks_path != "", case.expect.has("events"))
		else:
			actual = await world.call("port_smoke", inputs.duplicate(true))
			if actual is Dictionary and (actual as Dictionary).has("_hits"):
				var raw_hits: Variant = (actual as Dictionary)["_hits"]
				if raw_hits is Array:
					for h in (raw_hits as Array):
						var s: String = str(h).strip_edges()
						if s != "":
							custom_hits.append("hit:" + s)
			if _capture_dir != "":
				var loc: String = ctx.loc.get_locale() if ctx != null and ctx.loc != null else config.default_locale
				if world.has_method("port_capture"):
					await world.call("port_capture", _capture_dir, str(case_name))
				await _capture_png(str(case_name), "case:" + str(case_name), loc)
		await get_tree().process_frame
		var error := compare(case.expect, actual)
		if ctx != null and (not ctx.assets.missing_keys.is_empty() or not ctx.loc.missing_ids().is_empty()):
			error = "missing resources %s or texts %s" % [ctx.assets.missing_keys, ctx.loc.missing_ids()]
		if error != "" or VNLog.error_count > 0:
			_finish(false, "%s: %s (errors=%d)" % [case_name, error, VNLog.error_count])
			return
		var hits_map: Dictionary = {}
		if config.uses_ir():
			for key in ctx.runtime.hits.keys():
				hits_map[str(key)] = true
		for obs_key in case.expect.keys():
			hits_map["obs:%s:%s" % [str(case_name), str(obs_key)]] = true
		for hit_key in custom_hits:
			hits_map[hit_key] = true
		var hits: Array = hits_map.keys()
		hits.sort()
		print("VNKit coverage: ", JSON.stringify({"case": case_name, "hits": hits}))
		print("VNKit case OK: ", case_name)
	if _capture_dir != "":
		var manifest_path: String = _capture_dir.path_join("captures.json")
		VNStorage.write_json(manifest_path, {"captures": _captures}, true)
		print("VNKit captures: ", manifest_path, " (", _captures.size(), " pngs)")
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


func _play(ctx: VNContext, case_name: String, inputs: Dictionary, scripted: bool, record: bool) -> Dictionary:
	var choices: Variant = inputs.get("choices", [])
	var locale: String = str(inputs.get("locale", ctx.config.default_locale))
	if not (choices is Array) or not ctx.loc.set_locale(locale):
		return {}
	var requested_captures: Dictionary = {}
	var raw_captures: Variant = inputs.get("captures", [])
	if raw_captures is Array:
		for item in (raw_captures as Array):
			requested_captures[str(item)] = true
	if _capture_dir != "" and requested_captures.has("title"):
		await _capture_png("%s_title" % case_name, "title", locale)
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
	var captured_first_line: bool = false
	while ctx.runtime.is_active():
		match ctx.runtime.state_id:
			VNRuntime.State.WAIT_INPUT:
				var text_id: String = str(ctx.runtime.waiting_instruction().get("text", ""))
				lines.append(text_id)
				if _capture_dir != "":
					var want_line: bool = requested_captures.has("line:" + text_id) or (requested_captures.is_empty() and not captured_first_line)
					if want_line:
						captured_first_line = true
						_complete_active_textbox()
						await _capture_png("%s_line_%s" % [case_name, _safe_name(text_id)], "line:" + text_id, locale)
				ctx.runtime.send_intent(&"advance")
			VNRuntime.State.WAIT_CHOICE:
				if _capture_dir != "" and (requested_captures.has("choice:%d" % selected) or requested_captures.has("choice")):
					await _capture_png("%s_choice_%d" % [case_name, selected], "choice:%d" % selected, locale)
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


func _complete_active_textbox() -> void:
	var root_node: Node = get_parent()
	if root_node == null:
		return
	for node in root_node.find_children("*", "", true, false):
		if node.has_method("complete") and node.has_method("is_typing") and bool(node.call("is_typing")):
			node.call("complete")


func _capture_png(stem: String, checkpoint: String, locale: String) -> void:
	# Wait for screen fade-ins and two rendered frames so GPU buffers settle.
	await get_tree().create_timer(0.28, true, false, true).timeout
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var viewport: Viewport = get_viewport()
	if viewport == null:
		return
	var tex: ViewportTexture = viewport.get_texture()
	if tex == null:
		return
	var img: Image = tex.get_image()
	if img == null or img.is_empty():
		VNLog.error("VNKit capture: empty viewport image at %s" % checkpoint)
		return
	var file_path: String = _capture_dir.path_join(_safe_name(stem) + ".png")
	var err: int = img.save_png(file_path)
	if err != OK:
		VNLog.error("VNKit capture: failed to write %s (error %d)" % [file_path, err])
		return
	_captures.append({
		"file": file_path,
		"checkpoint": checkpoint,
		"locale": locale,
		"width": img.get_width(),
		"height": img.get_height(),
	})


static func _safe_name(value: String) -> String:
	var out: String = ""
	for i in range(value.length()):
		var c: String = value[i]
		if (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9") or c in ["_", "-"]:
			out += c
		else:
			out += "_"
	return out if out != "" else "capture"


func _finish(ok: bool, detail: String) -> void:
	print("VNKit smoke test: %s (%s)" % ["OK" if ok else "FAILED", detail])
	get_tree().quit(0 if ok else 1)
