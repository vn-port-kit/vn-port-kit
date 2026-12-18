class_name VNIr
extends RefCounted
## Definition of the VN Port Kit normalised instruction set (IR v1).
##
## Adapters compile original engine scripts (KAG `.ks`, System4, BGI, ...) into
## JSON `.vns` files made of these instructions. The runtime only ever executes
## this instruction set, so adding an adapter never touches core or UI code.
## See `docs/IR_SPEC.md` for the full specification.

## Version written into every `.vns` file. Bump when the instruction set changes incompatibly.
const IR_VERSION: int = 1

## All instruction opcodes understood by [VNRuntime].
const OPS: Array = [
	"nop", "label", "jump", "call", "ret", "if", "set", "choice",
	"say", "text_clear", "wait", "chapter", "plugin", "end",
	"bg", "char_show", "char_hide", "char_hide_all", "cg_show", "cg_hide",
	"fx", "transition", "movie",
	"bgm", "bgm_stop", "se",
]

## Required fields per opcode. Optional fields are documented in `docs/IR_SPEC.md`.
const REQUIRED_FIELDS: Dictionary = {
	"nop": [],
	"label": ["name"],
	"jump": ["target"],
	"call": ["target"],
	"ret": [],
	"if": ["cond", "target"],
	"set": ["var", "operator", "value"],
	"choice": ["options"],
	"say": ["text"],
	"text_clear": [],
	"wait": ["sec"],
	"chapter": ["text"],
	"plugin": ["id"],
	"end": [],
	"bg": ["id"],
	"char_show": ["char", "pose", "pos"],
	"char_hide": ["char"],
	"char_hide_all": [],
	"cg_show": ["id"],
	"cg_hide": [],
	"fx": ["name"],
	"transition": ["kind"],
	"movie": ["id"],
	"bgm": ["id"],
	"bgm_stop": [],
	"se": ["id"],
}

## Assignment operators accepted by the `set` instruction.
const SET_OPS: Array = ["=", "+=", "-="]

## Stage character positions understood by the default UI. Adapters may also emit a
## float between 0.0 and 1.0 for free horizontal placement.
const NAMED_POSITIONS: Array = ["far_left", "left", "center", "right", "far_right"]


## Returns `true` when [param op] is a known opcode.
static func is_op(op: String) -> bool:
	return op in OPS


## Validates the fields of one instruction. Returns an error message or "" when valid.
static func validate_instruction(ins: Variant, index: int) -> String:
	if not (ins is Dictionary):
		return "instruction %d: expected an object" % index
	var op: String = str(ins.get("op", ""))
	if op == "":
		return "instruction %d: missing 'op'" % index
	if not is_op(op):
		return "instruction %d: unknown op '%s'" % [index, op]
	for field in REQUIRED_FIELDS[op]:
		if not ins.has(field):
			return "instruction %d (%s): missing required field '%s'" % [index, op, field]
	if op in ["jump", "call", "if"]:
		if not (ins.target is String) or ins.target.strip_edges() == "":
			return "instruction %d (%s): target must be a non-empty string" % [index, op]
		if op == "jump" and ins.has("script") and (not (ins.script is String) or ins.script.strip_edges() == ""):
			return "instruction %d (jump): script must be a non-empty string" % index
	match op:
		"label":
			if not (ins.name is String) or ins.name.strip_edges() == "":
				return "instruction %d: label name must not be empty" % index
		"if":
			var err: String = VNCondition.validate(str(ins["cond"]))
			if err != "":
				return "instruction %d (if): invalid condition: %s" % [index, err]
		"set":
			if not str(ins["operator"]) in SET_OPS:
				return "instruction %d (set): invalid operator '%s'" % [index, str(ins["operator"])]
		"choice":
			var options: Variant = ins["options"]
			if not (options is Array) or (options as Array).is_empty():
				return "instruction %d (choice): 'options' must be a non-empty array" % index
			for oi in range((options as Array).size()):
				var opt: Variant = (options as Array)[oi]
				if not (opt is Dictionary):
					return "instruction %d (choice): option %d must be an object" % [index, oi]
				if not opt.has("text") or not opt.has("target"):
					return "instruction %d (choice): option %d needs 'text' and 'target'" % [index, oi]
				if not (opt.target is String) or opt.target.strip_edges() == "":
					return "instruction %d (choice): option %d needs a non-empty target" % [index, oi]
				if opt.has("cond") and str(opt["cond"]) != "":
					var cerr: String = VNCondition.validate(str(opt["cond"]))
					if cerr != "":
						return "instruction %d (choice): option %d invalid condition: %s" % [index, oi, cerr]
				if opt.has("set") and opt["set"] != null:
					if not (opt["set"] is Dictionary):
						return "instruction %d (choice): option %d 'set' must be an object" % [index, oi]
					var opt_set: Dictionary = opt["set"]
					if opt_set.has("operator") and not str(opt_set["operator"]) in SET_OPS:
						return "instruction %d (choice): option %d invalid set operator '%s'" % [index, oi, str(opt_set["operator"])]
		"wait":
			if not (typeof(ins["sec"]) in [TYPE_INT, TYPE_FLOAT]) or float(ins["sec"]) < 0.0:
				return "instruction %d (wait): 'sec' must be a non-negative number" % index
		"char_show":
			var pos: Variant = ins["pos"]
			if not (pos is String or pos is float or pos is int):
				return "instruction %d (char_show): 'pos' must be a name or a number" % index
		"bgm":
			if ins.has("fade") and (not (typeof(ins["fade"]) in [TYPE_INT, TYPE_FLOAT]) or float(ins["fade"]) < 0.0):
				return "instruction %d (bgm): 'fade' must not be negative" % index
	return ""


## Validates a whole instruction array and returns all errors found.
static func validate_instructions(instructions: Variant) -> PackedStringArray:
	var errors: PackedStringArray = PackedStringArray()
	if not (instructions is Array):
		errors.append("'instructions' must be an array")
		return errors
	for i in range((instructions as Array).size()):
		var err: String = validate_instruction((instructions as Array)[i], i)
		if err != "":
			errors.append(err)
	return errors
