class_name PortSmokeRunner
extends RefCounted
## Helper passed to `port_smoke(runner)` during `--smoke` and `--capture-dir` runs.
##
## Works with any Godot scene structure (ADV, NVL, dating sim, 2D, 3D) without
## enforcing a particular runtime or UI framework.

var tree: SceneTree
var user_dir: String = "user://"
var capture_dir: String = ""
var capture_only: bool = false
var case_filter: String = ""

var passed_cases: Array[String] = []
var failures: Array[String] = []
var captures: Array[Dictionary] = []

var _heartbeat_cb: Callable = Callable()


func setup(p_tree: SceneTree, p_user_dir: String, p_capture_dir: String, p_case_filter: String, p_heartbeat_cb: Callable, p_capture_only: bool = false) -> void:
	tree = p_tree
	user_dir = p_user_dir
	capture_dir = p_capture_dir
	capture_only = p_capture_only
	case_filter = p_case_filter
	_heartbeat_cb = p_heartbeat_cb


## Returns `true` when running under the headless Dummy display server
## (where GUI mouse/keyboard pointer routing is unavailable).
func is_headless() -> bool:
	return DisplayServer.get_name() == "headless"


## Returns `true` when `--capture-dir` is active (windowed GPU capture run).
func is_capture_mode() -> bool:
	return capture_dir != ""


## Returns `true` when launched with `--capture-only` (e.g. `scripts/capture.sh --fast`).
## Games can skip heavy non-visual regression loops and run only screenshot paths.
func is_capture_only() -> bool:
	return capture_only


## Returns `true` when [param case_name] should run (respects `--case=<name>`).
func wants_case(case_name: String) -> bool:
	return case_filter == "" or case_filter == case_name


## Resets the watchdog timer (call between long cases or multi-route checks).
func heartbeat(timeout_sec: float = 180.0) -> void:
	if _heartbeat_cb.is_valid():
		_heartbeat_cb.call(timeout_sec)


func pass_case(case_name: String) -> void:
	if not case_name in passed_cases:
		passed_cases.append(case_name)
	print("PortKit case OK: %s" % case_name)


func fail(message: String) -> void:
	failures.append(message)
	printerr("PortKit smoke failure: %s" % message)


func assert_true(condition: bool, message: String = "expected true") -> bool:
	if not condition:
		fail(message)
	return condition


func assert_false(condition: bool, message: String = "expected false") -> bool:
	if condition:
		fail(message)
	return not condition


func assert_eq(actual: Variant, expected: Variant, message: String = "") -> bool:
	if not _values_equal(actual, expected):
		var detail: String = "expected %s, got %s" % [_show(expected), _show(actual)]
		fail(detail if message == "" else "%s (%s)" % [message, detail])
		return false
	return true


static func _show(value: Variant) -> String:
	if value is String:
		return '"%s"' % str(value)
	return str(value)


static func _values_equal(a: Variant, b: Variant) -> bool:
	var ta: int = typeof(a)
	var tb: int = typeof(b)
	if ta == tb:
		return a == b
	if (ta == TYPE_INT or ta == TYPE_FLOAT) and (tb == TYPE_INT or tb == TYPE_FLOAT):
		return float(a) == float(b)
	if (ta == TYPE_STRING or ta == TYPE_STRING_NAME) and (tb == TYPE_STRING or tb == TYPE_STRING_NAME):
		return String(a) == String(b)
	return false


## Waits [param frames] process frames on the active [SceneTree].
func wait_frames(frames: int = 1) -> void:
	if tree == null:
		return
	var count: int = maxi(1, frames)
	for _i in range(count):
		await tree.process_frame


## Waits [param seconds] real wall-clock seconds (ignoring `Engine.time_scale`).
func wait_seconds(seconds: float) -> void:
	if tree == null or seconds <= 0.0:
		return
	heartbeat()
	await tree.create_timer(seconds, true, false, true).timeout


