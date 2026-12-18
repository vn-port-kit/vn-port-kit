class_name VNTextLabel
extends RichTextLabel
## RichTextLabel subclass that renders ruby (furigana) annotations and supports
## typewriter reveal via [method set_visible_chars].
##
## Text passed to [method set_bbcode] is Godot BBCode as produced by [VNText]
## (including `[vrruby reading=...]...[/vrruby]`). Readings are painted above the
## base glyphs in `_draw()` using per-instance glyph positions recorded by
## [VNRubyEffect]. Because readings sit above the first line, give the label top
## padding equal to [method ruby_pad] (the textbox component does this
## automatically) and keep [member clip_contents] `false`.

## Reading font size relative to the base font size.
@export var ruby_scale: float = 0.5
## Colour of ruby readings.
@export var ruby_color: Color = Color("#ffd27d")
## Minimum gap (pixels) between a reading and the top of its base glyphs.
@export var ruby_gap: float = 2.0

var _ruby_effect: VNRubyEffect = null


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


## Sets the BBCode text and resets this label's ruby records.
func set_bbcode(p_bbcode: String) -> void:
	VNRubyEffect.clear_records(get_instance_id())
	text = p_bbcode
	queue_redraw()


## Reveals the first [param count] visible characters (`-1` shows everything) and
## repaints ruby readings so they follow the reveal.
func set_visible_chars(count: int) -> void:
	visible_characters = count
	queue_redraw()


## Returns how many pixels of top padding the label needs so ruby readings on the
## first line are not clipped.
func ruby_pad() -> int:
	var base_size: int = get_theme_font_size("normal_font_size")
	return int(ceil(float(base_size) * ruby_scale)) + 6


## Updates the line separation so readings on wrapped lines never overlap the line
## above. Call again after changing the font size.
func refresh_spacing() -> void:
	add_theme_constant_override("line_separation", int(ceil(float(get_theme_font_size("normal_font_size")) * ruby_scale)) + 4)
	queue_redraw()


## Groups deduplicated glyph records into distinct ruby spans.
##
## Distinguishes adjacent spans that happen to share the same reading using
## `relative_index` (`rel`), and selects a single anchor line segment when one
## ruby span wraps across lines so its reading is never drawn twice.
static func _build_ruby_spans(recs: Array[Dictionary], fallback_advance: float) -> Array[Dictionary]:
	# The effect may fire more than once per glyph; keep the left-most origin per start index.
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
			# When `rel` is recorded, a reset (e.g. 0) marks a new `[vrruby]` span.
			if next.has("rel") and prev.has("rel") and int(next["rel"]) != int(prev["rel"]) + 1:
				break
			group.append(next)
			j += 1

		# Split the span by visual baseline in case it wrapped across lines, then pick
		# the widest line segment so the reading is painted exactly once.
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
		if ts != null:
			var adv: Vector2 = ts.font_get_glyph_advance(font_rid as RID, base_size, glyph_idx)
			if adv.x > 0.0:
				return adv.x
	return float(base_size)


func _draw() -> void:
	var recs: Array[Dictionary] = VNRubyEffect.consume_records(get_instance_id())
	if recs.is_empty():
		return

	var base_font: Font = get_theme_font("normal_font")
	var base_size: int = get_theme_font_size("normal_font_size")
	var ruby_size: int = maxi(8, int(round(float(base_size) * ruby_scale)))
	var vc: int = visible_characters

	# Attach actual glyph advances before grouping so narrow glyphs centre accurately.
	for rec in recs:
		rec["advance"] = _glyph_advance(rec, base_size)

	for span in _build_ruby_spans(recs, float(base_size)):
		# Show the reading as soon as the first base glyph of the span is visible.
		if vc < 0 or int(span["first_start"]) < vc:
			var reading: String = str(span["reading"])
			var span_center: float = (float(span["x_min"]) + float(span["x_max"])) * 0.5
			var text_width: float = base_font.get_string_size(reading, HORIZONTAL_ALIGNMENT_LEFT, -1, ruby_size).x
			var draw_x: float = clampf(span_center - text_width * 0.5, 0.0, maxf(0.0, size.x - text_width))
			var draw_y: float = float(span["y"]) - float(base_size) * 0.9 - ruby_gap
			draw_string(base_font, Vector2(draw_x, draw_y), reading, HORIZONTAL_ALIGNMENT_LEFT, -1, ruby_size, ruby_color)
