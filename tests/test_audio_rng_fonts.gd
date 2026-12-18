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


func test_fonts_bcp47_normalization() -> void:
	assert_eq(VNFonts.normalize_locale("ja-JP"), "ja")
	assert_eq(VNFonts.normalize_locale("ko_KR"), "ko")
	assert_eq(VNFonts.normalize_locale("zh-Hant"), "zh-hant")
	assert_eq(VNFonts.normalize_locale("zh_TW"), "zh-hant")
	assert_eq(VNFonts.normalize_locale("zh-Hans"), "zh")
	var tc_font: SystemFont = VNFonts.sans("zh-Hant")
	assert_has(tc_font.font_names, "Heiti TC")
	var sc_font: SystemFont = VNFonts.sans("zh")
	assert_has(sc_font.font_names, "Hiragino Sans GB")
	var ko_font: SystemFont = VNFonts.serif("ko")
	assert_has(ko_font.font_names, "AppleMyungjo")
