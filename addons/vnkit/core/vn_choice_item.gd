class_name VNChoiceItem
extends RefCounted
## One selectable option of a `choice` instruction, resolved for presentation.

## Zero-based index passed back through the `choice_selected` intent.
var index: int = 0
## Text table id of the option label.
var text_id: String = ""
## Neutral markup with variables resolved.
var markup: String = ""
## Plain text of the option.
var plain: String = ""
## Label to jump to when selected.
var target: String = ""
## Raw condition that was evaluated to include this option (empty when unconditional).
var cond: String = ""
## Optional state mutation applied when the option is selected.
var set_var: String = ""
## Operator for [member set_var] (`=`, `+=`, `-=`).
var set_op: String = "="
## Value for [member set_var].
var set_value: Variant = null


## Serialises the option into a JSON-friendly dictionary.
func to_dict() -> Dictionary:
	return {
		"index": index,
		"text_id": text_id,
		"plain": plain,
		"target": target,
	}
