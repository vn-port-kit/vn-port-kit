class_name VNTextLabel
extends RichTextLabel
## RichTextLabel subclass that renders ruby (furigana) annotations above base
## glyphs and syncs with typewriter reveal (`set_visible_chars`).
##
## Give the container top padding of [method ruby_pad] and keep
## `clip_contents = false` so readings on the first line are never clipped.

signal typing_finished
signal pause_reached(kind: String, duration_ms: int)

## Reading font size relative to the label's `normal_font_size`.
@export var ruby_scale: float = 0.5
## Colour of ruby readings. Leave alpha at 0 (default) to follow `default_color`.
@export var ruby_color: Color = Color(0, 0, 0, 0)
## Minimum gap (pixels) between a reading and the top of its base glyphs.
@export var ruby_gap: float = 2.0
## Typewriter reveal speed in characters per second (`<= 0` reveals immediately).
@export var chars_per_second: float = 45.0
## When `true`, [method start_typing] reveals the full line immediately.
@export var instant_display: bool = false
## Optional text colors for unread vs already-read dialogue lines (alpha 0 = keep theme default).
@export var unread_color: Color = Color(0, 0, 0, 0)
@export var read_color: Color = Color(0, 0, 0, 0)

var _ruby_effect: VNRubyEffect = null
var _typing: bool = false
var _typing_total: int = 0
var _typing_shown: float = 0.0
var _typing_pauses: Array = []
var _pause_index: int = 0
var _pause_timer: float = 0.0
var _waiting_click: bool = false
var _is_read_line: bool = false


func _init() -> void:
	bbcode_enabled = true
	clip_contents = false
	scroll_active = false
	fit_content = true
	selection_enabled = false
	context_menu_enabled = false
	autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ruby_effect = VNRubyEffect.new()
	_ruby_effect.owner_id = get_instance_id()
	install_effect(_ruby_effect)


func _ready() -> void:
	refresh_spacing()


func _exit_tree() -> void:
	VNRubyEffect.clear_records(get_instance_id())


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED:
		VNRubyEffect.clear_records(get_instance_id())


## Sets Godot BBCode text (as produced by [method VNText.to_bbcode]) and resets ruby records.
func set_bbcode(p_bbcode: String) -> void:
	VNRubyEffect.clear_records(get_instance_id())
	text = p_bbcode
	queue_redraw()


## Reveals the first [param count] visible characters (`-1` shows all) and repaints ruby.
func set_visible_chars(count: int) -> void:
	visible_characters = count
	queue_redraw()


## Starts typewriter reveal for resolved VN markup (output of [method VNText.resolve]),
## honoring `[w=N]` timed pauses, `[wc]` click pauses, [member instant_display],
## [member chars_per_second], and read/unread text color.
func start_typing(resolved_markup: String, is_read: bool = false) -> void:
	set_read_state(is_read)
	var plan: Dictionary = VNText.typing_plan(resolved_markup)
	set_bbcode(str(plan.get("bbcode", "")))
	_typing_total = int(plan.get("total", 0))
	_typing_pauses = plan.get("pauses", []) as Array
	_pause_index = 0
	_pause_timer = 0.0
	_waiting_click = false
	_typing_shown = 0.0
	if instant_display or chars_per_second <= 0.0 or _typing_total <= 0:
		_typing = false
		set_visible_chars(-1)
		typing_finished.emit()
		return
	_typing = true
	set_visible_chars(0)


## Immediately reveals the rest of the current line (clearing any active pause).
func finish_typing() -> void:
	_typing = false
	_waiting_click = false
	_pause_timer = 0.0
	_pause_index = _typing_pauses.size()
	set_visible_chars(-1)
	typing_finished.emit()


## Resumes typing after a `[wc]` click pause.
func resume_pause() -> void:
	if not _waiting_click:
		return
	_waiting_click = false
	_pause_index += 1


func is_typing() -> bool:
	return _typing


func is_waiting_click() -> bool:
	return _waiting_click


## Switches `default_color` between [member read_color] and [member unread_color]
## when those exports have non-zero alpha.
func set_read_state(is_read: bool) -> void:
	_is_read_line = is_read
	var target: Color = read_color if is_read else unread_color
	if target.a > 0.0:
		add_theme_color_override("default_color", target)
		queue_redraw()


