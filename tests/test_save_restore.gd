extends VNTestCase
## Tests for snapshots, save slots and restoring sessions ([VNSaveService], [VNRuntime.restore]).

var env: VNTestEnv


func _configure(cfg: VNConfig) -> void:
	cfg.characters = {"mio": {"ja": "ミオ", "ko": "미오", "en": "Mio", "color": "#ffb4c8"}}


func _make(configure: Callable = Callable(), plugins: Dictionary = {}) -> void:
	var opts: Dictionary = {"name": "save", "plugins": plugins}
	opts["configure"] = configure if configure.is_valid() else Callable(self, "_configure")
	env = VNTestEnv.create(opts)
	env.install_default_text()
	env.ctx.flow.autosave_enabled = false


func after_each() -> void:
	if env != null:
		env.cleanup()
		env = null


func _rich_script() -> Array:
	return [
		{"op": "label", "name": "start"},
		{"op": "chapter", "text": "t_chapter"},
		{"op": "bg", "id": "bg_room"},
		{"op": "bgm", "id": "bgm_theme", "loop": true, "fade": 0.2, "vol": 0.8},
		{"op": "char_show", "char": "mio", "pose": "smile", "pos": "center", "layer": 1},
		{"op": "set", "var": "trust", "operator": "=", "value": 2},
		{"op": "say", "speaker": "mio", "text": "t_hello", "voice": "v_001"},
		{"op": "say", "text": "t_bye"},
		{"op": "end"},
	]


func test_snapshot_and_restore_at_say() -> void:
	_make()
	env.write_script("main", _rich_script())
	var rt: VNRuntime = env.ctx.runtime
	assert_true(rt.start())
	assert_true(rt.send_intent(&"advance"))  # now waiting on t_bye
	var rng_before: int = env.ctx.rng.next_u32()
	var rng_after: int = env.ctx.rng.next_u32()
	env.ctx.rng.state = 777  # arbitrary state to verify restoration
	var snapshot: Dictionary = rt.snapshot()

	# Save through the save service and verify the record on disk.
	var meta: Dictionary = env.ctx.flow.build_meta()
	assert_eq(meta.get("chapter_title", ""), "第一章")
	assert_eq(meta.get("preview", ""), "またね")
	assert_true(env.ctx.save.save_slot(1, snapshot, meta))
	var record: Dictionary = env.ctx.save.load_slot(1)
	assert_eq(int(record.get("slot", -1)), 1)
	assert_eq(record["meta"].get("chapter", ""), "t_chapter")

	# Restore into a brand new environment (fresh context, same data).
	var env2: VNTestEnv = VNTestEnv.create({"name": "save_restore", "configure": Callable(self, "_configure")})
	env2.install_default_text()
	env2.write_script("main", _rich_script())
	env2.ctx.flow.autosave_enabled = false
	var rt2: VNRuntime = env2.ctx.runtime
	var events: Array = []
	var lines: Array = []
	env2.ctx.bus.stage_resynced.connect(func(stage: Dictionary): events.append(["stage_resynced", stage]))
	env2.ctx.bus.state_restored.connect(func(): events.append(["state_restored"]))
	env2.ctx.bus.say_shown.connect(func(line: VNSayLine): lines.append(line))
	env2.ctx.bus.choices_requested.connect(func(_p: String, _i: Array): events.append(["choices_requested"]))

	assert_true(rt2.restore(record["state"]))
	assert_eq(rt2.state_id, VNRuntime.State.WAIT_INPUT)
	assert_eq(events[0][0], "stage_resynced")
	assert_eq(events[0][1].get("bg"), "bg_room")
	assert_eq(events[0][1]["chars"]["mio"]["pose"], "smile")
	assert_true(events.any(func(e: Array): return e[0] == "state_restored"))
	assert_eq(lines.size(), 1, "the pending line is re-emitted exactly once")
	assert_eq(lines[0].text_id, "t_bye")
	assert_eq(lines[0].plain, "またね")
	assert_eq(env2.ctx.state.flags.get("trust"), 2)
	assert_eq(env2.ctx.state.chapter, "t_chapter")
	assert_eq(env2.ctx.state.audio.get("bgm"), "bgm_theme")
	assert_eq(env2.ctx.state.backlog.size(), 2, "backlog is restored, not appended again")
	# Read-text history lives in the player profile, not in the save slot.
	assert_false(env2.ctx.profile.is_read("t_hello"))
	assert_false(env2.ctx.profile.is_read("t_bye"))
	assert_true(lines[0].was_read == false)
	assert_eq(env2.ctx.rng.state, 777, "RNG state is restored from the snapshot")
	# Finishing the restored line ends the script.
	assert_true(rt2.send_intent(&"advance"))
	assert_eq(rt2.state_id, VNRuntime.State.FINISHED)
	assert_true(env2.ctx.profile.is_read("t_bye"))
	# The pre-snapshot RNG values were produced by the original generator.
	assert_ne(rng_before, rng_after)
	env2.cleanup()


