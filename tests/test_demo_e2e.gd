extends VNTestCase
## End-to-end tests for the bundled demo title (`game/` + `game/data` + `game/assets`).
##
## These tests run the real compiled scripts, text tables, manifest and plugin
## registry headlessly: no mocks, no fixtures.

var _ctx: VNContext = null
var _dir: String = ""
var _count: int = 0


func _new_demo(plugin_score: int = -1) -> VNContext:
	_count += 1
	_dir = "user://_vnkit_tests/demo_e2e_%d_%d" % [Time.get_ticks_usec(), _count]
	_ctx = VNTestEnv.make_demo_context(_dir.path_join("user"), plugin_score)
	return _ctx


func after_each() -> void:
	if _ctx != null:
		_ctx.dispose()
		_ctx = null
	VNStorage.remove_dir(_dir)


func test_demo_config_and_data_are_consistent() -> void:
	var ctx: VNContext = _new_demo()
	assert_eq(ctx.config.title, "星降るアトリエ")
	assert_eq(ctx.loc.available_locales(), PackedStringArray(["ja", "ko", "en"]))
	assert_eq(ctx.scripts.all_ids(), PackedStringArray(["epilogue", "main"]))
	for script_id in ctx.scripts.all_ids():
		var s: VNScript = ctx.scripts.load_script(script_id)
		assert_not_null(s, "script %s should compile" % script_id)
	# Every demo asset key resolves to an imported resource.
	for key in ["bg/bg_atelier_night", "bg/bg_atelier_morning", "cg/cg_ending", "ui/title_bg",
			"char/mio/smile", "char/mio/surprised", "char/shiori/calm"]:
		assert_not_null(ctx.assets.image(key), "missing image asset: %s" % key)
	for key in ["bgm/bgm_starlight", "bgm/bgm_morning", "se/se_shooting_star", "voice/v_mio_01"]:
		assert_not_null(ctx.assets.audio(key), "missing audio asset: %s" % key)
	assert_true(ctx.assets.missing_keys.is_empty(), "unexpected missing keys: %s" % str(ctx.assets.missing_keys))
	# Manifest has no duplicate/derived entries (e.g. Godot .import sidecars).
	assert_eq(ctx.assets.keys("images").size(), 7)
	assert_eq(ctx.assets.keys("audio").size(), 4)
	# Every text id used by the scripts exists in all locales, including UI strings.
	for locale in ["ja", "ko", "en"]:
		for text_id in ["ch_01", "ch_02", "ch_03", "t_0001", "t_0023", "t_brew_title", "t_brew_drop", "__var.name"]:
			assert_true(ctx.loc.has(text_id, locale), "%s missing in %s" % [text_id, locale])
	for ui_key in ["new_game", "continue", "load", "save", "gallery", "settings", "quit", "resume",
			"backlog", "backlog_empty", "pause", "language", "text_speed", "auto_delay", "close",
			"gallery_cg", "gallery_music", "gallery_empty", "empty_slot", "autosave", "slot_n",
			"confirm_title", "confirm_quit", "tagline", "master_volume", "bgm_volume", "se_volume",
			"voice_volume", "skip_unread", "stop_voice_on_advance", "fullscreen", "instant", "saved"]:
		for locale in ["ja", "ko", "en"]:
			assert_true(ctx.loc.has("__ui." + ui_key, locale), "__ui.%s missing in %s" % [ui_key, locale])


func test_demo_ui_overrides_are_active() -> void:
	var ctx: VNContext = _new_demo()
	var registry := VNRegistry.new()
	registry.setup(ctx.config, VNUiIds.default_scenes())
	assert_true(registry.missing_overrides().is_empty(), str(registry.missing_overrides()))
	assert_true(registry.is_overridden(VNUiIds.SCREEN_TITLE))
	assert_true(registry.is_overridden(VNUiIds.COMP_TEXTBOX))
	assert_false(registry.is_overridden(VNUiIds.SCREEN_ADV))
	var title: Node = registry.instantiate(VNUiIds.SCREEN_TITLE)
	assert_not_null(title)
	assert_true(title is VNTitleScreen)
	if title != null:
		title.free()
	var textbox: Node = registry.instantiate(VNUiIds.COMP_TEXTBOX)
	assert_not_null(textbox)
	assert_true(textbox is VNTextboxView)
	if textbox != null:
		textbox.free()