## Applies dialogue font, size, outline, and drop shadow in one call and refreshes ruby spacing.
func apply_text_style(
	font: Font = null,
	font_size: int = -1,
	outline_size: int = -1,
	outline_color: Color = Color(0, 0, 0, 0.85),
	shadow_offset: Vector2i = Vector2i.ZERO,
	shadow_color: Color = Color(0, 0, 0, 0.55),
) -> void:
	if font != null:
		add_theme_font_override("normal_font", font)
		add_theme_font_override("bold_font", font)
		add_theme_font_override("italics_font", font)
		add_theme_font_override("bold_italics_font", font)
	if font_size > 0:
		add_theme_font_size_override("normal_font_size", font_size)
		add_theme_font_size_override("bold_font_size", font_size)
		add_theme_font_size_override("italics_font_size", font_size)
		add_theme_font_size_override("bold_italics_font", font_size)
	if outline_size >= 0:
		add_theme_constant_override("outline_size", outline_size)
		add_theme_color_override("font_outline_color", outline_color)
	add_theme_constant_override("shadow_offset_x", shadow_offset.x)
	add_theme_constant_override("shadow_offset_y", shadow_offset.y)
	add_theme_color_override("font_shadow_color", shadow_color)
	refresh_spacing()


## Advances typewriter reveal by [param delta] seconds. Called automatically in `_process`
## and exposed as a public helper for deterministic unit/smoke testing.
func step_typing(delta: float) -> void:
	if not _typing or _waiting_click:
		return
	if instant_display or chars_per_second <= 0.0:
		finish_typing()
		return
	if _pause_timer > 0.0:
		_pause_timer -= delta
		if _pause_timer > 0.0:
			return
		_pause_timer = 0.0
		_pause_index += 1

	var prev_chars: int = int(floor(_typing_shown))
	_typing_shown += chars_per_second * maxf(0.0, delta)
	var next_chars: int = mini(_typing_total, int(floor(_typing_shown)))

	while _pause_index < _typing_pauses.size():
		var p: Dictionary = _typing_pauses[_pause_index] as Dictionary
		var at: int = int(p.get("at", 0))
		if at > next_chars:
			break
		_typing_shown = float(at)
		set_visible_chars(at)
		var ms: int = int(p.get("ms", 0))
		if ms < 0:
			_waiting_click = true
			pause_reached.emit("click", 0)
			return
		_pause_timer = maxf(0.0, float(ms) / 1000.0)
		pause_reached.emit("wait", ms)
		return

	if next_chars != prev_chars or visible_characters == 0:
		set_visible_chars(next_chars)
	if next_chars >= _typing_total:
		_typing = false
		set_visible_chars(-1)
		typing_finished.emit()


func _process(delta: float) -> void:
	if _typing:
		step_typing(delta)


## Top padding in pixels needed so ruby on the first line is not clipped.
func ruby_pad() -> int:
	var base_size: int = get_theme_font_size("normal_font_size")
	return int(ceil(float(base_size) * ruby_scale + maxf(0.0, ruby_gap))) + 4


## Reserves vertical line separation so ruby on wrapped lines never overlaps the line above.
func refresh_spacing() -> void:
	var base_size: int = get_theme_font_size("normal_font_size")
	add_theme_constant_override("line_separation", int(ceil(float(base_size) * ruby_scale + maxf(0.0, ruby_gap))) + 4)
	queue_redraw()


