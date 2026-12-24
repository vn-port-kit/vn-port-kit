extends VNTestCase

var _dir: String = ""


func before_each() -> void:
	_dir = "user://_test_texbtn_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	VNStorage.ensure_dir(_dir)


func after_each() -> void:
	VNStorage.remove_dir(_dir)


func _make_strip_texture(w: int, h: int, color: Color = Color(0.2, 0.5, 0.8, 1.0)) -> ImageTexture:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return ImageTexture.create_from_image(img)


func test_apply_strip_horizontal_2_3_4_states_and_null_clear() -> void:
	var btn := VNTextureButton.new()
	btn.ignore_texture_size = true

	# 2-state horizontal strip: normal = [0], hover & pressed = [1], disabled = null.
	var tex2: ImageTexture = _make_strip_texture(60, 20)
	btn.apply_strip(tex2, 2, true)
	assert_false(btn.ignore_texture_size)
	assert_true(btn.texture_normal is AtlasTexture)
	assert_true(btn.texture_hover is AtlasTexture)
	assert_true(btn.texture_pressed is AtlasTexture)
	assert_null(btn.texture_disabled)
	assert_eq((btn.texture_normal as AtlasTexture).region, Rect2(0, 0, 30, 20))
	assert_eq((btn.texture_hover as AtlasTexture).region, Rect2(30, 0, 30, 20))
	assert_eq((btn.texture_pressed as AtlasTexture).region, Rect2(30, 0, 30, 20))

	# 4-state horizontal strip: normal, hover, pressed, disabled.
	var tex4: ImageTexture = _make_strip_texture(120, 24)
	btn.apply_strip(tex4, 4, true)
	assert_eq((btn.texture_normal as AtlasTexture).region, Rect2(0, 0, 30, 24))
	assert_eq((btn.texture_hover as AtlasTexture).region, Rect2(30, 0, 30, 24))
	assert_eq((btn.texture_pressed as AtlasTexture).region, Rect2(60, 0, 30, 24))
	assert_not_null(btn.texture_disabled)
	assert_eq((btn.texture_disabled as AtlasTexture).region, Rect2(90, 0, 30, 24))

	# 3-state horizontal strip clears stale texture_disabled.
	var tex3: ImageTexture = _make_strip_texture(90, 24)
	btn.apply_strip(tex3, 3, true)
	assert_eq((btn.texture_normal as AtlasTexture).region, Rect2(0, 0, 30, 24))
	assert_eq((btn.texture_hover as AtlasTexture).region, Rect2(30, 0, 30, 24))
	assert_eq((btn.texture_pressed as AtlasTexture).region, Rect2(60, 0, 30, 24))
	assert_null(btn.texture_disabled)

	# Passing null clears all textures safely.
	btn.apply_strip(null, 3, true)
	assert_null(btn.texture_normal)
	assert_null(btn.texture_hover)
	assert_null(btn.texture_pressed)
	assert_null(btn.texture_disabled)
	btn.free()


func test_apply_strip_vertical_2_3_4_states() -> void:
	var btn := VNTextureButton.new()

	var tex2: ImageTexture = _make_strip_texture(40, 30)
	btn.apply_strip(tex2, 2, false)
	assert_eq((btn.texture_normal as AtlasTexture).region, Rect2(0, 0, 40, 15))
	assert_eq((btn.texture_hover as AtlasTexture).region, Rect2(0, 15, 40, 15))
	assert_eq((btn.texture_pressed as AtlasTexture).region, Rect2(0, 15, 40, 15))
	assert_null(btn.texture_disabled)

	var tex3: ImageTexture = _make_strip_texture(40, 60)
	btn.apply_strip(tex3, 3, false)
	assert_eq((btn.texture_normal as AtlasTexture).region, Rect2(0, 0, 40, 20))
	assert_eq((btn.texture_hover as AtlasTexture).region, Rect2(0, 20, 40, 20))
	assert_eq((btn.texture_pressed as AtlasTexture).region, Rect2(0, 40, 40, 20))
	assert_null(btn.texture_disabled)

	var tex4: ImageTexture = _make_strip_texture(40, 80)
	btn.apply_strip(tex4, 4, false)
	assert_eq((btn.texture_normal as AtlasTexture).region, Rect2(0, 0, 40, 20))
	assert_eq((btn.texture_hover as AtlasTexture).region, Rect2(0, 20, 40, 20))
	assert_eq((btn.texture_pressed as AtlasTexture).region, Rect2(0, 40, 40, 20))
	assert_eq((btn.texture_disabled as AtlasTexture).region, Rect2(0, 60, 40, 20))
	btn.free()


