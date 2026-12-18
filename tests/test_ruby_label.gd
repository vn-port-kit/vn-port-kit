extends VNTestCase


func test_ruby_effect_isolates_multiple_instances() -> void:
	var a := VNRubyEffect.new()
	var b := VNRubyEffect.new()
	a.owner_id = 1001
	b.owner_id = 1002
	VNRubyEffect.clear_records(1001)
	VNRubyEffect.clear_records(1002)

	var fx_a := CharFXTransform.new()
	fx_a.range = Vector2i(0, 1)
	fx_a.relative_index = 0
	fx_a.env = {"reading": "あ"}
	a._process_custom_fx(fx_a)

	var fx_b := CharFXTransform.new()
	fx_b.range = Vector2i(0, 1)
	fx_b.relative_index = 0
	fx_b.env = {"reading": "い"}
	b._process_custom_fx(fx_b)

	var ra: Array[Dictionary] = VNRubyEffect.consume_records(1001)
	var rb: Array[Dictionary] = VNRubyEffect.consume_records(1002)
	assert_eq(ra.size(), 1)
	assert_eq(rb.size(), 1)
	assert_eq(str(ra[0]["reading"]), "あ")
	assert_eq(str(rb[0]["reading"]), "い")
	assert_eq(VNRubyEffect.consume_records(1001).size(), 0)


func test_ruby_spans_separate_adjacent_same_reading_and_dedupe_wrapped() -> void:
	# Adjacent spans with identical reading separated by relative_index reset.
	var adjacent: Array[Dictionary] = [
		{"start": 0, "rel": 0, "origin": Vector2(10, 40), "advance": 20.0, "reading": "ひ"},
		{"start": 1, "rel": 0, "origin": Vector2(30, 40), "advance": 20.0, "reading": "ひ"},
	]
	var spans: Array[Dictionary] = VNTextLabel._build_ruby_spans(adjacent, 20.0)
	assert_eq(spans.size(), 2)

	# One span wrapped across two lines picks the widest segment once.
	var wrapped: Array[Dictionary] = [
		{"start": 0, "rel": 0, "origin": Vector2(180, 40), "advance": 20.0, "reading": "ながい"},
		{"start": 1, "rel": 1, "origin": Vector2(0, 80), "advance": 20.0, "reading": "ながい"},
		{"start": 2, "rel": 2, "origin": Vector2(20, 80), "advance": 20.0, "reading": "ながい"},
	]
	var wspans: Array[Dictionary] = VNTextLabel._build_ruby_spans(wrapped, 20.0)
	assert_eq(wspans.size(), 1)
	assert_almost_eq(float(wspans[0]["y"]), 80.0, 0.01)
	assert_almost_eq(float(wspans[0]["x_max"]) - float(wspans[0]["x_min"]), 40.0, 0.01)


func test_ruby_label_spacing_and_default_color() -> void:
	var label := VNTextLabel.new()
	label.add_theme_font_size_override("normal_font_size", 24)
	label.add_theme_color_override("default_color", Color("#112233"))
	label.refresh_spacing()
	var base_pad: int = label.ruby_pad()
	var base_sep: int = label.get_theme_constant("line_separation")
	assert_gt(float(base_pad), 12.0)
	label.ruby_gap = 8.0
	label.refresh_spacing()
	assert_gt(float(label.ruby_pad()), float(base_pad))
	assert_gt(float(label.get_theme_constant("line_separation")), float(base_sep))
	assert_eq(label._resolved_ruby_color(), Color("#112233"))
	label.ruby_color = Color("#ff00aa")
	assert_eq(label._resolved_ruby_color(), Color("#ff00aa"))
	# Stale/invalid font RIDs fall back cleanly without TextServer errors.
	assert_almost_eq(label._glyph_advance({"font": RID(), "glyph_index": 1}, 24), 24.0, 0.01)
	label.free()
