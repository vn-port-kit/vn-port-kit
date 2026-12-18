class_name VNAdvScreenDefault
extends VNAdvScreen
## Bundled in-game screen: composes the registry components (stage, textbox,
## choice list, overlays) and implements input handling, auto mode, skip mode
## (including read-only skipping), quick bar, chapter title card and save
## thumbnails.
##
## Every component is resolved through [VNRegistry], so a title can override the
## whole screen (`screen:adv`) or only pieces such as `component:textbox` or
## `component:stage` without touching this script.

const THUMB_SIZE := Vector2i(320, 180)

var _stage: Node = null
var _textbox: Node = null
var _choice_list: Node = null
var _quick_bar: HBoxContainer = null
var _quick_buttons: Dictionary = {}      # key -> Button
var _chapter_label: Label = null
var _toast_label: Label = null
var _chapter_timer: float = 0.0
var _toast_timer: float = 0.0

var _overlays: Array[Control] = []        # stack of overlay components
var _overlay_kinds: Array[String] = []    # logical id per overlay (for reuse)
var _pause_menu: Control = null
var _confirm: Control = null

var _auto_enabled: bool = false
var _skip_enabled: bool = false
var _auto_timer: float = 0.0
var _skip_timer: float = 0.0

var _thumb_image: Image = null
var _built: bool = false


func _on_bound() -> void:
	theme = VNTheme.build(ctx.loc.get_locale())
	_build_ui()
	ctx.bus.chapter_changed.connect(_on_chapter_changed)
	ctx.bus.notify.connect(_show_toast)
	ctx.bus.saved.connect(_on_saved)
	ctx.bus.locale_changed.connect(_on_locale_changed)
	ctx.flow.thumbnail_provider = Callable(self, "_get_thumbnail")
	_refresh_quickbar()


func _exit_tree() -> void:
	# Release the flow's reference to this screen so it can be freed cleanly.
	if ctx != null and is_instance_valid(ctx) and ctx.flow != null and ctx.flow.thumbnail_provider == Callable(self, "_get_thumbnail"):
		ctx.flow.thumbnail_provider = Callable()


func _process(delta: float) -> void:
	_update_fade_labels(delta)
	if not _built or ctx == null:
		return
	_update_skip_and_auto(delta)


func _unhandled_input(event: InputEvent) -> void:
	if not _built:
		return
	# While a Mode B plugin (mini game) owns the screen, its own UI handles input.
	if ctx.runtime.state_id == VNRuntime.State.WAIT_PLUGIN:
		return
	# A visible confirmation dialog swallows input first.
	if _confirm != null and _confirm.visible:
		if event.is_action_pressed("ui_cancel"):
			_confirm.cancel()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.pressed:
		match (event as InputEventMouseButton).button_index:
			MOUSE_BUTTON_LEFT:
				if _overlays.is_empty():
					_do_advance()
					get_viewport().set_input_as_handled()
			MOUSE_BUTTON_RIGHT:
				if _overlays.is_empty():
					_open_pause()
				else:
					_pop_overlay()
				get_viewport().set_input_as_handled()
			MOUSE_BUTTON_WHEEL_UP:
				if _overlays.is_empty():
					_open_simple_overlay(VNUiIds.COMP_BACKLOG)
					get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var key: int = (event as InputEventKey).keycode
		match key:
			KEY_ESCAPE:
				if _overlays.is_empty():
					_open_pause()
				else:
					_pop_overlay()
				get_viewport().set_input_as_handled()
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				if _overlays.is_empty():
					_do_advance()
					get_viewport().set_input_as_handled()
			KEY_A:
				if _overlays.is_empty():
					_toggle_auto()
					get_viewport().set_input_as_handled()
			KEY_S:
				if _overlays.is_empty():
					_toggle_skip()
					get_viewport().set_input_as_handled()
			KEY_PAGEUP, KEY_BACKSPACE:
				if _overlays.is_empty():
					_open_simple_overlay(VNUiIds.COMP_BACKLOG)
					get_viewport().set_input_as_handled()


# --- Playback control --------------------------------------------------------------

## Handles a "continue" press: completes typing first, then advances the script.
func _do_advance() -> void:
	if _overlay_open() or ctx == null:
		return
	if ctx.runtime.is_waiting_choice():
		return
	if _textbox == null or not _textbox.has_method("has_active_line") or not bool(_textbox.call("has_active_line")):
		return
	if bool(_textbox.call("advance_or_complete")):
		return
	if bool(ctx.settings.get_value("stop_voice_on_advance", true)) and ctx.audio != null:
		ctx.audio.stop_voice()
	ctx.runtime.send_intent(&"advance")


