extends VNTestCase


func _make_wav(seconds: float = 1.0, rate: int = 22050) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_8_BITS
	wav.mix_rate = rate
	var samples := PackedByteArray()
	samples.resize(int(seconds * float(rate)))
	wav.data = samples
	return wav


func test_audio_buses_loop_offset_bgs_and_multichannel_voice() -> void:
	var audio := VNAudio.new()
	for bus_name in VNAudio.BUSES:
		assert_gt(float(AudioServer.get_bus_index(bus_name)), -1.0, "bus '%s' exists" % bus_name)

	audio.set_bus_volume("BGM", 0.5)
	assert_almost_eq(audio.get_bus_volume("BGM"), 0.5, 0.001)
	audio.set_bus_volume("BGS", 0.0)
	assert_true(AudioServer.is_bus_mute(AudioServer.get_bus_index("BGS")))

	# WAV loop_offset sets sample-accurate loop_begin.
	var wav: AudioStreamWAV = _make_wav(2.0, 22050)
	var looped: AudioStreamWAV = VNAudio.apply_loop(wav, true, 0.5) as AudioStreamWAV
	assert_eq(looped.loop_mode, AudioStreamWAV.LOOP_FORWARD)
	assert_eq(looped.loop_begin, 11025)
	assert_eq(looped.loop_end, 44100)

	# State export tracks both BGM and BGS with loop offsets.
	audio.play_bgm(wav, "theme_01", true, 0.0, 0.7, 0.5)
	audio.play_bgs(wav, "rain_loop", 0.0, 0.6, 0.25)
	var st: Dictionary = audio.export_state()
	assert_eq(str(st["bgm"]), "theme_01")
	assert_almost_eq(float(st["bgm_loop_offset"]), 0.5, 0.001)
	assert_eq(str(st["bgs"]), "rain_loop")
	assert_almost_eq(float(st["bgs_loop_offset"]), 0.25, 0.001)

	# Multi-channel voice creates distinct named players for chorus lines.
	audio.play_voice(wav, "alice", 0.8)
	audio.play_voice(wav, "mio", 0.9)
	assert_has(audio._voice_players, "alice")
	assert_has(audio._voice_players, "mio")
	audio.stop_all()
	assert_eq(audio.current_bgm(), "")
	assert_eq(audio.current_bgs(), "")
	audio.free()


func test_audio_se_channels_state_restore_and_cleanup() -> void:
	var audio := VNAudio.new()
	var streams: Dictionary = {
		"bgm:theme_02": _make_wav(4.0, 22050),
		"bgs:rain": _make_wav(3.0, 22050),
		"se:steps": _make_wav(2.0, 22050),
		"se:clock": _make_wav(2.0, 22050),
	}
	var resolver := func(kind: String, id: String) -> AudioStream:
		return streams.get("%s:%s" % [kind, id], null) as AudioStream

	audio.play_bgm(streams["bgm:theme_02"], "theme_02", true, 0.0, 0.75, 0.5, 1.25)
	audio.play_bgs(streams["bgs:rain"], "rain", 0.0, 0.6, 0.25, 0.75)
	audio.play_se_channel(0, streams["se:steps"], "steps", true, 0.0, 0.5, 1.1, 0.2, 0.4)
	audio.play_se_channel("clock", streams["se:clock"], "clock", true, 0.0, 0.4, 0.9, 0.0, 0.3, "BGS")

	audio.set_se_channel_volume(0, 0.85, 0.0)
	audio.set_se_channel_pitch("clock", 1.2)
	audio.fade_bgm(0.65, 0.0)
	audio.fade_bgs(0.55, 0.0)

	assert_eq(audio.active_se_channels(), PackedStringArray(["0", "clock"]))
	assert_eq(audio.se_channel_id(0), "steps")
	assert_almost_eq(audio.bgm_position(), 1.25, 0.001)
	assert_almost_eq(audio.se_channel_position(0), 0.4, 0.001)

	var snap: Dictionary = audio.export_state()
	assert_almost_eq(float(snap["bgm_vol"]), 0.65, 0.001)
	assert_almost_eq(float(snap["bgm_pos"]), 1.25, 0.001)
	assert_almost_eq(float(snap["bgs_vol"]), 0.55, 0.001)
	assert_almost_eq(float(snap["bgs_pos"]), 0.75, 0.001)
	var se_map: Dictionary = snap["se_channels"] as Dictionary
	assert_eq(se_map.size(), 2)
	assert_eq(str(se_map["0"]["id"]), "steps")
	assert_true(bool(se_map["0"]["loop"]))
	assert_almost_eq(float(se_map["0"]["vol"]), 0.85, 0.001)
	assert_almost_eq(float(se_map["clock"]["pitch"]), 1.2, 0.001)
	assert_eq(str(se_map["clock"]["bus"]), "BGS")

	# Restore onto a fresh VNAudio with a stale SE channel that must be stopped.
	var restored := VNAudio.new()
	restored.play_se_channel("stale", streams["se:steps"], "steps", true, 0.0)
	restored.restore_state(snap, resolver, 0.0, true)
	assert_eq(restored.current_bgm(), "theme_02")
	assert_almost_eq(restored.bgm_position(), 1.25, 0.001)
	assert_eq(restored.current_bgs(), "rain")
	assert_almost_eq(restored.bgs_position(), 0.75, 0.001)
	assert_eq(restored.active_se_channels(), PackedStringArray(["0", "clock"]))
	assert_eq(restored.se_channel_id("stale"), "")
	assert_almost_eq(restored.se_channel_position("clock"), 0.3, 0.001)

	# Restore with restore_position=false restarts tracks from 0.0.
	restored.restore_state(snap, resolver, 0.0, false)
	assert_almost_eq(restored.bgm_position(), 0.0, 0.001)
	assert_almost_eq(restored.se_channel_position(0), 0.0, 0.001)

	# Cleanup stops all tracks and clears stream references cleanly.
	restored.cleanup()
	assert_eq(restored.current_bgm(), "")
	assert_eq(restored.current_bgs(), "")
	assert_eq(restored.active_se_channels().size(), 0)
	for p in restored._all_players():
		assert_null(p.stream)
	audio.cleanup()
	audio.free()
	restored.free()


