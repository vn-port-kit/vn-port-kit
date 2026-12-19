class_name VNSettingsBinder
extends RefCounted
## Declarative bridge connecting [VNProfile] settings (`setting_changed`) to live
## runtime targets ([VNAudio], [VNTextLabel], and custom callbacks).
##
## Eliminates repetitive glue code for text speed, instant text, outline/shadow,
## bus volumes/mutes, window opacity, font choice, right-click action, etc.

var _profile: VNProfile = null
var _bindings: Dictionary = {} # key (String) -> Array[Dictionary{cb: Callable, default: Variant}]
var _audio_targets: Array[Dictionary] = []


func setup(profile: VNProfile) -> void:
	unbind()
	_profile = profile
	if _profile != null and not _profile.setting_changed.is_connected(_on_setting_changed):
		_profile.setting_changed.connect(_on_setting_changed)


func unbind() -> void:
	if _profile != null and _profile.setting_changed.is_connected(_on_setting_changed):
		_profile.setting_changed.disconnect(_on_setting_changed)
	_profile = null
	_bindings.clear()
	_audio_targets.clear()


## Binds a single setting [param key] to [param callback] (`func(value)`),
## immediately applying the current stored value (or [param default_value]).
func bind_key(key: String, callback: Callable, default_value: Variant = null, apply_now: bool = true) -> void:
	if key == "" or not callback.is_valid():
		return
	if not _bindings.has(key):
		_bindings[key] = []
	(_bindings[key] as Array).append({"cb": callback, "default": default_value})
	if apply_now and _profile != null:
		callback.call(_profile.get_setting(key, default_value))


## Binds standard volume & mute setting keys to a [VNAudio] instance.
## Default keys: `master_volume`, `bgm_volume`, `bgs_volume`, `se_volume`, `voice_volume`
## and optional `*_mute` booleans.
func bind_audio(audio: VNAudio, bus_keys: Dictionary = {}) -> void:
	if audio == null:
		return
	var map: Dictionary = bus_keys if not bus_keys.is_empty() else {
		"Master": {"vol": "master_volume", "mute": "master_mute", "default": 1.0},
		"BGM": {"vol": "bgm_volume", "mute": "bgm_mute", "default": 0.8},
		"BGS": {"vol": "bgs_volume", "mute": "bgs_mute", "default": 0.8},
		"SE": {"vol": "se_volume", "mute": "se_mute", "default": 0.9},
		"Voice": {"vol": "voice_volume", "mute": "voice_mute", "default": 1.0},
	}
	_audio_targets.append({"audio": audio, "map": map})
	for bus_name in map:
		var cfg: Dictionary = map[bus_name] as Dictionary
		var vol_key: String = str(cfg.get("vol", ""))
		var mute_key: String = str(cfg.get("mute", ""))
		var def_vol: float = float(cfg.get("default", 1.0))
		var updater := func(_v: Variant) -> void:
			if not is_instance_valid(audio) or _profile == null:
				return
			var muted: bool = mute_key != "" and bool(_profile.get_setting(mute_key, false))
			var vol: float = 0.0 if muted else float(_profile.get_setting(vol_key, def_vol))
			audio.set_bus_volume(str(bus_name), vol)
		if vol_key != "":
			bind_key(vol_key, updater, def_vol, false)
		if mute_key != "":
			bind_key(mute_key, updater, false, false)
		updater.call(null)


## Binds standard ADV dialogue settings (`text_speed`, `text_instant`, `text_outline`,
## `text_shadow`) to a [VNTextLabel].
func bind_text_label(label: VNTextLabel, keys: Dictionary = {}) -> void:
	if label == null:
		return
	var speed_key: String = str(keys.get("speed", "text_speed"))
	var instant_key: String = str(keys.get("instant", "text_instant"))
	var outline_key: String = str(keys.get("outline", "text_outline"))
	var shadow_key: String = str(keys.get("shadow", "text_shadow"))
	if speed_key != "":
		bind_key(speed_key, func(v: Variant) -> void:
			if is_instance_valid(label):
				label.chars_per_second = float(v)
		, label.chars_per_second)
	if instant_key != "":
		bind_key(instant_key, func(v: Variant) -> void:
			if is_instance_valid(label):
				label.instant_display = bool(v)
		, label.instant_display)
	if outline_key != "":
		bind_key(outline_key, func(v: Variant) -> void:
			if is_instance_valid(label):
				var sz: int = int(v) if not (v is bool) else (2 if bool(v) else 0)
				label.add_theme_constant_override("outline_size", maxi(0, sz))
				label.queue_redraw()
		, 2)
	if shadow_key != "":
		bind_key(shadow_key, func(v: Variant) -> void:
			if is_instance_valid(label):
				var off: int = int(v) if not (v is bool) else (2 if bool(v) else 0)
				label.add_theme_constant_override("shadow_offset_x", off)
				label.add_theme_constant_override("shadow_offset_y", off)
				label.queue_redraw()
		, 1)


## Re-applies every bound setting from [VNProfile].
func apply_all() -> void:
	if _profile == null:
		return
	for key in _bindings:
		var entries: Array = _bindings[key] as Array
		for entry in entries:
			var cb: Callable = (entry as Dictionary)["cb"]
			if cb.is_valid():
				cb.call(_profile.get_setting(str(key), (entry as Dictionary)["default"]))


## Resets every key in [param defaults] through [VNProfile] (which triggers live updates).
func reset_defaults(defaults: Dictionary) -> void:
	if _profile == null:
		return
	for key in defaults:
		_profile.set_setting(str(key), defaults[key])


func _on_setting_changed(key: String, value: Variant) -> void:
	if not _bindings.has(key):
		return
	for entry in (_bindings[key] as Array):
		var cb: Callable = (entry as Dictionary)["cb"]
		if cb.is_valid():
			cb.call(value)
