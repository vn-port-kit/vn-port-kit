class_name VNLocalization
extends RefCounted
## Locale tables, speaker display names and translation fallback for a title.
##
## Text tables live in `<data_root>/text/<locale>.json` as flat `{id: markup}` maps.
## Lookup falls back from the active locale to the title's default locale and finally
## to Japanese, so partially translated titles still boot cleanly.

## Emitted after [method set_locale] switched to another locale.
signal locale_changed(locale: String)

var _tables: Dictionary = {}          # locale -> Dictionary[String, String]
var _variables: Dictionary = {}       # only __var.* keys, indexed once per reload
var _characters: Dictionary = {}      # character id -> {locale: name, color: "#hex"}
var _locales: PackedStringArray = PackedStringArray()
var _default_locale: String = "ja"
var _locale: String = "ja"
var _text_dir: String = ""
var _missing: Dictionary = {}         # text_id -> true


## Configures the service from [param config] and loads every available table.
func setup(config: VNConfig, data_root: String) -> void:
	_characters = config.characters if config != null else {}
	_locales = config.locales if config != null else PackedStringArray(["ja"])
	if _locales.is_empty():
		_locales = PackedStringArray(["ja"])
	_default_locale = config.default_locale if config != null else "ja"
	if not _default_locale in _locales:
		_default_locale = _locales[0]
	_text_dir = data_root.path_join("text")
	_locale = _default_locale
	reload()


## (Re)loads all locale tables from disk, keeping the active locale when possible.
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
		_tables[loc] = json.data
		var defaults: Dictionary = {}
		for key in json.data:
			if str(key).begins_with("__var."):
				defaults[str(key).substr(6)] = json.data[key]
		_variables[loc] = defaults
	if not _locale in _locales:
		_locale = _default_locale


## Locales configured for this title.
func available_locales() -> PackedStringArray:
	return _locales


## Currently active locale.
func get_locale() -> String:
	return _locale


## Default locale used as translation fallback.
func default_locale() -> String:
	return _default_locale


## Switches the active locale. Returns `false` when [param loc] is not configured.
func set_locale(loc: String) -> bool:
	if not loc in _locales:
		return false
	if loc == _locale:
		return true
	_locale = loc
	locale_changed.emit(loc)
	return true


## Returns the markup for [param text_id] in [param loc] (or the active locale),
## falling back through the default locale and Japanese.
func text(text_id: String, loc: String = "") -> String:
	var wanted: String = loc if loc != "" else _locale
	for candidate in [wanted, _default_locale, "ja"]:
		if _tables.has(candidate) and _tables[candidate].has(text_id):
			return str(_tables[candidate][text_id])
	_missing[text_id] = true
	return "[%s]" % text_id


## Returns `true` when [param text_id] exists in any fallback table.
func has(text_id: String, loc: String = "") -> bool:
	var wanted: String = loc if loc != "" else _locale
	for candidate in [wanted, _default_locale, "ja"]:
		if _tables.has(candidate) and _tables[candidate].has(text_id):
			return true
	return false


## Returns the localised display name for a character id (empty for narration).
func speaker_name(char_id: String, loc: String = "") -> String:
	if char_id == "":
		return ""
	var wanted: String = loc if loc != "" else _locale
	if _characters.has(char_id) and _characters[char_id] is Dictionary:
		var entry: Dictionary = _characters[char_id]
		for candidate in [wanted, _default_locale, "ja"]:
			if entry.has(candidate) and str(entry[candidate]) != "":
				return str(entry[candidate])
	return char_id


## Returns the nameplate colour configured for a character.
func speaker_color(char_id: String) -> Color:
	if _characters.has(char_id) and _characters[char_id] is Dictionary:
		var entry: Dictionary = _characters[char_id]
		if entry.has("color"):
			return Color.from_string(str(entry["color"]), Color("#ffd27d"))
	return Color("#ffd27d")


## Returns a text variable's default value from the active locale (`__var.<name>`),
## or [param fallback] when no table defines it.
func default_var(var_name: String, fallback: Variant = "") -> Variant:
	var key: String = "__var." + var_name
	for candidate in [_locale, _default_locale, "ja"]:
		if _tables.has(candidate) and _tables[candidate].has(key):
			return _tables[candidate][key]
	return fallback


## Returns every `__var.<key>` default from the locale fallback chain. Values from
## the active locale win over the default locale and Japanese.
func var_defaults() -> Dictionary:
	var out: Dictionary = {}
	for candidate in ["ja", _default_locale, _locale]:
		if _variables.has(candidate):
			out.merge(_variables[candidate], true)
	return out


## Ids requested through [method text] that were missing from every table.
func missing_ids() -> PackedStringArray:
	var ids: PackedStringArray = PackedStringArray(_missing.keys())
	ids.sort()
	return ids


## Returns a copy of the raw table for [param loc] (for tools and tests).
func table(loc: String) -> Dictionary:
	if _tables.has(loc):
		return (_tables[loc] as Dictionary).duplicate(true)
	return {}
