extends VNTestCase
## Execution tests for [VNRuntime]: dialogue, choices, flow control, timers, plugins.

var env: VNTestEnv
var rt: VNRuntime


func _make_env(configure: Callable = Callable(), plugins: Dictionary = {}) -> void:
	var opts: Dictionary = {"name": "runtime", "plugins": plugins}
	if configure.is_valid():
		opts["configure"] = configure
	env = VNTestEnv.create(opts)
	env.install_default_text()
	rt = env.ctx.runtime


func after_each() -> void:
	if env != null:
		env.cleanup()
		env = null


func _base_configure(cfg: VNConfig) -> void:
	cfg.characters = {
		"mio": {"ja": "ミオ", "ko": "미오", "en": "Mio", "color": "#ffb4c8"},
	}


func test_say_advance_and_read_tracking() -> void:
	_make_env(_base_configure)
	env.write_text("ja", {
		"t_ruby": "[ruby=ほし]星[/ruby]が[name]に降る",
	})
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "say", "speaker": "mio", "text": "t_hello", "voice": "v_001"},
		{"op": "say", "text": "t_ruby"},
		{"op": "say", "text": "t_bye"},
		{"op": "end"},
	])
	var lines: Array = []
	var finished: Array = []
	var voices: Array = []
	env.ctx.bus.say_shown.connect(func(line: VNSayLine): lines.append(line))
	env.ctx.bus.script_finished.connect(func(id: StringName): finished.append(id))
	env.ctx.bus.voice_played.connect(func(id: String): voices.append(id))

	assert_true(rt.start("main", "start"))
	assert_eq(rt.state_id, VNRuntime.State.WAIT_INPUT)
	assert_eq(lines.size(), 1)
	var first: VNSayLine = lines[0]
	assert_eq(first.text_id, "t_hello")
	assert_eq(first.speaker_id, "mio")
	assert_eq(first.speaker_name, "ミオ")
	assert_eq(first.speaker_color, Color("#ffb4c8"))
	assert_eq(first.voice_id, "v_001")
	assert_eq(first.plain, "こんにちは、はる！")
	assert_eq(first.bbcode, "こんにちは、はる！")
	assert_eq(first.locale, "ja")
	assert_false(first.was_read)
	assert_eq(voices, ["v_001"])
	assert_false(env.ctx.profile.is_read("t_hello"))

	# Unknown intents / wrong state are rejected.
	assert_false(rt.send_intent(&"choice_selected", {"index": 0}))
	assert_false(rt.send_intent(&"bogus"))

	# First advance marks the line as read and shows the next one.
	assert_true(rt.send_intent(&"advance"))
	assert_true(env.ctx.profile.is_read("t_hello"))
	assert_eq(lines.size(), 2)
	var second: VNSayLine = lines[1]
	assert_eq(second.speaker_id, "")
	assert_eq(second.speaker_name, "")
	assert_eq(second.plain, "星がはるに降る")
	assert_eq(second.bbcode, "[vrruby reading=ほし]星[/vrruby]がはるに降る")
	assert_eq(int(second.typing.get("total", -1)), 7)
	assert_eq(second.was_read, false)

	# Third line was read before? Not yet. Advance, then the script ends.
	assert_true(rt.send_intent(&"advance"))
	assert_eq(lines.size(), 3)
	assert_eq(lines[2].was_read, false)
	assert_true(rt.send_intent(&"advance"))
	assert_eq(rt.state_id, VNRuntime.State.FINISHED)
	assert_eq(finished, [&"main"])
	assert_eq(env.ctx.state.backlog.size(), 3)
	assert_eq(env.ctx.state.backlog[0], {"speaker": "mio", "text": "t_hello", "voice": "v_001"})
	# A finished runtime accepts no further advances.
	assert_false(rt.send_intent(&"advance"))

	# Starting again resets state; previously read lines are now flagged.
	lines.clear()
	assert_true(rt.start("main", "start"))
	assert_true(lines[0].was_read, "second playthrough knows the line was read")
	assert_eq(env.ctx.state.backlog.size(), 1)


