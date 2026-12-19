extends VNTestCase

var _dir: String = ""


func before_each() -> void:
	_dir = "user://_test_storage_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	VNStorage.ensure_dir(_dir)


func after_each() -> void:
	VNStorage.remove_dir(_dir)


func test_storage_atomic_roundtrip() -> void:
	var path: String = _dir.path_join("sub/data.json")
	assert_true(VNStorage.write_json(path, {"a": 1, "text": "日本語・한국어"}, true))
	var loaded: Variant = VNStorage.read_json(path)
	assert_true(loaded is Dictionary)
	assert_eq(int((loaded as Dictionary)["a"]), 1)
	assert_eq(str((loaded as Dictionary)["text"]), "日本語・한국어")
	assert_false(FileAccess.file_exists(path + ".tmp"))
	assert_true(VNStorage.remove_file(path))
	assert_null(VNStorage.read_json(path))

	# remove_dir must remove directories that contain hidden files such as .gdignore.
	var hidden_dir: String = _dir.path_join("with_hidden")
	VNStorage.ensure_dir(hidden_dir.path_join("sub"))
	assert_true(VNStorage.write_text(hidden_dir.path_join(".gdignore"), ""))
	assert_true(VNStorage.write_text(hidden_dir.path_join("sub/.hidden"), "x"))
	VNStorage.remove_dir(hidden_dir)
	assert_false(DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(hidden_dir)))


func test_save_store_slots_named_thumbnails_and_corruption() -> void:
	var store := VNSaveStore.new()
	store.setup(_dir, 50, "1.0.0", false)
	var img := Image.create(16, 12, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.5, 0.8, 1.0))

	assert_true(store.save_slot(1, {"scene": "day1", "affection": 5}, {"chapter": "Ch1"}, img))
	assert_true(store.save_slot(25, {"scene": "day4"}, {"chapter": "Ch4"}))
	assert_true(store.save_named("quicksave", {"scene": "mid_choice"}, {"tag": "qs"}, img))

	var r1: Dictionary = store.load_slot(1)
	assert_eq(str(r1["state"]["scene"]), "day1")
	assert_eq(int(r1["state"]["affection"]), 5)
	assert_not_null(store.load_thumbnail(1))

	var qs: Dictionary = store.load_named("quicksave")
	assert_eq(str(qs["state"]["scene"]), "mid_choice")
	assert_true(bool(store.named_info("quicksave")["valid"]))
	assert_not_null(store.load_named_thumbnail("quicksave"))

	# Paginated listing slice works cleanly for large slot counts.
	var page: Array[Dictionary] = store.list_slots(20, 29)
	assert_eq(page.size(), 10)
	assert_true(bool(page[5]["valid"]))  # slot 25

	# Corrupt slot is isolated from valid slots.
	VNStorage.write_text(store.save_path(2), "{not valid json")
	assert_eq(str(store.slot_info(2)["status"]), "corrupt")
	assert_true(store.load_slot(2).is_empty())
	assert_true(bool(store.slot_info(1)["valid"]))

	# Non-strict version mode still loads saves after minor patches; strict rejects them.
	var patched := VNSaveStore.new()
	patched.setup(_dir, 50, "1.0.1", false)
	assert_eq(str(patched.slot_info(1)["status"]), "valid")
	var strict := VNSaveStore.new()
	strict.setup(_dir, 50, "1.0.1", true)
	assert_eq(str(strict.slot_info(1)["status"]), "incompatible")
	assert_true(strict.load_slot(1).is_empty())

	store.delete_named("quicksave")
	assert_eq(str(store.named_info("quicksave")["status"]), "empty")


func test_profile_freeform_settings_reads_unlocks_and_flags() -> void:
	var p := VNProfile.new()
	var events: Array = []
	p.setting_changed.connect(func(k: String, v: Variant): events.append([k, v]))
	p.setup(_dir, {"text_speed": 45.0, "voice_heroine_a": 0.8})

	assert_eq(float(p.get_setting("text_speed")), 45.0)
	assert_eq(float(p.get_setting("voice_heroine_a")), 0.8)
	p.set_setting("voice_heroine_a", 0.5)
	p.set_setting("custom_window_alpha", 0.75)
	assert_eq(events.size(), 2)

	# Batched read marks flush after 2s of tick or explicit flush_reads().
	assert_true(p.mark_read("line_001"))
	assert_false(p.mark_read("line_001"))
	assert_true(p.is_read("line_001"))
	p.tick(2.1)

	# Generic unlock categories + global system flags.
	assert_true(p.unlock("cg", "cg_beach_01"))
	assert_true(p.unlock("scene", "replay_epilogue"))
	assert_true(p.unlock("ending", "true_end"))
	p.set_flag("cleared_route_a", true)
	p.set_flag("clear_count", 2)

	# Reload in a fresh VNProfile instance and verify persistence.
	var p2 := VNProfile.new()
	p2.setup(_dir, {"text_speed": 45.0})
	assert_eq(float(p2.get_setting("voice_heroine_a")), 0.5)
	assert_eq(float(p2.get_setting("custom_window_alpha")), 0.75)
	assert_true(p2.is_read("line_001"))
	assert_true(p2.is_unlocked("cg", "cg_beach_01"))
	assert_true(p2.is_unlocked("scene", "replay_epilogue"))
	assert_eq(p2.unlocked("ending"), PackedStringArray(["true_end"]))
	assert_true(bool(p2.get_flag("cleared_route_a", false)))
	assert_eq(int(p2.get_flag("clear_count", 0)), 2)

	p2.reset_all()
	assert_eq(p2.read_count(), 0)
	assert_false(p2.has_flag("cleared_route_a"))


