extends SceneTree
## Visual tour: drives the real demo UI and saves screenshots to docs/images/.
##
## Usage (needs a display, not --headless):
##   godot --path . --script res://tests/visual_tour.gd
##
## The tour wipes the demo's user profile/saves first so results are repeatable,
## then plays through title -> dialogue -> ruby -> choice -> mini game -> CG ->
## pause -> backlog -> save -> settings -> language switch -> ending -> gallery.

const OUT_DIR := "res://docs/images"


func _init() -> void:
	_run.call_deferred()


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _frames(count: int) -> void:
	for i in range(count):
		await process_frame


func _shot(file_name: String) -> void:
	await _frames(2)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(OUT_DIR.path_join(file_name + ".png"))
	img.save_png(path)
	print("shot ", file_name, " ", img.get_size())


func _click(app: VNAppRoot) -> void:
	var screen: Variant = app.get("_current")
	if screen != null and screen.has_method("_do_advance"):
		screen.call("_do_advance")


func _advance_until(app: VNAppRoot, ctx: VNContext, text_id: String, max_clicks: int = 60) -> bool:
	for i in range(max_clicks):
		if ctx.runtime.is_waiting_input() and str(ctx.runtime.waiting_instruction().get("text", "")) == text_id:
			return true
		if ctx.runtime.state_id != VNRuntime.State.WAIT_INPUT:
			print("advance_until(", text_id, "): runtime state ", ctx.runtime.state_id)
			return false
		if i == 3:
			var s: Variant = app.get("_current")
			var tb: Variant = s.get("_textbox") if s != null else null
			print("advance_until(", text_id, ") stalled: typing=", tb.get("_typing") if tb != null else "?",
				" wait_click=", tb.get("_wait_click") if tb != null else "?",
				" done=", tb.get("_done") if tb != null else "?",
				" total=", tb.get("_total") if tb != null else "?",
				" revealed=", tb.get("_revealed") if tb != null else "?",
				" pause_timer=", tb.get("_pause_timer") if tb != null else "?",
				" overlays=", (s.get("_overlays") as Array).size() if s != null else -1,
				" cur_id=", s.get_instance_id() if s != null else 0,
				" pc=", ctx.state.pc, " wait=", ctx.state.wait)
		_click(app)
		await _wait(0.12)
	print("advance_until(", text_id, "): gave up; waiting on '", str(ctx.runtime.waiting_instruction().get("text", "")), "' state=", ctx.runtime.state_id)
	return false


func _find_child_of_type(parent: Node, type_name: String) -> Node:
	for child in parent.get_children():
		if child.is_class(type_name) or (child.get_script() != null and str(child.get_script().get_global_name()) == type_name):
			return child
	return null


