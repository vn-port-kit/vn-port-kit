class_name VNTextureButton
extends TextureButton
## TextureButton helper for slicing multi-state UI button strips into
## [AtlasTexture]s and auto-refreshing localized strips on locale changes.

var _bound_loc: Object = null
var _bound_asset_path: String = ""
var _bound_state_count: int = 3
var _bound_horizontal: bool = true
var _bound_regions: Dictionary = {}
var _bound_tooltip_id: String = ""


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
		texture_focused = null
		return

	var slice_w: int = (tex_w / count) if horizontal else tex_w
	var slice_h: int = tex_h if horizontal else (tex_h / count)
	if slice_w <= 0 or slice_h <= 0:
		_clear_textures()
		return
	if (horizontal and (tex_w % count) != 0) or ((not horizontal) and (tex_h % count) != 0):
		VNLog.warn(
			"VNTextureButton.apply_strip: %dx%d texture is not evenly divisible by %d (%s); frame slices may drift — use apply_regions() for non-uniform strips"
			% [tex_w, tex_h, count, "horizontal" if horizontal else "vertical"]
		)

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
	texture_focused = null


## Assigns arbitrary rectangular [AtlasTexture] regions from [param tex] to button states.
## [param regions] maps state names (`"normal"`, `"hover"`, `"pressed"`, `"disabled"`,
## `"focused"`) to [Rect2] coordinates inside [param tex]. Ideal for original UI atlases
## with non-uniform button/tab/choice strips.
func apply_regions(tex: Texture2D, regions: Dictionary) -> void:
	ignore_texture_size = false
	if tex == null or regions.is_empty():
		_clear_textures()
		return
	texture_normal = _atlas_slice(tex, regions.get("normal", Rect2()))
	texture_hover = _atlas_slice(tex, regions.get("hover", Rect2()))
	texture_pressed = _atlas_slice(tex, regions.get("pressed", Rect2()))
	texture_disabled = _atlas_slice(tex, regions.get("disabled", Rect2()))
	texture_focused = _atlas_slice(tex, regions.get("focused", Rect2()))


## Locks this button to exact top-left pixel coordinates without container/anchor drift.
## When [param explicit_size] is zero, derives dimensions from `texture_normal` (or current `size`).
## [param origin] converts non-top-left engine anchors (e.g. `Vector2(0.5, 1.0)` for bottom-center)
## into exact Godot top-left coordinates.
func place_exact(pos: Vector2, explicit_size: Vector2 = Vector2.ZERO, origin: Vector2 = Vector2.ZERO) -> void:
	anchor_left = 0.0
	anchor_top = 0.0
	anchor_right = 0.0
	anchor_bottom = 0.0
	grow_horizontal = Control.GROW_DIRECTION_END
	grow_vertical = Control.GROW_DIRECTION_END

	var target_size: Vector2 = explicit_size
	if target_size.x > 0.0 and target_size.y > 0.0:
		ignore_texture_size = true
		stretch_mode = TextureButton.STRETCH_SCALE
	else:
		ignore_texture_size = false
		if texture_normal != null:
			target_size = texture_normal.get_size()
		elif size.x > 0.0 and size.y > 0.0:
			target_size = size

	var top_left := Vector2(
		pos.x - target_size.x * origin.x,
		pos.y - target_size.y * origin.y,
	)
	position = top_left
	if target_size.x > 0.0 and target_size.y > 0.0:
		size = target_size
		custom_minimum_size = target_size


## Convenience wrapper applying an exact top-left pixel [Rect2] (`x, y, w, h`).
func apply_layout_rect(rect: Rect2) -> void:
	place_exact(rect.position, rect.size, Vector2.ZERO)


## Creates a [StyleBoxTexture] from an atlas [param tex] and optional [param region]
## plus optional 9-patch [param margins] (`Vector4(left, top, right, bottom)`).
static func make_stylebox(tex: Texture2D, region: Rect2 = Rect2(), margins: Vector4 = Vector4.ZERO) -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = tex
	if region.size.x > 0.0 and region.size.y > 0.0:
		box.region_rect = region
	box.texture_margin_left = maxf(0.0, margins.x)
	box.texture_margin_top = maxf(0.0, margins.y)
	box.texture_margin_right = maxf(0.0, margins.z)
	box.texture_margin_bottom = maxf(0.0, margins.w)
	return box


