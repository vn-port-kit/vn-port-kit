class_name VNStageView
extends Control
## Renders the visual stage: background, character sprites, CG, movies, FX and
## screen transitions.
##
## Self-subscribing component: call [method setup] with the context and it reacts
## to stage events on [VNEventBus] (`bg_changed`, `char_shown`, `cg_shown`,
## `transition_requested`, `stage_resynced`, ...). Missing assets are replaced by
## labelled placeholders so a port stays playable while assets are being mapped.
## Override `component:stage` in [member VNConfig.ui_overrides] to replace the
## whole visual presentation.

## Emitted after an `fx` instruction was handled (useful for custom effects).
signal fx_played(fx_name: String, params: Dictionary)

const CHAR_HEIGHT_RATIO: float = 0.90
const CHAR_WIDTH_RATIO: float = 0.66
const POSITION_ANCHORS: Dictionary = {
	"far_left": 0.12, "left": 0.26, "center": 0.5, "right": 0.74, "far_right": 0.88,
}

var _ctx: VNContext = null
var _world: Control
var _bg_layer: Control
var _bg_current: Control = null
var _bg_id: String = ""
var _chars_layer: Control
var _cg_layer: Control
var _cg_current: Control = null
var _cg_id: String = ""
var _movie: VideoStreamPlayer
var _movie_placeholder: Label
var _fade: ColorRect
var _flash: ColorRect
var _chars: Dictionary = {}          # char_id -> {node: Control, pose: String, pos: Variant, layer: int, flip: bool}
var _tweens: Array[Tween] = []
var _bg_tween: Tween = null
var _cg_tween: Tween = null
var _bg_old: Control = null          # previous background waiting to be freed
var _cg_old: Control = null          # previous CG waiting to be freed
var _fx_tween: Tween = null
var _transition_tween: Tween = null


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	clip_contents = true
	_build_layers()


func _build_layers() -> void:
	_world = Control.new()
	_world.name = "World"
	_world.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_world.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_world)

	_bg_layer = Control.new()
	_bg_layer.name = "Background"
	_bg_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_world.add_child(_bg_layer)

	_chars_layer = Control.new()
	_chars_layer.name = "Characters"
	_chars_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chars_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_world.add_child(_chars_layer)

	_cg_layer = Control.new()
	_cg_layer.name = "CG"
	_cg_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cg_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_world.add_child(_cg_layer)

	_movie = VideoStreamPlayer.new()
	_movie.name = "Movie"
	_movie.expand = true
	_movie.visible = false
	_movie.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_movie.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_movie.finished.connect(_on_movie_finished)
	_world.add_child(_movie)

	_movie_placeholder = Label.new()
	_movie_placeholder.name = "MoviePlaceholder"
	_movie_placeholder.visible = false
	_movie_placeholder.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_movie_placeholder.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_movie_placeholder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_movie_placeholder.add_theme_color_override("font_color", VNTheme.TEXT_MUTED)
	_world.add_child(_movie_placeholder)

	# Full-screen tint layers used by transitions and flashes.
	_fade = ColorRect.new()
	_fade.name = "Fade"
	_fade.color = Color(0.02, 0.025, 0.08, 0.0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_fade)

	_flash = ColorRect.new()
	_flash.name = "Flash"
	_flash.color = Color(1, 1, 1, 0.0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_flash)


## Connects the stage to the context's event bus.
func setup(ctx: VNContext) -> void:
	_ctx = ctx
	var bus: VNEventBus = ctx.bus
	bus.bg_changed.connect(_on_bg_changed)
	bus.char_shown.connect(_on_char_shown)
	bus.char_hidden.connect(_on_char_hidden)
	bus.chars_hidden_all.connect(_on_chars_hidden_all)
	bus.cg_shown.connect(_on_cg_shown)
	bus.cg_hidden.connect(_on_cg_hidden)
	bus.fx_requested.connect(play_fx)
	bus.transition_requested.connect(play_transition)
	bus.movie_requested.connect(play_movie)
	bus.stage_resynced.connect(rebuild)


## Returns the logical id of the background currently shown.
func current_bg() -> String:
	return _bg_id


## Returns the logical id of the CG currently shown.
func current_cg() -> String:
	return _cg_id


## Returns the ids of characters currently on stage.
func visible_chars() -> Array:
	return _chars.keys()


# --- Background ----------------------------------------------------------------

