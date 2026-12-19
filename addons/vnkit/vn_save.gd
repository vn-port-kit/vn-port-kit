class_name VNSaveStore
extends RefCounted
## Title-agnostic save slot storage: atomic JSON snapshots, metadata and optional
## PNG thumbnails with corrupt-slot isolation.
##
## Supports numbered slots (`0..max_slots`, with slot 0 conventionally autosave)
## and arbitrary named slots (`save_named("quicksave", ...)` for quick saves or
## checkpoints). The stored `state` dictionary is entirely owned by the title.

const SAVE_SCHEMA: int = 1

var user_dir: String = "user://"
var max_slots: int = 100
## When non-empty and [member strict_version] is true, saves from another game
## version are marked `"incompatible"` instead of loading.
var version: String = ""
var strict_version: bool = false
## Optional title-owned save state schema version (`0` = unversioned).
## When `> 0`, saves record `state_version`, newer saves are marked
## `"incompatible"`, and older saves pass through the callback registered via
## [method set_migrator].
var state_version: int = 0

var _save_dir: String = "user://saves"
var _migrator: Callable = Callable()


## Configures save storage location, maximum numbered slot count and optional version check.
func setup(p_user_dir: String, p_max_slots: int = 100, p_version: String = "", p_strict_version: bool = false) -> void:
	user_dir = p_user_dir
	max_slots = maxi(1, p_max_slots)
	version = p_version
	strict_version = p_strict_version
	_save_dir = user_dir.path_join("saves")


## Registers an optional save state migrator / sanitizer callback:
## `func(state: Dictionary, from_state_version: int, meta: Dictionary) -> Variant`.
## Returning a [Dictionary] replaces the loaded `state`; returning `null` marks
## the save `"incompatible"`. When `target_state_version > 0`, the migrator runs
## only for older saves (`saved_state_version < target_state_version`); when `0`,
## it runs on every load.
func set_migrator(migrator: Callable, target_state_version: int = 0) -> void:
	_migrator = migrator
	state_version = maxi(0, target_state_version)


func save_dir() -> String:
	return _save_dir


func slot_ids() -> Array[int]:
	var ids: Array[int] = []
	for i in range(0, max_slots + 1):
		ids.append(i)
	return ids


func is_valid_slot(slot: int) -> bool:
	return slot >= 0 and slot <= max_slots


func save_path(slot: int) -> String:
	return _save_dir.path_join("slot_%d.json" % slot)


func thumb_path(slot: int) -> String:
	return _save_dir.path_join("slot_%d.png" % slot)


func named_save_path(name: String) -> String:
	var key: String = _safe_key(name)
	return _save_dir.path_join("named_%s.json" % key) if key != "" else ""


func named_thumb_path(name: String) -> String:
	var key: String = _safe_key(name)
	return _save_dir.path_join("named_%s.png" % key) if key != "" else ""


## Saves a numbered slot (`0..max_slots`).
func save_slot(slot: int, state: Dictionary, meta: Dictionary = {}, thumbnail: Image = null) -> bool:
	if not is_valid_slot(slot):
		VNLog.warn("VNSaveStore: invalid slot %d" % slot)
		return false
	return _write_record(save_path(slot), thumb_path(slot), slot, state, meta, thumbnail)


## Loads a numbered slot, returning `{}` when empty, corrupt or incompatible.
func load_slot(slot: int) -> Dictionary:
	if not is_valid_slot(slot):
		return {}
	return _read_valid_record(save_path(slot))


## Deletes a numbered slot and its thumbnail.
func delete_slot(slot: int) -> void:
	if not is_valid_slot(slot):
		return
	VNStorage.remove_file(save_path(slot))
	VNStorage.remove_file(thumb_path(slot))


## Saves a named slot (for example `"quicksave"`, `"qsave_1"` or `"clear"`).
func save_named(name: String, state: Dictionary, meta: Dictionary = {}, thumbnail: Image = null) -> bool:
	var key: String = _safe_key(name)
	if key == "":
		VNLog.warn("VNSaveStore: empty named slot key")
		return false
	return _write_record(named_save_path(key), named_thumb_path(key), key, state, meta, thumbnail)


## Loads a named slot, returning `{}` when missing, corrupt or incompatible.
func load_named(name: String) -> Dictionary:
	var key: String = _safe_key(name)
	if key == "":
		return {}
	return _read_valid_record(named_save_path(key))


