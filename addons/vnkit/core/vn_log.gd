class_name VNLog
extends RefCounted
## Tiny logging facade so the kit's output stays readable (no engine backtraces)
## and can be quieted by the headless test runner.

## When true, [method warn] and [method info] are silenced.
static var quiet_warnings: bool = false
## When true, [method error] is silenced.
static var quiet_errors: bool = false
static var error_count: int = 0


## Logs a non-fatal problem.
static func warn(message: String) -> void:
	if quiet_warnings:
		return
	printerr("[VNKit][WARN] " + message)


## Logs an error that usually explains a failed operation.
static func error(message: String) -> void:
	error_count += 1
	if quiet_errors:
		return
	printerr("[VNKit][ERROR] " + message)


## Logs an informational message.
static func info(message: String) -> void:
	if quiet_warnings:
		return
	print("[VNKit] " + message)
