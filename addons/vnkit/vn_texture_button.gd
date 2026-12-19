class_name VNTextureButton
extends TextureButton
## TextureButton helper for slicing multi-state UI button strips into
## [AtlasTexture]s and auto-refreshing localized strips on locale changes.

var _bound_loc: Object = null
var _bound_asset_path: String = ""
var _bound_state_count: int = 3
var _bound_horizontal: bool = true


func _exit_tree() -> void:
	_unbind_loc()


## Slices a 2-, 3-, or 4-state button strip (`normal`, `hover`, `pressed`,
## optional `disabled`) into [AtlasTexture]s and assigns them to this button.
## For 2-state strips, state 1 is mapped to both `texture_hover` and
## `texture_pressed`. Clears stale textures safely when [param tex] is `null`.
func apply_strip(tex: Texture2D, state_count: int = 3, horizontal: bool = true) -> void:
	ignore_texture_size = false
	if tex == null:
		_clear_textures()
		return

	var tex_w: int = tex.get_width()
	var tex_h: int = tex.get_height()
	if tex_w <= 0 or tex_h <= 0:
		_clear_textures()
		return

	var count: int = clampi(state_count, 1, 4)
	if count == 1:
		texture_normal = tex
		texture_hover = null
		texture_pressed = null
		texture_disabled = null
		return

	var slice_w: int = (tex_w / count) if horizontal else tex_w
	var slice_h: int = tex_h if horizontal else (tex_h / count)
	if slice_w <= 0 or slice_h <= 0:
		_clear_textures()
		return

	var slices: Array[AtlasTexture] = []
	for i in range(count):
		var region := Rect2(
			float(i * slice_w) if horizontal else 0.0,
			0.0 if horizontal else float(i * slice_h),
			float(slice_w),
			float(slice_h),
		)
		var atlas := AtlasTexture.new()
		atlas.atlas = tex
		atlas.region = region
		slices.append(atlas)

	texture_normal = slices[0]
	if count == 2:
		texture_hover = slices[1]
		texture_pressed = slices[1]
		texture_disabled = null
	elif count == 3:
		texture_hover = slices[1]
		texture_pressed = slices[2]
		texture_disabled = null
	else:
		texture_hover = slices[1]
		texture_pressed = slices[2]
		texture_disabled = slices[3]


## Resolves and loads [param asset_path] via [VNLocalization] ([param loc] if
## passed, otherwise a `VNLocalization` autoload node), applies the strip, and
## subscribes to `locale_changed` so switching languages refreshes the button.
func bind_localized_strip(asset_path: String, state_count: int = 3, horizontal: bool = true, loc: Object = null) -> void:
	_unbind_loc()
	_bound_asset_path = asset_path
	_bound_state_count = state_count
	_bound_horizontal = horizontal
	_bound_loc = loc if loc != null else _find_localization()

	if _bound_loc != null and _bound_loc.has_signal("locale_changed"):
		if not _bound_loc.is_connected("locale_changed", _on_locale_changed):
			_bound_loc.connect("locale_changed", _on_locale_changed)

	_refresh_localized_strip()


func _refresh_localized_strip() -> void:
	if not is_instance_valid(_bound_loc) or _bound_asset_path == "":
		apply_strip(null, _bound_state_count, _bound_horizontal)
		return
	var tex: Texture2D = null
	if _bound_loc is VNLocalization:
		tex = (_bound_loc as VNLocalization).load_texture(_bound_asset_path)
	elif _bound_loc.has_method("load_texture"):
		tex = _bound_loc.call("load_texture", _bound_asset_path) as Texture2D
	apply_strip(tex, _bound_state_count, _bound_horizontal)


func _on_locale_changed(_locale: String) -> void:
	_refresh_localized_strip()


func _unbind_loc() -> void:
	if is_instance_valid(_bound_loc) and _bound_loc.has_signal("locale_changed"):
		if _bound_loc.is_connected("locale_changed", _on_locale_changed):
			_bound_loc.disconnect("locale_changed", _on_locale_changed)
	_bound_loc = null


func _clear_textures() -> void:
	texture_normal = null
	texture_hover = null
	texture_pressed = null
	texture_disabled = null


func _find_localization() -> Object:
	var tree: SceneTree = get_tree()
	if tree == null:
		tree = Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		return tree.root.get_node_or_null("VNLocalization")
	return null
