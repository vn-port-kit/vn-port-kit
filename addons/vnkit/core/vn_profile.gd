class_name VNProfile
extends RefCounted
## Persistent player profile: settings, read-text database and gallery unlocks.
##
## Stored separately from save slots in `<user_dir>/profile.json` so starting a new
## game never wipes collected CGs, music or skip-read history. Read marks are batched.
## Settings, gallery changes, slot saves and shutdown flush them immediately.

## Emitted after the in-memory profile changes.
signal changed

## Player settings.
var settings: VNSettings
## Text ids the player has already read (skip-read support).
var read_ids: Dictionary = {}
## Unlocked CG ids.
var unlocked_cgs: Dictionary = {}
## Unlocked BGM ids.
var unlocked_bgm: Dictionary = {}
## Persistent system/global flags shared across playthroughs (`sf.*` in IR).
var flags: Dictionary = {}

var _path: String = ""
var _user_dir: String = "user://"
var _config: VNConfig = null
var _loaded: bool = false
var _pending_reads: bool = false
var _age: float = 0.0


## Loads the profile from [param user_dir], creating defaults when none exists.
func setup(user_dir: String, config: VNConfig = null) -> void:
	_user_dir = user_dir
	_config = config
	_path = user_dir.path_join("profile.json")
	settings = VNSettings.new()
	settings.changed.connect(_on_setting_changed)
	read_ids = {}
	unlocked_cgs = {}
	unlocked_bgm = {}
	flags = {}
	_loaded = true
	var data: Variant = VNStorage.read_json(_path)
	if data is Dictionary:
		_from_dict(data)
	settings.apply_config_defaults(config)


## Marks [param text_id] as read. Returns `true` when it was newly marked.
func mark_read(text_id: String) -> bool:
	if text_id == "" or read_ids.has(text_id):
		return false
	read_ids[text_id] = true
	_pending_reads = true
	changed.emit()
	return true


## Returns `true` when [param text_id] has been read before.
func is_read(text_id: String) -> bool:
	return read_ids.has(text_id)


## Number of distinct lines read.
func read_count() -> int:
	return read_ids.size()


## Clears the read-text database (gallery unlocks and settings are kept).
func reset_read() -> void:
	read_ids = {}
	save()
	changed.emit()


## Unlocks a CG id. Returns `true` when it was newly unlocked.
func unlock_cg(cg_id: String) -> bool:
	if cg_id == "" or unlocked_cgs.has(cg_id):
		return false
	unlocked_cgs[cg_id] = true
	save()
	changed.emit()
	return true


## Unlocks a BGM id. Returns `true` when it was newly unlocked.
func unlock_bgm(bgm_id: String) -> bool:
	if bgm_id == "" or unlocked_bgm.has(bgm_id):
		return false
	unlocked_bgm[bgm_id] = true
	save()
	changed.emit()
	return true


## Returns `true` when [param id] is unlocked in the gallery [param kind]
## (`"cg"` or `"bgm"`).
func is_unlocked(kind: String, id: String) -> bool:
	match kind:
		"cg":
			return unlocked_cgs.has(id)
		"bgm":
			return unlocked_bgm.has(id)
	return false


## Returns a persistent system flag value (for `sf.<key>`), or [param default_value].
func get_flag(key: String, default_value: Variant = false) -> Variant:
	if flags.has(key):
		return flags[key]
	return default_value


## Returns `true` when persistent system flag [param key] is set.
func has_flag(key: String) -> bool:
	return flags.has(key)


## Sets persistent system flag [param key] and flushes the profile to disk.
func set_flag(key: String, value: Variant) -> void:
	if key == "":
		return
	if flags.has(key) and typeof(flags[key]) == typeof(value) and flags[key] == value:
		return
	flags[key] = value
	save()
	changed.emit()


## Removes persistent system flag [param key]. Returns `true` when it existed.
func erase_flag(key: String) -> bool:
	if not flags.erase(key):
		return false
	save()
	changed.emit()
	return true


## Writes the profile to disk. Returns `true` on success.
func save() -> bool:
	if not _loaded:
		return false
	var data: Dictionary = {
		"schema": 1,
		"settings": settings.to_dict() if settings != null else {},
		"read": _keys_sorted(read_ids),
		"cgs": _keys_sorted(unlocked_cgs),
		"bgm": _keys_sorted(unlocked_bgm),
		"flags": flags.duplicate(true),
	}
	var ok := VNStorage.write_json(_path, data, true)
	if ok:
		_pending_reads = false
	_age = 0.0
	return ok


func tick(delta: float) -> void:
	if _pending_reads:
		_age += delta
		if _age >= 2.0:
			save()


func flush_reads() -> void:
	if _pending_reads:
		save()


## Breaks the profile <-> settings signal cycle so both can be freed. Called by
## [method VNContext.dispose].
func dispose() -> void:
	flush_reads()
	if settings != null and settings.changed.is_connected(_on_setting_changed):
		settings.changed.disconnect(_on_setting_changed)


## Deletes the profile file and resets to defaults.
##
## The [member settings] object is reset in place (not replaced) so listeners such
## as [VNContext] keep receiving change notifications.
func reset_all() -> void:
	VNStorage.remove_file(_path)
	read_ids = {}
	unlocked_cgs = {}
	unlocked_bgm = {}
	flags = {}
	settings.reset_to_defaults()
	settings.apply_config_defaults(_config)
	# Notify listeners (locale reconciliation, bus.settings_changed) of the reset.
	settings.changed.emit("locale")
	save()
	changed.emit()


func _from_dict(data: Dictionary) -> void:
	if data.get("settings") is Dictionary:
		settings.from_dict(data["settings"])
	for key in data.get("read", []):
		read_ids[str(key)] = true
	for key in data.get("cgs", []):
		unlocked_cgs[str(key)] = true
	for key in data.get("bgm", []):
		unlocked_bgm[str(key)] = true
	if data.get("flags") is Dictionary:
		flags = (data["flags"] as Dictionary).duplicate(true)


func _on_setting_changed(_key: String) -> void:
	save()
	changed.emit()


static func _keys_sorted(d: Dictionary) -> Array:
	var keys: Array = d.keys()
	keys.sort()
	return keys
