class_name VNStorage
extends RefCounted
## Filesystem helpers used for profile, settings and save files.
##
## All paths are Godot paths (`user://...`, `res://...`) so Unicode paths work the
## same on macOS and multilingual Windows without touching OS locale APIs. Writes
## go through a temporary file and are renamed into place, which keeps saves intact
## if the process is interrupted mid-write.


## Creates [param dir_path] (and parents) when it does not exist yet.
static func ensure_dir(dir_path: String) -> void:
	if dir_path == "" or dir_path == "user://" or dir_path == "res://":
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))


## Reads and parses a JSON file. Returns `null` when the file is missing or invalid.
static func read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		VNLog.warn("VNStorage: failed to parse %s: %s" % [path, json.get_error_message()])
		return null
	return json.data


## Atomically writes [param data] as JSON. Returns `true` on success.
static func write_json(path: String, data: Variant, pretty: bool = false) -> bool:
	var text: String = JSON.stringify(data, "\t" if pretty else "")
	return write_text(path, text)


## Atomically writes raw text to [param path]. Returns `true` on success.
static func write_text(path: String, text: String) -> bool:
	var dir_path: String = path.get_base_dir()
	ensure_dir(dir_path)
	var tmp_path: String = path + ".tmp"
	var file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		VNLog.error("VNStorage: cannot open %s for writing (error %d)" % [tmp_path, FileAccess.get_open_error()])
		return false
	file.store_string(text)
	file.close()

	# Rename the temp file over the destination; on Windows an existing destination
	# may block the rename, so remove it and retry once before falling back.
	var abs_tmp: String = ProjectSettings.globalize_path(tmp_path)
	var abs_dst: String = ProjectSettings.globalize_path(path)
	var err: int = DirAccess.rename_absolute(abs_tmp, abs_dst)
	if err != OK:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(abs_dst)
		err = DirAccess.rename_absolute(abs_tmp, abs_dst)
	if err != OK:
		var direct := FileAccess.open(path, FileAccess.WRITE)
		if direct == null:
			VNLog.error("VNStorage: cannot write %s (error %d)" % [path, FileAccess.get_open_error()])
			DirAccess.remove_absolute(abs_tmp)
			return false
		direct.store_string(text)
		direct.close()
		DirAccess.remove_absolute(abs_tmp)
	return true


## Reads a text file, returning [param fallback] when it does not exist.
static func read_text(path: String, fallback: String = "") -> String:
	if not FileAccess.file_exists(path):
		return fallback
	return FileAccess.get_file_as_string(path)


## Deletes a file if it exists. Returns `true` when the file is gone afterwards.
static func remove_file(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return true
	return DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) == OK


## Recursively removes a directory (used by tests to clean isolated user dirs).
static func remove_dir(dir_path: String) -> void:
	var abs_path: String = ProjectSettings.globalize_path(dir_path)
	if not DirAccess.dir_exists_absolute(abs_path):
		return
	var dir := DirAccess.open(abs_path)
	if dir == null:
		return
	for f in dir.get_files():
		DirAccess.remove_absolute(abs_path.path_join(f))
	for d in dir.get_directories():
		remove_dir(abs_path.path_join(d))
	DirAccess.remove_absolute(abs_path)
