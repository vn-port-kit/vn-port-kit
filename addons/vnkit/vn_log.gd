class_name VNLog
extends RefCounted
## Lightweight logging facade that counts errors for automated smoke/test runs.

static var quiet_warnings: bool = false
static var quiet_errors: bool = false
static var error_count: int = 0


static func reset_errors() -> void:
	error_count = 0


static func info(message: String) -> void:
	if quiet_warnings:
		return
	print("[VNKit] " + message)


static func warn(message: String) -> void:
	if quiet_warnings:
		return
	printerr("[VNKit][WARN] " + message)


static func error(message: String) -> void:
	error_count += 1
	if quiet_errors:
		return
	printerr("[VNKit][ERROR] " + message)
