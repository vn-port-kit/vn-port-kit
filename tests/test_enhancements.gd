extends VNTestCase

var _dir: String = ""


func before_each() -> void:
	_dir = "user://_test_enh_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	VNStorage.ensure_dir(_dir)


func after_each() -> void:
	VNStorage.remove_dir(_dir)


func _make_tex(w: int, h: int) -> ImageTexture:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.3, 0.5, 0.7, 1.0))
	return ImageTexture.create_from_image(img)


func test_texture_button_regions_stylebox_and_tooltip() -> void:
	var btn := VNTextureButton.new()
	var tex: ImageTexture = _make_tex(200, 100)
	btn.apply_regions(tex, {
		"normal": Rect2(0, 0, 50, 30),
		"hover": Rect2(50, 0, 50, 30),
		"pressed": Rect2(100, 0, 50, 30),
		"disabled": Rect2(0, 30, 50, 30),
		"focused": Rect2(50, 30, 50, 30),
	})
	assert_eq((btn.texture_normal as AtlasTexture).region, Rect2(0, 0, 50, 30))
	assert_eq((btn.texture_hover as AtlasTexture).region, Rect2(50, 0, 50, 30))
	assert_eq((btn.texture_pressed as AtlasTexture).region, Rect2(100, 0, 50, 30))
	assert_eq((btn.texture_disabled as AtlasTexture).region, Rect2(0, 30, 50, 30))
	assert_eq((btn.texture_focused as AtlasTexture).region, Rect2(50, 30, 50, 30))

	var box: StyleBoxTexture = VNTextureButton.make_stylebox(tex, Rect2(10, 10, 40, 20), Vector4(4, 5, 6, 7))
	assert_eq(box.region_rect, Rect2(10, 10, 40, 20))
	assert_eq(box.texture_margin_left, 4.0)
	assert_eq(box.texture_margin_bottom, 7.0)

	# Localized tooltip updates on locale switch.
	var text_dir: String = _dir.path_join("text")
	VNStorage.write_json(text_dir.path_join("ja.json"), {"tip_cfg": "設定"})
	VNStorage.write_json(text_dir.path_join("ko.json"), {"tip_cfg": "설정"})
	var loc := VNLocalization.new()
	loc.setup(text_dir, PackedStringArray(["ja", "ko"]), "ja")
	btn.bind_tooltip("tip_cfg", loc)
	assert_eq(btn.tooltip_text, "設定")
	loc.set_locale("ko")
	assert_eq(btn.tooltip_text, "설정")
	btn.free()


func test_text_label_adv_typewriter_pauses_and_style() -> void:
	var label := VNTextLabel.new()
	label.chars_per_second = 10.0
	label.unread_color = Color("#ffffff")
	label.read_color = Color("#99ccff")

	var finished_count := [0]
	var pauses: Array[String] = []
	label.typing_finished.connect(func() -> void: finished_count[0] += 1)
	label.pause_reached.connect(func(kind: String, _ms: int) -> void: pauses.append(kind))

	label.start_typing("ab[w=200]cd[wc]ef", false)
	assert_true(label.is_typing())
	assert_eq(label.get_theme_color("default_color"), Color("#ffffff"))

	# Step past "ab" -> hits timed wait pause.
	label.step_typing(0.3)
	assert_eq(label.visible_characters, 2)
	assert_eq(pauses.size(), 1)
	assert_eq(pauses[0], "wait")

	# Consume 200ms pause, then advance into "cd" -> hits click pause.
	label.step_typing(0.25)
	label.step_typing(0.3)
	assert_true(label.is_waiting_click())
	assert_eq(label.visible_characters, 4)

	# Resume click pause and finish.
	label.resume_pause()
	assert_false(label.is_waiting_click())
	label.step_typing(0.5)
	assert_false(label.is_typing())
	assert_eq(label.visible_characters, -1)
	assert_eq(finished_count[0], 1)

	# Read state & instant display & style preset.
	label.instant_display = true
	label.start_typing("hello", true)
	assert_false(label.is_typing())
	assert_eq(label.get_theme_color("default_color"), Color("#99ccff"))
	label.apply_text_style(VNFonts.sans("ko"), 26, 2, Color.BLACK, Vector2i(2, 2))
	assert_eq(label.get_theme_font_size("normal_font_size"), 26)
	assert_eq(label.get_theme_constant("outline_size"), 2)
	assert_eq(label.get_theme_constant("shadow_offset_x"), 2)
	label.free()


