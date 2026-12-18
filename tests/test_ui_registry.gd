extends VNTestCase
## Tests for [VNRegistry], [VNUiIds] and the screen/component contracts.


func test_default_scene_table_is_complete_and_loadable() -> void:
	var defaults: Dictionary = VNUiIds.default_scenes()
	for id in [VNUiIds.SCREEN_TITLE, VNUiIds.SCREEN_ADV, VNUiIds.SCREEN_GALLERY,
			VNUiIds.COMP_STAGE, VNUiIds.COMP_TEXTBOX, VNUiIds.COMP_CHOICE_LIST,
			VNUiIds.COMP_BACKLOG, VNUiIds.COMP_SAVE_LOAD, VNUiIds.COMP_SETTINGS,
			VNUiIds.COMP_PAUSE_MENU, VNUiIds.COMP_CONFIRM]:
		assert_has(defaults, id)
		var path: String = str(defaults.get(id, ""))
		assert_true(path.ends_with(".tscn"), "%s should point to a scene" % id)
		assert_true(ResourceLoader.exists(path), "missing default scene for %s: %s" % [id, path])


func test_registry_resolution_and_overrides() -> void:
	var cfg := VNConfig.new()
	cfg.ui_overrides = {
		"screen:title": "res://addons/vnkit/ui_default/screens/title_screen.tscn",
		"component:textbox": "res://addons/vnkit/ui_default/components/textbox_view.gd",
		"component:backlog": "res://does/not/exist.tscn",
	}
	var registry := VNRegistry.new()
	registry.setup(cfg, VNUiIds.default_scenes())
	assert_true(registry.is_overridden("screen:title"))
	assert_eq(registry.resolve("screen:title"), "res://addons/vnkit/ui_default/screens/title_screen.tscn")
	assert_true(registry.is_overridden("component:textbox"))
	assert_eq(registry.resolve("component:textbox"), "res://addons/vnkit/ui_default/components/textbox_view.gd")
	# Missing override paths fall back to the default and are reported.
	assert_false(registry.is_overridden("component:backlog"))
	assert_eq(registry.resolve("component:backlog"), VNUiIds.UI_ROOT + "components/backlog_view.tscn")
	assert_eq(registry.missing_overrides(), PackedStringArray(["component:backlog"]))
	# Unregistered ids resolve to an empty string.
	assert_false(registry.has("screen:unknown"))
	assert_eq(registry.resolve("screen:unknown"), "")
	# registered_ids lists defaults + overrides without duplicates.
	var ids: PackedStringArray = registry.registered_ids()
	assert_has(ids, "screen:title")
	assert_has(ids, "component:textbox")
	assert_eq(ids.count("screen:title"), 1)


func test_registry_instantiates_scenes_and_scripts() -> void:
	var cfg := VNConfig.new()
	cfg.ui_overrides = {"screen:title": "res://addons/vnkit/ui_default/screens/title_screen.tscn", "component:textbox": "res://addons/vnkit/ui_default/components/textbox_view.gd"}
	var registry := VNRegistry.new()
	registry.setup(cfg, VNUiIds.default_scenes())

	var title: Node = registry.instantiate("screen:title")
	assert_not_null(title)
	assert_true(title is VNTitleScreen, "override scene must satisfy the title contract")
	if title != null:
		title.free()

	var textbox: Node = registry.instantiate("component:textbox")
	assert_not_null(textbox)
	assert_true(textbox is VNTextboxView, "script override must extend the default component")
	if textbox != null:
		textbox.free()

	for id in ["screen:adv", "screen:gallery", "component:stage", "component:choice_list",
			"component:save_load", "component:settings", "component:pause_menu", "component:confirm"]:
		var node: Node = registry.instantiate(id)
		assert_not_null(node, "could not instantiate %s" % id)
		if node != null:
			node.free()
	assert_null(registry.instantiate("component:unknown"))


func test_screen_base_bind_calls_hook() -> void:
	# A minimal screen overriding _on_bound receives ctx/flow/registry.
	var env: VNTestEnv = VNTestEnv.create({"name": "contract"})
	var registry := VNRegistry.new()
	registry.setup(env.config, VNUiIds.default_scenes())
	var screen: VNTitleScreen = registry.instantiate("screen:title") as VNTitleScreen
	assert_not_null(screen)
	screen.bind(env.ctx, env.ctx.flow, registry)
	assert_true(screen.ctx == env.ctx)
	assert_true(screen.flow == env.ctx.flow)
	assert_true(screen.registry == registry)
	assert_false(screen.can_continue())
	screen.free()
	env.cleanup()


func test_title_contract_helpers_emit_signals_and_drive_flow() -> void:
	var env: VNTestEnv = VNTestEnv.create({"name": "title_contract"})
	env.install_default_text()
	env.write_script("main", [
		{"op": "label", "name": "start"},
		{"op": "chapter", "text": "t_chapter"},
		{"op": "say", "text": "t_hello"},
		{"op": "end"},
	])
	var registry := VNRegistry.new()
	registry.setup(env.config, VNUiIds.default_scenes())
	var screen: VNTitleScreen = registry.instantiate("screen:title") as VNTitleScreen
	screen.bind(env.ctx, env.ctx.flow, registry)
	var fired: Array = []
	screen.new_game_requested.connect(func(): fired.append("new"))
	screen.gallery_requested.connect(func(): fired.append("gallery"))
	screen.continue_requested.connect(func(): fired.append("continue"))
	screen.quit_requested.connect(func(): fired.append("quit"))
	assert_eq(screen.latest_slot(), -1)
	screen.do_new_game()
	assert_eq(fired, ["new"])
	assert_eq(env.ctx.flow.screen, VNFlow.SCREEN_ADV)
	assert_true(env.ctx.runtime.is_waiting_input())
	assert_true(screen.can_continue(), "autosave/chapter or manual save enables Continue")
	assert_true(screen.latest_slot() >= 0)
	screen.do_gallery()
	assert_eq(fired, ["new", "gallery"])
	assert_eq(env.ctx.flow.screen, VNFlow.SCREEN_GALLERY)
	screen.do_continue()
	assert_eq(fired, ["new", "gallery", "continue"])
	assert_eq(env.ctx.flow.screen, VNFlow.SCREEN_ADV)
	screen.do_quit()
	assert_eq(fired, ["new", "gallery", "continue", "quit"])
	screen.free()
	env.cleanup()
