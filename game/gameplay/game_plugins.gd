extends RefCounted
## Mode B plugin registry for the demo title.
##
## The `VN` autoload loads `plugins_script` from [VNConfig] at boot and calls
## `register(ctx)` on a fresh instance. Each plugin id maps to a callable that
## receives the IR `plugin.args` dictionary and must eventually call
## `ctx.runtime.complete_plugin(result)`.

const StarBrewPluginScript := preload("res://game/gameplay/star_brew.gd")


func register(ctx: VNContext) -> void:
	var brew: StarBrewPlugin = StarBrewPluginScript.new()
	brew.ctx = ctx
	# Keep the RefCounted handler alive for as long as the context lives.
	ctx.set_meta("plugin_star_brew", brew)
	ctx.register_plugin("star_brew", brew.run)