func _toggle_auto() -> void:
	_auto_enabled = not _auto_enabled
	if _auto_enabled:
		_skip_enabled = false
	_auto_timer = 0.0
	_refresh_quickbar()


func _toggle_skip() -> void:
	_skip_enabled = not _skip_enabled
	if _skip_enabled:
		_auto_enabled = false
	_skip_timer = 0.0
	_refresh_quickbar()


func _update_skip_and_auto(delta: float) -> void:
	if _overlay_open() or not ctx.runtime.is_waiting_input():
		return
	if _textbox == null or not bool(_textbox.call("has_active_line")):
		return
	var line: VNSayLine = _textbox.call("current_line") as VNSayLine
	if line == null:
		return
	var skipping: bool = _skip_enabled
	# Holding Ctrl temporarily skips as well (desktop keyboards only).
	if not skipping and DisplayServer.get_name() != "headless" and Input.is_key_pressed(KEY_CTRL):
		skipping = true
	if skipping:
		if not bool(ctx.settings.get_value("skip_unread", false)) and not line.was_read:
			# Unread line reached: stop toggled skip mode; Ctrl-skip simply pauses.
			if _skip_enabled:
				_skip_enabled = false
				_refresh_quickbar()
			_skip_timer = 0.0
		else:
			if bool(_textbox.call("is_typing")):
				_textbox.call("complete")
			_skip_timer += delta
			if _skip_timer >= float(ctx.settings.get_value("skip_speed", 0.04)):
				_skip_timer = 0.0
				_do_advance()
		return
	if _auto_enabled:
		if not bool(_textbox.call("is_done")):
			_auto_timer = 0.0
			return
		# Wait for the voice line to finish before counting the auto delay.
		var voice_busy: bool = false
		if DisplayServer.get_name() != "headless" and ctx.audio != null and line.voice_id != "":
			voice_busy = ctx.audio.is_voice_playing()
		if voice_busy:
			_auto_timer = 0.0
			return
		_auto_timer += delta
		if _auto_timer >= float(ctx.settings.get_value("auto_delay", 1.4)):
			_auto_timer = 0.0
			_do_advance()


func _capture_viewport_thumbnail() -> Image:
	if DisplayServer.get_name() == "headless" or not ctx.runtime.is_active():
		return null
	var viewport: Viewport = get_viewport()
	if viewport == null:
		return null
	var tex: ViewportTexture = viewport.get_texture()
	if tex == null:
		return null
	var img: Image = tex.get_image()
	if img == null or img.is_empty():
		return null
	img.resize(THUMB_SIZE.x, THUMB_SIZE.y, Image.INTERPOLATE_BILINEAR)
	return img


func _get_thumbnail() -> Image:
	# Return the clean scene snapshot captured before an overlay opened; otherwise
	# capture on demand (e.g. during autosave) without periodic per-frame readbacks.
	if _overlay_open():
		return _thumb_image
	return _capture_viewport_thumbnail()


# --- Overlays -----------------------------------------------------------------------

func _overlay_open() -> bool:
	return not _overlays.is_empty() or (_confirm != null and _confirm.visible)


func _push_overlay(node: Control, kind: String) -> void:
	if node == null:
		return
	if _overlays.is_empty():
		_thumb_image = _capture_viewport_thumbnail()
	else:
		_overlays.back().visible = false
	_overlays.append(node)
	_overlay_kinds.append(kind)
	node.z_index = 50
	node.visible = true


func _pop_overlay() -> void:
	if _overlays.is_empty():
		return
	var top: Control = _overlays.pop_back()
	_overlay_kinds.pop_back()
	top.queue_free()
	if not _overlays.is_empty():
		_overlays.back().visible = true
	else:
		_thumb_image = null


func _clear_overlays() -> void:
	for node in _overlays:
		if is_instance_valid(node):
			node.queue_free()
	_overlays.clear()
	_overlay_kinds.clear()
	_thumb_image = null
	if _confirm != null:
		_confirm.dismiss()


