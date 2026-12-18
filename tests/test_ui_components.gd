extends VNTestCase
## Headless behavioural tests for the default UI components and screens.
##
## Nodes are mounted under the SceneTree root and driven synchronously: the tests
## call component methods and `_process(delta)` directly, so no frames are needed
## and results are deterministic in headless CI.

var env: VNTestEnv = null
var _mounted: Array[Node] = []


func _configure_base(cfg: VNConfig) -> void:
	cfg.characters = {"mio": {"ja": "ミオ", "ko": "미오", "en": "Mio", "color": "#ff9ec4"}}
	cfg.plugins_script = ""


func _make_env(extra_configure: Callable = Callable()) -> VNTestEnv:
	env = VNTestEnv.create({"name": "ui", "configure": Callable(self, "_configure_base")})
	env.install_default_text()
	env.write_text("ja", {"t_pause": "あ[w=200]い[wc]う", "t_ruby": "[ruby=かんじ]漢字[/ruby]です"})
	env.write_text("ko", {"t_pause": "아[w=200]이[wc]우", "t_ruby": "한자입니다"})
	env.write_text("en", {"t_pause": "a[w=200]b[wc]c", "t_ruby": "kanji desu"})
	if extra_configure.is_valid():
		extra_configure.call(env.config)
	return env


func _mount(node: Node) -> Node:
	(Engine.get_main_loop() as SceneTree).root.add_child(node)
	_mounted.append(node)
	return node


func _registry() -> VNRegistry:
	var registry := VNRegistry.new()
	registry.setup(env.config, VNUiIds.default_scenes())
	return registry


func after_each() -> void:
	for node in _mounted:
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			node.free()
	_mounted.clear()
	if env != null:
		env.cleanup()
		env = null


func _simple_script() -> Array:
	return [
		{"op": "label", "name": "start"},
		{"op": "say", "speaker": "mio", "text": "t_hello"},
		{"op": "say", "text": "t_bye"},
		{"op": "end"},
	]


# --- Textbox ---------------------------------------------------------------------

func test_textbox_typewriter_complete_and_clear() -> void:
	_make_env()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "say", "speaker": "mio", "text": "t_hello"},
		{"op": "text_clear"},
		{"op": "wait", "sec": 0.5},
		{"op": "say", "text": "t_bye"},
		{"op": "end"},
	])
	var tb := VNTextboxView.new()
	tb.setup(env.ctx)
	_mount(tb)
	env.ctx.settings.set_value("text_speed", 20.0)
	var shown: Array = []
	tb.line_shown.connect(func(line: VNSayLine): shown.append(line.text_id))

	assert_true(env.ctx.runtime.start())
	assert_eq(shown, ["t_hello"])
	assert_true(tb.has_active_line())
	assert_true(tb.is_typing())
	assert_false(tb.is_done())
	assert_eq(tb.current_line().text_id, "t_hello")
	assert_true(tb._nameplate.visible)
	assert_eq(tb._name_label.text, "ミオ")
	assert_false(tb._indicator.visible)

	# A small time step reveals only part of the line.
	tb._process(0.05)
	assert_true(tb.is_typing())
	assert_lt(float(tb._revealed), float(tb._total))

	# First click completes the line; second click is handed back to the caller.
	assert_true(tb.advance_or_complete())
	assert_true(tb.is_done())
	assert_false(tb.is_typing())
	assert_true(tb._indicator.visible)
	assert_false(tb.advance_or_complete(), "completed line must be advanced by the screen")
	assert_true(env.ctx.runtime.send_intent(&"advance"))
	# text_clear runs in the same step and clears the textbox, then a timer waits.
	assert_eq(env.ctx.runtime.state_id, VNRuntime.State.WAIT_TIMER)
	assert_false(tb.has_active_line())
	assert_false(tb._nameplate.visible)
	assert_false(tb._indicator.visible)
	assert_eq(tb._text.text, "")
	# When the timer elapses, the runtime emits say_shown for the next line.
	env.ctx.runtime.tick(1.0)
	assert_true(tb.has_active_line())
	assert_eq(tb.current_line().text_id, "t_bye")
	assert_true(tb.is_typing())
	assert_false(tb._nameplate.visible, "narration hides the nameplate")

	# Instant speed shows the whole line immediately.
	env.ctx.settings.set_value("text_speed", 0.0)
	assert_true(env.ctx.runtime.send_intent(&"advance"))  # completes + advances -> end
	assert_eq(env.ctx.runtime.state_id, VNRuntime.State.FINISHED)
	assert_true(env.ctx.runtime.start())
	assert_true(tb.is_done())
	assert_false(tb.is_typing())
	assert_true(tb._indicator.visible)


func test_textbox_wait_tags_pause_typing() -> void:
	_make_env()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "say", "text": "t_pause"},
		{"op": "end"},
	])
	var tb := VNTextboxView.new()
	tb.setup(env.ctx)
	_mount(tb)
	env.ctx.settings.set_value("text_speed", 100.0)
	assert_true(env.ctx.runtime.start())
	assert_true(tb.is_typing())
	assert_eq(int(tb._total), 3)
	# After 10 ms one character is revealed and the 200 ms wait starts.
	tb._process(0.01)
	assert_almost_eq(tb._revealed, 1.0, 0.001)
	assert_almost_eq(tb._pause_timer, 0.2, 0.001)
	assert_eq(tb._text.visible_characters, 1)
	# While the timer runs, no new characters appear.
	tb._process(0.1)
	assert_eq(tb._text.visible_characters, 1)
	# Once it expires, typing resumes and stops at the click-wait tag with indicator visible.
	tb._process(0.15)
	assert_true(tb._wait_click)
	assert_true(tb._indicator.visible, "click-wait shows the continue indicator")
	assert_true(tb.is_typing(), "waiting for a click still counts as typing")
	assert_false(tb.is_done())
	# Clicking on [wc] resumes typing rather than skipping the rest of the line.
	assert_true(tb.advance_or_complete())
	assert_false(tb._wait_click)
	assert_false(tb._indicator.visible)
	assert_true(tb.is_typing())
	assert_false(tb.is_done())
	# Next process reveals the final character and finishes the line.
	tb._process(0.05)
	assert_true(tb.is_done())
	assert_eq(tb._text.visible_characters, -1)