func test_restore_at_choice_reemits_same_options() -> void:
	_make()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "set", "var": "trust", "operator": "=", "value": 1},
		{"op": "choice", "prompt": "t_chapter", "options": [
			{"text": "t_choice_a", "target": "a", "set": {"var": "trust", "operator": "+=", "value": 4}},
			{"text": "t_choice_b", "target": "b", "cond": "trust > 3"},
			{"text": "t_bye", "target": "c"},
		]},
		{"op": "label", "name": "a"},
		{"op": "say", "text": "t_choice_a"},
		{"op": "end"},
		{"op": "label", "name": "b"},
		{"op": "say", "text": "t_choice_b"},
		{"op": "end"},
		{"op": "label", "name": "c"},
		{"op": "say", "text": "t_bye"},
		{"op": "end"},
	])
	var rt: VNRuntime = env.ctx.runtime
	assert_true(rt.start())
	assert_eq(rt.state_id, VNRuntime.State.WAIT_CHOICE)
	var snapshot: Dictionary = rt.snapshot()

	var env2: VNTestEnv = VNTestEnv.create({"name": "save_choice"})
	env2.install_default_text()
	env2.write_script("main", rt.current_script.instructions)
	var rt2: VNRuntime = env2.ctx.runtime
	var choices: Array = []
	var prompts: Array = []
	env2.ctx.bus.choices_requested.connect(func(prompt: String, items: Array[VNChoiceItem]):
		prompts.append(prompt)
		choices.append(items)
	)
	assert_true(rt2.restore(snapshot))
	assert_eq(rt2.state_id, VNRuntime.State.WAIT_CHOICE)
	assert_eq(choices.size(), 1)
	assert_eq(choices[0].size(), 2, "conditional option filtering is re-applied on restore")
	assert_eq(choices[0][0].text_id, "t_choice_a")
	assert_eq(prompts, ["第一章"])
	assert_true(rt2.send_intent(&"choice_selected", {"index": 0}))
	assert_eq(env2.ctx.state.flags.get("trust"), 5)
	assert_eq(rt2.state_id, VNRuntime.State.WAIT_INPUT)
	assert_eq(rt2.build_say_line(rt2.waiting_instruction()).plain, "はい")
	env2.cleanup()


func test_restore_at_timer_keeps_remaining_time() -> void:
	_make()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "wait", "sec": 1.0},
		{"op": "say", "text": "t_bye"},
		{"op": "end"},
	])
	var rt: VNRuntime = env.ctx.runtime
	assert_true(rt.start())
	rt.tick(0.4)
	var snapshot: Dictionary = rt.snapshot()
	assert_almost_eq(float(snapshot["wait"]["remaining"]), 0.6)

	var env2: VNTestEnv = VNTestEnv.create({"name": "save_timer"})
	env2.install_default_text()
	env2.write_script("main", rt.current_script.instructions)
	var rt2: VNRuntime = env2.ctx.runtime
	var lines: Array = []
	env2.ctx.bus.say_shown.connect(func(line: VNSayLine): lines.append(line))
	assert_true(rt2.restore(snapshot))
	assert_eq(rt2.state_id, VNRuntime.State.WAIT_TIMER)
	rt2.tick(0.3)
	assert_eq(rt2.state_id, VNRuntime.State.WAIT_TIMER)
	assert_eq(lines.size(), 0)
	rt2.tick(0.35)
	assert_eq(rt2.state_id, VNRuntime.State.WAIT_INPUT)
	assert_eq(lines.size(), 1)
	env2.cleanup()