func _open_pause() -> void:
	if not is_instance_valid(_pause_menu):
		_pause_menu = make_component(VNUiIds.COMP_PAUSE_MENU) as Control
		if _pause_menu == null:
			return
		add_child(_pause_menu)
		_pause_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_pause_menu.setup(ctx)
		_pause_menu.resume_requested.connect(_pop_overlay)
		_pause_menu.save_requested.connect(_open_save_load.bind("save"))
		_pause_menu.load_requested.connect(_open_save_load.bind("load"))
		_pause_menu.backlog_requested.connect(func(): _open_simple_overlay(VNUiIds.COMP_BACKLOG))
		_pause_menu.settings_requested.connect(func(): _open_simple_overlay(VNUiIds.COMP_SETTINGS))
		_pause_menu.title_requested.connect(_confirm_to_title)
		_pause_menu.quit_requested.connect(_confirm_quit)
	if not _overlays.has(_pause_menu):
		_push_overlay(_pause_menu, VNUiIds.COMP_PAUSE_MENU)
	_pause_menu.open()


func _open_save_load(mode: String) -> void:
	var view := make_component(VNUiIds.COMP_SAVE_LOAD) as Control
	if view == null:
		return
	add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view.setup(ctx)
	view.closed.connect(_pop_overlay)
	view.slot_loaded.connect(_on_slot_loaded)
	_push_overlay(view, VNUiIds.COMP_SAVE_LOAD)
	view.open(mode)


func _open_simple_overlay(kind: String) -> void:
	var node: Control = make_component(kind) as Control
	if node == null:
		return
	add_child(node)
	node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if node.has_method("setup"):
		node.call("setup", ctx)
	if node.has_signal("closed"):
		node.connect("closed", Callable(self, "_pop_overlay"))
	_push_overlay(node, kind)
	if node.has_method("open"):
		node.call("open")


func _on_slot_loaded(_slot: int) -> void:
	# Loading switches the screen through the flow; nothing else to do here.
	pass


func _confirm_to_title() -> void:
	_ensure_confirm()
	_confirm.ask(
		VNUiText.text(ctx, "confirm_title", "Return to the title screen? Unsaved progress will be lost."),
		func():
			_clear_overlays()
			flow.to_title(),
		VNUiText.text(ctx, "return_to_title", "Return to Title"),
		VNUiText.text(ctx, "cancel", "Cancel")
	)


func _confirm_quit() -> void:
	_ensure_confirm()
	_confirm.ask(
		VNUiText.text(ctx, "confirm_quit", "Quit the game?"),
		func(): flow.quit_game(),
		VNUiText.text(ctx, "quit", "Quit"),
		VNUiText.text(ctx, "cancel", "Cancel")
	)


func _ensure_confirm() -> void:
	if _confirm != null:
		return
	_confirm = make_component(VNUiIds.COMP_CONFIRM) as Control
	if _confirm == null:
		_confirm = VNConfirmDialog.new()
	add_child(_confirm)
	_confirm.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_confirm.z_index = 60
	_confirm.setup(ctx)


# --- Events / labels ------------------------------------------------------------------

func _on_chapter_changed(_text_id: String, title: String) -> void:
	_chapter_label.text = "✦ " + title
	_chapter_timer = 3.4
	_chapter_label.modulate.a = 1.0


func _show_toast(message: String) -> void:
	if message == "":
		return
	_toast_label.text = message
	_toast_timer = 2.2
	_toast_label.modulate.a = 1.0


func _on_saved(slot: int) -> void:
	if slot != VNFlow.AUTOSAVE_SLOT:
		_show_toast("%s: %s" % [VNUiText.text(ctx, "saved", "Saved"), VNUiText.text(ctx, "slot_n", "Slot %d") % slot])


func _on_locale_changed(_locale: String) -> void:
	theme = VNTheme.build(ctx.loc.get_locale())
	_refresh_quickbar()


func _update_fade_labels(delta: float) -> void:
	if _chapter_timer > 0.0:
		_chapter_timer -= delta
		_chapter_label.modulate.a = clampf(_chapter_timer / 0.6, 0.0, 1.0)
	if _toast_timer > 0.0:
		_toast_timer -= delta
		_toast_label.modulate.a = clampf(_toast_timer / 0.5, 0.0, 1.0)


func _refresh_quickbar() -> void:
	if _quick_bar == null:
		return
	_quick_buttons["auto"].text = VNUiText.text(ctx, "auto", "Auto")
	_quick_buttons["skip"].text = VNUiText.text(ctx, "skip", "Skip")
	_quick_buttons["log"].text = VNUiText.text(ctx, "log", "Log")
	_quick_buttons["save"].text = VNUiText.text(ctx, "save", "Save")
	_quick_buttons["load"].text = VNUiText.text(ctx, "load", "Load")
	_quick_buttons["settings"].text = VNUiText.text(ctx, "settings", "Settings")
	_quick_buttons["title"].text = VNUiText.text(ctx, "title", "Title")
	_set_chip_active(_quick_buttons["auto"], _auto_enabled)
	_set_chip_active(_quick_buttons["skip"], _skip_enabled)


