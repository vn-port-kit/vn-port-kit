extends SceneTree
## Headless test runner for the VN Port Kit.
##
## Usage:
##   godot --headless --path . --script res://tests/run_tests.gd
##   godot --headless --path . --script res://tests/run_tests.gd -- --filter=runtime
##
## Discovers `tests/test_*.gd`, runs every `test_*` method on each [VNTestCase]
## and exits with code 0 when everything passed, 1 otherwise.

const TEST_DIR := "res://tests"


func _init() -> void:
	# Defer so the SceneTree (and autoloads) are fully ready before tests run.
	_run.call_deferred()


func _run() -> void:
	var filter: String = ""
	var verbose: bool = false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--filter="):
			filter = arg.substr("--filter=".length())
		elif arg == "--verbose":
			verbose = true
	VNLog.quiet_warnings = not verbose

	var files: Array[String] = []
	var dir := DirAccess.open(TEST_DIR)
	if dir != null:
		for f in dir.get_files():
			if f.begins_with("test_") and f.ends_with(".gd"):
				files.append(f)
	files.sort()

	var total: int = 0
	var passed: int = 0
	var failed: int = 0
	var failures: Array[String] = []
	var started: int = Time.get_ticks_msec()

	for file_name in files:
		var script: Script = load(TEST_DIR.path_join(file_name)) as Script
		if script == null:
			failed += 1
			total += 1
			failures.append("%s: failed to load test script" % file_name)
			print("not ok %d - %s (load error)" % [total, file_name])
			continue
		var methods: Array[String] = []
		for m in script.get_script_method_list():
			var method_name: String = str(m.get("name", ""))
			if method_name.begins_with("test_") and not method_name in methods:
				methods.append(method_name)
		methods.sort()
		for method_name in methods:
			var full_name: String = "%s::%s" % [file_name.get_basename(), method_name]
			if filter != "" and not filter in full_name:
				continue
			total += 1
			var instance: VNTestCase = script.new() as VNTestCase
			instance.test_name = full_name
			instance.reset_failures()
			if instance.has_method("before_each"):
				await instance.call("before_each")
			await instance.call(method_name)
			if instance.has_method("after_each"):
				await instance.call("after_each")
			if instance.failures.is_empty():
				passed += 1
				print("ok %d - %s" % [total, full_name])
			else:
				failed += 1
				print("not ok %d - %s" % [total, full_name])
				for msg in instance.failures:
					print("    " + msg)
					failures.append("%s: %s" % [full_name, msg])

	var elapsed: float = float(Time.get_ticks_msec() - started) / 1000.0
	print("")
	print("%d tests, %d passed, %d failed (%.2fs)" % [total, passed, failed, elapsed])
	if failed > 0:
		print("FAILURES:")
		for msg in failures:
			print("  - " + msg)
	VNFonts.clear_cache()
	quit(0 if failed == 0 else 1)
