class_name VNAppRoot
extends Control
## Root scene controller of a VN Port Kit project.
##
## The main scene (`res://game/main.tscn`) uses this script. On `_ready()` it takes
## the context booted by the `VN` autoload, builds the [VNRegistry], listens for
## [member VNFlow.screen] changes and swaps the active base screen. It also acts
## as the UI host for Mode B plugin overlays and installs the F1 debug overlay in
## debug builds.

## Active context (owned by the `VN` autoload).
var ctx: VNContext = null
## UI registry with bundled defaults + per-title overrides.
var registry: VNRegistry = null

var _current: VNScreenBase = null
var _debug_overlay: VNDebugOverlay = null
var _built: bool = false
var _boot_error: Label = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vn: Node = get_node_or_null("/root/VN")
	if vn == null or not bool(vn.get("booted")):
		_show_boot_error("VN autoload failed to boot.\nCheck the vnkit/config_path project setting and the VNConfig resource (game/title.tres).")
		return
	ctx = vn.get("ctx") as VNContext
	var config: VNConfig = vn.get("config")
	var world: Node = null
	if config.uses_ir():
		_boot()
	else:
		world = _start_world(config, vn.get("user_dir"))
		if world == null:
			_show_boot_error("Invalid entry_scene or missing port_setup(ctx, user_dir)")
			return
	if vn.get("smoke"):
		var checks := preload("res://addons/vnkit/devtools/port_smoke.gd").new()
		add_child(checks)
		checks.run.call_deferred(config, ctx, world)


func _start_world(config: VNConfig, user_dir: String) -> Node:
	if not ResourceLoader.exists(config.entry_scene, "PackedScene"):
		return null
	var scene := load(config.entry_scene) as PackedScene
	if scene == null or not scene.can_instantiate():
		return null
	var world := scene.instantiate()
	if not world.has_method("port_setup"):
		world.free()
		return null
	if ctx != null:
		ctx.ui_host = self
	world.call("port_setup", ctx, user_dir)
	add_child(world)
	return world


func _boot() -> void:
	registry = VNRegistry.new()
	registry.setup(ctx.config, VNUiIds.default_scenes())
	if ctx.strict_checks and not registry.missing_overrides().is_empty():
		VNLog.error("Missing overrides: " + str(registry.missing_overrides()))
	theme = VNTheme.build(ctx.loc.get_locale())
	ctx.ui_host = self
	ctx.bus.screen_changed.connect(_on_screen_changed)
	ctx.bus.locale_changed.connect(_on_locale_changed)

	# Restore the saved fullscreen preference on desktop.
	if bool(ctx.settings.get_value("fullscreen", false)) and DisplayServer.get_name() != "headless":
		VNSettingsView.apply_fullscreen(true)

	# F1 developer overlay in debug builds (can be disabled via config).
	if ctx.config.enable_devtools and OS.is_debug_build():
		_debug_overlay = VNDebugOverlay.new()
		add_child(_debug_overlay)
		_debug_overlay.setup(ctx)

	_built = true
	if ctx.flow.screen == &"":
		ctx.flow.start()
	else:
		_show_screen(ctx.flow.screen)


func _on_screen_changed(screen: StringName) -> void:
	if _built:
		_show_screen(screen)


func _on_locale_changed(locale: String) -> void:
	theme = VNTheme.build(locale)


func _show_screen(screen: StringName) -> void:
	if _current != null and is_instance_valid(_current):
		_current.queue_free()
		_current = null
	if _boot_error != null:
		_boot_error.queue_free()
		_boot_error = null
	var id: String = "screen:" + str(screen)
	var node: Node = registry.instantiate(id)
	if node == null or not (node is VNScreenBase):
		_show_boot_error("Screen '%s' could not be created.\nCheck VNConfig.ui_overrides." % id)
		return
	var scr: VNScreenBase = node as VNScreenBase
	_current = scr
	scr.theme = theme
	scr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(scr)
	# Keep the screen below the debug overlay (and any plugin overlays).
	move_child(scr, 0)
	scr.bind(ctx, ctx.flow, registry)
	scr.modulate.a = 0.0
	if is_inside_tree():
		scr.create_tween().tween_property(scr, "modulate:a", 1.0, 0.22)
	else:
		scr.modulate.a = 1.0


func _show_boot_error(message: String) -> void:
	if "--smoke" in OS.get_cmdline_user_args():
		get_tree().quit(1)
	VNLog.error("VNAppRoot: " + message.replace("\n", " "))
	if _boot_error != null:
		_boot_error.queue_free()
	var label := Label.new()
	label.text = message
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 24)
	label.add_theme_color_override("font_color", VNTheme.DANGER)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(label)
	move_child(label, 0)
	_boot_error = label