## Shows background [param id] with transition [param trans] (`fade`, `cut`) over [param dur] seconds.
func show_bg(id: String, trans: String = "fade", dur: float = 0.35) -> void:
	_bg_id = id
	var tex: Texture2D = _texture_or_null("bg/" + id)
	var node: Control = _make_full_placeholder("bg/" + id) if tex == null else _make_texture_rect(tex)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg_layer.add_child(node)
	if _bg_tween != null and _bg_tween.is_valid():
		_bg_tween.kill()
	_bg_tween = null
	# An interrupted crossfade may still have an older node waiting to be freed.
	if _bg_old != null and is_instance_valid(_bg_old):
		_bg_old.queue_free()
	_bg_old = null
	var old: Control = _bg_current
	if trans == "cut" or dur <= 0.0 or old == null or not is_inside_tree():
		node.modulate.a = 1.0
		_bg_current = node
		if old != null and is_instance_valid(old):
			old.queue_free()
		return
	# Crossfade: the new background fades in over the old one, then replaces it.
	node.modulate.a = 0.0
	_bg_current = node
	_bg_old = old
	_bg_tween = create_tween()
	_bg_tween.tween_property(node, "modulate:a", 1.0, dur)
	_bg_tween.tween_callback(_finish_bg_crossfade)


func _finish_bg_crossfade() -> void:
	if _bg_old != null and is_instance_valid(_bg_old):
		_bg_old.queue_free()
	_bg_old = null
	_bg_tween = null


func _on_bg_changed(id: String, trans: String, dur: float) -> void:
	show_bg(id, trans, dur)


# --- Characters ------------------------------------------------------------------

## Shows or updates character [param char_id] with [param pose] at [param pos].
func show_char(char_id: String, pose: String, pos: Variant = "center", layer: int = 0, flip: bool = false, trans: String = "fade", dur: float = 0.2) -> void:
	var entry: Dictionary = _chars.get(char_id, {})
	var node: Control = entry.get("node", null)
	var created: bool = false
	if node == null or not is_instance_valid(node):
		node = _make_char_node(char_id, pose)
		node.modulate.a = 0.0
		_chars_layer.add_child(node)
		created = true
	else:
		var replaced: Control = _replace_char_visual(node, char_id, pose)
		if replaced != node:
			# Placeholder upgraded to a real sprite: swap the nodes in place.
			replaced.modulate.a = 0.0
			_chars_layer.add_child(replaced)
			if node.get_parent() != null:
				node.get_parent().remove_child(node)
			node.queue_free()
			node = replaced
			created = true
	if node is TextureRect:
		(node as TextureRect).flip_h = flip
	entry = {"node": node, "pose": pose, "pos": pos, "layer": layer, "flip": flip}
	_chars[char_id] = entry
	node.z_index = layer
	_relayout_chars()
	if created and trans != "cut" and dur > 0.0 and is_inside_tree():
		var tw: Tween = create_tween()
		tw.tween_property(node, "modulate:a", 1.0, dur)
		_track(tw)
	else:
		node.modulate.a = 1.0


## Hides character [param char_id] with a fade over [param dur] seconds.
func hide_char(char_id: String, trans: String = "fade", dur: float = 0.2) -> void:
	if not _chars.has(char_id):
		return
	var entry: Dictionary = _chars[char_id]
	_chars.erase(char_id)
	var node: Variant = entry.get("node", null)
	if node == null or not is_instance_valid(node):
		return
	var ctrl: Control = node as Control
	if trans == "cut" or dur <= 0.0 or not is_inside_tree():
		ctrl.queue_free()
		return
	var tw: Tween = create_tween()
	tw.tween_property(ctrl, "modulate:a", 0.0, dur)
	tw.tween_callback(ctrl.queue_free)
	_track(tw)


## Removes every character from the stage immediately.
func hide_all_chars() -> void:
	for cid in _chars.keys():
		var entry: Dictionary = _chars[cid]
		var node: Variant = entry.get("node", null)
		if node != null and is_instance_valid(node):
			(node as Node).queue_free()
	_chars.clear()


func _on_char_shown(char_id: String, pose: String, pos: Variant, layer: int, flip: bool, trans: String, dur: float) -> void:
	show_char(char_id, pose, pos, layer, flip, trans, dur)


func _on_char_hidden(char_id: String, trans: String, dur: float) -> void:
	hide_char(char_id, trans, dur)


func _on_chars_hidden_all() -> void:
	hide_all_chars()


