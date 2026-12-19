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
## via `scripts/capture.sh` (`--capture-dir=...`). No-op during headless smoke.
func capture(name: String, settle_sec: float = 0.12) -> String:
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
	captures.append({
		"name": name,
		"file": file_path,
		"width": img.get_width(),
		"height": img.get_height(),
	})
	return file_path


static func safe_name(value: String) -> String:
	var out: String = ""
	for i in range(value.length()):
		var c: String = value[i]
		if (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9") or c in ["_", "-"]:
			out += c
		else:
			out += "_"
	return out if out != "" else "capture"
