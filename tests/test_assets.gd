extends VNTestCase
## Tests for [VNAssetResolver] (logical asset keys -> Godot resources).

var env: VNTestEnv


func before_each() -> void:
	env = VNTestEnv.create({"name": "assets", "create_context": false})


func after_each() -> void:
	env.cleanup()


func test_manifest_resolution_and_missing_keys() -> void:
	env.write_manifest(
		{"bg/room": "bg/room.png", "ui/icon": "res://icon.svg", "cg/01": "cg/01.png"},
		{"bgm/theme": "audio/bgm/theme.ogg", "se/click": "audio/se/click.wav"},
		{"opening": "movies/opening.ogv"}
	)
	env.build_context()
	var assets: VNAssetResolver = env.ctx.assets
	assert_eq(assets.asset_root, env.root.path_join("assets"))
	assert_true(assets.has_key("images", "bg/room"))
	assert_false(assets.has_key("images", "bg/missing"))
	assert_eq(assets.path_for("images", "bg/room"), env.root.path_join("assets").path_join("bg/room.png"))
	assert_eq(assets.path_for("images", "ui/icon"), "res://icon.svg", "res:// paths are kept absolute")
	assert_eq(assets.path_for("audio", "bgm/theme"), env.root.path_join("assets").path_join("audio/bgm/theme.ogg"))
	assert_eq(assets.path_for("movies", "opening"), env.root.path_join("assets").path_join("movies/opening.ogv"))
	assert_eq(assets.path_for("unknown_section", "x"), "")

	# Sorted key listing with optional prefix filter.
	assert_eq(assets.keys("images"), PackedStringArray(["bg/room", "cg/01", "ui/icon"]))
	assert_eq(assets.keys("images", "bg/"), PackedStringArray(["bg/room"]))
	assert_eq(assets.keys("audio", "se/"), PackedStringArray(["se/click"]))

	# Real resource loading through an absolute path works (icon.svg is imported).
	var icon: Texture2D = assets.image("ui/icon")
	assert_not_null(icon)
	assert_true(icon is Texture2D)
	# Relative paths to files that were never imported resolve to null and are tracked.
	assert_null(assets.image("bg/room"))
	assert_true(assets.missing_keys.has("bg/room"))
	assert_null(assets.image("nope"))
	assert_true(assets.missing_keys.has("nope"))
	assert_null(assets.audio("bgm/theme"))
	assert_null(assets.movie("opening"))


func test_missing_manifest_uses_empty_defaults() -> void:
	env.build_context()
	var assets: VNAssetResolver = env.ctx.assets
	assert_eq(assets.keys("images"), PackedStringArray())
	assert_false(assets.has_key("images", "anything"))
	assert_null(assets.image("anything"))
	assert_true(assets.missing_keys.has("anything"))


func test_manifest_reload_replaces_previous_keys() -> void:
	env.write_manifest({"bg/a": "bg/a.png"})
	env.build_context()
	assert_true(env.ctx.assets.has_key("images", "bg/a"))
	env.write_manifest({"bg/b": "bg/b.png"})
	assert_true(env.ctx.assets.load_manifest(env.data_root))
	assert_false(env.ctx.assets.has_key("images", "bg/a"))
	assert_true(env.ctx.assets.has_key("images", "bg/b"))
	env.ctx.assets.clear_cache()
	assert_true(env.ctx.assets.missing_keys.is_empty())


func test_wrong_resource_type_is_recorded() -> void:
	env.write_manifest({}, {"voice/bad": "res://icon.svg"})
	env.build_context()
	assert_null(env.ctx.assets.audio("voice/bad"))
	assert_true(env.ctx.assets.missing_keys.has("voice/bad"))