func test_bind_localized_strip_refreshes_on_locale_change_and_disconnects_on_exit() -> void:
	VNStorage.write_json(_dir.path_join("ja.json"), {"ok": "はい"})
	VNStorage.write_json(_dir.path_join("ko.json"), {"ok": "예"})

	var ui_dir: String = _dir.path_join("ui")
	VNStorage.ensure_dir(ui_dir.path_join("ja"))
	VNStorage.ensure_dir(ui_dir.path_join("ko"))

	var ja_img := Image.create(30, 12, false, Image.FORMAT_RGBA8)
	ja_img.fill(Color(1.0, 0.0, 0.0, 1.0))
	ja_img.save_png(ProjectSettings.globalize_path(ui_dir.path_join("ja/btn_ok.png")))

	var ko_img := Image.create(30, 12, false, Image.FORMAT_RGBA8)
	ko_img.fill(Color(0.0, 1.0, 0.0, 1.0))
	ko_img.save_png(ProjectSettings.globalize_path(ui_dir.path_join("ko/btn_ok.png")))

	var loc := VNLocalization.new()
	loc.setup(_dir, PackedStringArray(["ja", "ko"]), "ja")
	loc.setup_ui_assets(ui_dir)

	var btn := VNTextureButton.new()
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	tree.root.add_child(btn)

	# Repeated calls must not create duplicate signal connections.
	btn.bind_localized_strip("btn_ok.png", 3, true, loc)
	btn.bind_localized_strip("btn_ok.png", 3, true, loc)
	assert_eq(loc.locale_changed.get_connections().size(), 1)

	var ja_atlas: AtlasTexture = btn.texture_normal as AtlasTexture
	assert_not_null(ja_atlas)
	assert_eq(ja_atlas.region, Rect2(0, 0, 10, 12))
	var ja_px: Color = ja_atlas.atlas.get_image().get_pixel(0, 0)
	assert_gt(ja_px.r, 0.9)
	assert_lt(ja_px.g, 0.1)

	# Switching locale automatically refreshes button textures.
	assert_true(loc.set_locale("ko"))
	var ko_atlas: AtlasTexture = btn.texture_normal as AtlasTexture
	assert_not_null(ko_atlas)
	assert_eq(ko_atlas.region, Rect2(0, 0, 10, 12))
	var ko_px: Color = ko_atlas.atlas.get_image().get_pixel(0, 0)
	assert_gt(ko_px.g, 0.9)
	assert_lt(ko_px.r, 0.1)

	# Removing from the tree disconnects cleanly in _exit_tree().
	tree.root.remove_child(btn)
	assert_eq(loc.locale_changed.get_connections().size(), 0)
	btn.free()


func test_place_exact_apply_layout_rect_and_origin_conversion() -> void:
	var btn := VNTextureButton.new()
	var tex: ImageTexture = _make_strip_texture(90, 30)
	btn.apply_strip(tex, 3, true)

	# Native texture size (30x30) with bottom-center origin (0.5, 1.0) at (200, 400).
	btn.place_exact(Vector2(200, 400), Vector2.ZERO, Vector2(0.5, 1.0))
	assert_eq(btn.anchor_left, 0.0)
	assert_eq(btn.anchor_top, 0.0)
	assert_eq(btn.anchor_right, 0.0)
	assert_eq(btn.anchor_bottom, 0.0)
	assert_eq(btn.position, Vector2(185, 370))
	assert_eq(btn.size, Vector2(30, 30))
	assert_false(btn.ignore_texture_size)

	# Explicit layout rect locks size and stretch_mode.
	btn.apply_layout_rect(Rect2(64, 128, 120, 48))
	assert_eq(btn.position, Vector2(64, 128))
	assert_eq(btn.size, Vector2(120, 48))
	assert_true(btn.ignore_texture_size)
	assert_eq(btn.stretch_mode, TextureButton.STRETCH_SCALE)
	btn.free()
