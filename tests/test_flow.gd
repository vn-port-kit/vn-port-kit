extends VNTestCase
## Tests for [VNFlow]: screen transitions, new game, load/save, autosave, quit.

var env: VNTestEnv


func _configure(cfg: VNConfig) -> void:
	cfg.characters = {"mio": {"ja": "ミオ", "ko": "미오", "en": "Mio"}}
	cfg.save_slots = 3


func before_each() -> void:
	env = VNTestEnv.create({"name": "flow", "configure": Callable(self, "_configure")})
	env.install_default_text()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "chapter", "text": "t_chapter"},
		{"op": "say", "speaker": "mio", "text": "t_hello"},
		{"op": "choice", "options": [
			{"text": "t_choice_a", "target": "a"},
			{"text": "t_choice_b", "target": "b"},
		]},
		{"op": "label", "name": "a"},
		{"op": "say", "text": "t_bye"},
		{"op": "end"},
		{"op": "label", "name": "b"},
		{"op": "say", "text": "t_choice_b"},
		{"op": "end"},
	])
	env.write_script("bad_start", [
		{"op": "label", "name": "somewhere_else"},
		{"op": "end"},
	])


func after_each() -> void:
	env.cleanup()


func test_start_shows_title_screen() -> void:
	var screens: Array = []
	env.ctx.bus.screen_changed.connect(func(s: StringName): screens.append(s))
	assert_eq(env.ctx.flow.screen, &"")
	env.ctx.flow.start()
	assert_eq(env.ctx.flow.screen, VNFlow.SCREEN_TITLE)
	assert_eq(screens, [&"title"])


func test_new_game_to_ending_returns_to_title() -> void:
	var flow: VNFlow = env.ctx.flow
	var screens: Array = []
	var saved: Array = []
	var loaded: Array = []
	env.ctx.bus.screen_changed.connect(func(s: StringName): screens.append(s))
	env.ctx.bus.saved.connect(func(slot: int): saved.append(slot))
	env.ctx.bus.loaded.connect(func(slot: int): loaded.append(slot))
	flow.start()
	screens.clear()

	assert_true(flow.new_game())
	assert_eq(flow.screen, VNFlow.SCREEN_ADV)
	assert_eq(screens, [&"adv"])
	assert_eq(env.ctx.runtime.state_id, VNRuntime.State.WAIT_INPUT)
	# chapter_changed fired during start -> autosave slot 0.
	assert_has(saved, 0)
	assert_true(bool(env.ctx.save.slot_info(0)["valid"]))
	# The chapter autosave happens as the chapter starts (before the first line).
	assert_eq(env.ctx.save.slot_info(0)["meta"].get("chapter_title"), "第一章")
	assert_eq(env.ctx.save.slot_info(0)["meta"].get("chapter"), "t_chapter")

	# Advancing to the choice triggers another autosave; choosing ends the script.
	assert_true(env.ctx.runtime.send_intent(&"advance"))
	assert_eq(env.ctx.runtime.state_id, VNRuntime.State.WAIT_CHOICE)
	assert_true(env.ctx.save.slot_info(0)["valid"])
	assert_eq(env.ctx.save.slot_info(0)["meta"].get("chapter_title"), "第一章")
	assert_true(env.ctx.runtime.send_intent(&"choice_selected", {"index": 0}))
	assert_true(env.ctx.runtime.send_intent(&"advance"))
	assert_eq(flow.screen, VNFlow.SCREEN_TITLE, "script end returns to the title screen")
	assert_eq(screens.back(), &"title")
	assert_true(loaded.is_empty())


func test_manual_save_and_load_restores_session() -> void:
	var flow: VNFlow = env.ctx.flow
	flow.autosave_enabled = false
	flow.start()
	assert_true(flow.new_game())
	assert_true(env.ctx.runtime.send_intent(&"advance"))  # waiting on choice
	assert_true(flow.save_slot(2))
	assert_eq(env.ctx.save.slot_info(2)["meta"].get("preview", ""), "")
	assert_true(env.ctx.save.slot_info(2)["valid"])
	# Leave the session: saving is rejected while on the title screen.
	flow.to_title()
	assert_eq(flow.screen, VNFlow.SCREEN_TITLE)
	assert_false(env.ctx.runtime.is_active())
	assert_false(flow.save_slot(1), "cannot save when no session is active")
	# Loading the slot back resumes at the pending choice.
	assert_true(flow.load_slot(2))
	assert_eq(flow.screen, VNFlow.SCREEN_ADV)
	assert_eq(env.ctx.runtime.state_id, VNRuntime.State.WAIT_CHOICE)
	assert_eq(env.ctx.runtime.choice_items.size(), 2)
	assert_false(flow.load_slot(1), "empty slot cannot be loaded")


func test_continue_latest_prefers_newest_save() -> void:
	var flow: VNFlow = env.ctx.flow
	flow.autosave_enabled = false
	flow.start()
	assert_false(flow.continue_latest(), "no saves yet")
	assert_true(flow.new_game())
	assert_true(flow.save_slot(1))
	assert_true(env.ctx.runtime.send_intent(&"advance"))  # choice
	assert_true(flow.save_slot(2))
	flow.to_title()
	assert_true(flow.continue_latest())
	assert_eq(flow.screen, VNFlow.SCREEN_ADV)
	assert_eq(env.ctx.runtime.state_id, VNRuntime.State.WAIT_CHOICE)


func test_new_game_failure_keeps_title() -> void:
	var flow: VNFlow = env.ctx.flow
	flow.start()
	env.config.default_script = "missing_script"
	assert_false(flow.new_game())
	assert_eq(flow.screen, VNFlow.SCREEN_TITLE)
	env.config.default_script = "bad_start"
	assert_false(flow.new_game(), "script without the start label fails")
	assert_eq(flow.screen, VNFlow.SCREEN_TITLE)


func test_gallery_and_quit() -> void:
	var flow: VNFlow = env.ctx.flow
	var screens: Array = []
	var quits: Array = []
	env.ctx.bus.screen_changed.connect(func(s: StringName): screens.append(s))
	env.ctx.bus.quit_requested.connect(func(): quits.append(true))
	flow.start()
	flow.open_gallery()
	assert_eq(flow.screen, VNFlow.SCREEN_GALLERY)
	assert_eq(screens, [&"title", &"gallery"])
	flow.quit_game()
	assert_eq(quits.size(), 1)


func test_thumbnail_provider_is_used_for_saves() -> void:
	var flow: VNFlow = env.ctx.flow
	flow.autosave_enabled = false
	flow.start()
	assert_true(flow.new_game())
	var img := Image.create(16, 9, false, Image.FORMAT_RGBA8)
	img.fill(Color("#88aaff"))
	flow.thumbnail_provider = func() -> Image: return img
	assert_true(flow.save_slot(1))
	assert_true(bool(env.ctx.save.slot_info(1)["meta"].get("has_thumbnail", false)))
	assert_eq(env.ctx.save.load_thumbnail(1).get_width(), 16)
	# Explicit thumbnail argument wins over the provider.
	var img2 := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	assert_true(flow.save_slot(2, img2))
	assert_eq(env.ctx.save.load_thumbnail(2).get_width(), 8)


func test_autosave_can_be_disabled() -> void:
	var flow: VNFlow = env.ctx.flow
	flow.autosave_enabled = false
	flow.start()
	assert_true(flow.new_game())
	assert_true(env.ctx.runtime.send_intent(&"advance"))
	assert_false(env.ctx.save.slot_info(0)["valid"])
	assert_false(flow.auto_save())