## Polls [param predicate] every [param poll_frames] frames until it returns `true`
## or [param timeout_sec] elapses. Unlike [method wait_until], this does NOT record
## a failure on timeout, making it suitable for retry loops and soft waits.
func poll_until(predicate: Callable, timeout_sec: float = 5.0, poll_frames: int = 1) -> bool:
	if not predicate.is_valid():
		return false
	if tree == null:
		return bool(predicate.call())
	heartbeat()
	var timeout_ms: int = maxi(0, int(round(timeout_sec * 1000.0)))
	var deadline: int = Time.get_ticks_msec() + timeout_ms
	var last_beat: int = Time.get_ticks_msec()
	var step: int = maxi(1, poll_frames)
	while true:
		if bool(predicate.call()):
			return true
		var now: int = Time.get_ticks_msec()
		if now >= deadline:
			return false
		if now - last_beat >= 1000:
			heartbeat()
			last_beat = now
		for _i in range(step):
			await tree.process_frame
	return false


## Polls [param predicate] every [param poll_frames] frames until it returns `true`
## or [param timeout_sec] elapses. Records a failure and returns `false` on timeout.
func wait_until(predicate: Callable, timeout_sec: float = 5.0, message: String = "", poll_frames: int = 1) -> bool:
	if not predicate.is_valid():
		fail("wait_until: invalid predicate")
		return false
	var ok: bool = await poll_until(predicate, timeout_sec, poll_frames)
	if not ok:
		fail(message if message != "" else "wait_until timed out after %.2fs" % timeout_sec)
	return ok


## Waits until [param predicate] becomes `true`, then captures `<capture_dir>/<name>.png`.
## Still waits for [param predicate] during headless `--smoke` so test timing stays identical.
func capture_when(name: String, predicate: Callable, timeout_sec: float = 5.0, settle_sec: float = 0.12, message: String = "") -> String:
	var wait_msg: String = message if message != "" else "capture_when(%s): condition timed out after %.2fs" % [name, timeout_sec]
	var ready: bool = await wait_until(predicate, timeout_sec, wait_msg)
	if not ready:
		return ""
	return await capture(name, settle_sec)


## Sends a synthetic input action press and release through [Input].
func press_action(action: String, hold_frames: int = 1) -> void:
	var down := InputEventAction.new()
	down.action = action
	down.pressed = true
	Input.parse_input_event(down)
	await wait_frames(maxi(1, hold_frames))
	var up := InputEventAction.new()
	up.action = action
	up.pressed = false
	Input.parse_input_event(up)
	await wait_frames(1)


## Sends a synthetic key press and release through [Input].
func press_key(keycode: Key, hold_frames: int = 1) -> void:
	var down := InputEventKey.new()
	down.keycode = keycode
	down.physical_keycode = keycode
	down.pressed = true
	Input.parse_input_event(down)
	await wait_frames(maxi(1, hold_frames))
	var up := InputEventKey.new()
	up.keycode = keycode
	up.physical_keycode = keycode
	up.pressed = false
	Input.parse_input_event(up)
	await wait_frames(1)


## Sends a synthetic mouse click at viewport coordinates [param position].
func click(position: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT, hold_frames: int = 1) -> void:
	var move := InputEventMouseMotion.new()
	move.position = position
	move.global_position = position
	Input.parse_input_event(move)
	var down := InputEventMouseButton.new()
	down.button_index = button
	down.position = position
	down.global_position = position
	down.pressed = true
	Input.parse_input_event(down)
	await wait_frames(maxi(1, hold_frames))
	var up := InputEventMouseButton.new()
	up.button_index = button
	up.position = position
	up.global_position = position
	up.pressed = false
	Input.parse_input_event(up)
	await wait_frames(1)


