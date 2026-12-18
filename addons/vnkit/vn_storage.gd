class_name VNStorage
extends RefCounted
## Atomic, Unicode-safe filesystem helpers for `user://` and `res://` paths.
##
## Writes go through a `.tmp` sibling and rename into place so an interrupted
## save never truncates or corrupts the previous file.


## Creates [param dir_path] and any missing parent directories.
static func ensure_dir(dir_path: String) -> void:
	if dir_path == "" or dir_path == "user://" or dir_path == "res://":
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))


## Reads and parses a JSON file, returning `null` when missing or invalid.
static func read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		VNLog.warn("VNStorage: failed to parse %s: %s" % [path, json.get_error_message()])
		return null
	return json.data


## Atomically writes [param data] as UTF-8 JSON. Returns `true` on success.
static func write_json(path: String, data: Variant, pretty: bool = false) -> bool:
	var text: String = JSON.stringify(data, "\t" if pretty else "")
	return write_text(path, text)


## Atomically writes UTF-8 text to [param path]. Returns `true` on success.
static func write_text(path: String, text: String) -> bool:
	ensure_dir(path.get_base_dir())
	var tmp_path: String = path + ".tmp"
	var file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		VNLog.error("VNStorage: cannot open %s for writing (error %d)" % [tmp_path, FileAccess.get_open_error()])
		return false
	file.store_string(text)
	file.flush()
	var written := file.get_error() == OK
	file.close()
	var abs_tmp := ProjectSettings.globalize_path(tmp_path)
	var abs_dst := ProjectSettings.globalize_path(path)
	if not written or DirAccess.rename_absolute(abs_tmp, abs_dst) != OK:
		VNLog.error("VNStorage: cannot replace %s" % path)
		DirAccess.remove_absolute(abs_tmp)
		return false
	return true


## Reads a UTF-8 text file, returning [param fallback] when missing.
static func read_text(path: String, fallback: String = "") -> String:
	if not FileAccess.file_exists(path):
		return fallback
	return FileAccess.get_file_as_string(path)


## Removes a file if present. Returns `true` when it does not exist afterwards.
static func remove_file(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return true
	return DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) == OK


## Recursively removes a directory (used for test/smoke isolation cleanup).
static func remove_dir(dir_path: String) -> void:
	var abs_path: String = ProjectSettings.globalize_path(dir_path)
	if not DirAccess.dir_exists_absolute(abs_path):
		return
	var dir := DirAccess.open(abs_path)
	if dir == null:
		return
	dir.include_hidden = true
	dir.include_navigational = false
	for f in dir.get_files():
		DirAccess.remove_absolute(abs_path.path_join(f))
	for d in dir.get_directories():
		remove_dir(abs_path.path_join(d))
	DirAccess.remove_absolute(abs_path)
