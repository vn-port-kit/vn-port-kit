class_name VNSaveService
extends RefCounted
## Save slot storage: JSON state snapshots, metadata and optional PNG thumbnails.
##
## Slot `0` is reserved for autosave; slots `1..max_slots` are regular player slots.
## Each slot lives in its own file (`<user_dir>/saves/slot_<n>.json`) so a corrupt
## save can never take down the others.

const SAVE_SCHEMA: int = 1

## Directory that contains the `saves/` folder (usually `user://`).
var user_dir: String = "user://"
## Number of regular slots (slot 0 is autosave).
var max_slots: int = 12

var _save_dir: String = ""
var _version: String = ""


## Configures storage location and slot count.
func setup(p_user_dir: String, p_max_slots: int, version: String = "") -> void:
	_version = version
	user_dir = p_user_dir
	max_slots = maxi(1, p_max_slots)
	_save_dir = user_dir.path_join("saves")


## Directory that holds the save files.
func save_dir() -> String:
	return _save_dir


## All slot ids in display order: autosave (0) followed by regular slots.
func slot_ids() -> Array[int]:
	var ids: Array[int] = []
	for i in range(0, max_slots + 1):
		ids.append(i)
	return ids


## Path of the JSON file for [param slot].
func save_path(slot: int) -> String:
	return _save_dir.path_join("slot_%d.json" % slot)


## Path of the thumbnail PNG for [param slot].
func thumb_path(slot: int) -> String:
	return _save_dir.path_join("slot_%d.png" % slot)


## Returns `true` for slot ids in `0..max_slots`.
func is_valid_slot(slot: int) -> bool:
	return slot >= 0 and slot <= max_slots


## Saves [param state_dict] into [param slot].
##
## [param meta] may contain `chapter` (text id), `chapter_title`, `preview`,
## `speaker_name`, `title`, `version`, `locale` and `playtime`. [param thumbnail] is
## an optional screenshot stored as PNG next to the save file.
func save_slot(slot: int, state_dict: Dictionary, meta: Dictionary = {}, thumbnail: Image = null) -> bool:
	if not is_valid_slot(slot):
		VNLog.warn("VNSaveService: invalid slot %d" % slot)
		return false
	VNStorage.ensure_dir(_save_dir)
	var clean_meta: Dictionary = meta.duplicate(true)
	if _version != "":
		clean_meta["version"] = _version
	clean_meta["has_thumbnail"] = thumbnail != null
	if thumbnail != null:
		var err: int = thumbnail.save_png(thumb_path(slot))
		if err != OK:
			clean_meta["has_thumbnail"] = false
			VNLog.warn("VNSaveService: cannot write thumbnail for slot %d (error %d)" % [slot, err])
	elif FileAccess.file_exists(thumb_path(slot)):
		# Drop a stale thumbnail from a previous save in this slot.
		VNStorage.remove_file(thumb_path(slot))
	var record: Dictionary = {
		"schema": SAVE_SCHEMA,
		"saved_at": Time.get_unix_time_from_system(),
		"saved_at_text": Time.get_datetime_string_from_system(false, true),
		"slot": slot,
		"meta": clean_meta,
		"state": state_dict.duplicate(true),
	}
	return VNStorage.write_json(save_path(slot), record)


## Loads the raw record for [param slot]. Returns an empty dictionary when the slot
## is empty, corrupt or has an unsupported schema.
func load_slot(slot: int) -> Dictionary:
	if not is_valid_slot(slot):
		return {}
	var data: Variant = VNStorage.read_json(save_path(slot))
	if not (data is Dictionary):
		return {}
	var record: Dictionary = data
	if not record.has("state") or not (record["state"] is Dictionary):
		return {}
	var meta: Variant = record.get("meta", {})
	if not (meta is Dictionary) or (_version != "" and meta.get("version", _version) != _version):
		return {}
	return _migrate(record)


## Deletes save and thumbnail for [param slot].
func delete_slot(slot: int) -> void:
	if not is_valid_slot(slot):
		return
	VNStorage.remove_file(save_path(slot))
	VNStorage.remove_file(thumb_path(slot))


