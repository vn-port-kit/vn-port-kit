extends VNTestCase
## Tests for [VNSettings], [VNProfile] and [VNStorage].

var env: VNTestEnv


func before_each() -> void:
	env = VNTestEnv.create({"name": "profile"})


func after_each() -> void:
	env.cleanup()


func test_settings_defaults_and_clamping() -> void:
	var s: VNSettings = env.ctx.settings
	assert_eq(s.get_value("text_speed"), 45.0)
	assert_eq(s.get_value("skip_unread"), false)
	assert_eq(s.get_value("locale"), "ja")
	assert_eq(s.get_value("unknown_key", "fallback"), "fallback")
	var changed: Array = []
	s.changed.connect(func(key: String): changed.append(key))
	s.set_value("text_speed", 9999.0)
	assert_eq(s.get_value("text_speed"), 300.0)
	s.set_value("text_speed", -5.0)
	assert_eq(s.get_value("text_speed"), 0.0)
	s.set_value("bgm_volume", 1.7)
	assert_eq(s.get_value("bgm_volume"), 1.0)
	s.set_value("voice_volume", -0.2)
	assert_eq(s.get_value("voice_volume"), 0.0)
	s.set_value("auto_delay", 99.0)
	assert_eq(s.get_value("auto_delay"), 10.0)
	s.set_value("skip_speed", 0.0001)
	assert_eq(s.get_value("skip_speed"), 0.005)
	s.set_value("skip_unread", 1)
	assert_eq(s.get_value("skip_unread"), true)
	# Setting the same value again emits nothing.
	var count: int = changed.size()
	s.set_value("skip_unread", true)
	assert_eq(changed.size(), count)
	# Unknown keys are ignored.
	s.set_value("nonsense", 1)
	assert_eq(s.get_value("nonsense"), null)
	assert_eq(changed.size(), count)


func test_settings_persist_across_contexts() -> void:
	env.ctx.settings.set_value("text_speed", 77.0)
	env.ctx.settings.set_value("bgm_volume", 0.25)
	env.ctx.settings.set_value("fullscreen", true)
	env.ctx.settings.set_value("locale", "ko")
	assert_true(FileAccess.file_exists(env.user_dir.path_join("profile.json")))
	# Build a new context on the same user dir; values must survive.
	env.build_context()
	assert_eq(env.ctx.settings.get_value("text_speed"), 77.0)
	assert_eq(env.ctx.settings.get_value("bgm_volume"), 0.25)
	assert_eq(env.ctx.settings.get_value("fullscreen"), true)
	assert_eq(env.ctx.settings.get_value("locale"), "ko")
	assert_eq(env.ctx.loc.get_locale(), "ko", "saved locale is restored at boot")


func test_settings_config_defaults_only_for_unset_keys() -> void:
	var cfg := VNConfig.new()
	cfg.locales = PackedStringArray(["ja", "en"])
	cfg.default_locale = "en"
	cfg.text_speed_cps = 70.0
	cfg.auto_delay_sec = 2.2
	# Fresh settings pick up title defaults.
	var fresh := VNSettings.new()
	fresh.apply_config_defaults(cfg)
	assert_eq(fresh.get_value("text_speed"), 70.0)
	assert_eq(fresh.get_value("auto_delay"), 2.2)
	assert_eq(fresh.get_value("locale"), "en")
	# Explicit player choices are kept; unknown saved locale falls back to default.
	var stored := VNSettings.new()
	stored.from_dict({"text_speed": 30.0, "locale": "fr"})
	stored.apply_config_defaults(cfg)
	assert_eq(stored.get_value("text_speed"), 30.0)
	assert_eq(stored.get_value("auto_delay"), 2.2)
	assert_eq(stored.get_value("locale"), "en")


func test_profile_read_database_persists() -> void:
	var profile: VNProfile = env.ctx.profile
	assert_eq(profile.read_count(), 0)
	assert_false(profile.is_read("t_hello"))
	assert_true(profile.mark_read("t_hello"))
	assert_false(profile.mark_read("t_hello"), "marking twice reports no change")
	assert_true(profile.mark_read("t_bye"))
	assert_eq(profile.read_count(), 2)
	assert_true(profile.is_read("t_hello"))
	assert_false(profile.mark_read(""), "empty ids are ignored")
	# Reload from disk in a new context.
	env.build_context()
	assert_eq(env.ctx.profile.read_count(), 2)
	assert_true(env.ctx.profile.is_read("t_bye"))
	env.ctx.profile.reset_read()
	assert_eq(env.ctx.profile.read_count(), 0)