func _find_by_meta(parent: Node, key: String, value: Variant) -> Node:
	for child in parent.get_children():
		if child.has_meta(key) and child.get_meta(key) == value:
			return child
	return null


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	# Keep the window frontmost: macOS throttles drawing for occluded windows, which
	# would make viewport captures repeat the last rendered frame.
	root.always_on_top = true
	root.move_to_foreground()
	var vn: Node = root.get_node_or_null("VN")
	if vn == null:
		push_error("visual_tour: VN autoload not found")
		quit(1)
		return
	var ctx: VNContext = vn.get("ctx") as VNContext
	if ctx == null:
		push_error("visual_tour: VN context not booted")
		quit(1)
		return

	# Start from a clean profile and empty slots.
	for slot in ctx.save.slot_ids():
		ctx.save.delete_slot(slot)
	ctx.profile.reset_all()
	ctx.settings.set_value("locale", "ja")
	ctx.settings.set_value("text_speed", 45.0)
	ctx.settings.set_value("fullscreen", false)

	var main_scene: PackedScene = load("res://demo/main.tscn") as PackedScene
	var app: VNAppRoot = main_scene.instantiate() as VNAppRoot
	root.add_child(app)
	await _wait(1.1)
	await _shot("title")

	# --- New game: first lines -----------------------------------------------------
	ctx.flow.new_game()
	await _wait(0.8)
	var screen: Variant = app.get("_current")
	# First narration line fully typed.
	await _wait(1.8)
	await _shot("adv_narration")
	# Mio's first line (nameplate + voice).
	_click(app)
	await _wait(0.1)
	await _advance_until(app, ctx, "t_0002")
	await _wait(1.7)
	await _shot("adv_dialogue")
	# Ruby narration line.
	await _advance_until(app, ctx, "t_0004")
	await _wait(1.6)
	await _shot("adv_ruby")

	# --- Choices -------------------------------------------------------------------
	for i in range(12):
		if ctx.runtime.is_waiting_choice():
			break
		_click(app)
		await _wait(0.12)
	await _wait(0.5)
	await _shot("choice")

	# Pick the first option (help Mio): the branch line and chapter card play, then
	# the star_brew plugin UI takes over.
	var choice_list: VNChoiceListView = _find_child_of_type(screen, "VNChoiceListView") as VNChoiceListView
	if choice_list != null:
		choice_list.select(0)
	await _wait(0.4)
	for i in range(14):
		if ctx.runtime.state_id == VNRuntime.State.WAIT_PLUGIN:
			break
		if ctx.runtime.state_id == VNRuntime.State.WAIT_INPUT:
			_click(app)
		await _wait(0.16)
	await _wait(0.8)
	await _shot("minigame")
	var brew_ui: Control = _find_by_meta(app, "vnkit_plugin_ui", "star_brew") as Control
	if brew_ui != null:
		brew_ui.call("_on_option_pressed", 0)
	await _wait(0.7)

	# --- CG ending -----------------------------------------------------------------
	await _advance_until(app, ctx, "t_0016")
	await _wait(1.8)
	await _shot("cg")

	# --- Pause / backlog / save ------------------------------------------------------
	screen.call("_open_pause")
	await _wait(0.45)
	await _shot("pause")
	var pause_menu: VNPauseMenu = screen.get("_pause_menu") as VNPauseMenu
	if pause_menu != null:
		pause_menu.backlog_requested.emit()
	await _wait(0.45)
	await _shot("backlog")
	screen.call("_pop_overlay")
	await _wait(0.15)
	screen.call("_pop_overlay")
	await _wait(0.25)

	# Let the ADV screen capture a clean thumbnail, then save into slot 1.
	await _wait(0.7)
	screen.call("_open_save_load", "save")
	await _wait(0.45)
	var save_view: VNSaveLoadView = _find_child_of_type(screen, "VNSaveLoadView") as VNSaveLoadView
	if save_view != null:
		save_view.call("_on_slot_pressed", 1)
	await _wait(0.45)
	await _shot("save_load")
	if save_view != null:
		save_view.close()
	await _wait(0.3)

	# --- Settings + live language switch ----------------------------------------------
	screen.call("_open_simple_overlay", VNUiIds.COMP_SETTINGS)
	await _wait(0.45)
	await _shot("settings")
	var settings_view: VNSettingsView = _find_child_of_type(screen, "VNSettingsView") as VNSettingsView
	if settings_view != null:
		settings_view.call("_on_language_selected", 1)  # ko
		await _wait(0.5)
		await _shot("settings_ko")
		settings_view.close()
	await _wait(0.4)
	await _wait(0.9)
	await _shot("adv_ko")
	ctx.settings.set_value("locale", "ja")
	await _wait(0.3)

	# --- Play to the ending -----------------------------------------------------------
	for i in range(80):
		if ctx.runtime.state_id == VNRuntime.State.FINISHED or ctx.runtime.state_id == VNRuntime.State.IDLE:
			break
		if ctx.runtime.state_id == VNRuntime.State.WAIT_INPUT:
			_click(app)
		await _wait(0.09)
	await _wait(0.9)
	await _shot("title_continue")

	# --- Gallery ------------------------------------------------------------------------
	ctx.flow.open_gallery()
	await _wait(0.8)
	await _shot("gallery")
	var gallery: Variant = app.get("_current")
	if gallery != null and gallery.has_method("_on_tab"):
		gallery.call("_on_tab", "bgm")
		await _wait(0.45)
		await _shot("gallery_music")
		gallery.call("go_back")
	await _wait(0.4)
	print("visual tour complete")
	quit(0)
