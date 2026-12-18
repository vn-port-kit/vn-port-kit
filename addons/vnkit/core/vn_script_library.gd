class_name VNScriptLibrary
extends RefCounted
## Loads and caches compiled `.vns` scripts from `<data_root>/scripts/`.

var _dir: String = ""
var _cache: Dictionary = {}      # script_id -> VNScript
var _errors: Dictionary = {}     # script_id -> PackedStringArray


## Creates a library rooted at [param data_root] (the folder containing `scripts/`).
func _init(data_root: String = "") -> void:
	_dir = data_root.path_join("scripts") if data_root != "" else ""


## Directory scanned for `.vns` files.
func root_dir() -> String:
	return _dir


## Returns `true` when `<script_id>.vns` exists on disk.
func exists(script_id: String) -> bool:
	return FileAccess.file_exists(script_path(script_id))


## Absolute resource path of [param script_id].
func script_path(script_id: String) -> String:
	return _dir.path_join(script_id + ".vns")


## Loads (and caches) [param script_id]. Returns `null` when the script is missing
## or invalid; the problems are also pushed to the Godot log.
func load_script(script_id: String) -> VNScript:
	if _cache.has(script_id):
		return _cache[script_id]
	var s: VNScript = VNScript.load_file(script_path(script_id))
	if not s.is_valid():
		_errors[script_id] = s.errors
		for e in s.errors:
			VNLog.error("VNScriptLibrary [%s]: %s" % [script_id, e])
		return null
	_cache[script_id] = s
	return s


## Returns the validation errors recorded for [param script_id] (empty when valid).
func errors_for(script_id: String) -> PackedStringArray:
	if _errors.has(script_id):
		return _errors[script_id]
	return PackedStringArray()


## Lists every `.vns` file id in the scripts directory.
func all_ids() -> PackedStringArray:
	var ids: PackedStringArray = PackedStringArray()
	var dir := DirAccess.open(_dir)
	if dir == null:
		return ids
	for f in dir.get_files():
		if f.ends_with(".vns"):
			ids.append(f.get_basename())
	ids.sort()
	return ids


## Drops all cached scripts so edited files are reloaded.
func clear_cache() -> void:
	_cache.clear()
	_errors.clear()