func test_demo_help_branch_playthrough_matches_golden_trace() -> void:
	var ctx: VNContext = _new_demo()
	var result: Dictionary = VNTestEnv.play_demo(ctx, 0)
	assert_true(bool(result["finished"]), "playthrough should reach the ending")
	var lines: Array = result["lines"]
	# Branch: opt_help -> t_0010, plugin fallback score 1 -> cloudy branch t_0014.
	assert_eq(lines[0], "t_0001")
	assert_has(lines, "t_0010")
	assert_not_has(lines, "t_0011")
	assert_has(lines, "t_0014")
	assert_not_has(lines, "t_0013")
	assert_has(lines, "t_0016")
	assert_has(lines, "t_0018")
	assert_has(lines, "t_0021")
	assert_has(lines, "t_0023")
	assert_eq(lines.back(), "t_0023")
	assert_eq(ctx.state.flags.get("mood"), 1)
	assert_eq(ctx.state.flags.get("brew_score"), 1)
	assert_eq(ctx.state.flags.get("brew_ok", "unset"), "unset")
	assert_eq(ctx.flow.screen, VNFlow.SCREEN_TITLE, "ending returns to the title screen")
	assert_eq(ctx.state.script_id, "epilogue")
	assert_true(ctx.profile.is_unlocked("cg", "cg_ending"))
	assert_true(ctx.profile.is_unlocked("bgm", "bgm_starlight"))
	assert_true(ctx.profile.is_unlocked("bgm", "bgm_morning"))
	assert_true(ctx.save.slot_info(0)["valid"], "autosave slot was written")
	assert_true(ctx.loc.missing_ids().is_empty(), "missing text ids: %s" % str(ctx.loc.missing_ids()))

	# Golden trace: the exact semantic event sequence must never change silently.
	var golden_path: String = "res://tests/golden/demo_trace.json"
	if not FileAccess.file_exists(golden_path):
		fail("golden trace missing: %s (run tests/update_golden.gd)" % golden_path)
		return
	var golden: Variant = JSON.parse_string(FileAccess.get_file_as_string(golden_path))
	assert_true(golden is Array)
	if golden is Array:
		var actual: Array = JSON.parse_string(JSON.stringify(result["trace"])) as Array
		var expected: Array = golden as Array
		assert_eq(actual.size(), expected.size(), "trace event count differs")
		var limit: int = mini(actual.size(), expected.size())
		var first_diff: int = -1
		for i in range(limit):
			if JSON.stringify(actual[i]) != JSON.stringify(expected[i]):
				first_diff = i
				break
		if first_diff >= 0:
			fail("golden trace differs at event %d:\n  expected %s\n  actual   %s" % [
				first_diff, JSON.stringify(expected[first_diff]), JSON.stringify(actual[first_diff])])


func test_demo_watch_branch_and_good_plugin_score() -> void:
	# Pick "watch" (index 1) and force a perfect brew (score 2) -> sunny branches.
	var ctx: VNContext = _new_demo(2)
	var result: Dictionary = VNTestEnv.play_demo(ctx, 1)
	assert_true(bool(result["finished"]))
	var lines: Array = result["lines"]
	assert_has(lines, "t_0011")
	assert_not_has(lines, "t_0010")
	assert_has(lines, "t_0013")
	assert_not_has(lines, "t_0014")
	assert_has(lines, "t_0020")
	assert_not_has(lines, "t_0021")
	assert_eq(ctx.state.flags.get("brew_score"), 2)
	assert_eq(ctx.state.flags.get("brew_ok"), true)
	assert_eq(ctx.state.flags.get("mood", "unset"), "unset")


