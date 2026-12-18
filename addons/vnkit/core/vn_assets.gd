class_name VNAssetResolver
extends RefCounted
## Resolves logical asset keys to Godot resources using `<data_root>/manifest.json`.
##
## Adapters emit the manifest with logical keys such as `bg/classroom_day`,
## `char/alice/smile`, `bgm/theme` or `se/click` mapped to paths relative to
## [member asset_root]. The runtime and UI only ever use logical keys, which keeps
## game code free of original file names, case issues and Unicode normalisation
## problems on macOS. Missing assets resolve to `null` (and are recorded in
## [member missing_keys]) so a port can boot before every asset is mapped.

## Root folder prepended to relative manifest paths.
var asset_root: String = "res://game/assets"
## Parsed manifest with `images`, `audio` and `movies` dictionaries.
var manifest: Dictionary = {"version": 1, "images": {}, "audio": {}, "movies": {}}
## Logical keys that failed to resolve.
var missing_keys: Dictionary = {}



## Loads `<data_root>/manifest.json`. Returns `false` when it is missing or invalid.
func load_manifest(data_root: String) -> bool:
	var path: String = data_root.path_join("manifest.json")
	var data: Variant = VNStorage.read_json(path)
	if not (data is Dictionary):
		VNLog.warn("VNAssetResolver: no usable manifest at %s" % path)
		return false
	manifest = {"version": int((data as Dictionary).get("version", 1))}
	for section in ["images", "audio", "movies"]:
		var raw: Variant = (data as Dictionary).get(section, {})
		manifest[section] = (raw as Dictionary).duplicate() if raw is Dictionary else {}
	return true


## Resolves the resource path for a logical [param key] in [param section].
## Returns an empty string when the key is unknown.
func path_for(section: String, key: String) -> String:
	if not manifest.has(section) or not (manifest[section] is Dictionary):
		return ""
	var rel: String = str((manifest[section] as Dictionary).get(key, ""))
	if rel == "":
		return ""
	if rel.begins_with("res://") or rel.begins_with("user://"):
		return rel
	return asset_root.path_join(rel)


## Returns `true` when [param key] exists in the manifest's [param section].
func has_key(section: String, key: String) -> bool:
	return path_for(section, key) != ""


## Loads the texture for a logical image key, or `null` when missing.
func image(key: String) -> Texture2D:
	return _load("images", key) as Texture2D


## Loads the audio stream for a logical audio key, or `null` when missing.
func audio(key: String) -> AudioStream:
	return _load("audio", key) as AudioStream


## Loads the video stream for a logical movie key, or `null` when missing.
func movie(key: String) -> VideoStream:
	return _load("movies", key) as VideoStream


## Sorted logical keys of [param section], optionally filtered by [param prefix].
func keys(section: String, prefix: String = "") -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if not manifest.has(section) or not (manifest[section] is Dictionary):
		return out
	for key in (manifest[section] as Dictionary).keys():
		var k: String = str(key)
		if prefix == "" or k.begins_with(prefix):
			out.append(k)
	out.sort()
	return out


## ResourceLoader reuses live resources. Keep no strong references to old voices or scenes.
func clear_cache() -> void:
	missing_keys.clear()


func _load(section: String, key: String) -> Resource:
	var path: String = path_for(section, key)
	if path == "":
		missing_keys[key] = true
		return null
	if not ResourceLoader.exists(path):
		missing_keys[key] = true
		return null
	var res: Resource = ResourceLoader.load(path)
	if res == null or (section == "images" and not res is Texture2D) or (section == "audio" and not res is AudioStream) or (section == "movies" and not res is VideoStream):
		missing_keys[key] = true
		return null
	return res
