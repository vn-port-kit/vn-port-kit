class_name VNProfile
extends RefCounted
## Persistent cross-playthrough player profile stored in `<user_dir>/profile.json`.
##
## Keeps settings, read-text history (for skip-read), generic unlocks (`cg`,
## `bgm`, `scene`, `ending`, ...) and global system flags (`sf.*`) separate from
## individual save slots so starting a new game never wipes unlocks or history.

signal changed
signal setting_changed(key: String, value: Variant)

## Arbitrary per-title player settings (volumes, text speed, per-character voice
## levels, fullscreen, locale, etc.). No fixed schema enforced.
var settings: Dictionary = {}
## Text IDs already read by the player (O(1) dictionary lookup).
var read_ids: Dictionary = {}
## Generic category unlocks: `category -> {id: true}` (e.g. `"cg"`, `"bgm"`, `"scene"`).
var unlocks: Dictionary = {}
## Persistent global/system flags shared across playthroughs (e.g. route clears).
var flags: Dictionary = {}

var _path: String = ""
var _loaded: bool = false
var _pending_reads: bool = false
var _flush_age: float = 0.0
var _defaults: Dictionary = {}


## Loads `<user_dir>/profile.json` and merges [param default_settings] for unset keys.
func setup(user_dir: String, default_settings: Dictionary = {}) -> void:
	_path = user_dir.path_join("profile.json")
	_defaults = default_settings.duplicate(true)
	settings = _defaults.duplicate(true)
	read_ids = {}
	unlocks = {}
	flags = {}
	_pending_reads = false
	_flush_age = 0.0
	_loaded = true
	var data: Variant = VNStorage.read_json(_path)
	if data is Dictionary:
		_from_dict(data as Dictionary)


# --- Settings ----------------------------------------------------------------

func get_setting(key: String, fallback: Variant = null) -> Variant:
	if settings.has(key):
		return settings[key]
	if _defaults.has(key):
		return _defaults[key]
	return fallback


func set_setting(key: String, value: Variant) -> void:
	if key == "":
		return
	if settings.has(key) and typeof(settings[key]) == typeof(value) and settings[key] == value:
		return
	settings[key] = value
	save()
	setting_changed.emit(key, value)
	changed.emit()


# --- Read-text DB ------------------------------------------------------------

## Marks [param text_id] as read. Batched on disk until [method tick] / [method flush_reads] / [method save].
func mark_read(text_id: String) -> bool:
	if text_id == "" or read_ids.has(text_id):
		return false
	read_ids[text_id] = true
	_pending_reads = true
	changed.emit()
	return true


func is_read(text_id: String) -> bool:
	return read_ids.has(text_id)


func read_count() -> int:
	return read_ids.size()


func reset_read() -> void:
	read_ids = {}
	save()
	changed.emit()


## Flushes pending read marks every 2 seconds so fast skipping stays smooth.
func tick(delta: float) -> void:
	if _pending_reads:
		_flush_age += delta
		if _flush_age >= 2.0:
			save()


func flush_reads() -> void:
	if _pending_reads:
		save()


# --- Generic gallery / scene / ending unlocks --------------------------------

func unlock(category: String, id: String) -> bool:
	if category == "" or id == "":
		return false
	var bucket: Dictionary = unlocks.get(category, {})
	if bucket.has(id):
		return false
	bucket[id] = true
	unlocks[category] = bucket
	save()
	changed.emit()
	return true


func is_unlocked(category: String, id: String) -> bool:
	if not unlocks.has(category):
		return false
	return (unlocks[category] as Dictionary).has(id)


func unlocked(category: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if unlocks.has(category) and unlocks[category] is Dictionary:
		for key in (unlocks[category] as Dictionary).keys():
			out.append(str(key))
		out.sort()
	return out


# --- Persistent global flags -------------------------------------------------

func get_flag(key: String, default_value: Variant = false) -> Variant:
	return flags[key] if flags.has(key) else default_value


func has_flag(key: String) -> bool:
	return flags.has(key)


func set_flag(key: String, value: Variant) -> void:
	if key == "":
		return
	if flags.has(key) and typeof(flags[key]) == typeof(value) and flags[key] == value:
		return
	flags[key] = value
	save()
	changed.emit()


func erase_flag(key: String) -> bool:
	if not flags.erase(key):
		return false
	save()
	changed.emit()
	return true


# --- Persistence -------------------------------------------------------------

func save() -> bool:
	if not _loaded:
		return false
	var unlock_lists: Dictionary = {}
	for cat in unlocks:
		if unlocks[cat] is Dictionary:
			unlock_lists[str(cat)] = _keys_sorted(unlocks[cat] as Dictionary)
	var data: Dictionary = {
		"schema": 1,
		"settings": settings.duplicate(true),
		"read": _keys_sorted(read_ids),
		"unlocks": unlock_lists,
		"flags": flags.duplicate(true),
	}
	var ok: bool = VNStorage.write_json(_path, data, false)
	if ok:
		_pending_reads = false
	_flush_age = 0.0
	return ok


func reset_all() -> void:
	VNStorage.remove_file(_path)
	settings = _defaults.duplicate(true)
	read_ids = {}
	unlocks = {}
	flags = {}
	_pending_reads = false
	_flush_age = 0.0
	save()
	changed.emit()


func _from_dict(data: Dictionary) -> void:
	if data.get("settings") is Dictionary:
		for k in (data["settings"] as Dictionary):
			settings[str(k)] = (data["settings"] as Dictionary)[k]
	if data.get("read") is Array:
		for id in (data["read"] as Array):
			read_ids[str(id)] = true
	if data.get("unlocks") is Dictionary:
		for cat in (data["unlocks"] as Dictionary):
			var raw_list: Variant = (data["unlocks"] as Dictionary)[cat]
			if raw_list is Array:
				var bucket: Dictionary = {}
				for item in (raw_list as Array):
					bucket[str(item)] = true
				unlocks[str(cat)] = bucket
	if data.get("flags") is Dictionary:
		flags = (data["flags"] as Dictionary).duplicate(true)


static func _keys_sorted(d: Dictionary) -> Array:
	var keys: Array = d.keys()
	keys.sort()
	return keys
