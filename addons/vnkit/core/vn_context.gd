class_name VNContext
extends RefCounted
## Owns every core service for one running title and wires them together.
##
## [VNContext] is deliberately independent from the scene tree: tests and tools can
## create one with [method create] and drive the runtime headlessly. The `VN`
## autoload adds an [VNAudioDirector] (via [param audio_parent]) and registers the
## title's plugin handlers. UI layers receive the context from the flow / app root.

## Fail closed on missing gameplay during automated checks.
var strict_checks: bool = false
## Static title configuration.
var config: VNConfig
## Semantic event bus shared by core, UI and tools.
var bus: VNEventBus
## Live game state (script cursor, flags, stage, audio, backlog, ...).
var state: VNGameState
## Deterministic RNG; its state is part of saves.
var rng: VNRNG
## Locale tables and speaker names.
var loc: VNLocalization
## Persistent profile: settings, read-text DB, gallery unlocks.
var profile: VNProfile
## Save slot storage.
var save: VNSaveService
## Logical asset key resolver (manifest).
var assets: VNAssetResolver
## Compiled script loader/cache.
var scripts: VNScriptLibrary
## Script execution engine.
var runtime: VNRuntime
## High-level application flow (title <-> game <-> gallery).
var flow: VNFlow
## Optional audio playback node (null in headless unit tests).
var audio: VNAudioDirector = null
## Directory used for profile and saves (`user://` in the real app).
var user_dir: String = "user://"
## Node under which Mode B plugin UIs may add overlays (set by the app root).
var ui_host: Node = null
## Mode B plugin handlers: plugin id -> Callable(args: Dictionary).
var plugins: Dictionary = {}
## Seed used when a new game starts (saves and replays stay deterministic).
var initial_seed: int = 0x51A7C0DE


## Convenience access to the player settings stored in the profile.
var settings: VNSettings:
	get:
		return profile.settings if profile != null else null


## Builds a fully wired context for [param p_config].
##
## Options:
## - `user_dir` (String): where profile/saves live, defaults to `user://`.
## - `audio_parent` (Node): when provided, an [VNAudioDirector] is created and added.
## - `plugins` (Dictionary): initial plugin handlers.
## - `rng_seed` (int): seed used for new games.
## - `data_root` / `asset_root` (String): override the config paths (tests).
static func create(p_config: VNConfig, opts: Dictionary = {}) -> VNContext:
	var ctx := VNContext.new()
	ctx.config = p_config
	ctx.strict_checks = bool(opts.get("strict_checks", false))
	ctx.user_dir = str(opts.get("user_dir", "user://"))
	if opts.has("rng_seed"):
		ctx.initial_seed = int(opts["rng_seed"])
	if opts.has("data_root"):
		p_config.data_root = str(opts["data_root"])
	if opts.has("asset_root"):
		p_config.asset_root = str(opts["asset_root"])
	if opts.has("plugins") and opts["plugins"] is Dictionary:
		ctx.plugins = (opts["plugins"] as Dictionary).duplicate()

	# Build services in dependency order.
	ctx.bus = VNEventBus.new()
	ctx.state = VNGameState.new()
	ctx.rng = VNRNG.new()
	ctx.rng.seed_rng(ctx.initial_seed)
	ctx.assets = VNAssetResolver.new()
	ctx.assets.asset_root = p_config.asset_root
	ctx.assets.load_manifest(p_config.data_root)
	ctx.loc = VNLocalization.new()
	ctx.loc.setup(p_config, p_config.data_root)
	ctx.profile = VNProfile.new()
	ctx.profile.setup(ctx.user_dir, p_config)
	ctx.save = VNSaveService.new()
	ctx.save.setup(ctx.user_dir, p_config.save_slots, p_config.version)

	# Restore the saved locale preference and forward service signals to the bus.
	var saved_locale: String = str(ctx.profile.settings.get_value("locale", ""))
	if saved_locale != "" and saved_locale != ctx.loc.get_locale():
		ctx.loc.set_locale(saved_locale)
	ctx.profile.settings.changed.connect(ctx._on_setting_changed)
	ctx.loc.locale_changed.connect(ctx._on_locale_changed)

	if p_config.uses_ir():
		ctx.scripts = VNScriptLibrary.new(p_config.data_root)
		ctx.runtime = VNRuntime.new(ctx)
		ctx.flow = VNFlow.new(ctx)
	if opts.get("audio_parent") is Node:
		ctx.attach_audio(opts["audio_parent"])
	return ctx