func test_profile_gallery_unlocks_persist() -> void:
	var profile: VNProfile = env.ctx.profile
	assert_false(profile.is_unlocked("cg", "cg_01"))
	assert_true(profile.unlock_cg("cg_01"))
	assert_false(profile.unlock_cg("cg_01"))
	assert_true(profile.unlock_bgm("bgm_theme"))
	assert_true(profile.is_unlocked("cg", "cg_01"))
	assert_true(profile.is_unlocked("bgm", "bgm_theme"))
	assert_false(profile.is_unlocked("bgm", "cg_01"))
	assert_false(profile.is_unlocked("unknown_kind", "cg_01"))
	assert_false(profile.unlock_cg(""))
	# Read marks and gallery unlocks are independent.
	profile.mark_read("t_hello")
	env.build_context()
	assert_true(env.ctx.profile.is_unlocked("cg", "cg_01"))
	assert_true(env.ctx.profile.is_unlocked("bgm", "bgm_theme"))
	assert_true(env.ctx.profile.is_read("t_hello"))
	assert_true(env.ctx.profile.mark_read("t_second"), "unlock does not count as read")


func test_profile_reset_all_and_corrupt_file() -> void:
	env.ctx.profile.mark_read("t_hello")
	env.ctx.profile.unlock_cg("cg_01")
	env.ctx.settings.set_value("text_speed", 90.0)
	env.ctx.settings.set_value("locale", "en")
	assert_eq(env.ctx.loc.get_locale(), "en")
	env.ctx.profile.reset_all()
	assert_eq(env.ctx.profile.read_count(), 0)
	assert_false(env.ctx.profile.is_unlocked("cg", "cg_01"))
	assert_eq(env.ctx.profile.settings.get_value("text_speed"), 45.0)
	# Resetting the profile reconciles the active locale back to the title default.
	assert_eq(env.ctx.profile.settings.get_value("locale"), "ja")
	assert_eq(env.ctx.loc.get_locale(), "ja")
	# Corrupt profile file falls back to defaults instead of crashing.
	VNStorage.write_text(env.user_dir.path_join("profile.json"), "not json at all")
	env.build_context()
	assert_eq(env.ctx.profile.read_count(), 0)
	assert_eq(env.ctx.settings.get_value("locale"), "ja")


func test_storage_helpers() -> void:
	var path: String = env.user_dir.path_join("nested/dir/data.json")
	assert_true(VNStorage.write_json(path, {"a": 1, "b": ["x", "y"]}))
	assert_true(FileAccess.file_exists(path))
	assert_false(FileAccess.file_exists(path + ".tmp"), "temp file is renamed away")
	assert_eq(VNStorage.read_json(path), {"a": 1.0, "b": ["x", "y"]})
	assert_null(VNStorage.read_json(env.user_dir.path_join("missing.json")))
	VNStorage.write_text(path, "{broken")
	assert_null(VNStorage.read_json(path))
	assert_eq(VNStorage.read_text(path), "{broken")
	assert_eq(VNStorage.read_text(env.user_dir.path_join("missing.txt"), "fallback"), "fallback")
	assert_true(VNStorage.remove_file(path))
	assert_true(VNStorage.remove_file(path), "removing a missing file succeeds")
	assert_true(VNStorage.write_text(env.user_dir.path_join("raw.txt"), "유니코드 텍스트 ✓"))
	assert_eq(FileAccess.get_file_as_string(env.user_dir.path_join("raw.txt")), "유니코드 텍스트 ✓")


func test_read_marks_are_batched_then_flushed() -> void:
	var profile := env.ctx.profile
	var path := env.user_dir.path_join("profile.json")
	profile.mark_read("a")
	profile.mark_read("b")
	assert_true(profile.is_read("b"))
	assert_false(FileAccess.file_exists(path))
	profile.tick(2.1)
	assert_eq(VNStorage.read_json(path)["read"], ["a", "b"])


func test_profile_persistent_flags_roundtrip() -> void:
	var profile := env.ctx.profile
	assert_false(profile.has_flag("true_end"))
	assert_eq(profile.get_flag("true_end", false), false)
	profile.set_flag("true_end", true)
	profile.set_flag("clears", 2)
	assert_true(profile.has_flag("true_end"))
	env.build_context()
	assert_eq(env.ctx.profile.get_flag("true_end"), true)
	assert_eq(int(env.ctx.profile.get_flag("clears")), 2)
	assert_true(env.ctx.profile.erase_flag("true_end"))
	assert_false(env.ctx.profile.has_flag("true_end"))
	env.ctx.profile.reset_all()
	assert_false(env.ctx.profile.has_flag("clears"))