func test_fonts_bundled_with_fallback_and_cache() -> void:
	VNFonts.clear_cache()
	var base := SystemFont.new()
	base.font_names = PackedStringArray(["Arial"])
	var wrapped: Font = VNFonts.bundled_with_fallback(base, "ko", "sans", 400)
	assert_true(wrapped is FontVariation)
	var fv: FontVariation = wrapped as FontVariation
	assert_eq(fv.base_font, base)
	assert_eq(fv.fallbacks.size(), 1)
	# Second call hits cache.
	var wrapped2: Font = VNFonts.bundled_with_fallback(base, "ko", "sans", 400)
	assert_eq(wrapped, wrapped2)
	# Missing path falls back safely to SystemFont.
	var fallback_only: Font = VNFonts.bundled_with_fallback("res://does_not_exist.ttf", "ja", "serif")
	assert_true(fallback_only is SystemFont)
	VNFonts.clear_cache()
	assert_eq(VNFonts.cache_size(), 0)


func test_settings_binder_audio_text_and_reset() -> void:
	var profile := VNProfile.new()
	profile.setup(_dir, {"bgm_volume": 0.6, "bgm_mute": false, "text_speed": 30.0, "text_instant": false, "opacity": 0.8})
	var audio := VNAudio.new()
	var label := VNTextLabel.new()
	var binder := VNSettingsBinder.new()
	binder.setup(profile)
	binder.bind_audio(audio)
	binder.bind_text_label(label)

	var seen_opacity := [0.0]
	binder.bind_key("opacity", func(v: Variant) -> void: seen_opacity[0] = float(v), 1.0)
	assert_eq(seen_opacity[0], 0.8)
	assert_eq(label.chars_per_second, 30.0)

	profile.set_setting("bgm_mute", true)
	assert_eq(audio.get_bus_volume("BGM"), 0.0)
	profile.set_setting("bgm_mute", false)
	assert_eq(audio.get_bus_volume("BGM"), 0.6)

	binder.reset_defaults({"text_speed": 50.0, "opacity": 1.0})
	assert_eq(label.chars_per_second, 50.0)
	assert_eq(seen_opacity[0], 1.0)

	binder.unbind()
	audio.cleanup()
	audio.free()
	label.free()


func test_viewport_layout_switching() -> void:
	var layout := VNViewportLayout.new()
	layout.register_layout("in_window", Vector2i(1280, 720))
	layout.register_layout("out_window", Vector2i(1280, 900), Rect2i(0, 0, 1280, 720))
	var events: Array[String] = []
	layout.layout_changed.connect(func(id: String, _sz: Vector2i, _sr: Rect2i) -> void: events.append(id))

	assert_true(layout.apply_layout("out_window", null, false))
	assert_eq(layout.current_layout(), "out_window")
	assert_eq(layout.current_size(), Vector2i(1280, 900))
	assert_eq(layout.current_safe_rect(), Rect2i(0, 0, 1280, 720))
	assert_eq(events, ["out_window"])

	var ctrl := Control.new()
	layout.fit_control(ctrl, true)
	assert_eq(ctrl.size, Vector2(1280, 720))
	layout.fit_control(ctrl, false)
	assert_eq(ctrl.size, Vector2(1280, 900))
	ctrl.free()