func test_restore_at_plugin_reinvokes_handler() -> void:
	_make()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "plugin", "id": "mini", "args": {"round": 1}, "var": "score"},
		{"op": "say", "text": "t_bye"},
		{"op": "end"},
	])
	env.ctx.register_plugin("mini", func(_args: Dictionary): pass)
	var rt: VNRuntime = env.ctx.runtime
	assert_true(rt.start())
	assert_eq(rt.state_id, VNRuntime.State.WAIT_PLUGIN)
	var snapshot: Dictionary = rt.snapshot()

	var env2: VNTestEnv = VNTestEnv.create({"name": "save_plugin"})
	env2.install_default_text()
	env2.write_script("main", rt.current_script.instructions)
	var rt2: VNRuntime = env2.ctx.runtime
	var invoked: Array = []
	env2.ctx.register_plugin("mini", func(args: Dictionary): invoked.append(args))
	assert_true(rt2.restore(snapshot))
	assert_eq(rt2.state_id, VNRuntime.State.WAIT_PLUGIN)
	assert_eq(invoked.size(), 1)
	assert_eq(int(invoked[0].get("round", 0)), 1)
	assert_true(rt2.complete_plugin(4))
	assert_eq(env2.ctx.state.flags.get("score"), 4)
	assert_eq(rt2.state_id, VNRuntime.State.WAIT_INPUT)
	env2.cleanup()


func test_save_service_slots_listing_and_latest() -> void:
	_make()
	var svc: VNSaveService = env.ctx.save
	assert_eq(svc.slot_ids(), [0, 1, 2, 3])
	assert_false(svc.has_any())
	assert_eq(svc.latest_slot(), -1)
	assert_false(svc.save_slot(99, {"pc": 0}, {}))
	assert_false(svc.save_slot(-1, {"pc": 0}, {}))

	assert_true(svc.save_slot(0, {"pc": 10, "flags": {"a": 1}}, {"preview": "auto line", "chapter_title": "Auto"}))
	assert_true(svc.save_slot(2, {"pc": 20, "flags": {"a": 2}}, {"preview": "slot two"}))
	# Ensure the timestamps differ so "latest" is deterministic.
	var info: Dictionary = svc.slot_info(2)
	assert_true(bool(info["valid"]))
	assert_eq(info["meta"].get("preview", ""), "slot two")
	assert_eq(svc.latest_slot(), 2)
	var slots: Array = svc.list_slots()
	assert_eq(slots.size(), 4)
	assert_false(bool(slots[1]["valid"]))
	assert_true(bool(slots[0]["valid"]))
	assert_true(bool(slots[2]["valid"]))

	# Corrupt slot 2 -> it becomes invalid and latest falls back to slot 0.
	VNStorage.write_text(svc.save_path(2), "{ definitely not json")
	assert_false(bool(svc.slot_info(2)["valid"]))
	assert_true(bool(svc.slot_info(2)["exists"]))
	assert_eq(svc.latest_slot(), 0)
	assert_true(svc.load_slot(2).is_empty())
	# Deleting clears files and state.
	svc.delete_slot(0)
	assert_false(bool(svc.slot_info(0)["valid"]))
	assert_eq(svc.latest_slot(), -1)
	assert_false(svc.has_any())
	# Save files use the JSON schema field.
	assert_true(svc.save_slot(1, {"pc": 1}, {}))
	var raw: Dictionary = VNStorage.read_json(svc.save_path(1))
	assert_eq(int(raw.get("schema", 0)), VNSaveService.SAVE_SCHEMA)
	assert_eq(svc.latest_slot(), 1)


func test_save_service_thumbnails() -> void:
	_make()
	var svc: VNSaveService = env.ctx.save
	var img := Image.create(32, 18, false, Image.FORMAT_RGBA8)
	img.fill(Color("#ff9ec4"))
	assert_true(svc.save_slot(1, {"pc": 3}, {"preview": "with thumb"}, img))
	assert_true(bool(svc.slot_info(1)["meta"].get("has_thumbnail", false)))
	var loaded: Image = svc.load_thumbnail(1)
	assert_not_null(loaded)
	assert_eq(loaded.get_width(), 32)
	assert_eq(loaded.get_height(), 18)
	assert_not_null(svc.load_thumbnail_texture(1))
	# Saving again without a thumbnail removes the stale PNG.
	assert_true(svc.save_slot(1, {"pc": 4}, {}))
	assert_false(bool(svc.slot_info(1)["meta"].get("has_thumbnail", true)))
	assert_null(svc.load_thumbnail(1))
	assert_null(svc.load_thumbnail_texture(1))


