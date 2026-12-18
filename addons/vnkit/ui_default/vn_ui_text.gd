class_name VNUiText
extends RefCounted
## Localisation helper for the bundled default UI strings.
##
## UI labels use text-table keys of the form `__ui.<name>` so every title can
## translate the interface by adding those keys to its locale tables. When a key
## is missing (or no context is available) the English [param fallback] is shown,
## which keeps the default UI usable out of the box.

## Looks up `__ui.<param key>` and returns the localised string or [param fallback].
static func text(ctx: VNContext, key: String, fallback: String) -> String:
	if ctx == null or ctx.loc == null:
		return fallback
	var full: String = "__ui." + key
	if ctx.loc.has(full):
		return ctx.loc.text(full)
	return fallback