## Clicks [param position] up to [param retries] times until [param predicate]
## returns `true` (useful in windowed GPU captures where an OS focus change can
## drop an individual synthetic click). Returns `true` when [param predicate]
## succeeds, `false` otherwise without recording a failure.
func click_until(
	position: Vector2,
	predicate: Callable,
	retries: int = 3,
	wait_sec: float = 1.0,
	button: MouseButton = MOUSE_BUTTON_LEFT,
	hold_frames: int = 1,
) -> bool:
	if not predicate.is_valid():
		return false
	var attempts: int = maxi(1, retries)
	for _i in range(attempts):
		if bool(predicate.call()):
			return true
		await click(position, button, hold_frames)
		if await poll_until(predicate, wait_sec):
			return true
	return bool(predicate.call())


## Captures the live GPU viewport to `<capture_dir>/<name>.png` when launched
## via `scripts/capture.sh` (`--capture-dir=...`) and emits a matching
## `<capture_dir>/<name>.layout.json` node geometry dump. No-op during headless smoke.
func capture(name: String, settle_sec: float = 0.12, layout_root: Node = null) -> String:
	if capture_dir == "" or tree == null:
		return ""
	heartbeat()
	if settle_sec > 0.0:
		await tree.create_timer(settle_sec, true, false, true).timeout
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var viewport: Viewport = tree.root
	if viewport == null:
		fail("capture(%s): missing root viewport" % name)
		return ""
	var tex: ViewportTexture = viewport.get_texture()
	if tex == null:
		fail("capture(%s): missing viewport texture" % name)
		return ""
	var img: Image = tex.get_image()
	if img == null or img.is_empty():
		fail("capture(%s): empty viewport image" % name)
		return ""
	VNStorage.ensure_dir(capture_dir)
	var file_path: String = ProjectSettings.globalize_path(capture_dir).path_join(safe_name(name) + ".png")
	var err: int = img.save_png(file_path)
	if err != OK:
		fail("capture(%s): failed to write %s (error %d)" % [name, file_path, err])
		return ""
	var layout_path: String = capture_layout(name, layout_root)
	var entry: Dictionary = {
		"name": name,
		"file": file_path,
		"width": img.get_width(),
		"height": img.get_height(),
	}
	if layout_path != "":
		entry["layout_file"] = layout_path
	captures.append(entry)
	return file_path


## Writes `<capture_dir>/<name>.layout.json` describing visible UI controls and
## sprites under [param root] (default: `tree.current_scene`). Returns `""` when
## `--capture-dir` is not active.
func capture_layout(name: String, root: Node = null) -> String:
	if capture_dir == "":
		return ""
	var dump: Dictionary = dump_layout(root)
	if dump.is_empty():
		return ""
	VNStorage.ensure_dir(capture_dir)
	var layout_path: String = ProjectSettings.globalize_path(capture_dir).path_join(safe_name(name) + ".layout.json")
	if not VNStorage.write_json(layout_path, dump, true):
		fail("capture_layout(%s): failed to write %s" % [name, layout_path])
		return ""
	return layout_path


## Snapshots visible UI (`Control`) and 2D (`Sprite2D`) geometry under [param root]
## (default: `tree.current_scene`) for mechanical alignment auditing (`vnkit layout audit`).
func dump_layout(root: Node = null) -> Dictionary:
	var active_tree: SceneTree = _active_tree()
	var target: Node = root
	if target == null and active_tree != null:
		target = active_tree.current_scene
	if target == null:
		return {}
	var vp_size: Vector2 = _viewport_size()
	var nodes: Array[Dictionary] = []
	_collect_layout_nodes(target, target, nodes)
	return {
		"viewport": [_round2(vp_size.x), _round2(vp_size.y)],
		"root": str(target.name),
		"nodes": nodes,
	}


