extends VNTestCase

var _dir: String = ""


func before_each() -> void:
	_dir = "user://_test_layout_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	VNStorage.ensure_dir(_dir)


func after_each() -> void:
	VNStorage.remove_dir(_dir)


func _make_tex(w: int, h: int, color: Color = Color(0.3, 0.6, 0.9, 1.0)) -> ImageTexture:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return ImageTexture.create_from_image(img)


func test_dump_layout_and_geometry_assertions() -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var root := Control.new()
	root.name = "MockScreen"
	root.position = Vector2.ZERO
	root.size = Vector2(1280, 720)
	tree.root.add_child(root)

	var btn_start := VNTextureButton.new()
	btn_start.name = "BtnStart"
	btn_start.apply_strip(_make_tex(300, 40), 3, true)
	btn_start.place_exact(Vector2(100, 200))
	root.add_child(btn_start)

	var btn_load := VNTextureButton.new()
	btn_load.name = "BtnLoad"
	btn_load.apply_strip(_make_tex(300, 40), 3, true)
	btn_load.place_exact(Vector2(100, 260))
	root.add_child(btn_load)

	var spr := Sprite2D.new()
	spr.name = "Emblem"
	spr.texture = _make_tex(64, 64)
	spr.centered = false
	spr.position = Vector2(500, 120)
	root.add_child(spr)

	var hidden_btn := VNTextureButton.new()
	hidden_btn.name = "HiddenBtn"
	hidden_btn.visible = false
	hidden_btn.apply_layout_rect(Rect2(-500, -500, 100, 40))
	root.add_child(hidden_btn)

	await tree.process_frame

	var runner := PortSmokeRunner.new()
	runner.setup(tree, _dir, _dir, "", Callable())

	# dump_layout captures visible Control and Sprite2D nodes and skips hidden ones.
	var dump: Dictionary = runner.dump_layout(root)
	assert_true(dump.has("viewport"))
	assert_eq(dump.get("root", ""), "MockScreen")
	var nodes: Array = dump.get("nodes", [])
	var names: Array[String] = []
	for item in nodes:
		names.append(str(item.get("name", "")))
	assert_true("BtnStart" in names)
	assert_true("BtnLoad" in names)
	assert_true("Emblem" in names)
	assert_false("HiddenBtn" in names)

	# capture_layout writes valid JSON to capture_dir.
	var layout_file: String = runner.capture_layout("mock_title", root)
	assert_true(layout_file.ends_with("mock_title.layout.json"))
	var parsed: Variant = VNStorage.read_json(layout_file)
	assert_true(parsed is Dictionary and (parsed as Dictionary).get("nodes", []).size() == nodes.size())

	# Positive assertions pass with zero recorded failures.
	assert_true(runner.assert_rect(btn_start, Rect2(100, 200, 100, 40), 1.0))
	assert_true(runner.assert_rect(spr, Rect2(500, 120, 64, 64), 1.0))
	assert_true(runner.assert_in_viewport(root, 0.0, "mock", Vector2(1280, 720)))
	assert_true(runner.assert_no_overlap([btn_start, btn_load], 1.0))
	assert_eq(runner.failures.size(), 0)

	# Negative assertions catch drift, out-of-bounds, and overlap.
	assert_false(runner.assert_rect(btn_start, Rect2(115, 200, 100, 40), 2.0))
	btn_load.place_exact(Vector2(100, 220))  # Overlaps BtnStart (y=200..240)
	await tree.process_frame
	assert_false(runner.assert_no_overlap([btn_start, btn_load], 1.0))
	btn_load.place_exact(Vector2(1250, 220))  # Extends beyond 1280 viewport
	await tree.process_frame
	assert_false(runner.assert_in_viewport([btn_load], 0.0, "oob", Vector2(1280, 720)))
	assert_eq(runner.failures.size(), 3)

	tree.root.remove_child(root)
	root.free()
