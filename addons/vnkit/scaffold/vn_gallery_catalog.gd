class_name VNGalleryCatalog
extends RefCounted
## Opt-in data model for VN gallery & extras screens:
## CG groups with diff variants, scene replays, BGM tracks, and movies.
##
## Integrates directly with [VNProfile] unlock categories (`"cg"`, `"scene"`,
## `"bgm"`, `"movie"`) and supports pagination + localized title/description keys.

var cg_groups: Array[Dictionary] = []
var scenes: Array[Dictionary] = []
var bgm_tracks: Array[Dictionary] = []
var movies: Array[Dictionary] = []


func clear() -> void:
	cg_groups.clear()
	scenes.clear()
	bgm_tracks.clear()
	movies.clear()


## Registers a CG group containing one or more variant unlock IDs (e.g. expressions/diffs).
func add_cg_group(
	id: String,
	variants: PackedStringArray,
	title_key: String = "",
	desc_key: String = "",
	thumb: String = "",
	extra: Dictionary = {},
) -> void:
	cg_groups.append({
		"id": id,
		"variants": variants,
		"title_key": title_key,
		"desc_key": desc_key,
		"thumb": thumb,
		"extra": extra.duplicate(true),
	})


func add_scene(
	id: String,
	entry_point: String,
	title_key: String = "",
	desc_key: String = "",
	thumb: String = "",
	extra: Dictionary = {},
) -> void:
	scenes.append({
		"id": id,
		"entry_point": entry_point,
		"title_key": title_key,
		"desc_key": desc_key,
		"thumb": thumb,
		"extra": extra.duplicate(true),
	})


func add_bgm(id: String, asset_path: String, title_key: String = "", extra: Dictionary = {}) -> void:
	bgm_tracks.append({
		"id": id,
		"asset_path": asset_path,
		"title_key": title_key,
		"extra": extra.duplicate(true),
	})


func add_movie(id: String, asset_path: String, title_key: String = "", thumb: String = "", extra: Dictionary = {}) -> void:
	movies.append({
		"id": id,
		"asset_path": asset_path,
		"title_key": title_key,
		"thumb": thumb,
		"extra": extra.duplicate(true),
	})


## Bulk-loads catalog definitions from a JSON-parsed Dictionary (`cg_groups`, `scenes`, `bgm`, `movies`).
func load_from_dict(data: Dictionary) -> void:
	clear()
	for entry_v in data.get("cg_groups", []):
		if entry_v is Dictionary:
			var d: Dictionary = entry_v as Dictionary
			var vars_arr: PackedStringArray = PackedStringArray()
			for v in d.get("variants", []):
				vars_arr.append(str(v))
			add_cg_group(
				str(d.get("id", "")),
				vars_arr,
				str(d.get("title_key", "")),
				str(d.get("desc_key", "")),
				str(d.get("thumb", "")),
				d.get("extra", {}) as Dictionary if d.get("extra", null) is Dictionary else {},
			)
	for entry_v in data.get("scenes", []):
		if entry_v is Dictionary:
			var d: Dictionary = entry_v as Dictionary
			add_scene(
				str(d.get("id", "")),
				str(d.get("entry_point", "")),
				str(d.get("title_key", "")),
				str(d.get("desc_key", "")),
				str(d.get("thumb", "")),
				d.get("extra", {}) as Dictionary if d.get("extra", null) is Dictionary else {},
			)
	for entry_v in data.get("bgm", []):
		if entry_v is Dictionary:
			var d: Dictionary = entry_v as Dictionary
			add_bgm(
				str(d.get("id", "")),
				str(d.get("asset_path", "")),
				str(d.get("title_key", "")),
				d.get("extra", {}) as Dictionary if d.get("extra", null) is Dictionary else {},
			)
	for entry_v in data.get("movies", []):
		if entry_v is Dictionary:
			var d: Dictionary = entry_v as Dictionary
			add_movie(
				str(d.get("id", "")),
				str(d.get("asset_path", "")),
				str(d.get("title_key", "")),
				str(d.get("thumb", "")),
				d.get("extra", {}) as Dictionary if d.get("extra", null) is Dictionary else {},
			)


func is_cg_group_unlocked(profile: VNProfile, group_id: String, category: String = "cg") -> bool:
	return not unlocked_cg_variants(profile, group_id, category).is_empty()


func unlocked_cg_variants(profile: VNProfile, group_id: String, category: String = "cg") -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if profile == null:
		return out
	for g in cg_groups:
		if str(g.get("id", "")) != group_id:
			continue
		var variants: PackedStringArray = g.get("variants", PackedStringArray()) as PackedStringArray
		for v in variants:
			if profile.is_unlocked(category, v):
				out.append(v)
		break
	return out


func cg_progress(profile: VNProfile, category: String = "cg") -> Dictionary:
	var unlocked_groups: int = 0
	var unlocked_vars: int = 0
	var total_vars: int = 0
	for g in cg_groups:
		var variants: PackedStringArray = g.get("variants", PackedStringArray()) as PackedStringArray
		total_vars += variants.size()
		var group_has: bool = false
		if profile != null:
			for v in variants:
				if profile.is_unlocked(category, v):
					unlocked_vars += 1
					group_has = true
		if group_has:
			unlocked_groups += 1
	return {
		"unlocked_groups": unlocked_groups,
		"total_groups": cg_groups.size(),
		"unlocked_variants": unlocked_vars,
		"total_variants": total_vars,
	}


func category_progress(profile: VNProfile, kind: String, profile_category: String = "") -> Dictionary:
	var items: Array[Dictionary] = _items_for(kind)
	var cat: String = profile_category if profile_category != "" else kind
	var unlocked_count: int = 0
	if profile != null:
		for item in items:
			if profile.is_unlocked(cat, str(item.get("id", ""))):
				unlocked_count += 1
	return {"unlocked": unlocked_count, "total": items.size()}


func page_count(kind: String, per_page: int) -> int:
	if per_page <= 0:
		return 1
	var total: int = _items_for(kind).size()
	return maxi(1, int(ceil(float(total) / float(per_page))))


func page_items(kind: String, page: int, per_page: int) -> Array[Dictionary]:
	var items: Array[Dictionary] = _items_for(kind)
	if per_page <= 0:
		return items.duplicate()
	var safe_page: int = clampi(page, 0, page_count(kind, per_page) - 1)
	var start: int = safe_page * per_page
	var end: int = mini(items.size(), start + per_page)
	var out: Array[Dictionary] = []
	for i in range(start, end):
		out.append(items[i])
	return out


func _items_for(kind: String) -> Array[Dictionary]:
	match kind:
		"cg", "cg_groups":
			return cg_groups
		"scene", "scenes":
			return scenes
		"bgm", "bgm_tracks":
			return bgm_tracks
		"movie", "movies":
			return movies
		_:
			return []
