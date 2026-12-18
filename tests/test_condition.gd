extends VNTestCase
## Tests for the [VNCondition] expression evaluator.


func test_literals_and_flags() -> void:
	var flags: Dictionary = {"trust": 3, "name": "Haru", "has_key": true, "empty": ""}
	assert_true(VNCondition.evaluate("true", {}))
	assert_false(VNCondition.evaluate("false", {}))
	assert_true(VNCondition.evaluate("has_key", flags))
	assert_false(VNCondition.evaluate("missing_flag", flags))
	assert_true(VNCondition.evaluate("trust", flags))
	assert_false(VNCondition.evaluate("empty", flags))
	assert_true(VNCondition.evaluate("trust == 3", flags))
	assert_false(VNCondition.evaluate("trust == 4", flags))


func test_comparisons() -> void:
	var flags: Dictionary = {"trust": 3, "affection": 2.5, "name": "Haru"}
	assert_true(VNCondition.evaluate("trust >= 3", flags))
	assert_true(VNCondition.evaluate("trust > 2", flags))
	assert_false(VNCondition.evaluate("trust > 3", flags))
	assert_true(VNCondition.evaluate("trust <= 3", flags))
	assert_true(VNCondition.evaluate("trust < 4", flags))
	assert_true(VNCondition.evaluate("trust != 4", flags))
	assert_true(VNCondition.evaluate("affection > 2.4", flags))
	assert_true(VNCondition.evaluate("affection == 2.5", flags))
	assert_true(VNCondition.evaluate("name == \"Haru\"", flags))
	assert_true(VNCondition.evaluate("name == 'Haru'", flags))
	assert_false(VNCondition.evaluate("name == \"Mio\"", flags))
	assert_true(VNCondition.evaluate("name != \"Mio\"", flags))
	assert_true(VNCondition.evaluate("name > \"A\"", flags))
	assert_true(VNCondition.evaluate("trust == 3.0", flags))


func test_boolean_logic_and_precedence() -> void:
	var flags: Dictionary = {"a": true, "b": false, "trust": 3, "route": "mio"}
	assert_true(VNCondition.evaluate("a && !b", flags))
	assert_false(VNCondition.evaluate("a && b", flags))
	assert_true(VNCondition.evaluate("b || a", flags))
	assert_true(VNCondition.evaluate("a and not b", flags))
	assert_false(VNCondition.evaluate("a and b or false", flags))
	assert_true(VNCondition.evaluate("a and (b or true)", flags))
	assert_true(VNCondition.evaluate("!(trust < 2)", flags))
	assert_true(VNCondition.evaluate("not (trust == 4)", flags))
	assert_true(VNCondition.evaluate("trust >= 3 && route == \"mio\"", flags))
	assert_false(VNCondition.evaluate("trust >= 3 && route == \"shiori\"", flags))
	# `+` is not part of the language; validation must report it.
	assert_ne(VNCondition.validate("trust + 1"), "")


func test_missing_and_non_comparable_values() -> void:
	var flags: Dictionary = {"trust": 3, "name": "Haru", "flag": true}
	assert_true(VNCondition.evaluate("missing == false", flags))
	assert_true(VNCondition.evaluate("missing != true", flags))
	assert_false(VNCondition.evaluate("missing == 0", flags))
	assert_false(VNCondition.evaluate("trust > \"abc\"", flags))
	assert_false(VNCondition.evaluate("flag == 1", flags))
	assert_true(VNCondition.evaluate("flag == true", flags))


func test_negative_numbers() -> void:
	var flags: Dictionary = {"delta": -2, "ratio": -0.5}
	assert_true(VNCondition.evaluate("delta < 0", flags))
	assert_true(VNCondition.evaluate("delta == -2", flags))
	assert_true(VNCondition.evaluate("delta <= -2", flags))
	assert_true(VNCondition.evaluate("ratio < -0.25", flags))


func test_validation_errors() -> void:
	assert_eq(VNCondition.validate("trust >= 2 && flag"), "")
	assert_eq(VNCondition.validate(""), "empty condition")
	assert_ne(VNCondition.validate("trust >="), "")
	assert_ne(VNCondition.validate("(trust > 1"), "")
	assert_ne(VNCondition.validate("trust > 1)"), "")
	assert_ne(VNCondition.validate("name == \"unterminated"), "")
	assert_ne(VNCondition.validate("trust @ 2"), "")
	assert_false(VNCondition.evaluate("trust >=", {"trust": 1}))
	assert_false(VNCondition.evaluate("", {}))


func test_escaped_strings() -> void:
	var flags: Dictionary = {"quote": "it's"}
	assert_true(VNCondition.evaluate("quote == 'it\\'s'", flags))
	assert_true(VNCondition.evaluate("quote == \"it's\"", flags))
