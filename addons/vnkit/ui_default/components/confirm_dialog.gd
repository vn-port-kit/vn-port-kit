class_name VNConfirmDialog
extends Control
## Small modal confirmation dialog (Yes / No) used for destructive actions.
##
## Usage: `dialog.ask(message, on_yes_callable, yes_text, no_text)`.

## Emitted after the player answered.
signal answered(yes: bool)

var _ctx: VNContext = null
var _panel: PanelContainer = null
var _message: Label = null
var _yes_button: Button = null
var _no_button: Button = null
var _on_yes: Callable = Callable()
var _built: bool = false


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Builds the dialog.
func setup(ctx: VNContext) -> void:
	_ctx = ctx
	if not _built:
		_build_ui()


## Shows the dialog. [param on_yes] runs when the player confirms.
func ask(message: String, on_yes: Callable = Callable(), yes_text: String = "", no_text: String = "") -> void:
	_on_yes = on_yes
	_message.text = message
	_yes_button.text = yes_text if yes_text != "" else VNUiText.text(_ctx, "yes", "Yes")
	_no_button.text = no_text if no_text != "" else VNUiText.text(_ctx, "no", "No")
	visible = true
	_no_button.grab_focus.call_deferred()


## Hides the dialog without emitting [signal answered].
func dismiss() -> void:
	visible = false
	_on_yes = Callable()


## Cancels the dialog (same as pressing "No").
func cancel() -> void:
	_cancel()


func _confirm() -> void:
	var callback: Callable = _on_yes
	_on_yes = Callable()
	visible = false
	if callback.is_valid():
		callback.call()
	answered.emit(true)


func _cancel() -> void:
	_on_yes = Callable()
	visible = false
	answered.emit(false)


func _build_ui() -> void:
	_built = true
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.025, 0.08, 0.6)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(560, 0)
	center.add_child(_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 22)
	_panel.add_child(column)
	_message = Label.new()
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.add_theme_font_size_override("font_size", 23)
	column.add_child(_message)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	column.add_child(row)
	_no_button = Button.new()
	_no_button.custom_minimum_size = Vector2(170, 50)
	_no_button.pressed.connect(_cancel)
	row.add_child(_no_button)
	_yes_button = Button.new()
	_yes_button.custom_minimum_size = Vector2(170, 50)
	VNTheme.make_primary(_yes_button)
	_yes_button.pressed.connect(_confirm)
	row.add_child(_yes_button)
