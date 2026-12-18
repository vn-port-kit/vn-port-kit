class_name VNSettings
extends RefCounted
## Player-facing settings (text speed, volumes, auto/skip behaviour, language).
##
## Values are validated and clamped in [method set_value]; unknown keys are ignored.
## Persistence is handled by [VNProfile].

## Emitted when a value actually changed. The key is the setting name.
signal changed(key: String)

## Default values for every setting. Titles can adjust defaults through [VNConfig].
const DEFAULTS: Dictionary = {
	"locale": "",
	"text_speed": 45.0,
	"auto_delay": 1.4,
	"skip_unread": false,
	"skip_speed": 0.04,
	"stop_voice_on_advance": true,
	"master_volume": 1.0,
	"bgm_volume": 0.8,
	"se_volume": 0.9,
	"voice_volume": 1.0,
	"fullscreen": false,
}

## Valid range for the `text_speed` setting (characters per second).
const TEXT_SPEED_MAX: float = 300.0
## Valid range for the `auto_delay` setting (seconds).
const AUTO_DELAY_MAX: float = 10.0

var _values: Dictionary = {}
var _loaded_keys: Dictionary = {}


func _init() -> void:
	_values = DEFAULTS.duplicate(true)


## Returns the current value of [param key] (or [param fallback] for unknown keys).
func get_value(key: String, fallback: Variant = null) -> Variant:
	if _values.has(key):
		return _values[key]
	return fallback


## Sets [param key] after clamping/validating [param value]. Emits [signal changed]
## only when the stored value differs.
func set_value(key: String, value: Variant) -> void:
	if not DEFAULTS.has(key):
		VNLog.warn("VNSettings: unknown setting '%s'" % key)
		return
	var clean: Variant = _sanitize(key, value)
	if _values.has(key) and typeof(_values[key]) == typeof(clean) and _values[key] == clean:
		return
	_values[key] = clean
	_loaded_keys[key] = true
	changed.emit(key)


## Restores every value to its built-in default, keeping the object identity so
## existing signal connections (profile persistence, locale switching) stay intact.
func reset_to_defaults() -> void:
	_values = DEFAULTS.duplicate(true)
	_loaded_keys.clear()
	changed.emit("")


## Returns a copy of all current values.
func to_dict() -> Dictionary:
	return _values.duplicate(true)


## Loads values from [param data], keeping defaults for missing or invalid entries.
## Keys present in [param data] are remembered so [method apply_config_defaults]
## does not override explicit player choices.
func from_dict(data: Dictionary) -> void:
	for key in DEFAULTS:
		if data.has(key):
			_values[key] = _sanitize(key, data[key])
			_loaded_keys[key] = true


## Applies title-specific defaults from [param config] for values the player has
## not stored yet (or when the stored locale is no longer offered by the title).
func apply_config_defaults(config: VNConfig) -> void:
	if config == null:
		return
	if not _loaded_keys.has("locale") or not str(_values.get("locale", "")) in config.locales:
		_values["locale"] = config.default_locale
	if not _loaded_keys.has("text_speed"):
		_values["text_speed"] = clampf(config.text_speed_cps, 0.0, TEXT_SPEED_MAX)
	if not _loaded_keys.has("auto_delay"):
		_values["auto_delay"] = clampf(config.auto_delay_sec, 0.0, AUTO_DELAY_MAX)


func _sanitize(key: String, value: Variant) -> Variant:
	match key:
		"locale":
			return str(value)
		"text_speed":
			return clampf(float(value), 0.0, TEXT_SPEED_MAX)
		"auto_delay":
			return clampf(float(value), 0.0, AUTO_DELAY_MAX)
		"skip_speed":
			return clampf(float(value), 0.005, 0.5)
		"master_volume", "bgm_volume", "se_volume", "voice_volume":
			return clampf(float(value), 0.0, 1.0)
		"skip_unread", "stop_voice_on_advance", "fullscreen":
			return bool(value)
	return value
