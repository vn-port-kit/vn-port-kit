extends RefCounted
## Reference Mode B plugin pattern for `game/gameplay/game_plugins.gd`.
##
## - Keep RefCounted handlers alive via `ctx.set_meta("plugin_<id>", handler)`.
## - Keep interactive plugin overlays at `z_index >= 100` under `ctx.ui_host`.
## - Drive the exact same gameplay rules in headless smoke runs using explicit
##   deterministic inputs rather than returning a hardcoded dummy constant.

var ctx: VNContext = null


func register(p_ctx: VNContext) -> void:
	ctx = p_ctx
	ctx.set_meta("plugin_quiz", self)
	ctx.register_plugin("quiz", Callable(self, "_run_quiz"))


static func score_answer(answer: int, expected: int) -> int:
	return 10 if answer == expected else 0


func _run_quiz(args: Dictionary) -> void:
	var expected: int = int(args.get("expected", 1))
	# Headless smoke / automated tests provide deterministic input via args or flags.
	if ctx.strict_checks or ctx.ui_host == null or DisplayServer.get_name() == "headless":
		var chosen: int = int(ctx.state.flags.get("_smoke_quiz_answer", args.get("smoke_answer", 0)))
		ctx.runtime.complete_plugin(score_answer(chosen, expected))
		return

	var overlay := PanelContainer.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	overlay.z_index = 100
	var box := VBoxContainer.new()
	overlay.add_child(box)
	for choice in [1, 2]:
		var btn := Button.new()
		btn.text = str(choice)
		btn.pressed.connect(func():
			overlay.queue_free()
			ctx.runtime.complete_plugin(score_answer(choice, expected))
		)
		box.add_child(btn)
	ctx.ui_host.add_child(overlay)