## Returns the axis-aligned global bounding [Rect2] for a [Control] or [Sprite2D].
static func node_global_rect(node: Node) -> Rect2:
	if node == null or not is_instance_valid(node):
		return Rect2()
	if node is Control:
		return (node as Control).get_global_rect()
	if node is Sprite2D:
		var spr: Sprite2D = node as Sprite2D
		var local_rect: Rect2 = spr.get_rect()
		var xf: Transform2D = spr.get_global_transform()
		var p0: Vector2 = xf * local_rect.position
		var p1: Vector2 = xf * Vector2(local_rect.end.x, local_rect.position.y)
		var p2: Vector2 = xf * Vector2(local_rect.position.x, local_rect.end.y)
		var p3: Vector2 = xf * local_rect.end
		var min_x: float = minf(minf(p0.x, p1.x), minf(p2.x, p3.x))
		var min_y: float = minf(minf(p0.y, p1.y), minf(p2.y, p3.y))
		var max_x: float = maxf(maxf(p0.x, p1.x), maxf(p2.x, p3.x))
		var max_y: float = maxf(maxf(p0.y, p1.y), maxf(p2.y, p3.y))
		return Rect2(min_x, min_y, max_x - min_x, max_y - min_y)
	return Rect2()


## Asserts that [param node]'s live rendered global rect matches [param expected]
## within [param tolerance_px] on every component (`x, y, w, h`).
func assert_rect(node: Node, expected: Rect2, tolerance_px: float = 1.0, label: String = "") -> bool:
	var tag: String = label if label != "" else (str(node.name) if node != null else "<null>")
	if node == null or not is_instance_valid(node):
		fail("assert_rect(%s): node is null or freed" % tag)
		return false
	if node is CanvasItem and not (node as CanvasItem).is_visible_in_tree():
		fail("assert_rect(%s): node is not visible in tree" % tag)
		return false
	var actual: Rect2 = node_global_rect(node)
	var dx: float = actual.position.x - expected.position.x
	var dy: float = actual.position.y - expected.position.y
	var dw: float = actual.size.x - expected.size.x
	var dh: float = actual.size.y - expected.size.y
	if absf(dx) > tolerance_px or absf(dy) > tolerance_px or absf(dw) > tolerance_px or absf(dh) > tolerance_px:
		fail(
			"assert_rect(%s): actual=(%.1f, %.1f, %.1f, %.1f) expected=(%.1f, %.1f, %.1f, %.1f) delta=(%+.1f, %+.1f, %+.1f, %+.1f) tol=%.1f"
			% [
				tag,
				actual.position.x, actual.position.y, actual.size.x, actual.size.y,
				expected.position.x, expected.position.y, expected.size.x, expected.size.y,
				dx, dy, dw, dh, tolerance_px,
			]
		)
		return false
	return true


## Asserts that all visible visual/UI nodes in [param root_or_nodes] (a single [Node]
## subtree or an [Array] of [Node]s) lie within the active viewport bounds.
func assert_in_viewport(root_or_nodes: Variant, margin_px: float = 0.0, label: String = "", viewport_override: Vector2 = Vector2.ZERO) -> bool:
	var vp: Vector2 = viewport_override if (viewport_override.x > 0.0 and viewport_override.y > 0.0) else _viewport_size()
	var targets: Array[Node] = []
	if root_or_nodes is Array:
		for item in root_or_nodes:
			if item is Node:
				targets.append(item as Node)
	elif root_or_nodes is Node:
		_collect_visible_geometry_nodes(root_or_nodes as Node, targets)
	else:
		fail("assert_in_viewport(%s): expected Node or Array of Nodes" % label)
		return false

	var ok: bool = true
	for n in targets:
		if not is_instance_valid(n):
			continue
		if n is CanvasItem and not (n as CanvasItem).is_visible_in_tree():
			continue
		var r: Rect2 = node_global_rect(n)
		if r.size.x <= 0.0 or r.size.y <= 0.0:
			continue
		if r.position.x < -margin_px or r.position.y < -margin_px or r.end.x > vp.x + margin_px or r.end.y > vp.y + margin_px:
			var prefix: String = ("%s/" % label) if label != "" else ""
			fail(
				"assert_in_viewport(%s%s): rect=(%.1f, %.1f, %.1f, %.1f) exceeds viewport (%.1f x %.1f, margin=%.1f)"
				% [prefix, str(n.name), r.position.x, r.position.y, r.size.x, r.size.y, vp.x, vp.y, margin_px]
			)
			ok = false
	return ok


