class_name VNScreenStack
extends Node
## Opt-in screen & modal overlay router for standard VN screen flows:
## Title <-> In-Game (ADV) <-> Overlays (Save/Load, Config, Backlog, Confirm) <-> Gallery.
##
## Works with any title-owned scene/Control hierarchy. Register your existing
## original-artwork screens via [method register_screen], or drive pure state
## transitions and react to signals.

signal base_changed(prev_id: String, next_id: String, context: Dictionary)
signal overlay_pushed(id: String, context: Dictionary)
signal overlay_popped(id: String)
signal stack_changed

var _screens: Dictionary = {} # id (String) -> Control
var _base_id: String = ""
var _overlays: Array[String] = []


## Registers a [Control] screen/overlay under [param id] and hides it initially.
func register_screen(id: String, node: Control) -> void:
	if id == "" or node == null:
		return
	_screens[id] = node
	node.visible = (id == _base_id) or (id in _overlays)


func unregister_screen(id: String) -> void:
	_screens.erase(id)


func current_base() -> String:
	return _base_id


func top_overlay() -> String:
	return "" if _overlays.is_empty() else _overlays.back()


func overlay_stack() -> PackedStringArray:
	return PackedStringArray(_overlays)


func is_overlay_open(id: String = "") -> bool:
	if id == "":
		return not _overlays.is_empty()
	return id in _overlays


## Switches the active base screen (e.g. `"title"`, `"game"`, `"gallery"`),
## optionally clearing any open overlays first.
func show_base(id: String, context: Dictionary = {}, clear_active_overlays: bool = true) -> void:
	if clear_active_overlays:
		clear_overlays()
	var prev: String = _base_id
	if prev != "" and prev != id:
		_hide_node(prev)
	_base_id = id
	_show_node(id, context)
	base_changed.emit(prev, id, context)
	stack_changed.emit()


## Pushes a modal overlay (e.g. `"save"`, `"load"`, `"config"`, `"backlog"`, `"confirm"`).
## If [param id] is already at the top of the stack, refreshes it with [param context].
func push_overlay(id: String, context: Dictionary = {}) -> void:
	if id == "":
		return
	if not _overlays.is_empty() and _overlays.back() == id:
		_show_node(id, context)
		return
	if id in _overlays:
		_overlays.erase(id)
	_overlays.append(id)
	_show_node(id, context)
	overlay_pushed.emit(id, context)
	stack_changed.emit()


## Pops the topmost modal overlay and returns its id (or `""` if none was open).
func pop_overlay() -> String:
	if _overlays.is_empty():
		return ""
	var popped: String = _overlays.pop_back()
	_hide_node(popped)
	overlay_popped.emit(popped)
	stack_changed.emit()
	return popped


## Closes all open modal overlays from top to bottom.
func clear_overlays() -> void:
	while not _overlays.is_empty():
		pop_overlay()


## Convenience handler for Cancel / ESC / Right-Click: pops the top overlay if any
## and returns `true`, or returns `false` when no overlay was open.
func handle_cancel() -> bool:
	if _overlays.is_empty():
		return false
	pop_overlay()
	return true


func _show_node(id: String, context: Dictionary) -> void:
	var node: Control = _screens.get(id, null) as Control
	if node == null or not is_instance_valid(node):
		return
	node.visible = true
	if node.has_method("on_screen_enter"):
		node.call("on_screen_enter", context)


func _hide_node(id: String) -> void:
	var node: Control = _screens.get(id, null) as Control
	if node == null or not is_instance_valid(node):
		return
	if node.has_method("on_screen_exit"):
		node.call("on_screen_exit")
	node.visible = false
