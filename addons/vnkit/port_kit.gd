extends Node
## Autoload `PortKit`: non-intrusive runtime & verification harness.
##
## During normal gameplay this node does nothing except expose [member user_dir]
## (`"user://"`). When launched with `--smoke` or `--capture-dir=<dir>`, it:
## 1. Isolates storage in a temporary `user://_port_smoke/...` directory and
##    cleans it up on exit.
## 2. Rejects `--capture-dir` combined with `--headless` (Dummy renderer).
## 3. Runs a watchdog timer so broken scenes or hung coroutines never stall CI.
## 4. Calls `port_smoke(runner)` on the main scene and exits with status 0 or 1.

var user_dir: String = "user://"
var is_smoke: bool = false
var capture_dir: String = ""
var case_filter: String = ""

var _watchdog: Timer = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var user_args: PackedStringArray = OS.get_cmdline_user_args()
	is_smoke = "--smoke" in user_args
	for arg in user_args:
		if arg.begins_with("--capture-dir="):
			capture_dir = arg.trim_prefix("--capture-dir=").strip_edges()
		elif arg.begins_with("--case="):
			case_filter = arg.trim_prefix("--case=").strip_edges()
	if capture_dir != "":
		is_smoke = true
	if not is_smoke:
		return

	user_dir = "user://_port_smoke/%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	if capture_dir != "" and DisplayServer.get_name() == "headless":
		printerr("PortKit capture: FAILED (--capture-dir requires a GPU window, not --headless; use scripts/capture.sh)")
		get_tree().quit(1)
		return

	if capture_dir != "" and not capture_dir.is_absolute_path() and not capture_dir.begins_with("user://") and not capture_dir.begins_with("res://"):
		var cwd := DirAccess.open(".")
		if cwd != null:
			capture_dir = cwd.get_current_dir().path_join(capture_dir)

	VNLog.reset_errors()
	VNStorage.ensure_dir(user_dir)

	var timeout_sec: float = float(OS.get_environment("PORT_SMOKE_TIMEOUT")) if OS.has_environment("PORT_SMOKE_TIMEOUT") else 180.0
	if timeout_sec <= 0.0:
		timeout_sec = 180.0
	_watchdog = Timer.new()
	_watchdog.ignore_time_scale = true
	_watchdog.one_shot = true
	add_child(_watchdog)
	_watchdog.timeout.connect(_on_timeout)
	_watchdog.start(timeout_sec)

	_run_smoke.call_deferred()


func _exit_tree() -> void:
	VNFonts.clear_cache()
	if is_smoke and user_dir.begins_with("user://_port_smoke/"):
		VNStorage.remove_dir(user_dir)


func _reset_watchdog(timeout_sec: float = 180.0) -> void:
	if _watchdog != null and is_instance_valid(_watchdog):
		_watchdog.start(maxf(1.0, timeout_sec))


func _on_timeout() -> void:
	printerr("PortKit smoke: FAILED (watchdog timeout)")
	get_tree().quit(1)


func _run_smoke() -> void:
	# Allow the main scene to enter the tree and complete `_ready()`.
	await get_tree().process_frame
	var scene: Node = get_tree().current_scene
	if scene == null:
		_finish(false, "no current_scene loaded")
		return
	if not scene.has_method("port_smoke"):
		_finish(false, "main scene '%s' must implement port_smoke(runner)" % scene.name)
		return

	var runner := PortSmokeRunner.new()
	runner.setup(get_tree(), user_dir, capture_dir, case_filter, Callable(self, "_reset_watchdog"))

	await scene.call("port_smoke", runner)
	await get_tree().process_frame

	if capture_dir != "":
		var manifest_path: String = capture_dir.path_join("captures.json")
		if VNStorage.write_json(manifest_path, {"captures": runner.captures}, true):
			print("PortKit captures: %s (%d pngs)" % [manifest_path, runner.captures.size()])
		else:
			runner.fail("failed to write capture manifest: %s" % manifest_path)

	if not runner.failures.is_empty():
		_finish(false, "; ".join(runner.failures))
		return
	if VNLog.error_count > 0:
		_finish(false, "%d VNLog error(s) recorded" % VNLog.error_count)
		return
	if runner.passed_cases.is_empty():
		_finish(false, "port_smoke(runner) recorded 0 passed cases (call runner.pass_case(name))")
		return
	await get_tree().create_timer(0.1, true, false, true).timeout
	_finish(true, "%d cases" % runner.passed_cases.size())


func _finish(ok: bool, detail: String) -> void:
	print("PortKit smoke: %s (%s)" % ["OK" if ok else "FAILED", detail])
	get_tree().quit(0 if ok else 1)