## Asserts that no pair of visible nodes in [param nodes] overlaps by more than
## [param tolerance_px] in both axes.
func assert_no_overlap(nodes: Array, tolerance_px: float = 1.0, label: String = "") -> bool:
	var rects: Array[Dictionary] = []
	for item in nodes:
		if not (item is Node) or not is_instance_valid(item):
			continue
		var n: Node = item as Node
		if n is CanvasItem and not (n as CanvasItem).is_visible_in_tree():
			continue
		var r: Rect2 = node_global_rect(n)
		if r.size.x <= 0.0 or r.size.y <= 0.0:
			continue
		rects.append({"name": str(n.name), "rect": r})

	var ok: bool = true
	for i in range(rects.size()):
		var a_rect: Rect2 = rects[i]["rect"]
		var a_name: String = rects[i]["name"]
		for j in range(i + 1, rects.size()):
			var b_rect: Rect2 = rects[j]["rect"]
			var b_name: String = rects[j]["name"]
			var inter: Rect2 = a_rect.intersection(b_rect)
			if inter.size.x > tolerance_px and inter.size.y > tolerance_px:
				var prefix: String = ("%s: " % label) if label != "" else ""
				fail(
					"assert_no_overlap(%s%s vs %s): overlap=(%.1f x %.1f at %.1f, %.1f)"
					% [prefix, a_name, b_name, inter.size.x, inter.size.y, inter.position.x, inter.position.y]
				)
				ok = false
	return ok


func _active_tree() -> SceneTree:
	if tree != null:
		return tree
	return Engine.get_main_loop() as SceneTree


func _viewport_size() -> Vector2:
	var active_tree: SceneTree = _active_tree()
	if active_tree != null and active_tree.root != null:
		var r: Rect2 = active_tree.root.get_visible_rect()
		if r.size.x > 0.0 and r.size.y > 0.0:
			return r.size
	return Vector2(
		float(ProjectSettings.get_setting("display/window/size/viewport_width", 1280)),
		float(ProjectSettings.get_setting("display/window/size/viewport_height", 720)),
	)


static func _round2(v: float) -> float:
	return snappedf(v, 0.01)


static func _extract_texture_info(tex: Texture2D) -> Dictionary:
	if tex == null:
		return {}
	if tex is AtlasTexture:
		var atlas: AtlasTexture = tex as AtlasTexture
		var reg: Rect2 = atlas.region
		var info: Dictionary = {
			"texture_size": [_round2(reg.size.x), _round2(reg.size.y)],
			"region_rect": [_round2(reg.position.x), _round2(reg.position.y), _round2(reg.size.x), _round2(reg.size.y)],
		}
		if atlas.atlas != null:
			if atlas.atlas.resource_path != "":
				info["texture_path"] = atlas.atlas.resource_path
			info["atlas_size"] = [atlas.atlas.get_width(), atlas.atlas.get_height()]
		return info
	var out: Dictionary = {
		"texture_size": [tex.get_width(), tex.get_height()],
	}
	if tex.resource_path != "":
		out["texture_path"] = tex.resource_path
	return out


static func _collect_visible_geometry_nodes(node: Node, out: Array[Node]) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is CanvasItem and not (node as CanvasItem).is_visible_in_tree():
		return
	if node is Control or node is Sprite2D:
		out.append(node)
	for child in node.get_children():
		_collect_visible_geometry_nodes(child, out)