func _make_char_node(char_id: String, pose: String) -> Control:
	var key: String = "char/%s/%s" % [char_id, pose]
	var tex: Texture2D = _texture_or_null(key)
	if tex == null:
		return _make_char_placeholder(key)
	var rect := TextureRect.new()
	rect.texture = tex
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


## Updates [param node] to show the texture for `char/<char_id>/<pose>`.
## Returns the node to use: either [param node] itself, or a new TextureRect when a
## placeholder is upgraded to real art.
func _replace_char_visual(node: Control, char_id: String, pose: String) -> Control:
	var key: String = "char/%s/%s" % [char_id, pose]
	var tex: Texture2D = _texture_or_null(key)
	if node is TextureRect:
		var rect: TextureRect = node as TextureRect
		rect.texture = tex
		# A missing pose hides the sprite; a later valid pose must show it again.
		rect.visible = tex != null
		return node
	if tex != null:
		var upgraded := TextureRect.new()
		upgraded.texture = tex
		upgraded.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		upgraded.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		upgraded.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return upgraded
	if node.has_meta("placeholder_key") and node.get_meta("placeholder_key") != key:
		var label: Label = node.get_node_or_null("Label") as Label
		if label != null:
			label.text = "[missing %s]" % key
		node.set_meta("placeholder_key", key)
	return node


func _make_char_placeholder(key: String) -> Control:
	var root := ColorRect.new()
	root.color = Color(0.16, 0.17, 0.36, 0.85)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.set_meta("placeholder_key", key)
	var label := Label.new()
	label.name = "Label"
	label.text = "[missing %s]" % key
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", VNTheme.TEXT_MUTED)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(label)
	return root


func _relayout_chars() -> void:
	if _chars_layer == null:
		return
	var stage_size: Vector2 = size
	for cid in _chars:
		var entry: Dictionary = _chars[cid]
		var node: Variant = entry.get("node", null)
		if node == null or not is_instance_valid(node):
			continue
		var ctrl: Control = node as Control
		var h: float = stage_size.y * CHAR_HEIGHT_RATIO
		var w: float = h * CHAR_WIDTH_RATIO
		var anchor: float = _pos_to_anchor(entry.get("pos", "center"))
		ctrl.size = Vector2(w, h)
		ctrl.position = Vector2(anchor * stage_size.x - w * 0.5, stage_size.y - h + 4.0)


static func _pos_to_anchor(pos: Variant) -> float:
	if pos is float or pos is int:
		return clampf(float(pos), 0.0, 1.0)
	var name: String = str(pos)
	if POSITION_ANCHORS.has(name):
		return float(POSITION_ANCHORS[name])
	return 0.5


# --- CG --------------------------------------------------------------------------

## Shows CG [param id] on top of characters.
func show_cg(id: String, trans: String = "fade", dur: float = 0.4) -> void:
	_cg_id = id
	var tex: Texture2D = _texture_or_null("cg/" + id)
	var node: Control = _make_full_placeholder("cg/" + id) if tex == null else _make_texture_rect(tex)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cg_layer.add_child(node)
	if _cg_tween != null and _cg_tween.is_valid():
		_cg_tween.kill()
	_cg_tween = null
	# Free a node left over from an interrupted crossfade before starting over.
	if _cg_old != null and is_instance_valid(_cg_old):
		_cg_old.queue_free()
	_cg_old = null
	var old: Control = _cg_current
	_cg_current = node
	if trans == "cut" or dur <= 0.0 or old == null or not is_inside_tree():
		node.modulate.a = 1.0
		if old != null and is_instance_valid(old):
			old.queue_free()
		return
	node.modulate.a = 0.0
	_cg_old = old
	_cg_tween = create_tween()
	_cg_tween.tween_property(node, "modulate:a", 1.0, dur)
	_cg_tween.tween_callback(_finish_cg_crossfade)


func _finish_cg_crossfade() -> void:
	if _cg_old != null and is_instance_valid(_cg_old):
		_cg_old.queue_free()
	_cg_old = null
	_cg_tween = null


## Hides the current CG.
func hide_cg(trans: String = "fade", dur: float = 0.3) -> void:
	_cg_id = ""
	if _cg_tween != null and _cg_tween.is_valid():
		_cg_tween.kill()
	_cg_tween = null
	# Whatever was still fading out is removed immediately.
	if _cg_old != null and is_instance_valid(_cg_old):
		_cg_old.queue_free()
	_cg_old = null
	var old: Control = _cg_current
	_cg_current = null
	if old == null or not is_instance_valid(old):
		return
	if trans == "cut" or dur <= 0.0 or not is_inside_tree():
		old.queue_free()
		return
	_cg_tween = create_tween()
	_cg_tween.tween_property(old, "modulate:a", 0.0, dur)
	_cg_tween.tween_callback(func():
		old.queue_free()
		_cg_tween = null
	)