func test_textbox_click_mid_typing_stops_at_next_click_wait() -> void:
	_make_env()
	env.write_text("ja", {"t_multi_wc": "一二[wc]三四[wc]五"})
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "say", "text": "t_multi_wc"},
		{"op": "end"},
	])
	var tb := VNTextboxView.new()
	tb.setup(env.ctx)
	_mount(tb)
	env.ctx.settings.set_value("text_speed", 10.0)
	assert_true(env.ctx.runtime.start())
	# Clicking while typing before the first [wc] fast-forwards to the first [wc] and pauses.
	assert_true(tb.advance_or_complete())
	assert_true(tb._wait_click)
	assert_eq(tb._text.visible_characters, 2)
	# Clicking on the first [wc] resumes typing; clicking again fast-forwards to the second [wc].
	assert_true(tb.advance_or_complete())
	assert_false(tb._wait_click)
	assert_true(tb.advance_or_complete())
	assert_true(tb._wait_click)
	assert_eq(tb._text.visible_characters, 4)
	# Clicking on the second [wc] resumes, then a final click finishes the line.
	assert_true(tb.advance_or_complete())
	assert_true(tb.advance_or_complete())
	assert_true(tb.is_done())
	assert_false(tb.advance_or_complete())


func test_textbox_locale_refresh_retranslates_visible_line() -> void:
	_make_env()
	env.write_script("main", _simple_script())
	var tb := VNTextboxView.new()
	tb.setup(env.ctx)
	_mount(tb)
	env.ctx.settings.set_value("text_speed", 0.0)
	assert_true(env.ctx.runtime.start())
	assert_eq(tb.current_line().plain, "こんにちは、はる！")
	env.ctx.settings.set_value("locale", "en")
	assert_eq(tb.current_line().plain, "Hello, Haru!")
	assert_eq(tb.current_line().locale, "en")
	assert_true(tb.is_done(), "refreshed line is shown complete")


# --- VNTextLabel / ruby ------------------------------------------------------------

func test_text_label_ruby_metrics_and_reveal() -> void:
	_make_env()
	var label := VNTextLabel.new()
	_mount(label)
	label.add_theme_font_size_override("normal_font_size", 30)
	label.set_bbcode("[vrruby reading=かんじ]漢字[/vrruby]です")
	assert_eq(label.ruby_pad(), int(ceil(30.0 * label.ruby_scale)) + 6)
	label.refresh_spacing()
	assert_eq(label.get_theme_constant("line_separation"), int(ceil(30.0 * label.ruby_scale)) + 4)
	label.set_visible_chars(2)
	assert_eq(label.visible_characters, 2)
	label.set_visible_chars(-1)
	assert_eq(label.visible_characters, -1)
	assert_false(label.clip_contents, "ruby readings may extend above the label rect")
	# _draw without recorded glyphs must be a harmless no-op.
	VNRubyEffect.clear_records(label.get_instance_id())
	label._draw()


func test_text_label_ruby_isolation_adjacent_and_wrapped_spans() -> void:
	_make_env()
	var label_a := VNTextLabel.new()
	var label_b := VNTextLabel.new()
	_mount(label_a)
	_mount(label_b)
	assert_ne(label_a._ruby_effect.owner_id, label_b._ruby_effect.owner_id)
	# Two labels keep independent ruby glyph buffers.
	VNRubyEffect.records_by_owner[label_a.get_instance_id()] = [{"start": 0, "rel": 0, "origin": Vector2(0, 20), "reading": "あ"}]
	VNRubyEffect.records_by_owner[label_b.get_instance_id()] = [{"start": 0, "rel": 0, "origin": Vector2(0, 20), "reading": "い"}]
	assert_eq(VNRubyEffect.consume_records(label_a.get_instance_id()).size(), 1)
	assert_eq(VNRubyEffect.consume_records(label_b.get_instance_id()).size(), 1)

	# Adjacent ruby spans with identical readings stay separate because `rel` resets to 0.
	var adjacent_spans: Array[Dictionary] = VNTextLabel._build_ruby_spans([
		{"start": 0, "rel": 0, "origin": Vector2(0, 24), "advance": 20.0, "reading": "とき"},
		{"start": 1, "rel": 0, "origin": Vector2(20, 24), "advance": 20.0, "reading": "とき"},
	], 24.0)
	assert_eq(adjacent_spans.size(), 2)
	assert_almost_eq(float(adjacent_spans[0]["x_max"]), 20.0)
	assert_almost_eq(float(adjacent_spans[1]["x_min"]), 20.0)

	# A single multi-glyph ruby span wrapped onto two lines emits only one reading over the widest segment.
	var wrapped_spans: Array[Dictionary] = VNTextLabel._build_ruby_spans([
		{"start": 0, "rel": 0, "origin": Vector2(100, 24), "advance": 12.0, "reading": "かんじ"},
		{"start": 1, "rel": 1, "origin": Vector2(0, 56), "advance": 12.0, "reading": "かんじ"},
		{"start": 2, "rel": 2, "origin": Vector2(12, 56), "advance": 12.0, "reading": "かんじ"},
	], 24.0)
	assert_eq(wrapped_spans.size(), 1)
	assert_almost_eq(float(wrapped_spans[0]["y"]), 56.0)
	assert_almost_eq(float(wrapped_spans[0]["x_min"]), 0.0)
	assert_almost_eq(float(wrapped_spans[0]["x_max"]), 24.0)


