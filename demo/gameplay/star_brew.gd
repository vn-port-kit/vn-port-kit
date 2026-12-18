extends RefCounted
## Mode B plugin `star_brew`: the demo's ingredient-picking mini game.
##
## IR usage (from KAG `@plugin id="star_brew" ...`):
## [codeblock]
## {"op": "plugin", "id": "star_brew", "var": "brew_score",
##  "args": {"title": "t_brew_title", "prompt": "t_brew_prompt",
##           "options": "t_brew_star,t_brew_moon,t_brew_drop",
##           "scores": "2,1,0", "fallback": 1}}
## [/codeblock]
## In a real UI session the overlay from `star_brew_ui.gd` is added to
## [member VNContext.ui_host] and completes the plugin with the score of the
## picked option. In headless sessions (tests, CI) or when no UI host is
## available the plugin completes immediately with `args.fallback`, which keeps
## golden traces deterministic.
##
## Deliberately no `class_name`: a title copied from `demo/` into `game/` must not
## collide with the demo's global script classes.

const StarBrewUIScript := preload("res://demo/gameplay/star_brew_ui.gd")

var ctx: VNContext = null


## Plugin handler. Called by [VNRuntime] with the instruction's `args`.
func run(args: Dictionary) -> void:
	var options: PackedStringArray = str(args.get("options", "")).split(",", false)
	var scores: PackedStringArray = str(args.get("scores", "")).split(",", false)
	var fallback: int = int(args.get("fallback", 0))

	# Headless or host-less runs: complete deterministically without UI.
	if ctx.ui_host == null or not is_instance_valid(ctx.ui_host) or not ctx.ui_host.is_inside_tree() or DisplayServer.get_name() == "headless":
		ctx.runtime.complete_plugin(fallback)
		return

	# Interactive run: show the mini-game overlay and wait for the player's pick.
	var ui: Control = StarBrewUIScript.new()
	ui.setup(ctx, args, options, scores)
	ui.picked.connect(func(index: int):
		var score: int = fallback
		if index >= 0 and index < scores.size():
			score = int(scores[index])
		ui.queue_free()
		ctx.runtime.complete_plugin(score)
	)
	ctx.ui_host.add_child(ui)
