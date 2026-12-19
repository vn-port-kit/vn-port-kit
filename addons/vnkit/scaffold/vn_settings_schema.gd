class_name VNSettingsSchema
extends RefCounted
## Opt-in declarative schema & state helper for multi-tab VN config screens
## (tabs, checkboxes/ON-OFF toggles, sliders, discrete choices, and resets).
##
## Pair with [VNProfile] and [VNSettingsBinder] so your original-artwork config
## screen only needs to render widgets and forward user clicks.

var _tabs: Array[Dictionary] = []


func clear() -> void:
	_tabs.clear()


## Adds a config tab with an array of setting item descriptors:
## `{key, kind ("toggle"|"slider"|"choice"), label_key, default, min?, max?, step?, choices?}`
func add_tab(id: String, label_key: String, items: Array[Dictionary]) -> void:
	_tabs.append({
		"id": id,
		"label_key": label_key,
		"items": items.duplicate(true),
	})


func tabs() -> Array[Dictionary]:
	return _tabs.duplicate(true)


func items_for_tab(tab_id: String) -> Array[Dictionary]:
	for t in _tabs:
		if str(t.get("id", "")) == tab_id:
			return (t.get("items", []) as Array[Dictionary]).duplicate(true)
	return []


func find_item(key: String) -> Dictionary:
	for t in _tabs:
		for item in (t.get("items", []) as Array):
			if str((item as Dictionary).get("key", "")) == key:
				return (item as Dictionary).duplicate(true)
	return {}


## Returns a flat `{key: default_value}` map across all tabs (or one [param tab_id]).
func defaults_dict(tab_id: String = "") -> Dictionary:
	var out: Dictionary = {}
	for t in _tabs:
		if tab_id != "" and str(t.get("id", "")) != tab_id:
			continue
		for item_v in (t.get("items", []) as Array):
			var item: Dictionary = item_v as Dictionary
			var key: String = str(item.get("key", ""))
			if key != "" and item.has("default"):
				out[key] = item["default"]
	return out


func toggle_bool(profile: VNProfile, key: String) -> bool:
	if profile == null:
		return false
	var item: Dictionary = find_item(key)
	var cur: bool = bool(profile.get_setting(key, bool(item.get("default", false))))
	var next: bool = not cur
	profile.set_setting(key, next)
	return next


func set_slider(profile: VNProfile, key: String, value: float) -> float:
	var item: Dictionary = find_item(key)
	var lo: float = float(item.get("min", 0.0))
	var hi: float = float(item.get("max", 1.0))
	var step: float = float(item.get("step", 0.0))
	var clamped: float = clampf(value, lo, hi)
	if step > 0.0:
		clamped = snappedf(clamped, step)
		clamped = clampf(clamped, lo, hi)
	if profile != null:
		profile.set_setting(key, clamped)
	return clamped


func cycle_choice(profile: VNProfile, key: String, delta: int = 1) -> Variant:
	var item: Dictionary = find_item(key)
	var choices: Array = item.get("choices", []) as Array
	if choices.is_empty():
		return item.get("default", null)
	var cur: Variant = profile.get_setting(key, item.get("default", choices[0])) if profile != null else choices[0]
	var idx: int = choices.find(cur)
	if idx < 0:
		idx = 0
	var next_idx: int = posmod(idx + delta, choices.size())
	var next_val: Variant = choices[next_idx]
	if profile != null:
		profile.set_setting(key, next_val)
	return next_val


func reset_tab(profile: VNProfile, tab_id: String) -> void:
	if profile == null:
		return
	var defs: Dictionary = defaults_dict(tab_id)
	for key in defs:
		profile.set_setting(str(key), defs[key])


func reset_all(profile: VNProfile) -> void:
	reset_tab(profile, "")