func test_choice_filtering_set_and_branches() -> void:
	_make_env(_base_configure)
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "set", "var": "trust", "operator": "=", "value": 1},
		{"op": "say", "text": "t_hello"},
		{"op": "choice", "prompt": "t_choice_a", "options": [
			{"text": "t_choice_a", "target": "branch_a", "set": {"var": "trust", "operator": "+=", "value": 2}},
			{"text": "t_choice_b", "target": "branch_b", "cond": "trust >= 5"},
			{"text": "t_bye", "target": "branch_c", "cond": "trust == 1"},
		]},
		{"op": "label", "name": "branch_a"},
		{"op": "say", "text": "t_bye"},
		{"op": "end"},
		{"op": "label", "name": "branch_b"},
		{"op": "say", "text": "t_bye"},
		{"op": "end"},
		{"op": "label", "name": "branch_c"},
		{"op": "say", "text": "t_bye"},
		{"op": "end"},
	])
	var choices: Array = []
	var prompts: Array = []
	var resolved: Array = []
	env.ctx.bus.choices_requested.connect(func(prompt: String, items: Array[VNChoiceItem]):
		prompts.append(prompt)
		choices.append(items)
	)
	env.ctx.bus.choice_resolved.connect(func(index: int, target: String): resolved.append([index, target]))

	assert_true(rt.start())
	assert_true(rt.send_intent(&"advance"))
	assert_eq(rt.state_id, VNRuntime.State.WAIT_CHOICE)
	assert_eq(choices.size(), 1)
	var items: Array = choices[0]
	assert_eq(items.size(), 2, "option with cond 'trust >= 5' is hidden")
	assert_eq(items[0].text_id, "t_choice_a")
	assert_eq(items[0].plain, "はい")
	assert_eq(items[1].text_id, "t_bye")
	assert_eq(items[1].target, "branch_c")
	assert_eq(prompts[0], "はい")

	# Invalid index leaves the choice pending.
	assert_false(rt.send_intent(&"choice_selected", {"index": 5}))
	assert_eq(rt.state_id, VNRuntime.State.WAIT_CHOICE)
	assert_true(rt.send_intent(&"advance") == false, "advance is ignored while choosing")

	# Selecting the first option applies its set clause and jumps.
	assert_true(rt.send_intent(&"choice_selected", {"index": 0}))
	assert_eq(env.ctx.state.flags.get("trust"), 3)
	assert_eq(resolved, [[0, "branch_a"]])
	assert_eq(rt.state_id, VNRuntime.State.WAIT_INPUT)
	assert_true(rt.choice_items.is_empty())
	# branch_a says t_bye; finish.
	assert_true(rt.send_intent(&"advance"))
	assert_eq(rt.state_id, VNRuntime.State.FINISHED)


func test_choice_without_visible_options_is_skipped() -> void:
	_make_env()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "choice", "options": [{"text": "t_choice_a", "target": "x", "cond": "false"}]},
		{"op": "label", "name": "x"},
		{"op": "say", "text": "t_bye"},
		{"op": "end"},
	])
	assert_true(rt.start())
	assert_eq(rt.state_id, VNRuntime.State.WAIT_INPUT)


