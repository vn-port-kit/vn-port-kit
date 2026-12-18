class_name VNRubyEffect
extends RichTextEffect
## RichTextEffect backing ruby (furigana) rendering in [VNTextLabel].
##
## Godot 4.7's RichTextLabel has no built-in ruby tag, so [VNText] emits
## `[vrruby reading=...]base[/vrruby]` and this effect records the layout position
## of every base glyph while the label draws. [VNTextLabel] then paints the reading
## above the base glyphs in its own `_draw()` pass.
##
## Records are keyed by [member owner_id] so multiple [VNTextLabel] instances can
## render simultaneously without interfering with each other even if Godot
## duplicates the effect resource internally.

## BBCode tag handled by this effect.
var bbcode: String = "vrruby"
## Instance id of the owning [VNTextLabel] (0 uses the legacy shared bucket).
@export var owner_id: int = 0
## Legacy shared array kept for backwards compatibility when [member owner_id] is 0.
static var records: Array[Dictionary] = []
## Per-label glyph buffers: owner_id (int) -> Array[Dictionary].
static var records_by_owner: Dictionary = {}


## Returns and clears the glyph records collected for [param p_owner_id].
static func consume_records(p_owner_id: int) -> Array[Dictionary]:
	if p_owner_id == 0:
		var out: Array[Dictionary] = records
		records = []
		return out
	var bucket: Variant = records_by_owner.get(p_owner_id, null)
	records_by_owner.erase(p_owner_id)
	if bucket is Array:
		return bucket as Array[Dictionary]
	return []


## Drops any buffered glyph records for [param p_owner_id].
static func clear_records(p_owner_id: int) -> void:
	if p_owner_id == 0:
		records.clear()
		return
	records_by_owner.erase(p_owner_id)


func _process_custom_fx(char_fx: CharFXTransform) -> bool:
	var rec: Dictionary = {
		"start": char_fx.range.x,
		"end": char_fx.range.y,
		"rel": char_fx.relative_index,
		"origin": char_fx.transform.origin,
		"glyph_index": char_fx.glyph_index,
		"font": char_fx.font,
		"reading": str(char_fx.env.get("reading", "")),
	}
	if owner_id == 0:
		records.append(rec)
	else:
		if not records_by_owner.has(owner_id):
			var fresh: Array[Dictionary] = []
			records_by_owner[owner_id] = fresh
		(records_by_owner[owner_id] as Array[Dictionary]).append(rec)
	return true