func test_rng_determinism_and_state_roundtrip() -> void:
	var a := VNRNG.new()
	var b := VNRNG.new()
	a.seed_rng(12345)
	b.seed_rng(12345)
	for _i in range(10):
		assert_eq(a.next_u32(), b.next_u32())
	var saved_state: int = a.state
	var expected: int = a.range_int(1, 100)
	b.state = saved_state
	assert_eq(b.range_int(1, 100), expected)
	a.seed_rng(0)
	assert_eq(a.state, VNRNG.DEFAULT_SEED)


func test_fonts_bcp47_normalization_cache_and_missing_chars() -> void:
	VNFonts.clear_cache()
	assert_eq(VNFonts.cache_size(), 0)
	assert_eq(VNFonts.normalize_locale("ja-JP"), "ja")
	assert_eq(VNFonts.normalize_locale("ko_KR"), "ko")
	assert_eq(VNFonts.normalize_locale("zh-Hant"), "zh-hant")
	assert_eq(VNFonts.normalize_locale("zh_TW"), "zh-hant")
	assert_eq(VNFonts.normalize_locale("zh-Hans"), "zh")
	var tc_font: SystemFont = VNFonts.sans("zh-Hant")
	var tc_font_2: SystemFont = VNFonts.sans("zh_TW")
	assert_eq(tc_font, tc_font_2, "normalized locale shares cached SystemFont")
	var uncached: SystemFont = VNFonts.sans("zh-Hant", 400, false)
	assert_ne(tc_font, uncached, "use_cache=false creates fresh SystemFont")
	assert_has(tc_font.font_names, "Heiti TC")
	var sc_font: SystemFont = VNFonts.sans("zh")
	assert_has(sc_font.font_names, "Hiragino Sans GB")
	var ko_font: SystemFont = VNFonts.serif("ko")
	assert_has(ko_font.font_names, "AppleMyungjo")
	assert_gt(float(VNFonts.cache_size()), 0.0)

	# Empty FontFile has zero glyphs -> deterministic missing_chars check across all OSes.
	var empty_font := FontFile.new()
	assert_eq(VNFonts.missing_chars(empty_font, " \t\n\u3000"), PackedStringArray())
	assert_eq(VNFonts.missing_chars(empty_font, "B A A"), PackedStringArray(["A", "B"]))

	VNFonts.clear_cache()
	assert_eq(VNFonts.cache_size(), 0)