func test_save_store_named_isolation_corrupt_types_and_strict_unversioned() -> void:
	var store := VNSaveStore.new()
	store.setup(_dir, 10, "2.0.0", true)

	# Named slot "slot_3" must never overwrite or leak into numbered slot 3.
	assert_true(store.save_named("slot_3", {"origin": "named"}))
	assert_true(bool(store.named_info("slot_3")["valid"]))
	assert_eq(str(store.slot_info(3)["status"]), "empty")
	assert_true(store.load_slot(3).is_empty())
	assert_null(store.load_named_thumbnail("!!!"))

	# Corrupt field types must isolate as "corrupt" without raising SCRIPT ERROR.
	VNStorage.write_text(store.save_path(1), '{"state":{},"meta":{},"saved_at":{}}')
	assert_eq(str(store.slot_info(1)["status"]), "corrupt")
	VNStorage.write_text(store.save_path(2), '{"state":{},"meta":{},"schema":{}}')
	assert_eq(str(store.slot_info(2)["status"]), "corrupt")
	assert_true(store.load_slot(2).is_empty())

	# Unversioned save must be rejected under strict_version=true.
	VNStorage.write_text(store.save_path(4), '{"state":{"k":1},"meta":{}}')
	assert_eq(str(store.slot_info(4)["status"]), "incompatible")
	assert_true(store.load_slot(4).is_empty())

	# Corrupt profile fields (null read/unlocks/flags) must not crash setup().
	VNStorage.write_text(_dir.path_join("profile.json"), '{"settings":{"vol":0.5},"read":null,"unlocks":null,"flags":null}')
	var prof := VNProfile.new()
	prof.setup(_dir, {"vol": 1.0})
	assert_almost_eq(float(prof.get_setting("vol")), 0.5, 0.001)
	assert_eq(prof.read_count(), 0)


func test_save_store_state_migration_and_future_version_guard() -> void:
	# Write a legacy v0 save (no state_version) with stale display state.
	var v0 := VNSaveStore.new()
	v0.setup(_dir, 10, "1.0.0", false)
	assert_true(v0.save_slot(1, {"scene": "ch1", "overlay": "flash_stuck"}, {"chapter": "Ch1"}))

	# Load with v2 migrator: migrates v0 -> v2 and strips stale overlay.
	var calls: Array[int] = []
	var v2 := VNSaveStore.new()
	v2.setup(_dir, 10, "1.1.0", false)
	v2.set_migrator(func(state: Dictionary, from_ver: int, _meta: Dictionary) -> Variant:
		calls.append(from_ver)
		if bool(state.get("reject_me", false)):
			return null
		if from_ver < 2:
			state.erase("overlay")
			state["migrated_from"] = from_ver
		return state
	, 2)

	var info: Dictionary = v2.slot_info(1)
	assert_eq(str(info["status"]), "valid")
	assert_eq(int(info["state_version"]), 2)
	var loaded: Dictionary = v2.load_slot(1)
	assert_false((loaded["state"] as Dictionary).has("overlay"))
	assert_eq(int((loaded["state"] as Dictionary)["migrated_from"]), 0)
	assert_eq(int(loaded["state_version"]), 2)
	assert_true(calls.size() >= 1 and calls[0] == 0)

	# Fresh v2 save skips migrator on reload.
	calls.clear()
	assert_true(v2.save_slot(2, {"scene": "ch2"}))
	var fresh: Dictionary = v2.load_slot(2)
	assert_eq(str((fresh["state"] as Dictionary)["scene"]), "ch2")
	assert_eq(calls.size(), 0)

	# Migrator returning null marks save incompatible.
	assert_true(v0.save_slot(3, {"reject_me": true}))
	assert_eq(str(v2.slot_info(3)["status"]), "incompatible")
	assert_true(v2.load_slot(3).is_empty())

	# Newer state_version than store supports is marked incompatible.
	var v3 := VNSaveStore.new()
	v3.setup(_dir, 10, "1.2.0", false)
	v3.set_migrator(func(state: Dictionary, _from_ver: int, _meta: Dictionary) -> Variant: return state, 3)
	assert_true(v3.save_slot(4, {"scene": "ch3"}))
	assert_eq(str(v2.slot_info(4)["status"]), "incompatible")
	assert_true(v2.load_slot(4).is_empty())

	# Corrupt state_version type isolates as corrupt.
	VNStorage.write_text(v2.save_path(5), '{"state":{},"meta":{},"state_version":"bad"}')
	assert_eq(str(v2.slot_info(5)["status"]), "corrupt")
	assert_true(v2.load_slot(5).is_empty())