# --- Choices ---------------------------------------------------------------------

func test_choice_list_shows_localises_and_selects() -> void:
	_make_env()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "say", "text": "t_hello"},
		{"op": "choice", "prompt": "t_chapter", "options": [
			{"text": "t_choice_a", "target": "a"},
			{"text": "t_choice_b", "target": "b"},
		]},
		{"op": "label", "name": "a"},
		{"op": "say", "text": "t_choice_a"},
		{"op": "end"},
		{"op": "label", "name": "b"},
		{"op": "say", "text": "t_choice_b"},
		{"op": "end"},
	])
	var list := VNChoiceListView.new()
	list.setup(env.ctx)
	_mount(list)
	env.ctx.settings.set_value("text_speed", 0.0)
	assert_true(env.ctx.runtime.start())
	assert_false(list.is_showing())
	assert_true(env.ctx.runtime.send_intent(&"advance"))
	assert_eq(env.ctx.runtime.state_id, VNRuntime.State.WAIT_CHOICE)
	assert_true(list.is_showing())
	assert_eq(list.option_count(), 2)
	assert_eq(list._prompt.text, "第一章")
	assert_eq((list._box.get_child(0) as Button).text, "はい")
	assert_eq((list._box.get_child(1) as Button).text, "いいえ")

	# Language switch re-renders the buttons while the choice is still open.
	env.ctx.settings.set_value("locale", "en")
	assert_eq(list._prompt.text, "Chapter 1")
	assert_eq((list._box.get_child(0) as Button).text, "Yes")
	assert_eq((list._box.get_child(1) as Button).text, "No")
	env.ctx.settings.set_value("locale", "ja")

	# Selecting option 1 resolves the choice and hides the list.
	list.select(1)
	assert_false(list.is_showing())
	assert_eq(list.option_count(), 0)
	assert_eq(env.ctx.runtime.state_id, VNRuntime.State.WAIT_INPUT)
	assert_eq(env.ctx.runtime.waiting_instruction().get("text", ""), "t_choice_b")


# --- Stage -----------------------------------------------------------------------

func test_stage_view_tracks_events_and_rebuilds() -> void:
	_make_env()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "bg", "id": "bg_room"},
		{"op": "char_show", "char": "mio", "pose": "smile", "pos": "center", "layer": 1},
		{"op": "char_show", "char": "shiori", "pose": "calm", "pos": 0.3, "layer": 2},
		{"op": "cg_show", "id": "cg_01"},
		{"op": "fx", "name": "shake", "params": {"strength": 4.0}},
		{"op": "transition", "kind": "flash", "dur": 0.1},
		{"op": "movie", "id": "opening"},
		{"op": "say", "text": "t_hello"},
		{"op": "cg_hide"},
		{"op": "char_hide", "char": "mio"},
		{"op": "char_hide_all"},
		{"op": "end"},
	])
	var stage := VNStageView.new()
	stage.setup(env.ctx)
	_mount(stage)
	var fx_events: Array = []
	stage.fx_played.connect(func(name: String, params: Dictionary): fx_events.append([name, params]))
	assert_true(env.ctx.runtime.start())
	# Missing assets are replaced by placeholders instead of failing.
	assert_eq(stage.current_bg(), "bg_room")
	assert_eq(stage.current_cg(), "cg_01")
	assert_eq(stage.visible_chars(), ["mio", "shiori"])
	assert_true(env.ctx.assets.missing_keys.has("bg/bg_room"))
	assert_eq(fx_events.size(), 1)
	assert_eq(fx_events[0][0], "shake")
	assert_true(stage._movie_placeholder.visible, "missing movie shows a placeholder")

	# Rebuild from a snapshot (used when loading a save), including persistent fade_out.
	stage.rebuild({
		"bg": "bg_other",
		"chars": {"mio": {"pose": "surprised", "pos": "left", "layer": 1, "flip": true}},
		"cg": "",
		"movie": "",
		"fx": {"fade_out": {"dur": 0.3}},
	})
	assert_eq(stage.current_bg(), "bg_other")
	assert_eq(stage.current_cg(), "")
	assert_eq(stage.visible_chars(), ["mio"])
	var entry: Dictionary = stage._chars["mio"]
	assert_eq(entry.get("pose"), "surprised")
	assert_true((entry.get("node") as TextureRect) != null or (entry.get("node") as Control) != null)
	assert_false(stage._movie_placeholder.visible)
	assert_almost_eq(stage._fade.color.a, 1.0)
	# Stopping a movie clears stage["movie"] via movie_stopped.
	env.ctx.state.stage["movie"] = "opening"
	stage._movie_placeholder.visible = true
	stage.stop_movie()
	assert_eq(env.ctx.state.stage.get("movie"), "")

	# Finishing the line runs the trailing stage instructions.
	assert_true(env.ctx.runtime.send_intent(&"advance"))
	assert_eq(env.ctx.runtime.state_id, VNRuntime.State.FINISHED)
	assert_eq(stage.current_cg(), "")
	assert_eq(stage.visible_chars(), [])
	# Position mapping understands names and free floats.
	assert_almost_eq(VNStageView._pos_to_anchor("left"), 0.26)
	assert_almost_eq(VNStageView._pos_to_anchor("center"), 0.5)
	assert_almost_eq(VNStageView._pos_to_anchor(0.33), 0.33)
	assert_almost_eq(VNStageView._pos_to_anchor("bogus"), 0.5)