func test_screen_stack_gallery_save_pager_and_settings_schema() -> void:
	# 1. VNScreenStack
	var stack := VNScreenStack.new()
	var title_ui := Control.new()
	var cfg_ui := Control.new()
	stack.register_screen("title", title_ui)
	stack.register_screen("config", cfg_ui)
	stack.show_base("title")
	assert_true(title_ui.visible)
	assert_false(cfg_ui.visible)
	stack.push_overlay("config", {"tab": "sound"})
	assert_true(cfg_ui.visible)
	assert_true(stack.is_overlay_open("config"))
	assert_true(stack.handle_cancel())
	assert_false(cfg_ui.visible)
	assert_false(stack.handle_cancel())
	title_ui.free()
	cfg_ui.free()
	stack.free()

	# 2. VNGalleryCatalog
	var profile := VNProfile.new()
	profile.setup(_dir)
	var cat := VNGalleryCatalog.new()
	cat.add_cg_group("cg01", PackedStringArray(["cg01_a", "cg01_b"]), "cg01_t", "cg01_d")
	cat.add_cg_group("cg02", PackedStringArray(["cg02_a"]))
	cat.add_scene("sc01", "scene_01", "sc01_t")
	profile.unlock("cg", "cg01_a")
	profile.unlock("scene", "sc01")
	assert_true(cat.is_cg_group_unlocked(profile, "cg01"))
	assert_false(cat.is_cg_group_unlocked(profile, "cg02"))
	var prog: Dictionary = cat.cg_progress(profile)
	assert_eq(prog["unlocked_groups"], 1)
	assert_eq(prog["total_groups"], 2)
	assert_eq(prog["unlocked_variants"], 1)
	assert_eq(prog["total_variants"], 3)
	assert_eq(cat.page_count("cg", 1), 2)
	assert_eq(cat.page_items("cg", 1, 1).size(), 1)

	# 3. VNSavePager
	var store := VNSaveStore.new()
	store.setup(_dir, 20, "1.0")
	var pager := VNSavePager.new()
	pager.setup(store, 20, 6, 1)
	assert_eq(pager.page_count(), 4)
	assert_false(pager.needs_overwrite_confirm(1))
	assert_true(store.save_slot(1, {"line": 5}, {"label": "ch1"}))
	assert_true(pager.needs_overwrite_confirm(1))
	var page0: Array[Dictionary] = pager.slots_on_page(0)
	assert_eq(page0.size(), 6)
	assert_true(bool(page0[0]["exists"]))
	assert_false(bool(page0[1]["exists"]))
	assert_true(pager.quick_save({"line": 9}))
	assert_true(pager.has_quick_save())
	assert_eq(int(pager.quick_load().get("state", {}).get("line", 0)), 9)

	# 4. VNSettingsSchema
	var schema := VNSettingsSchema.new()
	schema.add_tab("text", "tab_text", [
		{"key": "instant", "kind": "toggle", "label_key": "lbl_instant", "default": false},
		{"key": "speed", "kind": "slider", "label_key": "lbl_speed", "default": 40.0, "min": 10.0, "max": 100.0, "step": 10.0},
		{"key": "rclick", "kind": "choice", "label_key": "lbl_rclick", "default": "menu", "choices": ["menu", "hide", "backlog"]},
	])
	assert_true(schema.toggle_bool(profile, "instant"))
	assert_eq(schema.set_slider(profile, "speed", 54.0), 50.0)
	assert_eq(schema.cycle_choice(profile, "rclick", 1), "hide")
	schema.reset_tab(profile, "text")
	assert_eq(profile.get_setting("instant", true), false)
	assert_eq(profile.get_setting("speed", 0.0), 40.0)
	assert_eq(profile.get_setting("rclick", ""), "menu")


func test_smoke_runner_poll_until_and_capture_only() -> void:
	var runner := PortSmokeRunner.new()
	runner.setup(null, _dir, "", "", Callable(), true)
	assert_true(runner.is_capture_only())
	assert_false(runner.is_capture_mode())
	# poll_until returns false without recording a failure.
	var ok: bool = await runner.poll_until(func() -> bool: return false, 0.01)
	assert_false(ok)
	assert_true(runner.failures.is_empty())
	# PortKit cleanup hook runs cleanly.
	var cleaned := [false]
	PortKit.register_cleanup(func() -> void: cleaned[0] = true)
	PortKit.run_cleanups()
	assert_true(cleaned[0])