func test_if_jump_and_set_operators() -> void:
	_make_env()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "set", "var": "score", "operator": "=", "value": 10},
		{"op": "set", "var": "score", "operator": "+=", "value": 5},
		{"op": "set", "var": "score", "operator": "-=", "value": 3},
		{"op": "set", "var": "ratio", "operator": "=", "value": 1.5},
		{"op": "set", "var": "ratio", "operator": "+=", "value": 0.25},
		{"op": "set", "var": "label", "operator": "=", "value": "a"},
		{"op": "set", "var": "label", "operator": "+=", "value": "b"},
		{"op": "if", "cond": "score == 12 && ratio > 1.7 && label == \"ab\"", "target": "high"},
		{"op": "say", "text": "t_bye"},
		{"op": "end"},
		{"op": "label", "name": "high"},
		{"op": "say", "text": "t_choice_a"},
		{"op": "end"},
	])
	assert_true(rt.start())
	assert_eq(env.ctx.state.flags.get("score"), 12)
	assert_eq(env.ctx.state.flags.get("ratio"), 1.75)
	assert_eq(env.ctx.state.flags.get("label"), "ab")
	assert_eq(rt.state_id, VNRuntime.State.WAIT_INPUT)
	assert_eq(rt.build_say_line(rt.waiting_instruction()).plain, "はい")


func test_call_ret_and_nested_calls() -> void:
	_make_env()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "call", "target": "sub1"},
		{"op": "say", "text": "t_bye"},
		{"op": "end"},
		{"op": "label", "name": "sub1"},
		{"op": "say", "text": "t_hello"},
		{"op": "call", "target": "sub2"},
		{"op": "ret"},
		{"op": "label", "name": "sub2"},
		{"op": "say", "text": "t_choice_a"},
		{"op": "ret"},
	])
	var seen: Array = []
	env.ctx.bus.say_shown.connect(func(line: VNSayLine): seen.append(line.text_id))
	assert_true(rt.start())
	assert_true(rt.send_intent(&"advance"))
	assert_true(rt.send_intent(&"advance"))
	assert_eq(seen, ["t_hello", "t_choice_a", "t_bye"])
	assert_eq(env.ctx.state.call_stack.size(), 0)
	assert_true(rt.send_intent(&"advance"))
	assert_eq(rt.state_id, VNRuntime.State.FINISHED)


func test_cross_script_jump() -> void:
	_make_env()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "say", "text": "t_hello"},
		{"op": "jump", "target": "start", "script": "epilogue"},
	])
	env.write_script("epilogue", [
		{"op": "label", "name": "start"},
		{"op": "say", "text": "t_bye"},
		{"op": "end"},
	])
	var switched: Array = []
	env.ctx.bus.script_switched.connect(func(id: StringName): switched.append(id))
	assert_true(rt.start())
	assert_true(rt.send_intent(&"advance"))
	assert_eq(env.ctx.state.script_id, "epilogue")
	assert_eq(switched, [&"epilogue"])
	assert_eq(rt.build_say_line(rt.waiting_instruction()).plain, "またね")
	assert_true(rt.send_intent(&"advance"))
	assert_eq(rt.state_id, VNRuntime.State.FINISHED)


func test_cross_script_jump_resets_call_stack() -> void:
	_make_env()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "call", "target": "sub"},
		{"op": "jump", "target": "start", "script": "part2"},
		{"op": "label", "name": "sub"},
		{"op": "say", "text": "t_hello"},
		{"op": "ret"},
	])
	env.write_script("part2", [
		{"op": "label", "name": "start"},
		{"op": "ret"},
		{"op": "say", "text": "t_bye"},
		{"op": "end"},
	])
	assert_true(rt.start())
	assert_eq(env.ctx.state.call_stack.size(), 1)
	assert_true(rt.send_intent(&"advance"))
	# Jumping to another script drops the old script's return address, so the
	# `ret` at part2:start finishes the script instead of jumping to a stale pc.
	assert_eq(env.ctx.state.script_id, "part2")
	assert_eq(env.ctx.state.call_stack.size(), 0)
	assert_eq(rt.state_id, VNRuntime.State.FINISHED)