func test_stage_view_crossfade_cleanup_and_placeholder_upgrade() -> void:
	env = VNTestEnv.create({"name": "ui_stage2", "configure": Callable(self, "_configure_base"), "create_context": false})
	env.install_default_text()
	# Use an imported texture through the public resolver, without pinning resources.
	var images: Dictionary = {}
	for key in ["bg/bg_a", "bg/bg_b", "cg/cg_a", "cg/cg_b", "char/mio/smile"]:
		images[key] = "res://icon.svg"
	env.write_manifest(images)
	env.build_context()
	var stage := VNStageView.new()
	stage.setup(env.ctx)
	_mount(stage)

	# Interrupted background crossfade keeps at most current + pending-old nodes.
	stage.show_bg("bg_a", "cut")
	stage.show_bg("bg_b", "fade", 0.5)
	stage.show_bg("bg_a", "fade", 0.5)
	assert_eq(stage.current_bg(), "bg_a")
	assert_eq(stage._bg_layer.get_child_count(), 3)
	assert_true(stage._bg_layer.get_child(0).is_queued_for_deletion(), "first background is released")
	assert_false(stage._bg_layer.get_child(1).is_queued_for_deletion(), "previous background waits for the fade")
	stage._finish_bg_crossfade()
	assert_true(stage._bg_layer.get_child(1).is_queued_for_deletion())

	# Interrupted CG crossfade followed by hide_cg leaves nothing visible behind.
	stage.show_cg("cg_a", "cut")
	stage.show_cg("cg_b", "fade", 0.5)
	stage.hide_cg("cut")
	assert_eq(stage.current_cg(), "")
	for child in stage._cg_layer.get_children():
		assert_true(child.is_queued_for_deletion(), "stale CG must be released")
	assert_null(stage._cg_old)

	# Placeholder -> real art upgrade, and missing pose hides / restores visibility.
	stage.show_char("mio", "sad", "center", 1, false, "cut", 0.0)   # missing: placeholder
	var first_node: Control = stage._chars["mio"]["node"] as Control
	assert_true(first_node is ColorRect)
	stage.show_char("mio", "smile", "center", 1, false, "cut", 0.0)  # upgraded to a sprite
	var second_node: TextureRect = stage._chars["mio"]["node"] as TextureRect
	assert_not_null(second_node)
	assert_true(second_node.texture != null)
	assert_true(second_node.visible)
	assert_true(first_node.is_queued_for_deletion())
	stage.show_char("mio", "sad", "center", 1, false, "cut", 0.0)   # missing pose hides
	assert_false(second_node.visible)
	stage.show_char("mio", "smile", "center", 1, false, "cut", 0.0)  # valid pose shows again
	assert_true(second_node.visible)


# --- Backlog ---------------------------------------------------------------------

func test_backlog_view_lists_localised_entries() -> void:
	_make_env()
	env.write_text("ja", {"t_coins": "所持金:[var=coins]G ([name])"})
	env.write_text("ko", {"t_coins": "소지금:[var=coins]G ([name])"})
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "set", "var": "coins", "operator": "=", "value": 10},
		{"op": "say", "speaker": "mio", "text": "t_coins", "voice": "v_001"},
		{"op": "set", "var": "coins", "operator": "=", "value": 99},
		{"op": "say", "text": "t_bye"},
		{"op": "end"},
	])
	var backlog := VNBacklogView.new()
	backlog.setup(env.ctx)
	_mount(backlog)
	var closed_count: Array = []
	var replayed: Array = []
	backlog.closed.connect(func(): closed_count.append(true))
	backlog.voice_replay_requested.connect(func(vid: String): replayed.append(vid))
	backlog.open()
	assert_true(backlog.visible)
	assert_true(backlog._empty.visible, "empty backlog shows the placeholder text")
	backlog.close()
	assert_false(backlog.visible)
	assert_eq(closed_count.size(), 1)

	env.ctx.settings.set_value("text_speed", 0.0)
	assert_true(env.ctx.runtime.start())
	assert_true(env.ctx.runtime.send_intent(&"advance"))  # coins becomes 99, second line shown
	backlog.open()
	assert_false(backlog._empty.visible)
	# Two entries, each followed by a separator.
	assert_eq(backlog._list.get_child_count(), 4)
	var first_row: VBoxContainer = backlog._list.get_child(0) as VBoxContainer
	var first_header: HBoxContainer = first_row.get_child(0) as HBoxContainer
	assert_eq((first_header.get_node("Speaker") as Label).text, "ミオ")
	var voice_btn: Button = first_header.get_node("VoiceButton") as Button
	assert_not_null(voice_btn)
	voice_btn.pressed.emit()
	assert_eq(replayed, ["v_001"])
	var first_body: VNTextLabel = first_row.get_node("BodyMargin/Body") as VNTextLabel
	assert_eq(first_body.get_parsed_text(), "所持金:10G (はる)", "past flag value stays frozen at 10")
	# Switching locale translates the line and __var.name while still preserving frozen coins=10.
	env.ctx.settings.set_value("locale", "ko")
	var row_after: VBoxContainer = backlog._list.get_child(0) as VBoxContainer
	assert_eq((row_after.get_child(0).get_node("Speaker") as Label).text, "미오")
	assert_eq((row_after.get_node("BodyMargin/Body") as VNTextLabel).get_parsed_text(), "소지금:10G (하루)")
	backlog.close()
	assert_eq(closed_count.size(), 2)


