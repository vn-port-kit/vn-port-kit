extends RefCounted
## Mode B plugin registry for the ported title.
##
## The `VN` autoload loads `VNConfig.plugins_script` at boot and calls
## `register(ctx)` on a fresh instance. Register each plugin id with
## `ctx.register_plugin("id", handler)`. Keep RefCounted handlers alive with
## `ctx.set_meta("plugin_<id>", handler)` (see AGENTS.md).


func register(ctx: VNContext) -> void:
	pass
