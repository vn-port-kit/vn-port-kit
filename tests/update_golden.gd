extends SceneTree
## Regenerates `tests/golden/demo_trace.json` from the demo's golden playthrough.
##
## Usage:
##   godot --headless --path . --script res://tests/update_golden.gd
##
## Run this only when the demo scenario or IR intentionally changed, and review the
## resulting diff before committing it.


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	VNLog.quiet_warnings = true
	VNLog.quiet_errors = true
	var dir: String = "user://_vnkit_tests/golden_update"
	VNStorage.remove_dir(dir)
	var ctx: VNContext = VNTestEnv.make_demo_context(dir.path_join("user"))
	var result: Dictionary = VNTestEnv.play_demo(ctx, 0)
	ctx.dispose()
	VNStorage.remove_dir(dir)
	var golden_dir: String = "res://tests/golden"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(golden_dir))
	var file := FileAccess.open(golden_dir.path_join("demo_trace.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(result["trace"], "  ") + "\n")
	file.close()
	print("wrote tests/golden/demo_trace.json (%d events, %d lines, finished=%s)" % [
		(result["trace"] as Array).size(), (result["lines"] as Array).size(), str(result["finished"])])
	quit(0 if bool(result["finished"]) else 1)