# --- Pause menu / confirm dialog ---------------------------------------------------

func test_pause_menu_signals_and_localisation() -> void:
	_make_env()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "chapter", "text": "t_chapter"},
		{"op": "say", "text": "t_hello"},
		{"op": "end"},
	])
	env.ctx.runtime.start()
	var menu := VNPauseMenu.new()
	menu.setup(env.ctx)
	_mount(menu)
	var fired: Array = []
	menu.resume_requested.connect(func(): fired.append("resume"))
	menu.save_requested.connect(func(): fired.append("save"))
	menu.load_requested.connect(func(): fired.append("load"))
	menu.backlog_requested.connect(func(): fired.append("backlog"))
	menu.settings_requested.connect(func(): fired.append("settings"))
	menu.title_requested.connect(func(): fired.append("title"))
	menu.quit_requested.connect(func(): fired.append("quit"))
	menu.open()
	assert_true(menu.visible)
	assert_eq(menu._title.text, "メニュー")
	assert_eq(menu._buttons["resume"].text, "再開")
	assert_has(menu._info.text, "第一章")
	for key in ["resume", "save", "load", "backlog", "settings", "title", "quit"]:
		menu._emit_and(key)
	assert_eq(fired, ["resume", "save", "load", "backlog", "settings", "title", "quit"])
	env.ctx.settings.set_value("locale", "en")
	assert_eq(menu._title.text, "Menu")
	assert_eq(menu._buttons["resume"].text, "Resume")
	assert_eq(menu._buttons["title"].text, "Return to Title")
	menu.close()
	assert_false(menu.visible)


func test_confirm_dialog_callbacks() -> void:
	_make_env()
	var dialog := VNConfirmDialog.new()
	dialog.setup(env.ctx)
	_mount(dialog)
	var answers: Array = []
	var calls: Array = []
	dialog.answered.connect(func(yes: bool): answers.append(yes))
	dialog.ask("Proceed?", func(): calls.append("yes"), "Proceed", "Back")
	assert_true(dialog.visible)
	assert_eq(dialog._yes_button.text, "Proceed")
	assert_eq(dialog._no_button.text, "Back")
	dialog._confirm()
	assert_false(dialog.visible)
	assert_eq(calls, ["yes"])
	assert_eq(answers, [true])
	# Cancelling does not run the callback.
	dialog.ask("Again?", func(): calls.append("second"))
	assert_eq(dialog._yes_button.text, "はい")
	dialog._cancel()
	assert_eq(calls, ["yes"])
	assert_eq(answers, [true, false])
	# cancel() behaves like pressing No; dismiss() stays silent.
	dialog.ask("Third?", func(): calls.append("third"))
	dialog.cancel()
	assert_eq(answers, [true, false, false])
	dialog.ask("Fourth?", func(): calls.append("fourth"))
	dialog.dismiss()
	assert_false(dialog.visible)
	assert_eq(answers.size(), 3)


# --- Save / load overlay -----------------------------------------------------------

func test_save_load_view_saves_then_loads() -> void:
	_make_env()
	env.write_script("main", _simple_script())
	var flow: VNFlow = env.ctx.flow
	flow.autosave_enabled = false
	flow.start()
	assert_true(flow.new_game())
	env.ctx.settings.set_value("text_speed", 0.0)
	var view := VNSaveLoadView.new()
	view.setup(env.ctx)
	_mount(view)
	var saved: Array = []
	var loaded: Array = []
	var closed: Array = []
	view.slot_saved.connect(func(slot: int): saved.append(slot))
	view.slot_loaded.connect(func(slot: int): loaded.append(slot))
	view.closed.connect(func(): closed.append(true))

	view.open("save")
	assert_true(view.visible)
	assert_eq(view.mode(), "save")
	assert_eq(view._title.text, "セーブ")
	view._on_slot_pressed(1)
	assert_eq(saved, [1])
	assert_true(bool(env.ctx.save.slot_info(1)["valid"]))
	assert_has(view._hint.text, "スロット 1")
	# Autosave slot is read-only in save mode.
	view._on_slot_pressed(0)
	assert_false(bool(env.ctx.save.slot_info(0)["valid"]))

	# Switch to load mode: empty slots are ignored, the saved slot restores.
	view.open("load")
	assert_eq(view._title.text, "ロード")
	view._on_slot_pressed(2)
	assert_true(loaded.is_empty())
	assert_true(view.visible)
	view._on_slot_pressed(1)
	assert_eq(loaded, [1])
	assert_eq(closed.size(), 1, "successful load closes the overlay")
	assert_false(view.visible)
	assert_eq(flow.screen, VNFlow.SCREEN_ADV)
	assert_eq(env.ctx.runtime.state_id, VNRuntime.State.WAIT_INPUT)
	assert_eq(env.ctx.runtime.waiting_instruction().get("text", ""), "t_hello")
	env.ctx.settings.set_value("locale", "ko")
	view.open("load")
	assert_eq(view._title.text, "불러오기")
	# Save card preview dynamically switches to Korean instead of keeping saved Japanese text.
	var meta_ko: Dictionary = env.ctx.save.slot_info(1)["meta"]
	assert_eq(view._resolve_preview_text(meta_ko), "미오「안녕, 하루!」")
	view.close()
	assert_eq(closed.size(), 2)


