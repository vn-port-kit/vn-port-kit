extends VNTestCase
## Tests for IR validation and [VNScript] loading.


func _valid_doc() -> Dictionary:
	return {
		"ir_version": 1,
		"script_id": "main",
		"instructions": [
			{"op": "label", "name": "start"},
			{"op": "say", "speaker": "alice", "text": "t_hello"},
			{"op": "choice", "options": [
				{"text": "t_choice_a", "target": "good", "set": {"var": "trust", "operator": "+=", "value": 1}},
				{"text": "t_choice_b", "target": "bad", "cond": "trust >= 1"},
			]},
			{"op": "label", "name": "good"},
			{"op": "jump", "target": "end"},
			{"op": "label", "name": "bad"},
			{"op": "label", "name": "end"},
			{"op": "end"},
		],
	}


func test_valid_script() -> void:
	var s: VNScript = VNScript.from_dict(_valid_doc(), "fallback")
	assert_true(s.is_valid(), str(s.errors))
	assert_eq(s.script_id, "main")
	assert_eq(s.instructions.size(), 8)
	assert_eq(s.label_index("start"), 0)
	assert_eq(s.label_index("good"), 3)
	assert_eq(s.label_index("missing"), -1)
	assert_eq(s.label_at(6), "end")
	assert_eq(str(s.instruction_at(1).get("op", "")), "say")
	assert_true(s.instruction_at(99).is_empty())


func test_unknown_op_and_missing_fields() -> void:
	var doc: Dictionary = _valid_doc()
	(doc["instructions"] as Array).append({"op": "teleport"})
	(doc["instructions"] as Array).append({"op": "say"})
	var s: VNScript = VNScript.from_dict(doc)
	assert_false(s.is_valid())
	assert_eq(s.errors.size(), 2)
	assert_has(s.errors[0], "unknown op 'teleport'")
	assert_has(s.errors[1], "missing required field 'text'")


func test_bad_ir_version() -> void:
	var doc: Dictionary = _valid_doc()
	doc["ir_version"] = 2
	var s: VNScript = VNScript.from_dict(doc)
	assert_false(s.is_valid())
	assert_has(s.errors[0], "unsupported ir_version")
	# Fractional versions are rejected; 1.0 is accepted as version 1.
	doc["ir_version"] = 1.5
	assert_false(VNScript.from_dict(doc).is_valid())
	doc["ir_version"] = 1.0
	assert_true(VNScript.from_dict(doc).is_valid())
	doc["ir_version"] = "1"
	assert_false(VNScript.from_dict(doc).is_valid())


func test_duplicate_label() -> void:
	var doc: Dictionary = _valid_doc()
	(doc["instructions"] as Array).append({"op": "label", "name": "good"})
	var s: VNScript = VNScript.from_dict(doc)
	assert_false(s.is_valid())
	assert_has(str(s.errors[0]), "duplicate label 'good'")


func test_unknown_targets() -> void:
	var doc: Dictionary = _valid_doc()
	doc["instructions"] = [
		{"op": "label", "name": "start"},
		{"op": "jump", "target": "nowhere"},
		{"op": "if", "cond": "true", "target": "also_nowhere"},
		{"op": "call", "target": "still_nowhere"},
		{"op": "choice", "options": [{"text": "t_a", "target": "gone"}]},
	]
	var s: VNScript = VNScript.from_dict(doc)
	assert_false(s.is_valid())
	assert_eq(s.errors.size(), 4, str(s.errors))


func test_cross_script_jump_target_is_not_checked_locally() -> void:
	var doc: Dictionary = {
		"ir_version": 1,
		"script_id": "main",
		"instructions": [
			{"op": "label", "name": "start"},
			{"op": "jump", "target": "start", "script": "epilogue"},
			{"op": "jump", "target": "missing", "script": "main"},
		],
	}
	var s: VNScript = VNScript.from_dict(doc)
	assert_false(s.is_valid())
	assert_eq(s.errors.size(), 1)
	assert_has(str(s.errors[0]), "unknown label 'missing'")


func test_invalid_fields() -> void:
	assert_has(VNIr.validate_instruction({"op": "set", "var": "x"}, 0), "missing required field 'operator'")
	assert_has(VNIr.validate_instruction({"op": "set", "var": "x", "operator": "**", "value": 1}, 0), "invalid operator")
	assert_eq(VNIr.validate_instruction({"op": "set", "var": "x", "operator": "+=", "value": 1}, 0), "")
	assert_has(VNIr.validate_instruction({"op": "if", "cond": "x >=", "target": "a"}, 0), "invalid condition")
	assert_has(VNIr.validate_instruction({"op": "choice", "options": []}, 0), "non-empty")
	assert_has(VNIr.validate_instruction({"op": "choice", "options": [{"text": "t"}]}, 0), "needs 'text' and 'target'")
	assert_has(VNIr.validate_instruction({"op": "wait", "sec": -1}, 0), "non-negative")
	assert_has(VNIr.validate_instruction({"op": "label", "name": ""}, 0), "must not be empty")
	assert_eq(VNIr.validate_instruction({"op": "char_show", "char": "a", "pose": "smile", "pos": 0.5}, 0), "")
	assert_eq(VNIr.validate_instruction("not a dict", 0), "instruction 0: expected an object")
	assert_has(VNIr.validate_instruction({"op": "choice", "options": [{"text": "t", "target": "a", "set": {"var": "x", "operator": "**", "value": 1}}]}, 0), "invalid set operator")
	assert_has(VNIr.validate_instruction({"op": "choice", "options": [{"text": "t", "target": "a", "set": "bad"}]}, 0), "'set' must be an object")
	assert_has(VNIr.validate_instruction({"op": "bgm", "id": "b", "fade": "fast"}, 0), "'fade'")
	assert_has(VNIr.validate_instruction({"op": "bgm", "id": "b", "fade": true}, 0), "'fade'")


func test_load_file_errors() -> void:
	var missing: VNScript = VNScript.load_file("res://tests/fixtures/does_not_exist.vns")
	assert_false(missing.is_valid())
	assert_has(str(missing.errors[0]), "not found")

	var bad_json_path: String = "user://_vnkit_tests/bad_json_script.vns"
	VNStorage.write_text(bad_json_path, "{not json")
	var broken: VNScript = VNScript.load_file(bad_json_path)
	assert_false(broken.is_valid())
	assert_has(str(broken.errors[0]), "JSON parse error")
	VNStorage.remove_file(bad_json_path)


func test_library_loads_and_caches() -> void:
	var env: VNTestEnv = VNTestEnv.create({"name": "scriptlib"})
	env.write_script("main", _valid_doc()["instructions"])
	env.write_script("broken", [{"op": "nope"}])
	var lib: VNScriptLibrary = env.ctx.scripts
	assert_true(lib.exists("main"))
	assert_true("main" in lib.all_ids())
	var s1: VNScript = lib.load_script("main")
	var s2: VNScript = lib.load_script("main")
	assert_not_null(s1)
	assert_true(s1 == s2, "library should cache scripts")
	assert_null(lib.load_script("broken"))
	assert_has(str(lib.errors_for("broken")), "unknown op")
	assert_null(lib.load_script("absent"))
	env.cleanup()


func test_empty_flow_destinations_are_errors() -> void:
	for ins in [
		{"op": "jump", "target": ""},
		{"op": "call", "target": " "},
		{"op": "jump", "target": "start", "script": ""},
		{"op": "choice", "options": [{"text": "t", "target": ""}]},
	]:
		assert_ne(VNIr.validate_instruction(ins, 0), "", str(ins))