func test_wait_timer_and_playtime() -> void:
	_make_env()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "wait", "sec": 0.5},
		{"op": "say", "text": "t_hello"},
		{"op": "end"},
	])
	var lines: Array = []
	env.ctx.bus.say_shown.connect(func(line: VNSayLine): lines.append(line))
	assert_true(rt.start())
	assert_eq(rt.state_id, VNRuntime.State.WAIT_TIMER)
	assert_eq(lines.size(), 0)
	assert_almost_eq(env.ctx.state.wait.get("remaining", 0.0), 0.5)
	rt.tick(0.2)
	assert_eq(rt.state_id, VNRuntime.State.WAIT_TIMER)
	assert_almost_eq(float(env.ctx.state.wait.get("remaining", 0.0)), 0.3)
	rt.tick(0.2)
	assert_eq(rt.state_id, VNRuntime.State.WAIT_TIMER)
	rt.tick(0.2)
	assert_eq(rt.state_id, VNRuntime.State.WAIT_INPUT)
	assert_eq(lines.size(), 1)
	assert_almost_eq(env.ctx.state.playtime, 0.6, 0.0001)
	rt.tick(1.0)
	assert_almost_eq(env.ctx.state.playtime, 1.6, 0.0001)
	assert_eq(rt.state_id, VNRuntime.State.WAIT_INPUT, "tick never advances dialogue")


func test_sync_plugin_with_result_var() -> void:
	_make_env(Callable(), {})
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "plugin", "id": "add", "args": {"a": 2, "b": 3}, "var": "sum"},
		{"op": "if", "cond": "sum == 5", "target": "ok"},
		{"op": "say", "text": "t_bye"},
		{"op": "end"},
		{"op": "label", "name": "ok"},
		{"op": "say", "text": "t_choice_a"},
		{"op": "end"},
	])
	var requested: Array = []
	var completed: Array = []
	env.ctx.bus.plugin_requested.connect(func(id: String, args: Dictionary, var_name: String): requested.append([id, args, var_name]))
	env.ctx.bus.plugin_completed.connect(func(id: String, result: Variant): completed.append([id, result]))
	env.ctx.register_plugin("add", func(args: Dictionary):
		rt.complete_plugin(int(args.get("a", 0)) + int(args.get("b", 0)))
	)
	assert_true(rt.start())
	# The handler completed synchronously; execution must continue in the same step.
	assert_eq(requested, [["add", {"a": 2.0, "b": 3.0}, "sum"]])
	assert_eq(completed, [["add", 5]])
	assert_eq(env.ctx.state.flags.get("sum"), 5)
	assert_eq(rt.state_id, VNRuntime.State.WAIT_INPUT)
	assert_eq(rt.build_say_line(rt.waiting_instruction()).plain, "はい")


func test_async_plugin_waits_for_completion() -> void:
	_make_env()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "plugin", "id": "mini", "var": "score"},
		{"op": "say", "text": "t_hello"},
		{"op": "end"},
	])
	var pending: Array = []
	env.ctx.register_plugin("mini", func(_args: Dictionary): pending.append(true))
	assert_true(rt.start())
	assert_eq(rt.state_id, VNRuntime.State.WAIT_PLUGIN)
	assert_eq(pending.size(), 1)
	assert_false(rt.send_intent(&"advance"), "advance is ignored while a plugin runs")
	assert_true(rt.complete_plugin(7))
	assert_eq(env.ctx.state.flags.get("score"), 7)
	assert_eq(rt.state_id, VNRuntime.State.WAIT_INPUT)
	assert_false(rt.complete_plugin(9), "second completion is rejected")


func test_missing_plugin_handler_auto_completes() -> void:
	_make_env()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "plugin", "id": "nobody_registered", "var": "unused"},
		{"op": "say", "text": "t_bye"},
		{"op": "end"},
	])
	assert_true(rt.start())
	assert_eq(rt.state_id, VNRuntime.State.WAIT_INPUT)
	assert_false(env.ctx.state.flags.has("unused"), "null results leave the flag untouched")