func test_save_load_view_protects_incompatible_saves() -> void:
	_make_env()
	env.write_script("main", _simple_script())
	env.ctx.flow.autosave_enabled = false
	env.ctx.flow.start()
	assert_true(env.ctx.flow.new_game())
	assert_true(env.ctx.flow.save_slot(1))

	# Bump game version so slot 1 becomes incompatible.
	env.config.version = "2.0.0"
	env.build_context()
	env.ctx.flow.autosave_enabled = false
	env.ctx.flow.start()
	assert_true(env.ctx.flow.new_game())
	var view := VNSaveLoadView.new()
	view.setup(env.ctx)
	_mount(view)
	var saved: Array = []
	view.slot_saved.connect(func(slot: int): saved.append(slot))
	view.open("save")
	var info: Dictionary = env.ctx.save.slot_info(1)
	assert_eq(info.get("status"), "incompatible")
	assert_has(view._unusable_label(info), "非互換セーブ")
	assert_has(view._unusable_label(info), "v1.0.0")
	# Clicking an incompatible slot in save mode asks for confirmation instead of overwriting immediately.
	view._on_slot_pressed(1)
	assert_true(saved.is_empty(), "must not overwrite incompatible save without confirmation")
	assert_not_null(view._confirm)
	assert_true(view._confirm.visible)
	view._confirm._cancel()
	assert_true(saved.is_empty())
	assert_eq(env.ctx.save.slot_info(1).get("status"), "incompatible")
	# Confirming overwrites with the new version.
	view._on_slot_pressed(1)
	view._confirm._confirm()
	assert_eq(saved, [1])
	assert_eq(env.ctx.save.slot_info(1).get("status"), "valid")


# --- Settings overlay ----------------------------------------------------------------

func test_settings_view_controls_update_settings() -> void:
	_make_env()
	var view := VNSettingsView.new()
	view.setup(env.ctx)
	_mount(view)
	var closed: Array = []
	view.closed.connect(func(): closed.append(true))
	view.open()
	assert_true(view.visible)
	assert_eq(view._title.text, "設定")
	assert_eq(view._speed_value.text, "45 cps")
	assert_eq(view._volume_values["bgm_volume"].text, "80%")

	view._on_language_selected(1)
	assert_eq(env.ctx.loc.get_locale(), "ko")
	assert_eq(view._title.text, "설정")
	view._on_language_selected(0)
	assert_eq(env.ctx.loc.get_locale(), "ja")

	view._on_speed_changed(80.0)
	assert_eq(env.ctx.settings.get_value("text_speed"), 80.0)
	assert_eq(view._speed_value.text, "80 cps")
	view._on_speed_changed(0.0)
	assert_eq(view._speed_value.text, "瞬時")
	view._on_auto_changed(2.5)
	assert_eq(env.ctx.settings.get_value("auto_delay"), 2.5)
	assert_eq(view._auto_value.text, "2.5 s")
	view._on_volume_changed(50.0, "bgm_volume")
	assert_almost_eq(float(env.ctx.settings.get_value("bgm_volume")), 0.5)
	assert_eq(view._volume_values["bgm_volume"].text, "50%")
	view._on_check_toggled(true, "skip_unread")
	assert_eq(env.ctx.settings.get_value("skip_unread"), true)
	view._on_check_toggled(true, "fullscreen")
	assert_eq(env.ctx.settings.get_value("fullscreen"), true)
	# The values survive a reload of the overlay.
	view._refresh_values()
	assert_eq(view._speed_slider.value, 0.0)
	assert_true((view._checks["skip_unread"] as CheckBox).button_pressed)
	view.close()
	assert_false(view.visible)
	assert_eq(closed.size(), 1)


# --- Default title screen ------------------------------------------------------------

func test_default_title_screen_actions_and_overlay() -> void:
	_make_env()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "chapter", "text": "t_chapter"},
		{"op": "say", "text": "t_hello"},
		{"op": "end"},
	])
	var registry := _registry()
	var title: VNTitleScreen = registry.instantiate(VNUiIds.SCREEN_TITLE) as VNTitleScreen
	assert_not_null(title)
	_mount(title)
	title.bind(env.ctx, env.ctx.flow, registry)
	assert_eq(title._title_label.text, "Test Title")
	# Default title screen must never stamp kit branding onto a ported game.
	for child in title._title_label.get_parent().get_children():
		if child is Label:
			assert_false("VN PORT KIT" in (child as Label).text, "no kit branding in title UI")
	assert_eq(title._buttons["new_game"].text, "はじめから")
	assert_true(title._buttons["continue"].disabled)
	assert_true(title._buttons["load"].disabled)
	# Language switch updates the labels live.
	env.ctx.settings.set_value("locale", "ko")
	assert_eq(title._buttons["new_game"].text, "새로 시작")
	env.ctx.settings.set_value("locale", "ja")
	# Settings overlay opens and closes through the registry component.
	title._on_settings()
	assert_not_null(title._overlay)
	assert_true(title._overlay is VNSettingsView)
	title._close_overlay()
	assert_null(title._overlay)
	# Quit asks for confirmation first.
	title._request_quit()
	var confirm: VNConfirmDialog = null
	for child in title.get_children():
		if child is VNConfirmDialog:
			confirm = child as VNConfirmDialog
	assert_not_null(confirm)
	if confirm != null:
		assert_true(confirm.visible)
		confirm.cancel()
	# Starting a new game switches the flow to the ADV screen.
	title._on_new_game()
	assert_eq(env.ctx.flow.screen, VNFlow.SCREEN_ADV)
	assert_eq(env.ctx.runtime.state_id, VNRuntime.State.WAIT_INPUT)
	# Back to the title: Continue is now enabled because a save exists.
	env.ctx.flow.to_title()
	title._refresh()
	assert_false(title._buttons["continue"].disabled)


# --- Default ADV screen --------------------------------------------------------------

