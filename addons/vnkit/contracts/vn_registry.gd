class_name VNRegistry
extends RefCounted
## Maps logical UI ids ([VNUiIds]) to scene or script paths, honouring per-title
## overrides from [member VNConfig.ui_overrides].
##
## Resolution order: title override -> bundled default. An override whose path does
## not exist is reported through [method missing_overrides] and ignored, so a typo
## degrades to the default UI instead of breaking the game.

var _defaults: Dictionary = {}
var _overrides: Dictionary = {}
var _missing: PackedStringArray = PackedStringArray()


## Configures the registry with [param config] and the [param defaults] table.
func setup(config: VNConfig, defaults: Dictionary) -> void:
	_defaults = defaults.duplicate()
	_overrides = {}
	_missing = PackedStringArray()
	if config == null:
		return
	for raw_key in config.ui_overrides:
		var id: String = str(raw_key)
		var path: String = str(config.ui_overrides[raw_key])
		if path == "":
			continue
		if ResourceLoader.exists(path) or FileAccess.file_exists(path):
			_overrides[id] = path
		else:
			_missing.append(id)
			VNLog.warn("VNRegistry: UI override '%s' points to missing path '%s'" % [id, path])


## Returns the path that will be used for [param id] (empty when unregistered).
func resolve(id: String) -> String:
	if _overrides.has(id):
		return str(_overrides[id])
	return str(_defaults.get(id, ""))


## Returns `true` when [param id] resolves to a path.
func has(id: String) -> bool:
	return resolve(id) != ""


## Returns `true` when [param id] is provided by the title instead of the default.
func is_overridden(id: String) -> bool:
	return _overrides.has(id)


## Ids whose configured override path was missing at setup time.
func missing_overrides() -> PackedStringArray:
	return _missing


## Instantiates the scene or script registered for [param id].
##
## Returns `null` (and logs) when the id is unknown or the resource fails to load.
## `.tscn` / `.scn` files are instantiated as scenes; `.gd` scripts are created
## with `.new()` and must extend [Node].
func instantiate(id: String) -> Node:
	var path: String = resolve(id)
	if path == "":
		VNLog.warn("VNRegistry: no scene registered for '%s'" % id)
		return null
	if path.ends_with(".gd"):
		var script: Script = load(path) as Script
		if script == null:
			VNLog.error("VNRegistry: cannot load script '%s' for '%s'" % [path, id])
			return null
		var obj: Variant = script.new()
		if obj is Node:
			return obj as Node
		VNLog.error("VNRegistry: script '%s' for '%s' does not extend Node" % [path, id])
		return null
	if not ResourceLoader.exists(path):
		VNLog.error("VNRegistry: missing scene '%s' for '%s'" % [path, id])
		return null
	var packed: Resource = load(path)
	if packed is PackedScene:
		return (packed as PackedScene).instantiate()
	VNLog.error("VNRegistry: '%s' is not a PackedScene" % path)
	return null


## Returns all logical ids currently registered (defaults + overrides).
func registered_ids() -> PackedStringArray:
	var ids: Array = []
	for key in _defaults:
		if not key in ids:
			ids.append(key)
	for key in _overrides:
		if not key in ids:
			ids.append(key)
	ids.sort()
	return PackedStringArray(ids)