static func _set_chip_active(button: Button, active: bool) -> void:
	button.add_theme_color_override("font_color", VNTheme.GOLD if active else VNTheme.TEXT)
	button.add_theme_color_override("font_hover_color", VNTheme.GOLD_SOFT)


func _on_quick(key: String) -> void:
	match key:
		"auto":
			_toggle_auto()
		"skip":
			_toggle_skip()
		"log":
			_open_simple_overlay(VNUiIds.COMP_BACKLOG)
		"save":
			_open_save_load("save")
		"load":
			_open_save_load("load")
		"settings":
			_open_simple_overlay(VNUiIds.COMP_SETTINGS)
		"title":
			_confirm_to_title()


# --- UI construction -----------------------------------------------------------------

func _build_ui() -> void:
	_built = true

	# Stage (background, characters, CG, movie, transitions).
	_stage = make_component(VNUiIds.COMP_STAGE)
	if _stage != null:
		add_child(_stage)
		_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		if _stage.has_method("setup"):
			_stage.call("setup", ctx)

	# Message window. High z-index keeps UI above character sprites, whose layer
	# numbers (0..N) are relative to the stage.
	_textbox = make_component(VNUiIds.COMP_TEXTBOX)
	if _textbox != null:
		add_child(_textbox)
		_textbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_textbox.z_index = 20
		if _textbox.has_method("setup"):
			_textbox.call("setup", ctx)

	# Quick bar, top-right.
	_quick_bar = HBoxContainer.new()
	_quick_bar.name = "QuickBar"
	_quick_bar.anchor_left = 1.0
	_quick_bar.anchor_right = 1.0
	_quick_bar.offset_left = -700.0
	_quick_bar.offset_right = -28.0
	_quick_bar.offset_top = 22.0
	_quick_bar.offset_bottom = 58.0
	_quick_bar.alignment = BoxContainer.ALIGNMENT_END
	_quick_bar.add_theme_constant_override("separation", 6)
	_quick_bar.z_index = 22
	add_child(_quick_bar)
	for key in ["auto", "skip", "log", "save", "load", "settings", "title"]:
		var button := Button.new()
		button.focus_mode = Control.FOCUS_NONE
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		VNTheme.make_chip(button, 15)
		button.pressed.connect(_on_quick.bind(key))
		_quick_bar.add_child(button)
		_quick_buttons[key] = button

	# Chapter title card, top-left.
	_chapter_label = Label.new()
	_chapter_label.name = "ChapterLabel"
	_chapter_label.anchor_left = 0.0
	_chapter_label.anchor_top = 0.0
	_chapter_label.offset_left = 38.0
	_chapter_label.offset_top = 26.0
	_chapter_label.offset_right = 640.0
	_chapter_label.offset_bottom = 64.0
	_chapter_label.add_theme_font_size_override("font_size", 22)
	_chapter_label.add_theme_color_override("font_color", VNTheme.GOLD_SOFT)
	_chapter_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	_chapter_label.add_theme_constant_override("shadow_offset_y", 2)
	_chapter_label.modulate.a = 0.0
	_chapter_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chapter_label.z_index = 21
	add_child(_chapter_label)

	# Toast, top-centre.
	_toast_label = Label.new()
	_toast_label.name = "Toast"
	_toast_label.anchor_left = 0.5
	_toast_label.anchor_right = 0.5
	_toast_label.offset_left = -320.0
	_toast_label.offset_right = 320.0
	_toast_label.offset_top = 66.0
	_toast_label.offset_bottom = 104.0
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_size_override("font_size", 21)
	_toast_label.add_theme_color_override("font_color", VNTheme.GOLD_SOFT)
	_toast_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
	_toast_label.add_theme_constant_override("shadow_offset_y", 2)
	_toast_label.modulate.a = 0.0
	_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_label.z_index = 23
	add_child(_toast_label)

	# Choices on top of the stage and textbox.
	_choice_list = make_component(VNUiIds.COMP_CHOICE_LIST)
	if _choice_list != null:
		add_child(_choice_list)
		_choice_list.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_choice_list.z_index = 30
		if _choice_list.has_method("setup"):
			_choice_list.call("setup", ctx)