func _adv_script() -> Array:
	return [
		{"op": "label", "name": "start"},
		{"op": "chapter", "text": "t_chapter"},
		{"op": "say", "speaker": "mio", "text": "t_hello"},
		{"op": "say", "text": "t_bye"},
		{"op": "choice", "options": [
			{"text": "t_choice_a", "target": "a"},
			{"text": "t_choice_b", "target": "b"},
		]},
		{"op": "label", "name": "a"},
		{"op": "say", "text": "t_choice_a"},
		{"op": "end"},
		{"op": "label", "name": "b"},
		{"op": "say", "text": "t_choice_b"},
		{"op": "end"},
	]


func _mount_adv_screen() -> VNAdvScreenDefault:
	var registry := _registry()
	var screen: VNAdvScreenDefault = registry.instantiate(VNUiIds.SCREEN_ADV) as VNAdvScreenDefault
	assert_not_null(screen)
	_mount(screen)
	screen.bind(env.ctx, env.ctx.flow, registry)
	return screen


func test_adv_screen_advance_flow_and_choice() -> void:
	_make_env()
	env.write_script("main", _adv_script())
	env.ctx.flow.autosave_enabled = false
	var screen: VNAdvScreenDefault = _mount_adv_screen()
	var tb: VNTextboxView = screen._textbox as VNTextboxView
	var choices: VNChoiceListView = screen._choice_list as VNChoiceListView
	env.ctx.settings.set_value("text_speed", 20.0)

	assert_true(env.ctx.runtime.start())
	assert_true(tb.has_active_line())
	# First press completes the typewriter; the second advances to the next line.
	screen._do_advance()
	assert_true(tb.is_done())
	assert_eq(tb.current_line().text_id, "t_hello")
	screen._do_advance()
	assert_eq(tb.current_line().text_id, "t_bye")
	assert_true(tb.is_typing())
	screen._do_advance()  # completes t_bye
	screen._do_advance()  # advances into the choice
	assert_eq(env.ctx.runtime.state_id, VNRuntime.State.WAIT_CHOICE)
	assert_true(choices.is_showing())
	# Presses are ignored while a choice is pending.
	screen._do_advance()
	assert_eq(env.ctx.runtime.state_id, VNRuntime.State.WAIT_CHOICE)
	choices.select(0)
	assert_eq(env.ctx.runtime.state_id, VNRuntime.State.WAIT_INPUT)
	assert_eq(tb.current_line().text_id, "t_choice_a")
	screen._do_advance()
	screen._do_advance()
	assert_eq(env.ctx.runtime.state_id, VNRuntime.State.FINISHED)
	assert_eq(env.ctx.flow.screen, VNFlow.SCREEN_TITLE, "finishing returns to the title screen")


func test_adv_screen_overlays_stack_and_confirm() -> void:
	_make_env()
	env.write_script("main", _adv_script())
	env.ctx.flow.autosave_enabled = false
	env.ctx.flow.start()
	var screen: VNAdvScreenDefault = _mount_adv_screen()
	env.ctx.settings.set_value("text_speed", 0.0)
	assert_true(env.ctx.flow.new_game())
	assert_eq(screen._overlays.size(), 0)

	# Pause -> Save overlay -> back to pause -> closed.
	screen._open_pause()
	assert_eq(screen._overlays.size(), 1)
	assert_true(screen._pause_menu.visible)
	screen._pause_menu.save_requested.emit()
	assert_eq(screen._overlays.size(), 2)
	var save_view: VNSaveLoadView = screen._overlays.back() as VNSaveLoadView
	assert_not_null(save_view)
	assert_false(screen._pause_menu.visible, "previous overlay is hidden while a child is open")
	assert_eq(save_view.mode(), "save")
	save_view._on_slot_pressed(1)
	assert_true(bool(env.ctx.save.slot_info(1)["valid"]))
	screen._pop_overlay()
	assert_eq(screen._overlays.size(), 1)
	assert_true(screen._pause_menu.visible, "closing a child overlay reveals the pause menu again")
	screen._pop_overlay()
	assert_eq(screen._overlays.size(), 0)

	# Backlog overlay closes itself via its signal.
	screen._open_simple_overlay(VNUiIds.COMP_BACKLOG)
	assert_eq(screen._overlays.size(), 1)
	var backlog: VNBacklogView = screen._overlays.back() as VNBacklogView
	assert_not_null(backlog)
	backlog.close()
	assert_eq(screen._overlays.size(), 0)

	# Settings overlay.
	screen._open_simple_overlay(VNUiIds.COMP_SETTINGS)
	assert_eq(screen._overlays.size(), 1)
	var settings_view: VNSettingsView = screen._overlays.back() as VNSettingsView
	assert_not_null(settings_view)
	settings_view.close()
	assert_eq(screen._overlays.size(), 0)

	# Return-to-title asks for confirmation, then clears overlays and leaves the game.
	screen._open_pause()
	screen._pause_menu.title_requested.emit()
	assert_not_null(screen._confirm)
	assert_true(screen._confirm.visible)
	screen._confirm._cancel()
	assert_eq(env.ctx.flow.screen, VNFlow.SCREEN_ADV)
	screen._confirm_to_title()
	screen._confirm._confirm()
	assert_eq(env.ctx.flow.screen, VNFlow.SCREEN_TITLE)
	assert_eq(screen._overlays.size(), 0)
	assert_false(env.ctx.runtime.is_active())