func _on_cg_shown(id: String, trans: String, dur: float) -> void:
	show_cg(id, trans, dur)


func _on_cg_hidden(trans: String, dur: float) -> void:
	hide_cg(trans, dur)


# --- Transitions / FX / Movie ------------------------------------------------------

## Plays a full-screen transition: `fade_out`, `fade_in`, `flash` or `cut`.
func play_transition(kind: String, dur: float = 0.3) -> void:
	if _transition_tween != null and _transition_tween.is_valid():
		_transition_tween.kill()
	_fade.color.a = clampf(_fade.color.a, 0.0, 1.0)
	match kind:
		"fade_out":
			if not is_inside_tree() or dur <= 0.0:
				_fade.color.a = 1.0
			else:
				_transition_tween = create_tween()
				_transition_tween.tween_property(_fade, "color:a", 1.0, dur)
		"fade_in":
			if not is_inside_tree() or dur <= 0.0:
				_fade.color.a = 0.0
			else:
				_fade.color.a = 1.0
				_transition_tween = create_tween()
				_transition_tween.tween_property(_fade, "color:a", 0.0, dur)
		"flash":
			_play_flash(dur)
		"cut":
			_fade.color.a = 0.0
		_:
			# Unknown transition names fall back to a fade-out.
			play_transition("fade_out", dur)


## Plays a named visual effect. Built-in effects: `shake`, `flash`, `fade_out`, `fade_in`, `clear`.
func play_fx(fx_name: String, params: Dictionary = {}) -> void:
	match fx_name:
		"shake":
			_play_shake(float(params.get("strength", 8.0)), float(params.get("dur", 0.35)))
		"flash":
			_play_flash(float(params.get("dur", 0.18)))
		"fade_out":
			play_transition("fade_out", float(params.get("dur", 0.3)))
		"fade_in":
			play_transition("fade_in", float(params.get("dur", 0.3)))
		"clear":
			var target: String = str(params.get("target", ""))
			if target == "" or target == "fade_out":
				if _transition_tween != null and _transition_tween.is_valid():
					_transition_tween.kill()
				_fade.color.a = 0.0
		_:
			VNLog.info("VNStageView: no built-in effect for '%s' (emitted fx_played)" % fx_name)
	fx_played.emit(fx_name, params)


## Plays a movie (`.ogv`) by logical id, or shows a labelled placeholder when the
## asset is missing. Playback is non-blocking; the script continues immediately.
func play_movie(id: String, loop: bool = false, _skippable: bool = true) -> void:
	_movie.stop()
	_movie.visible = false
	_movie_placeholder.visible = false
	if id == "":
		_emit_movie_stopped()
		return
	var stream: VideoStream = null
	if _ctx != null:
		stream = _ctx.assets.movie("movie/" + id)
	if stream == null:
		_movie_placeholder.text = "[movie %s]" % id
		_movie_placeholder.visible = true
		if is_inside_tree():
			var tw: Tween = create_tween()
			tw.tween_interval(0.8)
			tw.tween_callback(func():
				_movie_placeholder.visible = false
				_emit_movie_stopped()
			)
			_track(tw)
		return
	_movie.stream = stream
	_movie.loop = loop
	_movie.visible = true
	_movie.play()


## Stops any active movie or placeholder and notifies the runtime.
func stop_movie() -> void:
	var was_active: bool = _movie.is_playing() or _movie.visible or _movie_placeholder.visible
	_movie.stop()
	_movie.visible = false
	_movie_placeholder.visible = false
	if was_active:
		_emit_movie_stopped()


func _on_movie_finished() -> void:
	_movie.visible = false
	_emit_movie_stopped()


func _emit_movie_stopped() -> void:
	if _ctx != null and _ctx.bus != null:
		_ctx.bus.movie_stopped.emit()