func test_stage_audio_chapter_and_text_clear_events() -> void:
	_make_env()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "chapter", "text": "t_chapter"},
		{"op": "bg", "id": "bg_room", "trans": "fade", "dur": 0.4},
		{"op": "bgm", "id": "bgm_theme", "loop": true, "fade": 0.2, "vol": 0.7},
		{"op": "char_show", "char": "mio", "pose": "smile", "pos": "center", "layer": 1, "flip": true, "dur": 0.1},
		{"op": "char_show", "char": "ren", "pose": "calm", "pos": 0.25},
		{"op": "char_hide", "char": "ren", "dur": 0.1},
		{"op": "cg_show", "id": "cg_01"},
		{"op": "fx", "name": "shake", "params": {"strength": 4}},
		{"op": "transition", "kind": "flash", "dur": 0.2},
		{"op": "movie", "id": "opening", "loop": false, "skippable": true},
		{"op": "se", "id": "se_click"},
		{"op": "say", "text": "t_hello"},
		{"op": "text_clear"},
		{"op": "cg_hide"},
		{"op": "char_hide_all"},
		{"op": "bgm_stop", "fade": 0.3},
		{"op": "end"},
	])
	var events: Array = []
	var bus: VNEventBus = env.ctx.bus
	bus.chapter_changed.connect(func(text_id: String, title: String): events.append(["chapter", text_id, title]))
	bus.bg_changed.connect(func(id: String, trans: String, dur: float): events.append(["bg", id, trans, dur]))
	bus.char_shown.connect(func(c: String, pose: String, pos: Variant, layer: int, flip: bool, _t: String, _d: float): events.append(["char_show", c, pose, pos, layer, flip]))
	bus.char_hidden.connect(func(c: String, _t: String, _d: float): events.append(["char_hide", c]))
	bus.cg_shown.connect(func(id: String, _t: String, _d: float): events.append(["cg_show", id]))
	bus.fx_requested.connect(func(name: String, params: Dictionary): events.append(["fx", name, params]))
	bus.transition_requested.connect(func(kind: String, _d: float): events.append(["transition", kind]))
	bus.movie_requested.connect(func(id: String, loop: bool, skippable: bool): events.append(["movie", id, loop, skippable]))
	bus.bgm_changed.connect(func(id: String, loop: bool): events.append(["bgm", id, loop]))
	bus.se_played.connect(func(id: String): events.append(["se", id]))
	bus.text_cleared.connect(func(): events.append(["text_clear"]))
	bus.chars_hidden_all.connect(func(): events.append(["chars_hide_all"]))
	bus.cg_hidden.connect(func(_t: String, _d: float): events.append(["cg_hide"]))

	assert_true(rt.start())
	assert_eq(env.ctx.state.chapter, "t_chapter")
	assert_eq(env.ctx.state.stage.get("bg"), "bg_room")
	assert_eq(env.ctx.state.stage.get("cg"), "cg_01")
	assert_eq(env.ctx.state.stage.get("movie"), "opening")
	assert_eq(env.ctx.state.stage["chars"].size(), 1)
	assert_eq(env.ctx.state.stage["chars"]["mio"], {"pose": "smile", "pos": "center", "layer": 1, "flip": true})
	assert_eq(env.ctx.state.audio, {"bgm": "bgm_theme", "bgm_loop": true, "bgm_vol": 0.7})
	# Gallery unlocks happen automatically on first presentation.
	assert_true(env.ctx.profile.is_unlocked("cg", "cg_01"))
	assert_true(env.ctx.profile.is_unlocked("bgm", "bgm_theme"))
	assert_true(env.ctx.profile.is_unlocked("cg", "cg_01"))

	assert_has(events, ["chapter", "t_chapter", "第一章"])
	assert_has(events, ["bg", "bg_room", "fade", 0.4])
	assert_has(events, ["char_show", "mio", "smile", "center", 1, true])
	assert_has(events, ["char_hide", "ren"])
	assert_has(events, ["cg_show", "cg_01"])
	# JSON numbers are parsed as floats, so 4 in JSON arrives as 4.0.
	assert_has(events, ["fx", "shake", {"strength": 4.0}])
	assert_has(events, ["transition", "flash"])
	assert_has(events, ["movie", "opening", false, true])
	assert_has(events, ["se", "se_click"])
	assert_has(events, ["bgm", "bgm_theme", true])

	# Finish the line; trailing instructions run in the same step as `advance`.
	assert_true(rt.send_intent(&"advance"))
	assert_eq(rt.state_id, VNRuntime.State.FINISHED)
	assert_eq(env.ctx.state.stage["chars"].size(), 0)
	assert_eq(env.ctx.state.stage.get("cg"), "")
	assert_eq(env.ctx.state.audio.get("bgm"), "")
	assert_has(events, ["text_clear"])
	assert_has(events, ["cg_hide"])
	assert_has(events, ["chars_hide_all"])
	assert_has(events, ["bgm", "", false])