func test_adv_screen_auto_and_skip_modes() -> void:
	_make_env()
	env.write_script("main", _simple_script())
	env.ctx.flow.autosave_enabled = false
	env.ctx.flow.start()
	var screen: VNAdvScreenDefault = _mount_adv_screen()
	var tb: VNTextboxView = screen._textbox as VNTextboxView
	env.ctx.settings.set_value("text_speed", 0.0)
	env.ctx.settings.set_value("auto_delay", 0.5)
	assert_true(env.ctx.flow.new_game())
	assert_eq(tb.current_line().text_id, "t_hello")

	# Auto mode waits for the delay, then advances; it does not advance earlier.
	screen._toggle_auto()
	assert_true(screen._auto_enabled)
	assert_false(screen._skip_enabled)
	screen._process(0.2)
	assert_eq(tb.current_line().text_id, "t_hello")
	screen._process(0.2)
	assert_eq(tb.current_line().text_id, "t_hello")
	screen._process(0.2)
	assert_eq(tb.current_line().text_id, "t_bye")
	screen._toggle_auto()
	assert_false(screen._auto_enabled)

	# Skip mode with "skip unread" off stops at unread lines.
	assert_false(bool(env.ctx.settings.get_value("skip_unread")))
	screen._toggle_skip()
	assert_true(screen._skip_enabled)
	screen._process(0.1)
	assert_false(screen._skip_enabled, "unread line stops toggled skip mode")
	assert_eq(tb.current_line().text_id, "t_bye")

	# With both lines already read, skip mode advances automatically.
	env.ctx.profile.mark_read("t_bye")
	assert_true(env.ctx.runtime.start())  # restart: t_hello is read, t_bye is marked read
	assert_true(tb.current_line().was_read)
	screen._toggle_skip()
	screen._process(0.01)
	assert_eq(tb.current_line().text_id, "t_hello")
	screen._process(0.06)
	assert_eq(tb.current_line().text_id, "t_bye")
	screen._process(0.06)
	assert_eq(env.ctx.runtime.state_id, VNRuntime.State.FINISHED)
	assert_eq(env.ctx.flow.screen, VNFlow.SCREEN_TITLE)


# --- Default gallery screen ------------------------------------------------------------

func test_gallery_screen_lists_unlocked_entries() -> void:
	_make_env()
	env.write_manifest(
		{"cg/cg_ending": "res://game/assets/cg/cg_ending.png"},
		{"bgm/bgm_morning": "res://game/assets/audio/bgm/bgm_morning.ogg",
			"bgm/bgm_starlight": "res://game/assets/audio/bgm/bgm_starlight.ogg"},
		{},
	)
	env.ctx.assets.load_manifest(env.data_root)
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "bgm", "id": "bgm_starlight"},
		{"op": "cg_show", "id": "cg_ending"},
		{"op": "say", "speaker": "mio", "text": "t_hello"},
		{"op": "bgm", "id": "bgm_morning"},
		{"op": "end"},
	])
	var ctx: VNContext = env.ctx
	assert_true(bool(VNTestEnv.play_through(ctx, 0)["finished"]))
	var registry := _registry()
	var gallery: VNGalleryScreenDefault = registry.instantiate(VNUiIds.SCREEN_GALLERY) as VNGalleryScreenDefault
	assert_not_null(gallery)
	_mount(gallery)
	gallery.bind(ctx, ctx.flow, registry)
	assert_eq(gallery.cg_keys(), PackedStringArray(["cg/cg_ending"]))
	assert_eq(gallery.bgm_keys(), PackedStringArray(["bgm/bgm_morning", "bgm/bgm_starlight"]))
	assert_true(gallery.is_cg_unlocked("cg_ending"))
	assert_true(gallery.is_bgm_unlocked("bgm_starlight"))
	assert_true(gallery.is_bgm_unlocked("bgm_morning"))
	assert_false(gallery.is_cg_unlocked("cg_unknown"))
	# Tab switching rebuilds the content list.
	gallery._on_tab("bgm")
	assert_eq(gallery._tab, "bgm")
	assert_eq(gallery._content.get_child_count(), 2)
	gallery._on_tab("cg")
	assert_eq(gallery._tab, "cg")
	assert_eq(gallery._content.get_child_count(), 1)
	# A missing texture does not open a viewer; unlock state is still tracked.
	gallery._open_viewer("cg_ending")
	assert_null(gallery._viewer)
	# Going back returns to the title screen.
	ctx.flow.start()
	gallery.go_back()
	assert_eq(ctx.flow.screen, VNFlow.SCREEN_TITLE)


# --- Trace recorder --------------------------------------------------------------------

func test_trace_recorder_records_and_stops() -> void:
	_make_env()
	env.write_script("main", _simple_script())
	env.ctx.flow.start()
	var recorder := VNTraceRecorder.new()
	recorder.attach(env.ctx)
	recorder.start()
	assert_true(recorder.recording)
	env.ctx.settings.set_value("text_speed", 0.0)
	assert_true(env.ctx.runtime.start())
	assert_true(env.ctx.runtime.send_intent(&"advance"))
	assert_true(env.ctx.runtime.send_intent(&"advance"))
	recorder.stop()
	assert_false(recorder.recording)
	var count: int = recorder.events.size()
	var types: PackedStringArray = recorder.types()
	assert_eq(types[0], "script_started")
	assert_eq(types[types.size() - 1], "script_finished")
	assert_eq(types.count("say"), 2)
	assert_eq(types.count("script_started"), 1)
	# Events after stop() are ignored.
	env.ctx.runtime.start()
	assert_eq(recorder.events.size(), count)
	# JSON export is parseable and keeps event order.
	var parsed: Variant = JSON.parse_string(recorder.to_json())
	assert_true(parsed is Array)
	assert_eq((parsed as Array).size(), count)