## Rebuilds the whole stage instantly from a saved stage snapshot.
func rebuild(stage: Dictionary) -> void:
	_kill_all_tweens()
	# Background.
	for child in _bg_layer.get_children():
		child.queue_free()
	_bg_current = null
	_bg_old = null
	_bg_id = str(stage.get("bg", ""))
	if _bg_id != "":
		var tex: Texture2D = _texture_or_null("bg/" + _bg_id)
		var node: Control = _make_full_placeholder("bg/" + _bg_id) if tex == null else _make_texture_rect(tex)
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
		node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_bg_layer.add_child(node)
		_bg_current = node
	# Characters.
	hide_all_chars()
	var chars: Variant = stage.get("chars", {})
	if chars is Dictionary:
		for cid in (chars as Dictionary):
			var c: Variant = (chars as Dictionary)[cid]
			if c is Dictionary:
				show_char(str(cid), str(c.get("pose", "")), c.get("pos", "center"), int(c.get("layer", 0)), bool(c.get("flip", false)), "cut", 0.0)
	# CG.
	for child in _cg_layer.get_children():
		child.queue_free()
	_cg_current = null
	_cg_old = null
	_cg_id = str(stage.get("cg", ""))
	if _cg_id != "":
		show_cg(_cg_id, "cut", 0.0)
	# Movie.
	_movie.stop()
	_movie.visible = false
	_movie_placeholder.visible = false
	var movie_id: String = str(stage.get("movie", ""))
	if movie_id != "":
		play_movie(movie_id, bool(stage.get("movie_loop", false)), true)
	# Reset overlays and world offset, then re-apply any persistent FX snapshot.
	_fade.color.a = 0.0
	_flash.color.a = 0.0
	_world.position = Vector2.ZERO
	var fx: Variant = stage.get("fx", {})
	if fx is Dictionary:
		var fx_dict: Dictionary = fx as Dictionary
		if fx_dict.has("fade_out"):
			_fade.color.a = 1.0
		for fx_key in fx_dict:
			var name_str: String = str(fx_key)
			if name_str == "fade_out":
				continue
			var params: Dictionary = fx_dict[fx_key] if fx_dict[fx_key] is Dictionary else {}
			play_fx(name_str, params)
	_relayout_chars()


# --- Internals ---------------------------------------------------------------------

func _texture_or_null(key: String) -> Texture2D:
	if _ctx == null or _ctx.assets == null:
		return null
	return _ctx.assets.image(key)


func _make_texture_rect(tex: Texture2D) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = tex
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


func _make_full_placeholder(key: String) -> Control:
	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := ColorRect.new()
	bg.color = Color(0.10, 0.11, 0.25, 0.95)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var label := Label.new()
	label.text = "[missing %s]" % key
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", VNTheme.TEXT_MUTED)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(label)
	return root


func _play_flash(dur: float) -> void:
	if _transition_tween != null and _transition_tween.is_valid():
		_transition_tween.kill()
	_flash.color.a = 0.0
	if not is_inside_tree() or dur <= 0.0:
		return
	_transition_tween = create_tween()
	_transition_tween.tween_property(_flash, "color:a", 0.85, dur * 0.35)
	_transition_tween.tween_property(_flash, "color:a", 0.0, dur * 0.65)


func _play_shake(strength: float, dur: float) -> void:
	if _fx_tween != null and _fx_tween.is_valid():
		_fx_tween.kill()
	_world.position = Vector2.ZERO
	if not is_inside_tree() or dur <= 0.0 or strength <= 0.0:
		return
	# Decaying pseudo-random offsets sampled at a fixed step.
	var steps: int = maxi(4, int(dur / 0.03))
	var step_time: float = dur / float(steps)
	_fx_tween = create_tween()
	for i in range(steps):
		var decay: float = 1.0 - float(i) / float(steps)
		var angle: float = float(i) * 2.39996
		var offset := Vector2(cos(angle), sin(angle)) * strength * decay
		_fx_tween.tween_property(_world, "position", offset, step_time)
	_fx_tween.tween_property(_world, "position", Vector2.ZERO, step_time)


func _track(tween: Tween) -> void:
	if tween != null:
		_tweens.append(tween)
		# Finished tweens remove themselves so the list never grows unbounded.
		tween.finished.connect(func(): _tweens.erase(tween))


func _kill_all_tweens() -> void:
	for tw in _tweens:
		if tw != null and tw.is_valid():
			tw.kill()
	_tweens.clear()
	for tw in [_bg_tween, _cg_tween, _fx_tween, _transition_tween]:
		if tw != null and tw.is_valid():
			tw.kill()
	_bg_tween = null
	_cg_tween = null
	_fx_tween = null
	_transition_tween = null


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and _chars_layer != null:
		_relayout_chars()