## Returns metadata for every slot in display order. Each entry is
## `{slot, exists, valid, saved_at, meta}`.
func list_slots() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for slot in slot_ids():
		out.append(slot_info(slot))
	return out


## Returns `{slot, exists, valid, status, saved_version, saved_at, saved_at_text, meta}` for one slot.
## `status` is `"empty"`, `"valid"`, `"incompatible"` or `"corrupt"`.
func slot_info(slot: int) -> Dictionary:
	var exists: bool = is_valid_slot(slot) and FileAccess.file_exists(save_path(slot))
	if not exists:
		return {
			"slot": slot, "exists": false, "valid": false, "status": "empty",
			"saved_version": "", "saved_at": 0.0, "saved_at_text": "", "meta": {},
		}
	var raw: Variant = VNStorage.read_json(save_path(slot))
	if not (raw is Dictionary):
		return {
			"slot": slot, "exists": true, "valid": false, "status": "corrupt",
			"saved_version": "", "saved_at": 0.0, "saved_at_text": "", "meta": {},
		}
	var raw_dict: Dictionary = raw as Dictionary
	if not raw_dict.has("state") or not (raw_dict["state"] is Dictionary) or not (raw_dict.get("meta", {}) is Dictionary):
		return {
			"slot": slot, "exists": true, "valid": false, "status": "corrupt",
			"saved_version": "", "saved_at": 0.0, "saved_at_text": "", "meta": {},
		}
	var raw_meta: Dictionary = raw_dict.get("meta", {}) as Dictionary
	var saved_version: String = str(raw_meta.get("version", ""))
	var schema: int = int(raw_dict.get("schema", 1))
	if schema > SAVE_SCHEMA or (_version != "" and raw_meta.get("version", _version) != _version):
		return {
			"slot": slot, "exists": true, "valid": false, "status": "incompatible",
			"saved_version": saved_version, "saved_at": float(raw_dict.get("saved_at", 0.0)),
			"saved_at_text": str(raw_dict.get("saved_at_text", "")), "meta": raw_meta,
		}
	var record: Dictionary = _migrate(raw_dict)
	if record.is_empty():
		return {
			"slot": slot, "exists": true, "valid": false, "status": "incompatible",
			"saved_version": saved_version, "saved_at": float(raw_dict.get("saved_at", 0.0)),
			"saved_at_text": str(raw_dict.get("saved_at_text", "")), "meta": raw_meta,
		}
	var meta: Dictionary = record.get("meta", {}) if record.get("meta") is Dictionary else {}
	return {
		"slot": slot,
		"exists": true,
		"valid": true,
		"status": "valid",
		"saved_version": saved_version,
		"saved_at": float(record.get("saved_at", 0.0)),
		"saved_at_text": str(record.get("saved_at_text", "")),
		"meta": meta,
	}


## Returns the slot id of the most recently saved valid slot, or -1 when none exists.
func latest_slot() -> int:
	var best_slot: int = -1
	var best_time: float = -1.0
	for slot in slot_ids():
		var info: Dictionary = slot_info(slot)
		if bool(info["valid"]) and float(info["saved_at"]) > best_time:
			best_time = float(info["saved_at"])
			best_slot = slot
	return best_slot


## Returns `true` when at least one valid save exists.
func has_any() -> bool:
	return latest_slot() >= 0


## Loads the thumbnail image for [param slot], or `null` when none exists.
func load_thumbnail(slot: int) -> Image:
	var path: String = thumb_path(slot)
	if not FileAccess.file_exists(path):
		return null
	var img := Image.new()
	if img.load(path) != OK:
		return null
	return img


## Returns the thumbnail texture for [param slot] (for UI grids), or `null`.
func load_thumbnail_texture(slot: int) -> ImageTexture:
	var img: Image = load_thumbnail(slot)
	if img == null:
		return null
	return ImageTexture.create_from_image(img)


# --- Schema migration --------------------------------------------------------

func _migrate(record: Dictionary) -> Dictionary:
	var schema: int = int(record.get("schema", 1))
	# Future migrations chain here, e.g.:
	# if schema < 2: record = _migrate_1_to_2(record); schema = 2
	if schema > SAVE_SCHEMA:
		return {}
	record["schema"] = SAVE_SCHEMA
	return record
