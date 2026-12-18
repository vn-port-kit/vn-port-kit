extends Node
## Autoload `VN`: boots the configured title, owns its [VNContext] and ticks it.
##
## The addon never hardcodes a title. `project.godot` points the autoload at a
## [VNConfig] through the `vnkit/config_path` project setting (default
## `res://game/title.tres`; the bundled demo points it at
## `res://demo/title.tres`). Unit tests bypass this node and build their own
## [VNContext] instances with [method VNContext.create].

## Active context, or `null` when boot failed.
var ctx: VNContext = null
## Loaded title configuration.
var config: VNConfig = null
## Whether boot succeeded.
var booted: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	boot()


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
	ctx = VNContext.create(config, {"user_dir": "user://", "audio_parent": self})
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
		ctx.runtime.tick(delta)


func _exit_tree() -> void:
	if ctx != null:
		ctx.dispose()
		ctx = null


func _on_quit_requested() -> void:
	_quit_gracefully.call_deferred()


## Stops audio and lets the audio server release playbacks before quitting.
func _quit_gracefully() -> void:
	if ctx != null and ctx.audio != null:
		ctx.audio.stop_all()
	await get_tree().process_frame
	await get_tree().create_timer(0.1).timeout
	get_tree().quit()