static func _collect_layout_nodes(root: Node, node: Node, out: Array[Dictionary]) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is CanvasItem and not (node as CanvasItem).is_visible_in_tree():
		return

	if node is Control:
		var ctrl: Control = node as Control
		var r: Rect2 = ctrl.get_global_rect()
		var item: Dictionary = {
			"name": str(ctrl.name),
			"path": str(ctrl.name) if ctrl == root else str(root.get_path_to(ctrl)),
			"class": ctrl.get_class(),
			"rect": [_round2(r.position.x), _round2(r.position.y), _round2(r.size.x), _round2(r.size.y)],
			"z_index": ctrl.z_index,
			"scale": [_round2(ctrl.scale.x), _round2(ctrl.scale.y)],
			"anchors": [_round2(ctrl.anchor_left), _round2(ctrl.anchor_top), _round2(ctrl.anchor_right), _round2(ctrl.anchor_bottom)],
			"clip_contents": ctrl.clip_contents,
			"interactive": ctrl is BaseButton,
			"mouse_filter": ctrl.mouse_filter,
		}
		if ctrl is BaseButton:
			item["disabled"] = (ctrl as BaseButton).disabled
		if ctrl is TextureButton:
			var tb: TextureButton = ctrl as TextureButton
			item["stretch_mode"] = tb.stretch_mode
			item["ignore_texture_size"] = tb.ignore_texture_size
			item.merge(_extract_texture_info(tb.texture_normal), true)
		elif ctrl is TextureRect:
			var tr: TextureRect = ctrl as TextureRect
			item["stretch_mode"] = tr.stretch_mode
			item["expand_mode"] = tr.expand_mode
			item.merge(_extract_texture_info(tr.texture), true)
		elif ctrl is NinePatchRect:
			var np: NinePatchRect = ctrl as NinePatchRect
			item.merge(_extract_texture_info(np.texture), true)
		elif ctrl is Label:
			var lbl_text: String = (ctrl as Label).text.strip_edges()
			if lbl_text != "":
				item["text"] = lbl_text.left(80)
		elif ctrl is Button:
			var btn_text: String = (ctrl as Button).text.strip_edges()
			if btn_text != "":
				item["text"] = btn_text.left(80)
		elif ctrl is RichTextLabel:
			var rtl_text: String = (ctrl as RichTextLabel).get_parsed_text().strip_edges()
			if rtl_text != "":
				item["text"] = rtl_text.left(80)
		out.append(item)
	elif node is Sprite2D:
		var spr: Sprite2D = node as Sprite2D
		var sr: Rect2 = node_global_rect(spr)
		var sitem: Dictionary = {
			"name": str(spr.name),
			"path": str(spr.name) if spr == root else str(root.get_path_to(spr)),
			"class": spr.get_class(),
			"rect": [_round2(sr.position.x), _round2(sr.position.y), _round2(sr.size.x), _round2(sr.size.y)],
			"z_index": spr.z_index,
			"scale": [_round2(spr.scale.x), _round2(spr.scale.y)],
			"centered": spr.centered,
			"offset": [_round2(spr.offset.x), _round2(spr.offset.y)],
			"interactive": false,
		}
		if spr.region_enabled:
			var rr: Rect2 = spr.region_rect
			sitem["region_rect"] = [_round2(rr.position.x), _round2(rr.position.y), _round2(rr.size.x), _round2(rr.size.y)]
			sitem["texture_size"] = [_round2(rr.size.x), _round2(rr.size.y)]
			if spr.texture != null and spr.texture.resource_path != "":
				sitem["texture_path"] = spr.texture.resource_path
		else:
			sitem.merge(_extract_texture_info(spr.texture), true)
		out.append(sitem)

	for child in node.get_children():
		_collect_layout_nodes(root, child, out)


static func safe_name(value: String) -> String:
	var out: String = ""
	for i in range(value.length()):
		var c: String = value[i]
		if (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9") or c in ["_", "-"]:
			out += c
		else:
			out += "_"
	return out if out != "" else "capture"