## Creates the audio director under [param parent] and connects it to this context.
func attach_audio(parent: Node) -> VNAudioDirector:
	if audio != null:
		return audio
	audio = VNAudioDirector.new()
	audio.name = "VNAudio"
	parent.add_child(audio)
	audio.setup(self)
	return audio


## Registers a Mode B plugin handler. The callable receives the plugin `args`
## dictionary and must call `ctx.runtime.complete_plugin(result)` when finished
## (synchronously or after awaiting UI/scene interactions).
func register_plugin(id: String, handler: Callable) -> void:
	plugins[id] = handler


## Removes a plugin handler. Returns `true` when one existed.
func unregister_plugin(id: String) -> bool:
	return plugins.erase(id)


## Returns the variables available to text interpolation (`[name]`, `[var=key]`).
## Precedence: session flags > persistent `sf.*` flags > locale defaults (`__var.<key>`) > config defaults.
func variables(override_vars: Dictionary = {}) -> Dictionary:
	var vars: Dictionary = config.default_vars.duplicate(true)
	var localized: Dictionary = loc.var_defaults()
	for key in localized:
		vars[str(key)] = _format_var(localized[key])
	if profile != null:
		for key in profile.flags:
			var pv: Variant = profile.flags[key]
			if typeof(pv) in [TYPE_STRING, TYPE_STRING_NAME, TYPE_INT, TYPE_FLOAT, TYPE_BOOL]:
				vars["sf." + str(key)] = _format_var(pv)
	for key in state.flags:
		var value: Variant = state.flags[key]
		if typeof(value) in [TYPE_STRING, TYPE_STRING_NAME, TYPE_INT, TYPE_FLOAT, TYPE_BOOL]:
			vars[str(key)] = _format_var(value)
	for key in override_vars:
		vars[str(key)] = _format_var(override_vars[key])
	return vars


## Captures current flag values (`state.flags` and `sf.*`) referenced by [param raw_markup].
## Locale defaults (`__var.*`) are intentionally omitted so language switches still apply.
func flag_variables_for(raw_markup: String) -> Dictionary:
	var out: Dictionary = {}
	for var_name in VNText.referenced_vars(raw_markup):
		if var_name.begins_with("sf.") and profile != null:
			var skey: String = var_name.substr(3)
			if profile.has_flag(skey):
				var sv: Variant = profile.get_flag(skey)
				if typeof(sv) in [TYPE_STRING, TYPE_STRING_NAME, TYPE_INT, TYPE_FLOAT, TYPE_BOOL]:
					out[var_name] = _format_var(sv)
		elif state.flags.has(var_name):
			var fv: Variant = state.flags[var_name]
			if typeof(fv) in [TYPE_STRING, TYPE_STRING_NAME, TYPE_INT, TYPE_FLOAT, TYPE_BOOL]:
				out[var_name] = _format_var(fv)
	return out


static func _format_var(value: Variant) -> String:
	# JSON parses integer literals in scripts/saves as floats; render whole numbers cleanly.
	if typeof(value) == TYPE_FLOAT:
		var f: float = float(value)
		if is_finite(f) and f == floor(f) and absf(f) <= 9007199254740991.0:
			return str(int(f))
	return str(value)


## Breaks reference cycles so the context can be freed. Call it when discarding a
## context (tests, tools, or application shutdown); the context is unusable after.
func dispose() -> void:
	if runtime != null:
		runtime.dispose()
		runtime.ctx = null
	if flow != null:
		flow.ctx = null
	if profile != null:
		if profile.settings != null and profile.settings.changed.is_connected(_on_setting_changed):
			profile.settings.changed.disconnect(_on_setting_changed)
		profile.dispose()
	if loc != null and loc.locale_changed.is_connected(_on_locale_changed):
		loc.locale_changed.disconnect(_on_locale_changed)
	if audio != null:
		audio.detach()
		if audio.get_parent() != null:
			audio.get_parent().remove_child(audio)
		audio.free()
		audio = null
	ui_host = null
	plugins.clear()
	# Drop metadata references (titles often keep plugin handler objects there).
	for key in get_meta_list():
		remove_meta(key)


func _on_setting_changed(_key: String) -> void:
	# Keep the active locale in sync with settings (language switch, profile reset).
	var wanted: String = str(profile.settings.get_value("locale", ""))
	if wanted != "" and wanted != loc.get_locale():
		loc.set_locale(wanted)
	bus.settings_changed.emit()


func _on_locale_changed(locale: String) -> void:
	bus.locale_changed.emit(locale)