## Deletes a named slot and its thumbnail.
func delete_named(name: String) -> void:
	var key: String = _safe_key(name)
	if key == "":
		return
	VNStorage.remove_file(named_save_path(key))
	VNStorage.remove_file(named_thumb_path(key))


## Returns `{slot, exists, valid, status, saved_version, saved_at, saved_at_text, meta}`
## where `status` is `"empty"`, `"valid"`, `"incompatible"` or `"corrupt"`.
func slot_info(slot: int) -> Dictionary:
	if not is_valid_slot(slot):
		return _empty_info(slot)
	return _inspect_record(save_path(slot), slot)


## Returns metadata for a named slot in the same shape as [method slot_info].
func named_info(name: String) -> Dictionary:
	var key: String = _safe_key(name)
	if key == "":
		return _empty_info(name)
	return _inspect_record(named_save_path(key), key)


## Returns metadata for every numbered slot in range `start_slot..end_slot` (inclusive).
func list_slots(start_slot: int = 0, end_slot: int = -1) -> Array[Dictionary]:
	var hi: int = max_slots if end_slot < 0 else mini(end_slot, max_slots)
	var lo: int = maxi(0, start_slot)
	var out: Array[Dictionary] = []
	for slot in range(lo, hi + 1):
		out.append(slot_info(slot))
	return out


## Returns the most recently saved valid numbered slot id, or -1 if none exist.
func latest_slot() -> int:
	var best_slot: int = -1
	var best_time: float = -1.0
	for slot in slot_ids():
		if not FileAccess.file_exists(save_path(slot)):
			continue
		var info: Dictionary = slot_info(slot)
		if bool(info["valid"]) and float(info["saved_at"]) > best_time:
			best_time = float(info["saved_at"])
			best_slot = slot
	return best_slot


func has_any() -> bool:
	return latest_slot() >= 0


func load_thumbnail(slot: int) -> Image:
	return _load_image(thumb_path(slot))


func load_thumbnail_texture(slot: int) -> ImageTexture:
	var img: Image = load_thumbnail(slot)
	return ImageTexture.create_from_image(img) if img != null else null


func load_named_thumbnail(name: String) -> Image:
	var path: String = named_thumb_path(name)
	return _load_image(path) if path != "" else null


func load_named_thumbnail_texture(name: String) -> ImageTexture:
	var img: Image = load_named_thumbnail(name)
	return ImageTexture.create_from_image(img) if img != null else null


# --- Internals ---------------------------------------------------------------

func _write_record(path: String, thumb: String, slot_key: Variant, state: Dictionary, meta: Dictionary, thumbnail: Image) -> bool:
	VNStorage.ensure_dir(_save_dir)
	var clean_meta: Dictionary = meta.duplicate(true)
	if version != "":
		clean_meta["version"] = version
	clean_meta["has_thumbnail"] = thumbnail != null
	if thumbnail != null:
		var tmp_thumb: String = thumb + ".tmp"
		var err: int = thumbnail.save_png(tmp_thumb)
		if err == OK:
			err = DirAccess.rename_absolute(
				ProjectSettings.globalize_path(tmp_thumb),
				ProjectSettings.globalize_path(thumb)
			)
		if err != OK:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_thumb))
			clean_meta["has_thumbnail"] = false
			VNLog.warn("VNSaveStore: cannot write thumbnail %s (error %d)" % [thumb, err])
	elif FileAccess.file_exists(thumb):
		VNStorage.remove_file(thumb)
	var record: Dictionary = {
		"schema": SAVE_SCHEMA,
		"saved_at": Time.get_unix_time_from_system(),
		"saved_at_text": Time.get_datetime_string_from_system(false, true),
		"slot": slot_key,
		"meta": clean_meta,
		"state": state.duplicate(true),
	}
	if state_version > 0:
		record["state_version"] = state_version
	return VNStorage.write_json(path, record)


func _read_valid_record(path: String) -> Dictionary:
	var data: Variant = VNStorage.read_json(path)
	if not (data is Dictionary):
		return {}
	var record: Dictionary = data as Dictionary
	if not record.has("state") or not (record["state"] is Dictionary):
		return {}
	var meta: Variant = record.get("meta", {})
	if not (meta is Dictionary):
		return {}
	if record.has("schema") and not _is_number(record["schema"]):
		return {}
	if record.has("state_version") and not _is_number(record["state_version"]):
		return {}
	if _is_version_mismatch(meta as Dictionary):
		return {}
	return _migrate(record)


