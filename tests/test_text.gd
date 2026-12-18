extends VNTestCase
## Tests for the neutral text markup pipeline ([VNText]).


func test_resolve_variables_and_escaping() -> void:
	assert_eq(VNText.resolve("こんにちは、[name]！", {"name": "はる"}), "こんにちは、はる！")
	assert_eq(VNText.resolve("[var=title] [name]", {"title": "先生", "name": "Haru"}), "先生 Haru")
	assert_eq(VNText.resolve("[name]", {}), "")
	# Brackets inside variable values must not become markup.
	assert_eq(VNText.resolve("[name]", {"name": "[b]x[/b]"}), "[lb]b[rb]x[lb]/b[rb]")
	# Escaped brackets stay escaped for downstream helpers.
	assert_eq(VNText.resolve("\\[name\\] [name]", {"name": "A"}), "\\[name\\] A")
	# Other tags pass through untouched.
	assert_eq(VNText.resolve("[ruby=かんじ]漢字[/ruby] [w=200]", {}), "[ruby=かんじ]漢字[/ruby] [w=200]")


func test_to_bbcode_basic() -> void:
	assert_eq(VNText.to_bbcode("こんにちは"), "こんにちは")
	assert_eq(VNText.to_bbcode("一行目[br]二行目"), "一行目\n二行目")
	assert_eq(VNText.to_bbcode("待って[w=500]ね"), "待ってね")
	assert_eq(VNText.to_bbcode("クリック[wc]待ち"), "クリック待ち")
	assert_eq(VNText.to_bbcode("[b]太字[/b]と[color=#ffcc00]色[/color]"), "[b]太字[/b]と[color=#ffcc00]色[/color]")
	assert_eq(VNText.to_bbcode("[ruby=かんじ]漢字[/ruby]です"), "[vrruby reading=かんじ]漢字[/vrruby]です")
	assert_eq(VNText.to_bbcode("\\[literal\\]"), "[lb]literal[rb]")
	assert_eq(VNText.to_bbcode("[lb][rb]"), "[lb][rb]")


func test_unknown_tags_are_literal() -> void:
	assert_eq(VNText.to_bbcode("[foo]bar"), "[lb]foo]bar")
	assert_eq(VNText.plain_text("[foo]bar"), "[foo]bar")
	assert_eq(VNText.visible_length("[foo]bar"), 8)


func test_ruby_sanitises_attributes() -> void:
	assert_eq(VNText.to_bbcode("[ruby=a b]漢字[/ruby]"), "[vrruby reading=a　b]漢字[/vrruby]")
	assert_eq(VNText.to_bbcode("[ruby=x]y]漢[/ruby]"), "[vrruby reading=x]y]漢[/vrruby]")


func test_plain_text() -> void:
	assert_eq(VNText.plain_text("こんにちは[br]世界"), "こんにちは\n世界")
	assert_eq(VNText.plain_text("[ruby=かんじ]漢字[/ruby]です"), "漢字です")
	assert_eq(VNText.plain_text("待って[w=300]ね[wc]！"), "待ってね！")
	assert_eq(VNText.plain_text("[b]太字[/b] [i]斜体[/i] [color=#fff]色[/color]"), "太字 斜体 色")
	assert_eq(VNText.plain_text("\\[x\\] [lb]y[rb]"), "[x] [y]")
	assert_eq(VNText.plain_text("a[br]b"), "a\nb")


func test_typing_plan_counts_visible_characters() -> void:
	# Plain text: one visible char per code point.
	var plan: Dictionary = VNText.typing_plan("あいうえお")
	assert_eq(int(plan["total"]), 5)
	assert_eq(plan["bbcode"], "あいうえお")
	assert_true((plan["pauses"] as Array).is_empty())

	# Ruby readings do not count as visible characters.
	plan = VNText.typing_plan("[ruby=かんじ]漢字[/ruby]です")
	assert_eq(int(plan["total"]), 4, "2 base + 2 kana")
	assert_eq(plan["bbcode"], "[vrruby reading=かんじ]漢字[/vrruby]です")

	# Newlines and escaped brackets count as one visible character each.
	plan = VNText.typing_plan("a[br]b\\[c\\]")
	assert_eq(int(plan["total"]), 6)
	assert_eq(plan["bbcode"], "a\nb[lb]c[rb]")

	# Formatting tags are invisible.
	plan = VNText.typing_plan("[b]ab[/b]")
	assert_eq(int(plan["total"]), 2)


func test_typing_plan_pauses() -> void:
	var plan: Dictionary = VNText.typing_plan("あい[w=300]う[wc]え")
	assert_eq(int(plan["total"]), 4)
	var pauses: Array = plan["pauses"]
	assert_eq(pauses.size(), 2)
	assert_eq(int(pauses[0]["at"]), 2)
	assert_eq(int(pauses[0]["ms"]), 300)
	assert_eq(int(pauses[1]["at"]), 3)
	assert_eq(int(pauses[1]["ms"]), -1)
	# Default wait duration when no value is given.
	plan = VNText.typing_plan("x[w]y")
	assert_eq(int((plan["pauses"] as Array)[0]["ms"]), 300)


func test_resolve_then_bbcode_pipeline() -> void:
	var resolved: String = VNText.resolve("[ruby=ほし]星[/ruby]が[name]に降る", {"name": "[特急]"})
	assert_eq(resolved, "[ruby=ほし]星[/ruby]が[lb]特急[rb]に降る")
	assert_eq(VNText.to_bbcode(resolved), "[vrruby reading=ほし]星[/vrruby]が[lb]特急[rb]に降る")
	assert_eq(VNText.plain_text(resolved), "星が[特急]に降る")
	assert_eq(VNText.visible_length(resolved), 9)


func test_unclosed_bracket() -> void:
	assert_eq(VNText.to_bbcode("abc["), "abc[lb]")
	assert_eq(VNText.plain_text("abc["), "abc[")
	assert_eq(VNText.visible_length("abc["), 4)


func test_referenced_vars() -> void:
	assert_eq(VNText.referenced_vars("plain text"), PackedStringArray())
	assert_eq(
		VNText.referenced_vars("\\[name\\] [name] [var=coins] [var=sf.clears] [name]"),
		PackedStringArray(["coins", "name", "sf.clears"]),
	)
