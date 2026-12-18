extends VNTestCase
## Tests for [VNLocalization] (tables, fallback, speakers, locales).

var _env: VNTestEnv


func before_each() -> void:
	_env = VNTestEnv.create({"name": "loc"})
	_env.install_default_text()
	_env.write_text("ja", {"only_ja": "日本語だけ", "t_partial": "完全"})
	_env.write_text("ko", {"t_partial": "부분 번역"})
	_env.write_text("en", {"t_partial": "Partial translation"})
	_env.ctx.loc.reload()
	_env.ctx.loc.set_locale("ja")
	_env.config.characters = {
		"mio": {"ja": "ミオ", "ko": "미오", "en": "Mio", "color": "#ffb4c8"},
		"narrator": {"ja": "ナレーター"},
	}
	_env.ctx.loc.setup(_env.config, _env.data_root)


func after_each() -> void:
	_env.cleanup()


func test_defaults_and_locale_switching() -> void:
	var loc: VNLocalization = _env.ctx.loc
	assert_eq(loc.get_locale(), "ja")
	assert_eq(loc.available_locales(), PackedStringArray(["ja", "ko", "en"]))
	var seen: Array = []
	loc.locale_changed.connect(func(l: String): seen.append(l))
	assert_true(loc.set_locale("ko"))
	assert_eq(loc.get_locale(), "ko")
	assert_eq(seen, ["ko"])
	assert_true(loc.set_locale("ko"), "re-selecting the active locale succeeds")
	assert_eq(seen.size(), 1, "no signal when locale did not change")
	assert_false(loc.set_locale("fr"))
	assert_eq(loc.get_locale(), "ko")


func test_text_lookup_and_fallback() -> void:
	var loc: VNLocalization = _env.ctx.loc
	assert_eq(loc.text("t_hello"), "こんにちは、[name]！")
	loc.set_locale("ko")
	assert_eq(loc.text("t_hello"), "안녕, [name]!")
	assert_eq(loc.text("t_hello", "en"), "Hello, [name]!")
	assert_eq(loc.text("only_ja"), "日本語だけ", "falls back to default locale (ja)")
	assert_true(loc.has("only_ja"))
	assert_false(loc.has("nope"))
	assert_eq(loc.text("nope"), "[nope]")
	assert_has(loc.missing_ids(), "nope")


func test_partial_translation_falls_back_per_key() -> void:
	var loc: VNLocalization = _env.ctx.loc
	loc.set_locale("ko")
	assert_eq(loc.text("t_partial"), "부분 번역")
	assert_eq(loc.text("t_bye"), "또 만나")
	# Removing a key from ko falls back to ja for that key only.
	_env.write_text("ko", {"t_partial": "부분 번역"})
	loc.reload()
	assert_eq(loc.text("t_partial"), "부분 번역")
	# A locale table that is missing entirely still resolves via fallback.
	loc.setup(_env.config, "user://_vnkit_tests/no_such_data_dir")
	assert_eq(loc.text("t_hello"), "[t_hello]")


func test_speaker_names_and_colors() -> void:
	var loc: VNLocalization = _env.ctx.loc
	assert_eq(loc.speaker_name(""), "")
	assert_eq(loc.speaker_name("mio"), "ミオ")
	loc.set_locale("en")
	assert_eq(loc.speaker_name("mio"), "Mio")
	loc.set_locale("ko")
	assert_eq(loc.speaker_name("mio"), "미오")
	# Missing translation falls back to ja, unknown character falls back to its id.
	loc.set_locale("ko")
	assert_eq(loc.speaker_name("narrator"), "ナレーター")
	assert_eq(loc.speaker_name("stranger"), "stranger")
	assert_eq(loc.speaker_color("mio"), Color("#ffb4c8"))
	assert_eq(loc.speaker_color("stranger"), Color("#ffd27d"))


func test_default_vars_are_localised() -> void:
	var loc: VNLocalization = _env.ctx.loc
	# Arbitrary `__var.<key>` entries (not just `name`) feed text interpolation.
	_env.write_text("ja", {"__var.player": "主人公", "__var.title": "先輩"})
	_env.write_text("ko", {"__var.player": "주인공"})
	_env.write_text("en", {"__var.player": "Protagonist", "__var.title": "Senior"})
	loc.reload()
	loc.set_locale("ja")
	assert_eq(loc.default_var("name"), "はる")
	loc.set_locale("ko")
	assert_eq(loc.default_var("name"), "하루")
	assert_eq(loc.default_var("unknown", "fallback"), "fallback")
	loc.set_locale("en")
	assert_eq(_env.ctx.variables().get("name", ""), "Haru")
	assert_eq(_env.ctx.variables().get("player", ""), "Protagonist")
	assert_eq(_env.ctx.variables().get("title", ""), "Senior")
	loc.set_locale("ko")
	# `title` has no Korean entry: falls back to the default locale (ja).
	assert_eq(_env.ctx.variables().get("player", ""), "주인공")
	assert_eq(_env.ctx.variables().get("title", ""), "先輩")
	assert_eq(loc.var_defaults().get("player", ""), "주인공")
	loc.set_locale("en")
	_env.ctx.state.flags["name"] = "Custom"
	_env.ctx.state.flags["player"] = "FlagPlayer"
	assert_eq(_env.ctx.variables().get("name", ""), "Custom", "flags override locale defaults")
	assert_eq(_env.ctx.variables().get("player", ""), "FlagPlayer")
	_env.config.default_vars = {"title": "ConfigTitle", "other": "ConfigOther"}
	assert_eq(_env.ctx.variables().get("title", ""), "Senior", "locale defaults beat config defaults")
	assert_eq(_env.ctx.variables().get("other", ""), "ConfigOther")
	_env.config.default_vars = {}


func test_settings_locale_switch_updates_locale() -> void:
	var loc: VNLocalization = _env.ctx.loc
	var bus_events: Array = []
	_env.ctx.bus.locale_changed.connect(func(l: String): bus_events.append(l))
	_env.ctx.settings.set_value("locale", "en")
	assert_eq(loc.get_locale(), "en")
	assert_eq(bus_events, ["en"])
	# Invalid locale values are ignored by the service.
	loc.setup(_env.config, _env.data_root)
	_env.ctx.settings.set_value("locale", "fr")
	assert_eq(loc.get_locale(), "ja")


func test_reload_refreshes_cached_variables() -> void:
	_env.write_text("ja", {"__var.name": "New"})
	var copy := _env.ctx.loc.var_defaults()
	copy.name = "edited"
	assert_eq(_env.ctx.loc.var_defaults().name, "New")
