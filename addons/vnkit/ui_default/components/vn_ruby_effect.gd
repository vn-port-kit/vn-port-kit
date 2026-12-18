class_name VNRubyEffect
extends RichTextEffect
## RichTextEffect backing ruby (furigana) rendering in [VNTextLabel].
##
## Godot 4.7's RichTextLabel has no built-in ruby tag, so [VNText] emits
## `[vrruby reading=...]base[/vrruby]` and this effect records the layout position
## of every base glyph while the label draws. [VNTextLabel] then paints the reading
## above the base glyphs in its own `_draw()` pass.
##
## Records are stored in a static array because RichTextLabel may duplicate effect
## resources internally; [VNTextLabel] consumes and clears the array on every draw.

## BBCode tag handled by this effect.
var bbcode: String = "vrruby"
## Glyph records collected during the current draw pass.
static var records: Array[Dictionary] = []


func _process_custom_fx(char_fx: CharFXTransform) -> bool:
	records.append({
		"start": char_fx.range.x,
		"end": char_fx.range.y,
		"origin": char_fx.transform.origin,
		"glyph_index": char_fx.glyph_index,
		"reading": str(char_fx.env.get("reading", "")),
	})
	return true