## Groups deduplicated glyph records into distinct ruby spans.
static func _build_ruby_spans(recs: Array[Dictionary], fallback_advance: float) -> Array[Dictionary]:
	var glyphs: Dictionary = {}
	for rec in recs:
		var start: int = int(rec.get("start", -1))
		if start < 0:
			continue
		var origin: Vector2 = rec.get("origin", Vector2.ZERO)
		if not glyphs.has(start) or origin.x < float(glyphs[start].get("origin", Vector2.ZERO).x):
			glyphs[start] = rec
	if glyphs.is_empty():
		return []

	var keys: Array = glyphs.keys()
	keys.sort()
	var spans: Array[Dictionary] = []
	var i: int = 0
	while i < keys.size():
		var first: Dictionary = glyphs[keys[i]]
		var reading: String = str(first.get("reading", ""))
		if reading == "":
			i += 1
			continue
		var group: Array[Dictionary] = [first]
		var j: int = i + 1
		while j < keys.size():
			var prev: Dictionary = glyphs[keys[j - 1]]
			var next: Dictionary = glyphs[keys[j]]
			if str(next.get("reading", "")) != reading:
				break
			if int(next.get("start", -1)) != int(prev.get("start", -2)) + 1:
				break
			if next.has("rel") and prev.has("rel") and int(next["rel"]) != int(prev["rel"]) + 1:
				break
			group.append(next)
			j += 1

		# Split by visual baseline if the span wrapped; draw once over the widest segment.
		var segments: Array[Dictionary] = []
		for g in group:
			var origin: Vector2 = g.get("origin", Vector2.ZERO)
			var adv: float = float(g.get("advance", fallback_advance))
			if adv <= 0.0:
				adv = fallback_advance
			if segments.is_empty() or absf(origin.y - float(segments.back()["y"])) > 1.0:
				segments.append({"x_min": origin.x, "x_max": origin.x + adv, "y": origin.y})
			else:
				var seg: Dictionary = segments.back()
				seg["x_min"] = minf(float(seg["x_min"]), origin.x)
				seg["x_max"] = maxf(float(seg["x_max"]), origin.x + adv)
		var best: Dictionary = segments[0]
		var best_width: float = float(best["x_max"]) - float(best["x_min"])
		for seg in segments:
			var w: float = float(seg["x_max"]) - float(seg["x_min"])
			if w > best_width:
				best = seg
				best_width = w
		spans.append({
			"reading": reading,
			"first_start": int(first.get("start", 0)),
			"x_min": float(best["x_min"]),
			"x_max": float(best["x_max"]),
			"y": float(best["y"]),
		})
		i = j
	return spans


func _glyph_advance(rec: Dictionary, base_size: int) -> float:
	if rec.has("advance"):
		var explicit: float = float(rec["advance"])
		if explicit > 0.0:
			return explicit
	var font_rid: Variant = rec.get("font", null)
	var glyph_idx: int = int(rec.get("glyph_index", 0))
	if font_rid is RID and (font_rid as RID).is_valid() and glyph_idx > 0:
		var ts: TextServer = TextServerManager.get_primary_interface()
		if ts != null and ts.has(font_rid as RID):
			var adv: Vector2 = ts.font_get_glyph_advance(font_rid as RID, base_size, glyph_idx)
			if adv.x > 0.0:
				return adv.x
	return float(base_size)


func _resolved_ruby_color() -> Color:
	if ruby_color.a > 0.0:
		return ruby_color
	return get_theme_color("default_color")


func _draw() -> void:
	var recs: Array[Dictionary] = VNRubyEffect.consume_records(get_instance_id())
	if recs.is_empty():
		return

	var base_font: Font = get_theme_font("normal_font")
	if base_font == null:
		return
	var base_size: int = get_theme_font_size("normal_font_size")
	var ruby_size: int = maxi(8, int(round(float(base_size) * ruby_scale)))
	var ascent: float = base_font.get_ascent(base_size)
	if ascent <= 0.0:
		ascent = float(base_size) * 0.9
	var color: Color = _resolved_ruby_color()
	var vc: int = visible_characters

	for rec in recs:
		rec["advance"] = _glyph_advance(rec, base_size)

	for span in _build_ruby_spans(recs, float(base_size)):
		if vc < 0 or int(span["first_start"]) < vc:
			var reading: String = str(span["reading"])
			var span_center: float = (float(span["x_min"]) + float(span["x_max"])) * 0.5
			var text_width: float = base_font.get_string_size(reading, HORIZONTAL_ALIGNMENT_LEFT, -1, ruby_size).x
			var draw_x: float = clampf(span_center - text_width * 0.5, 0.0, maxf(0.0, size.x - text_width))
			var draw_y: float = float(span["y"]) - ascent - ruby_gap
			draw_string(base_font, Vector2(draw_x, draw_y), reading, HORIZONTAL_ALIGNMENT_LEFT, -1, ruby_size, color)
