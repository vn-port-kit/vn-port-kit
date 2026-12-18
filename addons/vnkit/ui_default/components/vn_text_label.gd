class_name VNTextLabel
extends RichTextLabel
## RichTextLabel subclass that renders ruby (furigana) annotations and supports
## typewriter reveal via [method set_visible_chars].
##
## Text passed to [method set_bbcode] is Godot BBCode as produced by [VNText]
## (including `[vrruby reading=...]...[/vrruby]`). Readings are painted above the
## base glyphs in `_draw()` using glyph positions recorded by [VNRubyEffect].
## Because readings sit above the first line, give the label top padding equal to
## [method ruby_pad] (the textbox component does this automatically) and keep
## [member clip_contents] `false`.

## Reading font size relative to the base font size.
@export var ruby_scale: float = 0.5
## Colour of ruby readings.
@export var ruby_color: Color = Color("#ffd27d")
## Minimum gap (pixels) between a reading and the top of its base glyphs.
@export var ruby_gap: float = 2.0


func _init() -> void:
	bbcode_enabled = true
	clip_contents = false
	scroll_active = false
	fit_content = true
	selection_enabled = false
	context_menu_enabled = false
	autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	install_effect(VNRubyEffect.new())


func _ready() -> void:
	refresh_spacing()


## Sets the BBCode text and resets ruby records.
func set_bbcode(p_bbcode: String) -> void:
	VNRubyEffect.records.clear()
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


func _draw() -> void:
	# Collect the latest glyph positions recorded by the ruby effect.
	var recs: Array[Dictionary] = VNRubyEffect.records
	if recs.is_empty():
		return
	VNRubyEffect.records = []

	# The effect fires twice per glyph (real glyph + placeholder); keep the left-most
	# origin for each parsed-text index.
	var glyphs: Dictionary = {}
	for rec in recs:
		var start: int = int(rec.get("start", -1))
		if start < 0:
			continue
		var origin: Vector2 = rec.get("origin", Vector2.ZERO)
		if not glyphs.has(start) or origin.x < float(glyphs[start].get("origin", Vector2.ZERO).x):
			glyphs[start] = rec
	if glyphs.is_empty():
		return

	var base_font: Font = get_theme_font("normal_font")
	var base_size: int = get_theme_font_size("normal_font_size")
	var ruby_size: int = maxi(8, int(round(float(base_size) * ruby_scale)))
	var vc: int = visible_characters
	var keys: Array = glyphs.keys()
	keys.sort()

	# Merge consecutive glyphs that share the same reading on the same line into one
	# ruby group, then draw the reading centred above the group.
	var i: int = 0
	while i < keys.size():
		var first: Dictionary = glyphs[keys[i]]
		var reading: String = str(first.get("reading", ""))
		if reading == "":
			i += 1
			continue
		var first_origin: Vector2 = first.get("origin", Vector2.ZERO)
		var x_min: float = first_origin.x
		var x_max: float = first_origin.x
		var baseline_y: float = first_origin.y
		var j: int = i + 1
		while j < keys.size():
			var prev: Dictionary = glyphs[keys[j - 1]]
			var next: Dictionary = glyphs[keys[j]]
			var next_origin: Vector2 = next.get("origin", Vector2.ZERO)
			if str(next.get("reading", "")) != reading:
				break
			if int(next.get("start", -1)) != int(prev.get("start", -2)) + 1:
				break
			if absf(next_origin.y - baseline_y) > 1.0:
				break
			x_max = maxf(x_max, next_origin.x)
			j += 1
		# Show the reading as soon as the first base glyph of the group is visible.
		if vc < 0 or int(first.get("start", 0)) < vc:
			var span_center: float = (x_min + x_max + float(base_size)) * 0.5
			var text_width: float = base_font.get_string_size(reading, HORIZONTAL_ALIGNMENT_LEFT, -1, ruby_size).x
			var draw_x: float = clampf(span_center - text_width * 0.5, 0.0, maxf(0.0, size.x - text_width))
			var draw_y: float = baseline_y - float(base_size) * 0.9 - ruby_gap
			draw_string(base_font, Vector2(draw_x, draw_y), reading, HORIZONTAL_ALIGNMENT_LEFT, -1, ruby_size, ruby_color)
		i = j
