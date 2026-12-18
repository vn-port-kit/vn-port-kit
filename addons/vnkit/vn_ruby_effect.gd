class_name VNRubyEffect
extends RichTextEffect
## RichTextEffect backing ruby (furigana) rendering in [VNTextLabel].
##
## Godot 4's RichTextLabel has no built-in ruby tag, so [VNText] emits
## `[vrruby reading=...]base[/vrruby]` and this effect records glyph layout
## positions per owning label instance (`owner_id`).

var bbcode: String = "vrruby"
@export var owner_id: int = 0

static var records: Array[Dictionary] = []
static var records_by_owner: Dictionary = {}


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