func test_reentrant_advance_from_say_listener() -> void:
	_make_env()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "say", "text": "t_hello"},
		{"op": "say", "text": "t_bye"},
		{"op": "say", "text": "t_choice_a"},
		{"op": "end"},
	])
	var seen: Array = []
	var finished: Array = []
	env.ctx.bus.say_shown.connect(func(line: VNSayLine):
		seen.append(line.text_id)
		if seen.size() < 3:
			# Immediate-skip style UI: advance synchronously from inside the handler.
			rt.send_intent(&"advance")
	)
	env.ctx.bus.script_finished.connect(func(id: StringName): finished.append(id))
	assert_true(rt.start())
	assert_eq(seen, ["t_hello", "t_bye", "t_choice_a"])
	assert_eq(rt.state_id, VNRuntime.State.WAIT_INPUT)
	assert_true(rt.send_intent(&"advance"))
	assert_eq(finished, [&"main"])


func test_start_errors_return_false() -> void:
	_make_env()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "say", "text": "t_hello"},
		{"op": "end"},
	])
	assert_false(rt.start("does_not_exist", "start"))
	assert_false(rt.start("main", "no_such_label"))
	assert_eq(rt.state_id, VNRuntime.State.IDLE)
	assert_false(rt.is_active())
	assert_true(rt.start("main", "start"))
	assert_true(rt.is_active())
	rt.stop()
	assert_eq(rt.state_id, VNRuntime.State.IDLE)
	assert_true(rt.waiting_instruction().is_empty())


func test_ret_with_empty_stack_finishes() -> void:
	_make_env()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "ret"},
	])
	assert_true(rt.start())
	assert_eq(rt.state_id, VNRuntime.State.FINISHED)


func test_jump_past_end_finishes_gracefully() -> void:
	_make_env()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "say", "text": "t_bye"},
	])
	assert_true(rt.start())
	assert_true(rt.send_intent(&"advance"))
	assert_eq(rt.state_id, VNRuntime.State.FINISHED)


func test_failed_jump_never_signals_a_successful_ending() -> void:
	_make_env()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "jump", "script": "absent", "target": "start"},
	])
	var endings: Array = []
	env.ctx.bus.script_finished.connect(func(id: StringName): endings.append(id))
	assert_false(rt.start())
	assert_false(rt.is_active())
	assert_ne(rt.state_id, VNRuntime.State.FINISHED)
	assert_true(endings.is_empty())


func test_execution_hits_exclude_hidden_text_and_unreached_instructions() -> void:
	_make_env()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "choice", "options": [
			{"text": "t_hello", "target": "end"},
			{"text": "t_bye", "target": "end", "cond": "false"},
		]},
		{"op": "say", "text": "t_bye"},
		{"op": "label", "name": "end"},
		{"op": "end"},
	])
	env.ctx.strict_checks = true
	assert_true(rt.start("main", "start"))
	assert_true(rt.send_intent(&"choice_selected", {"index": 0}))
	assert_true(rt.hits.has("ir:main:1"))
	assert_true(rt.hits.has("text:t_hello"))
	assert_false(rt.hits.has("text:t_bye"))
	assert_false(rt.hits.has("ir:main:2"))


