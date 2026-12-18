class_name VNTitleScreenDefault
extends VNTitleScreen
## Bundled default title screen: background art (or gradient + starfield), the
## title/subtitle block and a vertical menu (new game, continue, load, gallery,
## settings, quit). Override `screen:title` in [member VNConfig.ui_overrides] to
## replace it entirely, or use this class as a reference for the contract.

var _built: bool = false
var _title_label: Label = null
var _subtitle_label: Label = null
var _menu: VBoxContainer = null
var _buttons: Dictionary = {}      # key -> Button
var _footer: Label = null
var _overlay: Control = null


func _on_bound() -> void:
	theme = VNTheme.build(ctx.loc.get_locale())
	_build_ui()
	ctx.bus.locale_changed.connect(_on_locale_changed)
	_refresh()
	_focus_default_action()


func _unhandled_input(event: InputEvent) -> void:
	if _overlay != null:
		if event.is_action_pressed("ui_cancel"):
			_close_overlay()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel"):
		_request_quit()
		get_viewport().set_input_as_handled()
	elif (
		(event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down")
		or event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right"))
		and is_inside_tree() and get_viewport().gui_get_focus_owner() == null
	):
		_focus_default_action()
		get_viewport().set_input_as_handled()


func _focus_default_action() -> void:
	if _overlay != null or not is_inside_tree():
		return
	var first: Button = _buttons.get("new_game", null) as Button
	if first != null and first.is_visible_in_tree() and not first.disabled:
		first.grab_focus.call_deferred()


# --- Actions ----------------------------------------------------------------------

func _on_new_game() -> void:
	do_new_game()


func _on_continue() -> void:
	do_continue()


func _on_gallery() -> void:
	do_gallery()


func _on_load() -> void:
	_open_overlay(VNUiIds.COMP_SAVE_LOAD, "load")


func _on_settings() -> void:
	_open_overlay(VNUiIds.COMP_SETTINGS, null)


func _request_quit() -> void:
	# Confirm before quitting from the title screen.
	var dialog := make_component(VNUiIds.COMP_CONFIRM) as Control
	if dialog == null:
		do_quit()
		return
	dialog.setup(ctx)
	add_child(dialog)
	dialog.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dialog.answered.connect(func(yes: bool):
		if yes:
			do_quit()
		dialog.queue_free()
	)
	dialog.ask(VNUiText.text(ctx, "confirm_quit", "Quit the game?"), Callable(), VNUiText.text(ctx, "quit", "Quit"), VNUiText.text(ctx, "cancel", "Cancel"))


func _open_overlay(id: String, arg: Variant) -> void:
	if _overlay != null:
		return
	var node: Control = make_component(id) as Control
	if node == null:
		return
	_overlay = node
	add_child(node)
	node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if node.has_method("setup"):
		node.call("setup", ctx)
	if node.has_signal("closed"):
		node.connect("closed", Callable(self, "_close_overlay"))
	if arg != null and node.has_method("open"):
		node.call("open", arg)
	elif node.has_method("open"):
		node.call("open")


func _close_overlay() -> void:
	if _overlay == null:
		return
	_overlay.queue_free()
	_overlay = null
	_refresh()
	_focus_default_action()


func _on_locale_changed(_locale: String) -> void:
	theme = VNTheme.build(ctx.loc.get_locale())
	_refresh()


func _refresh() -> void:
	if not _built or ctx == null:
		return
	_title_label.text = ctx.config.title
	_subtitle_label.text = ctx.config.subtitle
	_subtitle_label.visible = ctx.config.subtitle != ""
	_buttons["new_game"].text = VNUiText.text(ctx, "new_game", "New Game")
	_buttons["continue"].text = VNUiText.text(ctx, "continue", "Continue")
	_buttons["load"].text = VNUiText.text(ctx, "load", "Load")
	_buttons["gallery"].text = VNUiText.text(ctx, "gallery", "Gallery")
	_buttons["settings"].text = VNUiText.text(ctx, "settings", "Settings")
	_buttons["quit"].text = VNUiText.text(ctx, "quit", "Quit")
	var can_continue: bool = can_continue()
	_buttons["continue"].disabled = not can_continue
	_buttons["load"].disabled = not can_continue
	_footer.text = "v%s" % ctx.config.version
	# Make sure a disabled first button hands focus to the next available action.
	if not can_continue and is_inside_tree():
		(_buttons["new_game"] as Button).grab_focus.call_deferred()


# --- UI ---------------------------------------------------------------------------

func _build_ui() -> void:
	_built = true
	# Base gradient sky.
	var base := ColorRect.new()
	base.color = VNTheme.BG_DEEP
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(base)
	base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# Optional title background art from the manifest.
	var bg_key: String = "ui/" + ctx.config.title_background if ctx.config.title_background != "" else ""
	if bg_key != "":
		var tex: Texture2D = ctx.assets.image(bg_key)
		if tex != null:
			var bg := TextureRect.new()
			bg.texture = tex
			bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(bg)
			bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			# Darken the left side so the logo and menu stay readable.
			var shade := ColorRect.new()
			shade.color = Color(0.03, 0.035, 0.10, 0.34)
			shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(shade)
			shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var stars := VNStarfield.new()
	stars.modulate.a = 0.85
	add_child(stars)
	stars.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# Title block, upper-left.
	var title_block := VBoxContainer.new()
	title_block.anchor_left = 0.0
	title_block.anchor_top = 0.0
	title_block.offset_left = 92.0
	title_block.offset_top = 108.0
	title_block.offset_right = 900.0
	title_block.offset_bottom = 380.0
	title_block.add_theme_constant_override("separation", 10)
	title_block.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(title_block)

	var eyebrow: String = str(ctx.config.extra.get("title_eyebrow", ""))
	if eyebrow != "":
		var accent := Label.new()
		accent.text = eyebrow
		accent.add_theme_font_size_override("font_size", 17)
		accent.add_theme_color_override("font_color", VNTheme.PINK)
		title_block.add_child(accent)

	_title_label = Label.new()
	_title_label.add_theme_font_override("font", VNTheme.serif(ctx.loc.get_locale(), 600))
	_title_label.add_theme_font_size_override("font_size", 82)
	_title_label.add_theme_color_override("font_color", VNTheme.GOLD_SOFT)
	_title_label.add_theme_color_override("font_shadow_color", Color(0.02, 0.02, 0.1, 0.75))
	_title_label.add_theme_constant_override("shadow_offset_x", 0)
	_title_label.add_theme_constant_override("shadow_offset_y", 4)
	title_block.add_child(_title_label)

	_subtitle_label = Label.new()
	_subtitle_label.add_theme_font_size_override("font_size", 24)
	_subtitle_label.add_theme_color_override("font_color", VNTheme.TEXT_MUTED)
	title_block.add_child(_subtitle_label)

	# Menu, lower-left.
	_menu = VBoxContainer.new()
	_menu.anchor_left = 0.0
	_menu.anchor_top = 1.0
	_menu.offset_left = 96.0
	_menu.offset_top = -452.0
	_menu.offset_right = 476.0
	_menu.offset_bottom = -64.0
	_menu.add_theme_constant_override("separation", 11)
	add_child(_menu)

	for key in ["new_game", "continue", "load", "gallery", "settings", "quit"]:
		var button := Button.new()
		button.custom_minimum_size = Vector2(0, 54)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.add_theme_font_size_override("font_size", 23)
		button.pressed.connect(_on_menu_pressed.bind(key))
		if key == "new_game":
			VNTheme.make_primary(button)
		_menu.add_child(button)
		_buttons[key] = button

	# Version footer, lower-right.
	_footer = Label.new()
	_footer.anchor_left = 1.0
	_footer.anchor_top = 1.0
	_footer.offset_left = -260.0
	_footer.offset_top = -52.0
	_footer.offset_right = -40.0
	_footer.offset_bottom = -24.0
	_footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_footer.add_theme_font_size_override("font_size", 16)
	_footer.add_theme_color_override("font_color", VNTheme.TEXT_DIM)
	add_child(_footer)


func _on_menu_pressed(key: String) -> void:
	match key:
		"new_game":
			_on_new_game()
		"continue":
			_on_continue()
		"load":
			_on_load()
		"gallery":
			_on_gallery()
		"settings":
			_on_settings()
		"quit":
			_request_quit()
