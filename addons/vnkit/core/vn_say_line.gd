class_name VNSayLine
extends RefCounted
## A fully resolved line of dialogue ready for presentation.
##
## Built by [VNRuntime] whenever a `say` instruction is executed. It carries both
## the neutral markup (for debugging/translation tools) and the BBCode and typing
## plan produced by [VNText] that [VNTextLabel] consumes.

## Id of the line in the text tables (used for read tracking and localisation).
var text_id: String = ""
## Character id of the speaker, or an empty string for narration.
var speaker_id: String = ""
## Localised display name of the speaker (empty for narration).
var speaker_name: String = ""
## Nameplate colour configured for the speaker.
var speaker_color: Color = Color.WHITE
## Voice asset id (without the `voice/` prefix), or empty.
var voice_id: String = ""
## Neutral markup with variables resolved.
var markup: String = ""
## Godot BBCode for the label, including `[vrruby]` tags for ruby annotations.
var bbcode: String = ""
## Plain text without any markup (used for backlog, previews and logs).
var plain: String = ""
## Typing plan from [method VNText.typing_plan].
var typing: Dictionary = {}
## Whether this line was already read before it was shown.
var was_read: bool = false
## Locale the line was resolved in.
var locale: String = ""


## Serialises the line into a JSON-friendly dictionary (used for traces and logs).
func to_dict() -> Dictionary:
	return {
		"text_id": text_id,
		"speaker_id": speaker_id,
		"speaker_name": speaker_name,
		"voice_id": voice_id,
		"markup": markup,
		"bbcode": bbcode,
		"plain": plain,
		"was_read": was_read,
		"locale": locale,
	}


## Returns the number of visible glyphs in the line.
func glyph_count() -> int:
	return int(typing.get("total", 0))
