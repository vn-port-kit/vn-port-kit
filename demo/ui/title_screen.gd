extends VNTitleScreen
## Demo title screen — a per-title override of `screen:title` (see demo/title.tres).
##
## Shows how little code a custom title needs: extend [VNTitleScreen], compose your
## own layout from the title art and call the contract helpers (`do_new_game`,
## `do_continue`, `do_gallery`, `do_quit`). The save/load and settings overlays are
## reused from the registry, and a language switcher is added on top.

const LOCALE_LABELS: Dictionary = {"ja": "日本語", "ko": "한국어", "en": "English"}

var _stars: VNStarfield = null
var _kicker: Label = null
var _title_label: Label = null
var _tagline: Label = null
var _menu: VBoxContainer = null
var _buttons: Dictionary = {}          # key -> Button
var _lang_buttons: Dictionary = {}     # locale -> Button
var _footer: Label = null
var _overlay: Control = null
var _confirm: VNConfirmDialog = null
var _built: bool = false


func _on_bound() -> void:
	_build_ui()
	ctx.bus.locale_changed.connect(_on_locale_changed)
	_refresh()


func _process(_delta: float) -> void:
	# Keep keyboard / gamepad focus on the first available action.
	if _overlay == null and (not _confirm or not _confirm.visible) and is_inside_tree() and get_viewport().gui_get_focus_owner() == null:
		var first: Button = _buttons["new_game"] as Button
		if first != null and first.is_visible_in_tree():
			first.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if _confirm != null and _confirm.visible:
		_confirm.cancel()
	elif _overlay != null:
		_close_overlay()
	else:
		_request_quit()
	get_viewport().set_input_as_handled()


# --- Menu actions -----------------------------------------------------------------

func _on_menu_pressed(key: String) -> void:
	match key:
		"new_game":
			do_new_game()
		"continue":
			do_continue()
		"load":
			_open_overlay(VNUiIds.COMP_SAVE_LOAD, "load")
		"gallery":
			do_gallery()
		"settings":
			_open_overlay(VNUiIds.COMP_SETTINGS, null)
		"quit":
			_request_quit()


func _on_language(locale: String) -> void:
	# Switching language goes through settings so the choice is persisted.
	ctx.settings.set_value("locale", locale)


func _request_quit() -> void:
	_ensure_confirm()
	_confirm.ask(
		VNUiText.text(ctx, "confirm_quit", "Quit the game?"),
		func(): do_quit(),
		VNUiText.text(ctx, "quit", "Quit"),
		VNUiText.text(ctx, "cancel", "Cancel")
	)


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


func _ensure_confirm() -> void:
	if _confirm != null:
		return
	_confirm = make_component(VNUiIds.COMP_CONFIRM) as VNConfirmDialog
	if _confirm == null:
		_confirm = VNConfirmDialog.new()
	add_child(_confirm)
	_confirm.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_confirm.setup(ctx)


func _on_locale_changed(_locale: String) -> void:
	_refresh()


func _refresh() -> void:
	if not _built or ctx == null:
		return
	var locale: String = ctx.loc.get_locale()
	_title_label.add_theme_font_override("font", VNTheme.serif(locale, 600))
	_title_label.text = ctx.config.title
	_kicker.text = "VN PORT KIT  ·  DEMO TITLE"
	_tagline.text = VNUiText.text(ctx, "tagline", "A starter kit demo for porting Japanese visual novels")
	_buttons["new_game"].text = VNUiText.text(ctx, "new_game", "New Game")
	_buttons["continue"].text = VNUiText.text(ctx, "continue", "Continue")
	_buttons["load"].text = VNUiText.text(ctx, "load", "Load")
	_buttons["gallery"].text = VNUiText.text(ctx, "gallery", "Gallery")
	_buttons["settings"].text = VNUiText.text(ctx, "settings", "Settings")
	_buttons["quit"].text = VNUiText.text(ctx, "quit", "Quit")
	var can_continue: bool = can_continue()
	_buttons["continue"].disabled = not can_continue
	_buttons["load"].disabled = not can_continue
	for loc in _lang_buttons:
		var active: bool = loc == locale
		var button: Button = _lang_buttons[loc] as Button
		button.add_theme_color_override("font_color", VNTheme.GOLD if active else VNTheme.TEXT_MUTED)
		button.add_theme_color_override("font_hover_color", VNTheme.GOLD_SOFT)
	_footer.text = "v%s  ·  Godot 4  ·  F1 debug overlay" % ctx.config.version
	if is_inside_tree():
		(_buttons["new_game"] as Button).grab_focus.call_deferred()


# --- UI -----------------------------------------------------------------------------