func test_save_slot_payload_survives_json_roundtrip() -> void:
	_make()
	var rt: VNRuntime = env.ctx.runtime
	env.write_script("main", _rich_script())
	assert_true(rt.start())
	var snapshot: Dictionary = rt.snapshot()
	assert_true(env.ctx.save.save_slot(1, snapshot, {"note": "한국어", "nested": {"n": 1.5, "list": [1, "a", true]}}))
	var record: Dictionary = env.ctx.save.load_slot(1)
	var state: Dictionary = record["state"]
	assert_eq(state.get("script_id"), "main")
	# JSON numbers are stored as floats; condition evaluation treats 2 == 2.0.
	assert_eq(state.get("flags"), {"trust": 2.0})
	assert_eq(state["stage"]["chars"]["mio"]["pos"], "center")
	assert_eq(state["audio"]["bgm"], "bgm_theme")
	assert_eq(state["wait"]["kind"], "input")
	assert_eq(int(state["wait"]["pc"]), 6)
	assert_eq(record["meta"].get("note"), "한국어")
	assert_eq(float(record["meta"]["nested"]["n"]), 1.5)
	assert_eq(record["meta"]["nested"]["list"], [1.0, "a", true])


func test_restore_skips_choice_with_no_visible_options() -> void:
	_make()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "choice", "options": [{"text": "t_choice_a", "target": "a", "cond": "flag >= 1"}]},
		{"op": "label", "name": "a"},
		{"op": "say", "text": "t_bye"},
		{"op": "end"},
	])
	# A save made while the choice was visible, restored with flags that hide all
	# options: the runtime must continue past the choice instead of stalling.
	var rt: VNRuntime = env.ctx.runtime
	assert_true(rt.restore({
		"script_id": "main", "pc": 2, "flags": {"flag": 0}, "wait": {"kind": "choice", "pc": 1, "remaining": 0.0},
	}))
	assert_eq(rt.state_id, VNRuntime.State.WAIT_INPUT)
	assert_eq(rt.waiting_instruction().get("text", ""), "t_bye")
	assert_true(rt.send_intent(&"advance"))
	assert_eq(rt.state_id, VNRuntime.State.FINISHED)


func test_restore_rejects_unknown_script_and_bad_state() -> void:
	_make()
	env.write_script("main", _rich_script())
	var rt: VNRuntime = env.ctx.runtime
	var events: Array = []
	env.ctx.bus.script_finished.connect(func(id: StringName): events.append(id))
	assert_false(rt.restore({"script_id": "ghost", "pc": 0, "wait": {"kind": "", "pc": -1}}))
	# A state pointing at a non-say instruction with wait kind "input" recovers by
	# continuing execution from the saved program counter.
	assert_true(rt.restore({"script_id": "main", "pc": 0, "flags": {}, "wait": {"kind": "input", "pc": 1}}))
	assert_eq(rt.state_id, VNRuntime.State.WAIT_INPUT)
	assert_eq(rt.waiting_instruction().get("text", ""), "t_hello")
	assert_true(events.is_empty())


func test_incompatible_save_is_excluded_from_continue() -> void:
	_make()
	assert_true(env.ctx.save.save_slot(1, {"coins": 4}))
	var valid_info: Dictionary = env.ctx.save.slot_info(1)
	assert_eq(valid_info.get("status"), "valid")
	env.config.version = "2.0.0"
	env.build_context()
	assert_eq(env.ctx.save.latest_slot(), -1)
	assert_true(env.ctx.save.load_slot(1).is_empty())
	assert_true(FileAccess.file_exists(env.ctx.save.save_path(1)))
	var incompat_info: Dictionary = env.ctx.save.slot_info(1)
	assert_eq(incompat_info.get("status"), "incompatible")
	assert_eq(incompat_info.get("saved_version"), "1.0.0")
	VNStorage.write_text(env.ctx.save.save_path(2), "{bad json")
	assert_eq(env.ctx.save.slot_info(2).get("status"), "corrupt")
	assert_eq(env.ctx.save.slot_info(3).get("status"), "empty")
