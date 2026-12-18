class_name VNStarfield
extends Control
## Decorative, deterministic twinkling starfield drawn with `_draw()`.
##
## Used behind the default title, gallery and ending screens to give the UI some
## atmosphere without any textures. Purely cosmetic; ignores the mouse.

## Number of stars to scatter across the control.
@export var star_count: int = 90
## Seed so the layout is stable between runs.
@export var star_seed: int = 20261218
## When `false`, the stars are drawn once without animation.
@export var animated: bool = true

var _stars: Array[Dictionary] = []
var _time: float = 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	_build_stars()
	set_process(animated)


func _build_stars() -> void:
	_stars.clear()
	var state: int = star_seed & 0xFFFFFFFF
	if state == 0:
		state = 1
	for i in range(star_count):
		# xorshift32 keeps the star layout independent from global RNG state.
		state ^= (state << 13) & 0xFFFFFFFF
		state ^= state >> 17
		state ^= (state << 5) & 0xFFFFFFFF
		state &= 0xFFFFFFFF
		var rx: float = float(state) / 4294967296.0
		state ^= (state << 13) & 0xFFFFFFFF
		state ^= state >> 17
		state ^= (state << 5) & 0xFFFFFFFF
		state &= 0xFFFFFFFF
		var ry: float = float(state) / 4294967296.0
		state ^= (state << 13) & 0xFFFFFFFF
		state ^= state >> 17
		state ^= (state << 5) & 0xFFFFFFFF
		state &= 0xFFFFFFFF
		var rr: float = float(state) / 4294967296.0
		_stars.append({
			"x": rx,
			"y": ry,
			"size": 1.0 + rr * 2.2,
			"phase": rr * TAU * 4.0,
			"speed": 0.6 + rr * 1.8,
			"tint": rr,
		})
	queue_redraw()


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w <= 0.0 or h <= 0.0:
		return
	for star in _stars:
		var pulse: float = 0.55 + 0.45 * sin(_time * float(star["speed"]) + float(star["phase"]))
		var col: Color = VNTheme.GOLD_SOFT.lerp(Color("#c9c2ff"), float(star["tint"]))
		col.a = 0.25 + 0.6 * pulse
		var pos := Vector2(float(star["x"]) * w, float(star["y"]) * h)
		var r: float = float(star["size"]) * (0.75 + 0.25 * pulse)
		draw_circle(pos, r, col)
		if r > 2.4:
			# Larger stars get a subtle cross glint.
			draw_line(pos - Vector2(r * 2.6, 0), pos + Vector2(r * 2.6, 0), Color(col, col.a * 0.45), 1.0)
			draw_line(pos - Vector2(0, r * 2.6), pos + Vector2(0, r * 2.6), Color(col, col.a * 0.45), 1.0)