func test_persistent_system_flags_survive_new_game_and_reload() -> void:
	_make_env(_base_configure)
	env.write_text("ja", {
		"t_clears": "クリア回数:[var=sf.clears]",
		"t_unlocked": "隠しルート",
	})
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "choice", "options": [
			{"text": "t_choice_a", "target": "normal"},
			{"text": "t_unlocked", "target": "secret", "cond": "sf.cleared && sf.clears >= 1"},
		]},
		{"op": "label", "name": "normal"},
		{"op": "set", "var": "sf.cleared", "operator": "=", "value": true},
		{"op": "set", "var": "sf.clears", "operator": "+=", "value": 1},
		{"op": "plugin", "id": "bonus", "var": "sf.best_score"},
		{"op": "say", "text": "t_clears"},
		{"op": "end"},
		{"op": "label", "name": "secret"},
		{"op": "say", "text": "t_unlocked"},
		{"op": "end"},
	])
	env.ctx.register_plugin("bonus", func(_args: Dictionary): rt.complete_plugin(99))
	# First playthrough: only 1 choice is visible because sf.cleared is not set yet.
	assert_true(rt.start())
	assert_eq(rt.choice_items.size(), 1)
	assert_true(rt.send_intent(&"choice_selected", {"index": 0}))
	assert_eq(rt.build_say_line(rt.waiting_instruction()).plain, "クリア回数:1")
	assert_true(rt.send_intent(&"advance"))
	assert_eq(rt.state_id, VNRuntime.State.FINISHED)
	assert_eq(env.ctx.profile.get_flag("cleared"), true)
	assert_eq(int(env.ctx.profile.get_flag("best_score")), 99)

	# Second playthrough in a fresh context: sf.* persisted on disk and unlocks the bonus choice.
	env.build_context()
	rt = env.ctx.runtime
	assert_true(rt.start())
	assert_eq(rt.choice_items.size(), 2)
	assert_eq(rt.choice_items[1].text_id, "t_unlocked")
	assert_true(rt.send_intent(&"choice_selected", {"index": 1}))
	assert_eq(rt.waiting_instruction().get("text", ""), "t_unlocked")


func test_movie_stopped_and_fx_persistence_rules() -> void:
	_make_env()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "fx", "name": "shake", "params": {"strength": 6.0}},
		{"op": "fx", "name": "flash", "params": {"dur": 0.2}},
		{"op": "fx", "name": "sepia", "params": {"intensity": 0.5}},
		{"op": "transition", "kind": "fade_out", "dur": 0.3},
		{"op": "movie", "id": "opening", "loop": false},
		{"op": "say", "text": "t_hello"},
		{"op": "transition", "kind": "fade_in", "dur": 0.3},
		{"op": "fx", "name": "clear", "params": {"target": "sepia"}},
		{"op": "say", "text": "t_bye"},
		{"op": "end"},
	])
	assert_true(rt.start())
	# One-shot shake/flash do not linger; persistent fade_out & custom fx do.
	assert_false(env.ctx.state.stage["fx"].has("shake"))
	assert_false(env.ctx.state.stage["fx"].has("flash"))
	assert_true(env.ctx.state.stage["fx"].has("fade_out"))
	assert_true(env.ctx.state.stage["fx"].has("sepia"))
	assert_eq(env.ctx.state.stage.get("movie"), "opening")
	# When the presentation finishes the movie, movie_stopped clears stage["movie"].
	env.ctx.bus.movie_stopped.emit()
	assert_eq(env.ctx.state.stage.get("movie"), "")
	# Advancing clears fade_out and sepia.
	assert_true(rt.send_intent(&"advance"))
	assert_false(env.ctx.state.stage["fx"].has("fade_out"))
	assert_false(env.ctx.state.stage["fx"].has("sepia"))
