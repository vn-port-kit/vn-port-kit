extends Node
## Autoload `VN`: boots the configured title, owns its [VNContext] and ticks it.
##
## The addon never hardcodes a title. `project.godot` points the autoload at a
## [VNConfig] through the `vnkit/config_path` project setting (default
## `res://game/title.tres`). Unit tests bypass this node and build their own
## [VNContext] instances with [method VNContext.create].

## Only this directory may be used for title-owned persistent data.
var user_dir: String = "user://"
var smoke: bool = false
var capture_dir: String = ""
var case_timeout: Timer
## Active context. Mode D deliberately has none.
var ctx: VNContext = null
## Loaded title configuration.
var config: VNConfig = null
## Whether boot succeeded.
var booted: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var user_args: PackedStringArray = OS.get_cmdline_user_args()
	smoke = "--smoke" in user_args
	for arg in user_args:
		if arg.begins_with("--capture-dir="):
			capture_dir = arg.trim_prefix("--capture-dir=").strip_edges()
	if capture_dir != "":
		smoke = true
	if smoke:
		if capture_dir != "" and DisplayServer.get_name() == "headless":
			printerr("VNKit capture: FAILED (--capture-dir requires a GPU window, not --headless; use scripts/capture.sh)")
			get_tree().quit(1)
			return
		user_dir = "user://_vnkit_smoke/%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
		VNStorage.ensure_dir(user_dir)
		# A broken scene, script error or hung coroutine must not leave CI waiting.
		case_timeout = Timer.new()
		case_timeout.ignore_time_scale = true
		case_timeout.one_shot = true
		add_child(case_timeout)
		case_timeout.timeout.connect(_timeout)
		case_timeout.start(180.0)
	if not boot() and smoke:
		get_tree().quit(1)


func _timeout() -> void:
	printerr("VNKit smoke test: FAILED (timeout)")
	get_tree().quit(1)


## Loads the title configuration and builds the context. Safe to call again.
func boot() -> bool:
	booted = false
	# Release a previous context when boot() is called again.
	if ctx != null:
		ctx.dispose()
		ctx = null
	var config_path: String = str(ProjectSettings.get_setting("vnkit/config_path", "res://game/title.tres"))
	if not ResourceLoader.exists(config_path):
		VNLog.error("VN: VNConfig not found at %s" % config_path)
		return false
	config = load(config_path) as VNConfig
	if config == null:
		VNLog.error("VN: %s is not a VNConfig resource" % config_path)
		return false
	if config.port_mode not in ["A", "B", "C", "D"]:
		VNLog.error("Unknown port mode: " + config.port_mode)
		return false
	if config.port_mode != "D":
		ctx = VNContext.create(config, {"user_dir": user_dir, "audio_parent": self, "strict_checks": smoke})
		if config.uses_ir():
			_register_plugins()
		ctx.bus.quit_requested.connect(_on_quit_requested)
	booted = true
	return true


func _register_plugins() -> void:
	if config.plugins_script == "" or not ResourceLoader.exists(config.plugins_script):
		return
	var script: Script = load(config.plugins_script) as Script
	if script == null:
		VNLog.warn("VN: cannot load plugins script %s" % config.plugins_script)
		return
	var helper: Object = script.new()
	if helper.has_method("register"):
		helper.call("register", ctx)
	else:
		VNLog.warn("VN: plugins script %s has no register(ctx) method" % config.plugins_script)


func _process(delta: float) -> void:
	if ctx != null:
		ctx.profile.tick(delta)
		if ctx.runtime != null:
			ctx.runtime.tick(delta)


func _exit_tree() -> void:
	if ctx != null:
		ctx.dispose()
		ctx = null
	if smoke and user_dir.begins_with("user://_vnkit_smoke/"):
		VNStorage.remove_dir(user_dir)


func _on_quit_requested() -> void:
	_quit_gracefully.call_deferred()


## Stops audio and lets the audio server release playbacks before quitting.
func _quit_gracefully() -> void:
	if ctx != null and ctx.audio != null:
		ctx.audio.stop_all()
	await get_tree().process_frame
	await get_tree().create_timer(0.1).timeout
	get_tree().quit()
