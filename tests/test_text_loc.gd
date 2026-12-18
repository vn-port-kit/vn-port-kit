extends VNTestCase

var _dir: String = ""


func before_each() -> void:
	_dir = "user://_test_loc_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	VNStorage.ensure_dir(_dir)


func after_each() -> void:
	VNStorage.remove_dir(_dir)


func test_text_resolve_escaping_and_whole_numbers() -> void:
	var resolved: String = VNText.resolve("Hello [name], score=[var=score], raw=[var=tag]", {
		"name": "A[b]B",
		"score": 42.0,
		"tag": "[color=red]x[/color]",
	})
	assert_eq(VNText.plain_text(resolved), "Hello A[b]B, score=42, raw=[color=red]x[/color]")
	var refs: PackedStringArray = VNText.referenced_vars("[name] has [var=coins] and [var=coins]")
	assert_eq(refs, PackedStringArray(["coins", "name"]))


func test_text_markup_bbcode_size_ruby_and_pauses() -> void:
	var src: String = "[ruby=かんじ]漢字[/ruby][w=250][br][size=40][b]どーん！[/b][/size][wc]"
	var plan: Dictionary = VNText.typing_plan(src)
	assert_eq(str(plan["bbcode"]), "[vrruby reading=かんじ]漢字[/vrruby]\n[font_size=40][b]どーん！[/b][/font_size]")
	assert_eq(VNText.plain_text(src), "漢字\nどーん！")
	# Visible chars: 2 ("漢字") + 1 ("\n") + 4 ("どーん！") = 7
	assert_eq(int(plan["total"]), 7)
	var pauses: Array = plan["pauses"]
	assert_eq(pauses.size(), 2)
	assert_eq(int(pauses[0]["at"]), 2)
	assert_eq(int(pauses[0]["ms"]), 250)
	assert_eq(int(pauses[1]["at"]), 7)
	assert_eq(int(pauses[1]["ms"]), -1)


func test_localization_switching_fallback_and_vars() -> void:
	VNStorage.write_json(_dir.path_join("ko.json"), {
		"__var.name": "주인공",
		"greet": "안녕, [name]",
		"only_ko": "한국어 전용",
	})
	VNStorage.write_json(_dir.path_join("en.json"), {
		"__var.name": "Hero",
		"greet": "Hi, [name]",
	})

	var loc := VNLocalization.new()
	var switched: Array[String] = []
	loc.locale_changed.connect(func(l: String): switched.append(l))
	loc.setup(_dir, PackedStringArray(["ko", "en"]), "ko")

	assert_eq(loc.get_locale(), "ko")
	assert_eq(loc.text("greet"), "안녕, [name]")
	assert_eq(str(loc.var_defaults()["name"]), "주인공")

	assert_true(loc.set_locale("en"))
	assert_eq(switched, ["en"])
	assert_eq(loc.text("greet"), "Hi, [name]")
	assert_eq(str(loc.var_defaults()["name"]), "Hero")
	# Missing in `en` falls back to default (`ko`), without hardcoding `ja`.
	assert_eq(loc.text("only_ko"), "한국어 전용")
	assert_eq(loc.text("missing_id"), "[missing_id]")
	assert_eq(loc.missing_ids(), PackedStringArray(["missing_id"]))
	assert_false(loc.set_locale("fr"))


func test_text_backslash_escaping_nested_brackets_and_ruby_attrs() -> void:
	# Backslashes in variable values never escape subsequent markup tags.
	var res_tail: String = VNText.resolve("[var=x][b]hi[/b]", {"x": "foo\\"})
	assert_eq(VNText.plain_text(res_tail), "foo\\hi")
	assert_eq(VNText.to_bbcode(res_tail), "foo\\[b]hi[/b]")

	var res_combo: String = VNText.resolve("[var=a] [var=b]", {"a": "x\\[", "b": "y\\\\["})
	assert_eq(VNText.plain_text(res_combo), "x\\[ y\\\\[")
	assert_eq(VNText.to_bbcode(res_combo), "x\\[lb] y\\\\[lb]")

	# Nested brackets containing valid tags remain intact and never inject BBCode.
	assert_eq(VNText.plain_text("[a [b]c[/b]]"), "[a c]")
	assert_eq(VNText.to_bbcode("[a [b]c[/b]]"), "[lb]a [b]c[/b]]")
	assert_eq(VNText.to_bbcode("[foo[bar]]"), "[lb]foo[lb]bar]]")
	assert_eq(VNText.referenced_vars("[unclosed [name]"), PackedStringArray(["name"]))

	# Ruby reading containing `=` sanitizes cleanly so Godot does not leak `[vrruby ...]`.
	var ruby_bb: String = VNText.to_bbcode("[ruby=A=B]記号[/ruby]")
	assert_eq(ruby_bb, "[vrruby reading=A＝B]記号[/vrruby]")
	var rtl := VNTextLabel.new()
	rtl.set_bbcode(ruby_bb)
	assert_eq(rtl.get_parsed_text(), "記号")
	rtl.free()

	# Malformed/empty tags stay literal instead of emitting broken BBCode.
	assert_eq(VNText.plain_text("[ruby=]x[/ruby][w=abc]"), "[ruby=]x[w=abc]")


func test_assert_eq_handles_mismatched_variant_types() -> void:
	var runner := PortSmokeRunner.new()
	assert_true(runner.assert_eq(1, 1.0, "numeric eq"))
	assert_true(runner.assert_eq(&"abc", "abc", "stringname eq"))
	assert_false(runner.assert_eq(1, "1", "int vs string"))
	assert_false(runner.assert_eq({}, [], "dict vs array"))
	assert_false(runner.assert_eq(null, 1, "null vs int"))
	assert_eq(runner.failures.size(), 3)
	assert_false(_values_equal(1, "1"))
	assert_false(_values_equal({}, []))
	assert_true(_values_equal(&"abc", "abc"))