func _inspect_record(path: String, slot_key: Variant) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _empty_info(slot_key)
	var raw: Variant = VNStorage.read_json(path)
	if not (raw is Dictionary):
		return _status_info(slot_key, "corrupt", "", 0.0, "", {})
	var d: Dictionary = raw as Dictionary
	if not d.has("state") or not (d["state"] is Dictionary) or not (d.get("meta", {}) is Dictionary):
		return _status_info(slot_key, "corrupt", "", 0.0, "", {})
	if d.has("saved_at") and not _is_number(d["saved_at"]):
		return _status_info(slot_key, "corrupt", "", 0.0, "", {})
	if d.has("schema") and not _is_number(d["schema"]):
		return _status_info(slot_key, "corrupt", "", 0.0, "", {})
	if d.has("state_version") and not _is_number(d["state_version"]):
		return _status_info(slot_key, "corrupt", "", 0.0, "", {})
	if d.has("saved_at_text") and not (d["saved_at_text"] is String):
		return _status_info(slot_key, "corrupt", "", 0.0, "", {})
	var meta: Dictionary = d.get("meta", {}) as Dictionary
	var saved_version: String = str(meta.get("version", ""))
	var saved_at: float = float(d.get("saved_at", 0.0))
	var saved_at_text: String = str(d.get("saved_at_text", ""))
	var schema: int = int(d.get("schema", 1))
	if schema > SAVE_SCHEMA or _is_version_mismatch(meta):
		return _status_info(slot_key, "incompatible", saved_version, saved_at, saved_at_text, meta)
	var migrated: Dictionary = _migrate(d)
	if migrated.is_empty():
		return _status_info(slot_key, "incompatible", saved_version, saved_at, saved_at_text, meta)
	return {
		"slot": slot_key,
		"exists": true,
		"valid": true,
		"status": "valid",
		"saved_version": saved_version,
		"state_version": int(migrated.get("state_version", 0)),
		"saved_at": saved_at,
		"saved_at_text": saved_at_text,
		"meta": migrated.get("meta", meta) if migrated.get("meta") is Dictionary else meta,
	}


func _is_version_mismatch(meta: Dictionary) -> bool:
	return strict_version and version != "" and str(meta.get("version", "")) != version


static func _is_number(value: Variant) -> bool:
	var t: int = typeof(value)
	return t == TYPE_INT or t == TYPE_FLOAT


func _migrate(record: Dictionary) -> Dictionary:
	var schema: int = int(record.get("schema", 1))
	if schema > SAVE_SCHEMA:
		return {}
	var saved_state_version: int = int(record.get("state_version", 0))
	if state_version > 0 and saved_state_version > state_version:
		return {}
	if _migrator.is_valid() and (state_version <= 0 or saved_state_version < state_version):
		var meta_copy: Dictionary = (record.get("meta", {}) as Dictionary).duplicate(true)
		var state_copy: Dictionary = (record["state"] as Dictionary).duplicate(true)
		var migrated_state: Variant = _migrator.call(state_copy, saved_state_version, meta_copy)
		if not (migrated_state is Dictionary):
			return {}
		record["state"] = migrated_state
	if state_version > 0:
		record["state_version"] = state_version
	record["schema"] = SAVE_SCHEMA
	return record


static func _empty_info(slot_key: Variant) -> Dictionary:
	return {
		"slot": slot_key, "exists": false, "valid": false, "status": "empty",
		"saved_version": "", "saved_at": 0.0, "saved_at_text": "", "meta": {},
	}


static func _status_info(slot_key: Variant, status: String, saved_version: String, saved_at: float, saved_at_text: String, meta: Dictionary) -> Dictionary:
	return {
		"slot": slot_key, "exists": true, "valid": false, "status": status,
		"saved_version": saved_version, "saved_at": saved_at, "saved_at_text": saved_at_text, "meta": meta,
	}


static func _load_image(path: String) -> Image:
	if not FileAccess.file_exists(path):
		return null
	var img := Image.new()
	return img if img.load(path) == OK else null


static func _safe_key(name: String) -> String:
	var out: String = ""
	for i in range(name.length()):
		var c: String = name[i]
		if (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9") or c in ["_", "-"]:
			out += c
	return out