## Resolves and loads [param asset_path] via [VNLocalization] ([param loc] if
## passed, otherwise a `VNLocalization` autoload node), applies the strip, and
## subscribes to `locale_changed` so switching languages refreshes the button.
func bind_localized_strip(asset_path: String, state_count: int = 3, horizontal: bool = true, loc: Object = null) -> void:
	_bound_regions = {}
	_bound_asset_path = asset_path
	_bound_state_count = state_count
	_bound_horizontal = horizontal
	_ensure_loc_connected(loc)
	_refresh_localized_assets()


## Resolves and loads [param asset_path] via [VNLocalization], applies arbitrary
## [param regions] (`{normal, hover, pressed, disabled, focused}`), and auto-refreshes
## on `locale_changed`.
func bind_localized_regions(asset_path: String, regions: Dictionary, loc: Object = null) -> void:
	_bound_asset_path = asset_path
	_bound_regions = regions.duplicate()
	_ensure_loc_connected(loc)
	_refresh_localized_assets()


## Binds `tooltip_text` to a localized key in [VNLocalization] and refreshes it on `locale_changed`.
func bind_tooltip(text_id: String, loc: Object = null) -> void:
	_bound_tooltip_id = text_id
	_ensure_loc_connected(loc)
	_refresh_tooltip()


func _ensure_loc_connected(loc: Object) -> void:
	var target: Object = loc if loc != null else (_bound_loc if is_instance_valid(_bound_loc) else _find_localization())
	if target != _bound_loc:
		_unbind_loc()
		_bound_loc = target
		if _bound_loc != null and _bound_loc.has_signal("locale_changed"):
			if not _bound_loc.is_connected("locale_changed", _on_locale_changed):
				_bound_loc.connect("locale_changed", _on_locale_changed)


func _refresh_localized_assets() -> void:
	if not is_instance_valid(_bound_loc) or _bound_asset_path == "":
		_clear_textures()
		return
	var tex: Texture2D = null
	if _bound_loc is VNLocalization:
		tex = (_bound_loc as VNLocalization).load_texture(_bound_asset_path)
	elif _bound_loc.has_method("load_texture"):
		tex = _bound_loc.call("load_texture", _bound_asset_path) as Texture2D
	if not _bound_regions.is_empty():
		apply_regions(tex, _bound_regions)
	else:
		apply_strip(tex, _bound_state_count, _bound_horizontal)


func _refresh_tooltip() -> void:
	if _bound_tooltip_id == "":
		tooltip_text = ""
		return
	if not is_instance_valid(_bound_loc):
		return
	if _bound_loc is VNLocalization:
		tooltip_text = (_bound_loc as VNLocalization).text(_bound_tooltip_id)
	elif _bound_loc.has_method("text"):
		tooltip_text = str(_bound_loc.call("text", _bound_tooltip_id))


func _on_locale_changed(_locale: String) -> void:
	if _bound_asset_path != "":
		_refresh_localized_assets()
	if _bound_tooltip_id != "":
		_refresh_tooltip()


func _unbind_loc() -> void:
	if is_instance_valid(_bound_loc) and _bound_loc.has_signal("locale_changed"):
		if _bound_loc.is_connected("locale_changed", _on_locale_changed):
			_bound_loc.disconnect("locale_changed", _on_locale_changed)
	_bound_loc = null


static func _atlas_slice(tex: Texture2D, region_v: Variant) -> AtlasTexture:
	if not (region_v is Rect2):
		return null
	var rect: Rect2 = region_v as Rect2
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return null
	var atlas := AtlasTexture.new()
	atlas.atlas = tex
	atlas.region = rect
	return atlas


func _clear_textures() -> void:
	texture_normal = null
	texture_hover = null
	texture_pressed = null
	texture_disabled = null
	texture_focused = null


func _find_localization() -> Object:
	var tree: SceneTree = get_tree()
	if tree == null:
		tree = Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		return tree.root.get_node_or_null("VNLocalization")
	return null
