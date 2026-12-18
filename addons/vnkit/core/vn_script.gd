class_name VNScript
extends RefCounted
## A compiled VN script (`.vns`, JSON) loaded from `<data_root>/scripts/`.
##
## Loading never throws: all problems are collected in [member errors] so adapters,
## tools and tests can inspect them. [VNContext] refuses to run invalid scripts.

## Script identifier (matches the file name without extension).
var script_id: String = ""
## Original source path recorded by the adapter (informational).
var source: String = ""
## The instruction array.
var instructions: Array[Dictionary] = []
## Label name -> instruction index.
var labels: Dictionary = {}
## Validation problems found while loading (empty when valid).
var errors: PackedStringArray = PackedStringArray()


## Builds a script from parsed JSON data. [param fallback_id] is used when the
## document does not carry its own `script_id`.
static func from_dict(data: Variant, fallback_id: String = "") -> VNScript:
	var s := VNScript.new()
	s.script_id = fallback_id
	if not (data is Dictionary):
		s.errors.append("script root must be a JSON object")
		return s
	var d: Dictionary = data
	s.script_id = str(d.get("script_id", fallback_id))
	s.source = str(d.get("source", ""))

	# Check the IR version before looking at instructions (1 and 1.0 are accepted;
	# fractional values such as 1.5 are not).
	var ver: Variant = d.get("ir_version", null)
	if not (ver is int or ver is float) or float(ver) != float(VNIr.IR_VERSION):
		s.errors.append("unsupported ir_version: %s (expected %d)" % [str(ver), VNIr.IR_VERSION])

	# Validate every instruction's shape first.
	var raw: Variant = d.get("instructions", null)
	if not (raw is Array):
		s.errors.append("'instructions' must be an array")
		return s
	for e in VNIr.validate_instructions(raw):
		s.errors.append(e)
	for item in (raw as Array):
		if item is Dictionary:
			s.instructions.append(item)

	# Collect labels (duplicates are errors).
	for i in range(s.instructions.size()):
		var ins: Dictionary = s.instructions[i]
		if str(ins.get("op", "")) == "label":
			var lname: String = str(ins.get("name", ""))
			if lname == "":
				continue
			if s.labels.has(lname):
				s.errors.append("instruction %d: duplicate label '%s'" % [i, lname])
			else:
				s.labels[lname] = i

	# Verify that every jump-like target resolves to a label in this script.
	for i in range(s.instructions.size()):
		var ins: Dictionary = s.instructions[i]
		var op: String = str(ins.get("op", ""))
		match op:
			"jump", "call", "if":
				if op == "jump" and ins.has("script") and str(ins["script"]) != s.script_id:
					continue
				var target: String = str(ins.get("target", ""))
				if target != "" and not s.labels.has(target):
					s.errors.append("instruction %d (%s): unknown label '%s'" % [i, op, target])
			"choice":
				var options: Variant = ins.get("options", [])
				if options is Array:
					for oi in range((options as Array).size()):
						var opt: Variant = (options as Array)[oi]
						if opt is Dictionary:
							var target: String = str((opt as Dictionary).get("target", ""))
							if target != "" and not s.labels.has(target):
								s.errors.append("instruction %d (choice): option %d targets unknown label '%s'" % [i, oi, target])
	return s


## Loads a `.vns` file from [param path]. Returns a script whose [member errors]
## describe any failure (missing file, invalid JSON, invalid IR).
static func load_file(path: String) -> VNScript:
	if not FileAccess.file_exists(path):
		var missing := VNScript.new()
		missing.script_id = path.get_file().get_basename()
		missing.errors.append("script file not found: %s" % path)
		return missing
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		var broken := VNScript.new()
		broken.script_id = path.get_file().get_basename()
		broken.errors.append("JSON parse error at line %d: %s" % [json.get_error_line(), json.get_error_message()])
		return broken
	return from_dict(json.data, path.get_file().get_basename())


## Returns `true` when no validation errors were recorded.
func is_valid() -> bool:
	return errors.is_empty()


## Returns the instruction index of [param label], or -1 when it does not exist.
func label_index(label: String) -> int:
	return int(labels.get(label, -1))


## Returns the instruction at [param pc] or an empty dictionary when out of range.
func instruction_at(pc: int) -> Dictionary:
	if pc < 0 or pc >= instructions.size():
		return {}
	return instructions[pc]


## Returns the label that points at [param pc], or an empty string.
func label_at(pc: int) -> String:
	for lname in labels:
		if int(labels[lname]) == pc:
			return str(lname)
	return ""
