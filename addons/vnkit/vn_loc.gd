class_name VNLocalization
extends RefCounted
## Flat JSON locale tables (`<text_dir>/<locale>.json`) with fallback chain,
## live locale switching and `__var.<key>` default variable indexing.

signal locale_changed(locale: String)

var _tables: Dictionary = {}        # locale -> Dictionary[String, String]
var _variables: Dictionary = {}     # locale -> Dictionary[String, Variant] (__var.* keys)
var _locales: PackedStringArray = PackedStringArray()
var _default_locale: String = "ja"
var _locale: String = "ja"
var _text_dir: String = ""
var _ui_dir: String = "res://game/assets/ui"
var _missing: Dictionary = {}


## Loads locale JSON tables from [param text_dir] (for example `res://game/data/text`).
## If [param locales] is empty, discovers every `*.json` file in [param text_dir].
func setup(text_dir: String, locales: PackedStringArray = PackedStringArray(), default_locale: String = "") -> void:
	_text_dir = text_dir
	_locales = locales.duplicate()
	if _locales.is_empty():
		_locales = _discover_locales(text_dir)
	if _locales.is_empty():
		_locales = PackedStringArray(["ja"])
	_default_locale = default_locale if (default_locale != "" and default_locale in _locales) else _locales[0]
	_locale = _default_locale
	reload()


## Reloads all configured locale tables from disk.
func reload() -> void:
	_tables.clear()
	_variables.clear()
	_missing.clear()
	for loc in _locales:
		var path: String = _text_dir.path_join(loc + ".json")
		if not FileAccess.file_exists(path):
			VNLog.warn("VNLocalization: missing text table %s" % path)
			continue
		var json := JSON.new()
		if json.parse(FileAccess.get_file_as_string(path)) != OK or not (json.data is Dictionary):
			VNLog.error("VNLocalization: cannot parse %s: %s" % [path, json.get_error_message()])
			continue
		var raw: Dictionary = json.data as Dictionary
		_tables[loc] = raw
		var defaults: Dictionary = {}
		for key in raw:
			var ks: String = str(key)
			if ks.begins_with("__var."):
				defaults[ks.substr(6)] = raw[key]
		_variables[loc] = defaults
	if not _locale in _locales:
		_locale = _default_locale


func available_locales() -> PackedStringArray:
	return _locales


func get_locale() -> String:
	return _locale


func default_locale() -> String:
	return _default_locale


func set_locale(loc: String) -> bool:
	if not loc in _locales:
		return false
	if loc == _locale:
		return true
	_locale = loc
	locale_changed.emit(loc)
	return true


## Resolves [param text_id] in [param loc] (or active locale) with fallback to
## [method default_locale] and the first configured locale.
func text(text_id: String, loc: String = "") -> String:
	var wanted: String = loc if loc != "" else _locale
	for candidate in _fallback_chain(wanted):
		if _tables.has(candidate) and (_tables[candidate] as Dictionary).has(text_id):
			return str((_tables[candidate] as Dictionary)[text_id])
	_missing[text_id] = true
	return "[%s]" % text_id


func has(text_id: String, loc: String = "") -> bool:
	var wanted: String = loc if loc != "" else _locale
	for candidate in _fallback_chain(wanted):
		if _tables.has(candidate) and (_tables[candidate] as Dictionary).has(text_id):
			return true
	return false


func default_var(var_name: String, fallback: Variant = "") -> Variant:
	var key: String = "__var." + var_name
	for candidate in _fallback_chain(_locale):
		if _tables.has(candidate) and (_tables[candidate] as Dictionary).has(key):
			return (_tables[candidate] as Dictionary)[key]
	return fallback


func var_defaults() -> Dictionary:
	var out: Dictionary = {}
	var chain: PackedStringArray = _fallback_chain(_locale)
	for i in range(chain.size() - 1, -1, -1):
		var candidate: String = chain[i]
		if _variables.has(candidate):
			out.merge(_variables[candidate] as Dictionary, true)
	return out


func missing_ids() -> PackedStringArray:
	var ids: PackedStringArray = PackedStringArray(_missing.keys())
	ids.sort()
	return ids


func clear_missing() -> void:
	_missing.clear()


func table(loc: String) -> Dictionary:
	if _tables.has(loc):
		return (_tables[loc] as Dictionary).duplicate(true)
	return {}


# --- Localized UI / asset resolution -----------------------------------------

## Sets the default root directory used by [method resolve_asset] and [method load_texture]
## (default `"res://game/assets/ui"`).
func setup_ui_assets(ui_dir: String) -> void:
	_ui_dir = ui_dir.trim_suffix("/")


## Resolves a localized asset path using the active locale fallback chain:
## `<base_dir>/<locale>/<rel_path>` -> `<base_dir>/<default_locale>/<rel_path>` -> `<base_dir>/<rel_path>`.
## Uses `ResourceLoader.exists()` for `res://` paths so imported textures work in exported `.pck` builds.
func resolve_asset(rel_path: String, loc: String = "", base_dir: String = "") -> String:
	var root: String = (base_dir if base_dir != "" else _ui_dir).trim_suffix("/")
	var rel: String = rel_path.strip_edges()
	if rel == "":
		return ""
	if root != "" and rel.begins_with(root + "/"):
		rel = rel.substr(root.length() + 1)
	rel = rel.trim_prefix("/")
	if rel == "":
		return ""

	var wanted: String = loc if loc != "" else _locale
	for candidate in _fallback_chain(wanted):
		var localized_path: String = root.path_join(candidate).path_join(rel)
		if _asset_exists(localized_path):
			return localized_path
	var base_path: String = root.path_join(rel)
	if _asset_exists(base_path):
		return base_path
	return ""


## Returns `true` when [param rel_path] resolves to an existing localized or base asset.
func has_asset(rel_path: String, loc: String = "", base_dir: String = "") -> bool:
	return resolve_asset(rel_path, loc, base_dir) != ""


## Loads a localized [Texture2D] via [method resolve_asset], returning `null` if missing.
func load_texture(rel_path: String, loc: String = "", base_dir: String = "") -> Texture2D:
	var path: String = resolve_asset(rel_path, loc, base_dir)
	if path == "":
		return null
	if path.begins_with("res://") and ResourceLoader.exists(path):
		return ResourceLoader.load(path) as Texture2D
	if FileAccess.file_exists(path):
		var img := Image.new()
		if img.load(ProjectSettings.globalize_path(path)) == OK and not img.is_empty():
			return ImageTexture.create_from_image(img)
	return null


static func _asset_exists(path: String) -> bool:
	if path.begins_with("res://"):
		return ResourceLoader.exists(path) or FileAccess.file_exists(path)
	return FileAccess.file_exists(path)


func _fallback_chain(wanted: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for candidate in [wanted, _default_locale, _locales[0] if not _locales.is_empty() else ""]:
		if candidate != "" and not candidate in out:
			out.append(candidate)
	return out


static func _discover_locales(dir_path: String) -> PackedStringArray:
	var found: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir != null:
		for f in dir.get_files():
			if f.ends_with(".json"):
				found.append(f.get_basename())
	found.sort()
	return PackedStringArray(found)