func test_demo_manual_save_and_load_roundtrip() -> void:
	var ctx: VNContext = _new_demo()
	ctx.flow.start()
	assert_true(ctx.flow.new_game())
	for i in range(3):
		assert_true(ctx.runtime.send_intent(&"advance"))
	assert_eq(ctx.runtime.waiting_instruction().get("text", ""), "t_0004")
	# Save into slot 3 with a thumbnail, then return to the title.
	var thumb := Image.create(16, 9, false, Image.FORMAT_RGBA8)
	thumb.fill(Color("#334466"))
	assert_true(ctx.flow.save_slot(3, thumb))
	var info: Dictionary = ctx.save.slot_info(3)
	assert_true(bool(info["valid"]))
	assert_eq(info["meta"].get("chapter_title", ""), "第一章　星の落ちる夜")
	assert_eq(info["meta"].get("preview", ""), "夜空を横切る一筋の光。ガラス越しに、星のかけらが机へ落ちた。")
	assert_true(bool(info["meta"].get("has_thumbnail", false)))
	ctx.flow.to_title()
	assert_eq(ctx.flow.screen, VNFlow.SCREEN_TITLE)
	assert_true(ctx.flow.continue_latest(), "Continue loads the newest save (slot 3)")
	assert_eq(ctx.flow.screen, VNFlow.SCREEN_ADV)
	assert_eq(ctx.runtime.state_id, VNRuntime.State.WAIT_INPUT)
	assert_eq(ctx.runtime.waiting_instruction().get("text", ""), "t_0004")
	assert_eq(ctx.state.stage.get("bg"), "bg_atelier_night")
	assert_eq(ctx.state.stage["chars"]["mio"]["pose"], "surprised")
	assert_eq(ctx.state.audio.get("bgm"), "bgm_starlight")
	assert_eq(ctx.state.chapter, "ch_01")
	# Continue playing from the restored line.
	assert_true(ctx.runtime.send_intent(&"advance"))
	assert_eq(ctx.runtime.waiting_instruction().get("text", ""), "t_0005")


func test_demo_language_switching_changes_lines_and_speakers() -> void:
	var ctx: VNContext = _new_demo()
	ctx.flow.start()
	assert_true(ctx.flow.new_game())
	assert_true(ctx.runtime.send_intent(&"advance"))  # t_0002 (mio)
	var ja_line: VNSayLine = ctx.runtime.build_say_line(ctx.runtime.waiting_instruction())
	assert_eq(ja_line.plain, "「やっと来たね、はる！ 今夜は星がよく降るよ」")
	assert_eq(ja_line.speaker_name, "ミオ")

	ctx.settings.set_value("locale", "ko")
	var ko_line: VNSayLine = ctx.runtime.build_say_line(ctx.runtime.waiting_instruction())
	assert_eq(ko_line.locale, "ko")
	assert_eq(ko_line.plain, "「드디어 왔구나, 하루! 오늘 밤은 별이 잔뜩 내려와」")
	assert_eq(ko_line.speaker_name, "미오")

	ctx.settings.set_value("locale", "en")
	var en_line: VNSayLine = ctx.runtime.build_say_line(ctx.runtime.waiting_instruction())
	assert_eq(en_line.plain, "\"You finally made it, Haru! The stars are really falling tonight.\"")
	assert_eq(en_line.speaker_name, "Mio")
	assert_eq(ctx.state.flags.size(), 0, "changing language never mutates game state")


func test_demo_ruby_and_wait_tags_are_normalised() -> void:
	var ctx: VNContext = _new_demo()
	var main_script: VNScript = ctx.scripts.load_script("main")
	assert_not_null(main_script)
	# Find the ruby narration instruction (t_0004) and the wait-tag line (t_0015).
	for ins in main_script.instructions:
		if str(ins.get("op", "")) == "say" and str(ins.get("text", "")) == "t_0004":
			var line: VNSayLine = ctx.runtime.build_say_line(ins)
			assert_eq(line.speaker_id, "", "narration resets the speaker")
			assert_eq(line.bbcode, "夜空を[vrruby reading=よこぎ]横切[/vrruby]る一筋の光。ガラス越しに、[vrruby reading=ほし]星[/vrruby]のかけらが机へ落ちた。")
			assert_eq(line.plain, "夜空を横切る一筋の光。ガラス越しに、星のかけらが机へ落ちた。")
			var pauses: Array = line.typing.get("pauses", [])
			assert_true(pauses.is_empty())
		elif str(ins.get("op", "")) == "say" and str(ins.get("text", "")) == "t_0015":
			var line2: VNSayLine = ctx.runtime.build_say_line(ins)
			var pauses2: Array = line2.typing.get("pauses", [])
			assert_eq(pauses2.size(), 1)
			assert_eq(int(pauses2[0].get("ms", 0)), 400)
			assert_eq(line2.plain, "「……悪くない出来ね」")
