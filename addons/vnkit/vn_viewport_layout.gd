class_name VNViewportLayout
extends RefCounted
## Manages dynamic viewport resolution & safe-rect layout switching (for example,
## in-window 1280x720 vs out-of-window dialogue box 1280x900, or 4:3 <-> 16:9).
##
## Emits [signal layout_changed] whenever a preset is applied so titles, menus,
## overlays, and confirmation dialogs can stay aligned without hardcoded sizes.

signal layout_changed(layout_id: String, size: Vector2i, safe_rect: Rect2i)

var _layouts: Dictionary = {} # id -> {size: Vector2i, safe_rect: Rect2i}
var _current_id: String = ""
var _current_size: Vector2i = Vector2i(1280, 720)
var _current_safe_rect: Rect2i = Rect2i(0, 0, 1280, 720)


## Registers a named viewport layout preset. When [param safe_rect] has zero size,
## it defaults to `Rect2i(Vector2i.ZERO, size)`.
func register_layout(id: String, size: Vector2i, safe_rect: Rect2i = Rect2i()) -> void:
	if id == "" or size.x <= 0 or size.y <= 0:
		return
	var rect: Rect2i = safe_rect if (safe_rect.size.x > 0 and safe_rect.size.y > 0) else Rect2i(Vector2i.ZERO, size)
	_layouts[id] = {"size": size, "safe_rect": rect}


func has_layout(id: String) -> bool:
	return _layouts.has(id)


func current_layout() -> String:
	return _current_id


func current_size() -> Vector2i:
	return _current_size


func current_safe_rect() -> Rect2i:
	return _current_safe_rect


## Applies a registered layout preset to [param window] (updating `content_scale_size`
## and optionally resizing the OS window when windowed and not headless).
func apply_layout(id: String, window: Window = null, resize_window: bool = true) -> bool:
	if not _layouts.has(id):
		return false
	var entry: Dictionary = _layouts[id] as Dictionary
	var target_size: Vector2i = entry["size"] as Vector2i
	var target_rect: Rect2i = entry["safe_rect"] as Rect2i
	_current_id = id
	_current_size = target_size
	_current_safe_rect = target_rect

	if window != null and is_instance_valid(window):
		window.content_scale_size = target_size
		if resize_window and DisplayServer.get_name() != "headless":
			if window.mode == Window.MODE_WINDOWED:
				window.size = target_size

	layout_changed.emit(_current_id, _current_size, _current_safe_rect)
	return true


## Fits [param control] to the current layout's `safe_rect` (or full `size` when
## [param use_safe_rect] is `false`).
func fit_control(control: Control, use_safe_rect: bool = true) -> void:
	if control == null or not is_instance_valid(control):
		return
	var rect: Rect2i = _current_safe_rect if use_safe_rect else Rect2i(Vector2i.ZERO, _current_size)
	control.position = Vector2(rect.position)
	control.size = Vector2(rect.size)
