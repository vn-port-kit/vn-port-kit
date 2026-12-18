extends VNTestCase
## Tests for [VNAudioDirector]: category buses, volume settings, playback state.

var env: VNTestEnv
var _holder: Node
var _master_db: float


func before_each() -> void:
	_master_db = AudioServer.get_bus_volume_db(0)
	env = VNTestEnv.create({"name": "audio"})
	env.install_default_text()
	_holder = Node.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(_holder)
	env.build_context({"audio_parent": _holder})


func after_each() -> void:
	env.cleanup()
	if _holder != null and is_instance_valid(_holder):
		_holder.free()
	AudioServer.set_bus_volume_db(0, _master_db)
	AudioServer.set_bus_mute(0, false)


func test_players_are_routed_to_category_buses() -> void:
	var audio: VNAudioDirector = env.ctx.audio
	assert_not_null(audio)
	assert_true(audio.is_inside_tree())
	for bus_name in ["BGM", "SE", "Voice"]:
		assert_true(AudioServer.get_bus_index(bus_name) >= 0, "missing bus %s" % bus_name)
	for player in audio._bgm_players:
		assert_eq(str(player.bus), "BGM")
	for player in audio._se_players:
		assert_eq(str(player.bus), "SE")
	assert_eq(str(audio._voice_player.bus), "Voice")
	assert_eq(str(audio._preview_player.bus), "BGM")


func test_volume_settings_drive_bus_levels() -> void:
	var audio: VNAudioDirector = env.ctx.audio
	assert_not_null(audio)
	env.ctx.settings.set_value("bgm_volume", 0.5)
	var bgm_bus: int = AudioServer.get_bus_index("BGM")
	assert_almost_eq(AudioServer.get_bus_volume_db(bgm_bus), linear_to_db(0.5), 0.01)
	assert_false(AudioServer.is_bus_mute(bgm_bus))
	# Zero volume mutes the bus instead of using -inf dB.
	env.ctx.settings.set_value("se_volume", 0.0)
	var se_bus: int = AudioServer.get_bus_index("SE")
	assert_true(AudioServer.is_bus_mute(se_bus))
	env.ctx.settings.set_value("se_volume", 0.9)
	assert_false(AudioServer.is_bus_mute(se_bus))
	assert_almost_eq(AudioServer.get_bus_volume_db(se_bus), linear_to_db(0.9), 0.01)
	env.ctx.settings.set_value("voice_volume", 0.25)
	assert_almost_eq(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Voice")), linear_to_db(0.25), 0.01)
	env.ctx.settings.set_value("master_volume", 0.4)
	assert_almost_eq(AudioServer.get_bus_volume_db(0), linear_to_db(0.4), 0.01)
	# Non-volume settings do not touch the buses.
	env.ctx.settings.set_value("text_speed", 90.0)
	assert_almost_eq(AudioServer.get_bus_volume_db(bgm_bus), linear_to_db(0.5), 0.01)


func test_playback_api_is_safe_with_missing_assets() -> void:
	var audio: VNAudioDirector = env.ctx.audio
	assert_not_null(audio)
	# No manifest assets exist in this environment: every call logs a warning but
	# must keep its state consistent and never crash.
	audio.play_bgm("theme", true, 0.0, 0.8)
	assert_eq(audio.current_bgm(), "theme")
	audio.play_se("click")
	audio.play_voice("v_001")
	assert_false(audio.is_voice_playing())
	audio.stop_voice()
	audio.preview_bgm("theme")
	assert_false(audio.is_preview_playing())
	audio.stop_preview()
	audio.sync_from_state({"bgm": "theme", "bgm_loop": false, "bgm_vol": 0.5})
	assert_eq(audio.current_bgm(), "theme")
	audio.sync_from_state({"bgm": ""})
	assert_eq(audio.current_bgm(), "")
	audio.play_bgm("other", true, 0.0, 1.0)
	audio.stop_all()
	assert_eq(audio.current_bgm(), "")
	assert_false(audio.is_preview_playing())


func test_runtime_audio_commands_reach_the_director() -> void:
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "bgm", "id": "bgm_story", "loop": true, "fade": 0.0, "vol": 0.7},
		{"op": "se", "id": "se_hit"},
		{"op": "say", "text": "t_hello", "voice": "v_001"},
		{"op": "bgm_stop", "fade": 0.0},
		{"op": "end"},
	])
	assert_true(env.ctx.runtime.start())
	assert_eq(env.ctx.audio.current_bgm(), "bgm_story")
	assert_eq(env.ctx.state.audio.get("bgm"), "bgm_story")
	assert_true(env.ctx.runtime.send_intent(&"advance"))
	assert_eq(env.ctx.audio.current_bgm(), "")
	assert_eq(env.ctx.runtime.state_id, VNRuntime.State.FINISHED)
	# Loading a save resynchronises BGM from the snapshot.
	assert_true(env.ctx.runtime.restore({
		"script_id": "main", "pc": 3, "flags": {}, "rng_state": 0,
		"stage": {"bg": "", "chars": {}, "cg": "", "movie": "", "fx": {}},
		"audio": {"bgm": "bgm_saved", "bgm_loop": true, "bgm_vol": 0.6},
		"backlog": [], "wait": {"kind": "input", "pc": 2, "remaining": 0.0},
	}))
	assert_eq(env.ctx.audio.current_bgm(), "bgm_saved")
	assert_eq(env.ctx.runtime.state_id, VNRuntime.State.WAIT_INPUT)
