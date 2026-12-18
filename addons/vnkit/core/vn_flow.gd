class_name VNFlow
extends RefCounted
## High-level application flow: title screen, new game, load/save, gallery, quit.
##
## [VNFlow] decides which *base screen* should be visible and announces it through
## `bus.screen_changed`. The UI layer ([VNRegistry] / app root) maps logical screen
## names to scenes, so per-title screens only need to implement the contract.

const SCREEN_TITLE: StringName = &"title"
const SCREEN_ADV: StringName = &"adv"
const SCREEN_GALLERY: StringName = &"gallery"

## Autosave slot id.
const AUTOSAVE_SLOT: int = 0

## Shared context.
var ctx: VNContext
## Currently requested base screen (`title`, `adv` or `gallery`).
var screen: StringName = &""
## When true (default) chapter changes and choice prompts trigger an autosave.
var autosave_enabled: bool = true
## Optional callable returning an [Image] used as save thumbnail. The default UI
## installs one that captures the viewport; headless tests leave it unset.
var thumbnail_provider: Callable = Callable()


func _init(p_ctx: VNContext) -> void:
	ctx = p_ctx
	ctx.bus.script_failed.connect(_on_script_failed)
	ctx.bus.script_finished.connect(_on_script_finished)
	ctx.bus.chapter_changed.connect(_on_chapter_changed)
	ctx.bus.choices_requested.connect(_on_choices_requested)


## Boots the flow on the title screen.
func start() -> void:
	_set_screen(SCREEN_TITLE)


## Starts a new game and switches to the ADV screen.
##
## The ADV screen is shown *before* the runtime starts so its components are
## already subscribed when the first `bg`, `bgm` and `say` events are emitted.
func new_game() -> bool:
	ctx.runtime.stop()
	if ctx.audio != null:
		ctx.audio.stop_voice()
		ctx.audio.stop_preview()
	# Validate first so a broken title does not flash the ADV screen.
	var script: VNScript = ctx.scripts.load_script(ctx.config.default_script)
	if script == null or script.label_index(ctx.config.start_label) < 0:
		return ctx.runtime.start(ctx.config.default_script, ctx.config.start_label)
	_set_screen(SCREEN_ADV)
	return ctx.runtime.start(ctx.config.default_script, ctx.config.start_label)


## Loads the most recently saved slot (autosave included). Returns `false` if none.
func continue_latest() -> bool:
	var slot: int = ctx.save.latest_slot()
	if slot < 0:
		return false
	return load_slot(slot)


## Loads [param slot] and switches to the ADV screen.
##
## Like [method new_game], the ADV screen is created before `restore()` emits its
## resynchronisation events so the fresh components rebuild the saved stage, text
## and choices immediately.
func load_slot(slot: int) -> bool:
	var record: Dictionary = ctx.save.load_slot(slot)
	if record.is_empty():
		return false
	var state_dict: Dictionary = record["state"]
	if ctx.scripts.load_script(str(state_dict.get("script_id", ""))) == null:
		return false
	ctx.runtime.stop()
	if ctx.audio != null:
		ctx.audio.stop_voice()
		ctx.audio.stop_preview()
	_set_screen(SCREEN_ADV)
	if not ctx.runtime.restore(state_dict):
		_set_screen(SCREEN_TITLE)
		return false
	ctx.bus.loaded.emit(slot)
	return true


## Saves the current session into [param slot].
func save_slot(slot: int, thumbnail: Image = null) -> bool:
	if not ctx.runtime.is_active():
		return false
	ctx.profile.flush_reads()
	var image: Image = thumbnail if thumbnail != null else capture_thumbnail()
	var ok: bool = ctx.save.save_slot(slot, ctx.runtime.snapshot(), build_meta(), image)
	if ok:
		ctx.bus.saved.emit(slot)
	return ok


## Saves into the autosave slot (slot 0). Skipped when disabled or not in game.
func auto_save(thumbnail: Image = null) -> bool:
	if not autosave_enabled or not ctx.runtime.is_active():
		return false
	return save_slot(AUTOSAVE_SLOT, thumbnail)


## Stops the session and returns to the title screen.
func to_title() -> void:
	ctx.runtime.stop()
	if ctx.audio != null:
		ctx.audio.stop_voice()
		ctx.audio.stop_preview()
		ctx.audio.stop_bgm(0.4)
	_set_screen(SCREEN_TITLE)


## Opens the gallery screen (available from the title screen).
func open_gallery() -> void:
	ctx.runtime.stop()
	_set_screen(SCREEN_GALLERY)


## Persists the profile and asks the application to quit.
func quit_game() -> void:
	ctx.profile.save()
	if ctx.audio != null:
		ctx.audio.stop_voice()
		ctx.audio.stop_bgm(0.0)
	ctx.bus.quit_requested.emit()


## Builds the save metadata for the current session.
func build_meta() -> Dictionary:
	var meta: Dictionary = {
		"title": ctx.config.title,
		"version": ctx.config.version,
		"locale": ctx.loc.get_locale(),
		"playtime": ctx.state.playtime,
		"chapter": ctx.state.chapter,
	}
	if ctx.state.chapter != "":
		meta["chapter_title"] = VNText.plain_text(VNText.resolve(ctx.loc.text(ctx.state.chapter), ctx.variables()))
	var wait_kind: String = str(ctx.state.wait.get("kind", ""))
	var ins: Dictionary = ctx.runtime.waiting_instruction()
	if wait_kind == "input" and not ins.is_empty() and str(ins.get("op", "")) == "say":
		var line: VNSayLine = ctx.runtime.build_say_line(ins)
		meta["preview"] = line.plain
		meta["speaker_name"] = line.speaker_name
		meta["preview_text_id"] = line.text_id
		meta["preview_speaker_id"] = line.speaker_id
		var preview_vars: Dictionary = ctx.flag_variables_for(ctx.loc.text(line.text_id))
		if not preview_vars.is_empty():
			meta["preview_vars"] = preview_vars
	return meta


## Asks the thumbnail provider for a screenshot, returning `null` when unavailable.
func capture_thumbnail() -> Image:
	if thumbnail_provider.is_valid():
		var img: Variant = thumbnail_provider.call()
		if img is Image:
			return img
	return null


func _set_screen(name: StringName) -> void:
	screen = name
	ctx.bus.screen_changed.emit(name)


func _on_script_finished(_script_id: StringName) -> void:
	# Reaching `end` returns to the title screen.
	if ctx.audio != null:
		ctx.audio.stop_voice()
		ctx.audio.stop_bgm(0.6)
	_set_screen(SCREEN_TITLE)


func _on_chapter_changed(_text_id: String, _title: String) -> void:
	if autosave_enabled:
		auto_save()


func _on_choices_requested(_prompt: String, _items: Array) -> void:
	if autosave_enabled:
		auto_save()


func _on_script_failed(message: String) -> void:
	if ctx.audio != null:
		ctx.audio.stop_all()
	_set_screen(SCREEN_TITLE)
	ctx.bus.notify.emit(message)
