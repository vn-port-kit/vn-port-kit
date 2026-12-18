class_name PortSmokeRunner
extends RefCounted
## Helper passed to `port_smoke(runner)` during `--smoke` and `--capture-dir` runs.
##
## Works with any Godot scene structure (ADV, NVL, dating sim, 2D, 3D) without
## enforcing a particular runtime or UI framework.

var tree: SceneTree
var user_dir: String = "user://"
var capture_dir: String = ""
var case_filter: String = ""

var passed_cases: Array[String] = []
var failures: Array[String] = []
var captures: Array[Dictionary] = []

var _heartbeat_cb: Callable = Callable()


func setup(p_tree: SceneTree, p_user_dir: String, p_capture_dir: String, p_case_filter: String, p_heartbeat_cb: Callable) -> void:
	tree = p_tree
	user_dir = p_user_dir
	capture_dir = p_capture_dir
	case_filter = p_case_filter
	_heartbeat_cb = p_heartbeat_cb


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