func _build_ui() -> void:
	_built = true
	# Title art from the manifest (`ui/title_bg`), falling back to the night palette.
	var base := ColorRect.new()
	base.color = VNTheme.BG_DEEP
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(base)
	base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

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

	# Soft dark veil on the left so the logo and menu stay readable over the art.
	var shade := TextureRect.new()
	var grad := Gradient.new()
	grad.set_color(0, Color(0.025, 0.03, 0.09, 0.82))
	grad.set_color(1, Color(0.025, 0.03, 0.09, 0.0))
	grad.add_point(0.52, Color(0.025, 0.03, 0.09, 0.42))
	var grad_tex := GradientTexture2D.new()
	grad_tex.gradient = grad
	grad_tex.width = 256
	grad_tex.height = 4
	grad_tex.fill_from = Vector2(0, 0)
	grad_tex.fill_to = Vector2(1, 0)
	shade.texture = grad_tex
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_stars = VNStarfield.new()
	_stars.star_count = 46
	_stars.star_seed = 424242
	_stars.modulate.a = 0.55
	add_child(_stars)
	_stars.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# Logo block.
	var logo := VBoxContainer.new()
	logo.anchor_left = 0.0
	logo.anchor_top = 0.0
	logo.offset_left = 92.0
	logo.offset_top = 88.0
	logo.offset_right = 860.0
	logo.offset_bottom = 420.0
	logo.add_theme_constant_override("separation", 6)
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(logo)

	_kicker = Label.new()
	_kicker.add_theme_font_size_override("font_size", 17)
	_kicker.add_theme_color_override("font_color", VNTheme.PINK)
	logo.add_child(_kicker)

	_title_label = Label.new()
	_title_label.add_theme_font_size_override("font_size", 104)
	_title_label.add_theme_color_override("font_color", VNTheme.GOLD_SOFT)
	_title_label.add_theme_color_override("font_shadow_color", Color(0.02, 0.02, 0.10, 0.85))
	_title_label.add_theme_constant_override("shadow_offset_x", 0)
	_title_label.add_theme_constant_override("shadow_offset_y", 6)
	logo.add_child(_title_label)

	var rule := ColorRect.new()
	rule.color = VNTheme.GOLD
	rule.custom_minimum_size = Vector2(132, 3)
	rule.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	logo.add_child(rule)

	_tagline = Label.new()
	_tagline.add_theme_font_size_override("font_size", 23)
	_tagline.add_theme_color_override("font_color", VNTheme.TEXT_MUTED)
	_tagline.add_theme_color_override("font_shadow_color", Color(0.02, 0.02, 0.1, 0.7))
	_tagline.add_theme_constant_override("shadow_offset_y", 2)
	logo.add_child(_tagline)

	# Language switcher, top-right.
	var langs := HBoxContainer.new()
	langs.anchor_left = 1.0
	langs.anchor_right = 1.0
	langs.offset_left = -420.0
	langs.offset_right = -44.0
	langs.offset_top = 40.0
	langs.offset_bottom = 76.0
	langs.alignment = BoxContainer.ALIGNMENT_END
	langs.add_theme_constant_override("separation", 4)
	add_child(langs)
	for loc in ctx.loc.available_locales():
		var chip := Button.new()
		chip.text = str(LOCALE_LABELS.get(loc, loc))
		chip.focus_mode = Control.FOCUS_NONE
		VNTheme.make_chip(chip, 17)
		chip.pressed.connect(_on_language.bind(loc))
		langs.add_child(chip)
		_lang_buttons[loc] = chip

	# Vertical menu with text-shift hover styling, lower-left.
	_menu = VBoxContainer.new()
	_menu.anchor_left = 0.0
	_menu.anchor_top = 1.0
	_menu.offset_left = 84.0
	_menu.offset_top = -430.0
	_menu.offset_right = 470.0
	_menu.offset_bottom = -74.0
	_menu.add_theme_constant_override("separation", 4)
	add_child(_menu)

	var normal := VNTheme.flat(Color(0, 0, 0, 0), Color.TRANSPARENT, 8, 0, Vector4(20, 8, 20, 8))
	var hover := VNTheme.flat(Color(1.0, 0.824, 0.49, 0.10), Color(1.0, 0.824, 0.49, 0.9), 8, 0, Vector4(30, 8, 20, 8))
	hover.border_width_left = 3
	var pressed := VNTheme.flat(Color(1.0, 0.824, 0.49, 0.2), VNTheme.GOLD, 8, 0, Vector4(30, 8, 20, 8))
	pressed.border_width_left = 3
	var disabled := VNTheme.flat(Color(0, 0, 0, 0), Color.TRANSPARENT, 8, 0, Vector4(20, 8, 20, 8))
	var focus := VNTheme.flat(Color(0, 0, 0, 0), Color(1.0, 0.824, 0.49, 0.55), 8, 0, Vector4(20, 8, 20, 8))
	focus.border_width_left = 3

	for key in ["new_game", "continue", "load", "gallery", "settings", "quit"]:
		var button := Button.new()
		button.custom_minimum_size = Vector2(0, 52)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.add_theme_font_size_override("font_size", 27)
		button.add_theme_stylebox_override("normal", normal)
		button.add_theme_stylebox_override("hover", hover)
		button.add_theme_stylebox_override("pressed", pressed)
		button.add_theme_stylebox_override("disabled", disabled)
		button.add_theme_stylebox_override("focus", focus)
		button.pressed.connect(_on_menu_pressed.bind(key))
		_menu.add_child(button)
		_buttons[key] = button

	# Footer, lower-right.
	_footer = Label.new()
	_footer.anchor_left = 1.0
	_footer.anchor_top = 1.0
	_footer.offset_left = -460.0
	_footer.offset_top = -48.0
	_footer.offset_right = -40.0
	_footer.offset_bottom = -22.0
	_footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_footer.add_theme_font_size_override("font_size", 15)
	_footer.add_theme_color_override("font_color", Color(0.86, 0.84, 0.96, 0.62))
	_footer.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	_footer.add_theme_constant_override("shadow_offset_y", 1)
	_footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_footer)
