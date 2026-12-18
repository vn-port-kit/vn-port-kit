class_name VNTestCase
extends RefCounted
## Minimal zero-dependency test case base class for the headless GDScript suite.
##
## Test files live in `tests/test_*.gd`, extend [VNTestCase] and define methods
## whose names start with `test_`. Optional `before_each()` / `after_each()` hooks
## run around every test method. Assertions record failures instead of aborting,
## so one test can report several problems at once.

## Failure messages recorded by the current test method.
var failures: PackedStringArray = PackedStringArray()
## Name of the running test (set by the runner).
var test_name: String = ""


## Clears recorded failures before a test method starts.
func reset_failures() -> void:
	failures = PackedStringArray()


## Records a failure.
func fail(message: String) -> void:
	failures.append(message)


## Asserts that [param condition] is `true`.
func assert_true(condition: bool, message: String = "") -> bool:
	if not condition:
		fail(_suffix("expected true", message))
	return condition


## Asserts that [param condition] is `false`.
func assert_false(condition: bool, message: String = "") -> bool:
	if condition:
		fail(_suffix("expected false", message))
	return not condition


## Asserts that [param actual] equals [param expected] (`==`).
func assert_eq(actual: Variant, expected: Variant, message: String = "") -> bool:
	if not _values_equal(actual, expected):
		fail(_suffix("expected %s, got %s" % [_show(expected), _show(actual)], message))
		return false
	return true


## Asserts that [param actual] does not equal [param unexpected].
func assert_ne(actual: Variant, unexpected: Variant, message: String = "") -> bool:
	if _values_equal(actual, unexpected):
		fail(_suffix("expected a value different from %s" % _show(unexpected), message))
		return false
	return true


## Asserts that two floats are within [param eps] of each other.
func assert_almost_eq(actual: float, expected: float, eps: float = 0.0001, message: String = "") -> bool:
	if absf(actual - expected) > eps:
		fail(_suffix("expected %s ± %s, got %s" % [str(expected), str(eps), str(actual)], message))
		return false
	return true


## Asserts that [param value] is `null`.
func assert_null(value: Variant, message: String = "") -> bool:
	if value != null:
		fail(_suffix("expected null, got %s" % _show(value), message))
		return false
	return true


## Asserts that [param value] is not `null`.
func assert_not_null(value: Variant, message: String = "") -> bool:
	if value == null:
		fail(_suffix("expected a value, got null", message))
		return false
	return true


## Asserts that [param container] contains [param item] (Dictionary key, Array item
## or substring of a String).
func assert_has(container: Variant, item: Variant, message: String = "") -> bool:
	var ok: bool = false
	if container is Dictionary:
		ok = (container as Dictionary).has(item)
	elif container is Array:
		ok = (container as Array).has(item)
	elif container is PackedStringArray:
		ok = (container as PackedStringArray).has(item)
	elif container is String:
		ok = (container as String).contains(str(item))
	if not ok:
		fail(_suffix("expected %s to contain %s" % [_show(container), _show(item)], message))
	return ok


## Asserts that [param container] does not contain [param item].
func assert_not_has(container: Variant, item: Variant, message: String = "") -> bool:
	var ok: bool = false
	if container is Dictionary:
		ok = not (container as Dictionary).has(item)
	elif container is Array:
		ok = not (container as Array).has(item)
	elif container is PackedStringArray:
		ok = not (container as PackedStringArray).has(item)
	elif container is String:
		ok = not (container as String).contains(str(item))
	if not ok:
		fail(_suffix("expected %s not to contain %s" % [_show(container), _show(item)], message))
	return ok


## Asserts `actual > threshold`.
func assert_gt(actual: float, threshold: float, message: String = "") -> bool:
	if not (actual > threshold):
		fail(_suffix("expected %s > %s" % [str(actual), str(threshold)], message))
		return false
	return true


## Asserts `actual < threshold`.
func assert_lt(actual: float, threshold: float, message: String = "") -> bool:
	if not (actual < threshold):
		fail(_suffix("expected %s < %s" % [str(actual), str(threshold)], message))
		return false
	return true


func _suffix(text: String, message: String) -> String:
	return text if message == "" else "%s (%s)" % [text, message]


func _values_equal(a: Variant, b: Variant) -> bool:
	# Arrays and dictionaries compare deeply with == in GDScript; guard
	# incompatible Variant types so mismatched assertions fail cleanly instead
	# of raising a GDScript runtime error.
	var ta: int = typeof(a)
	var tb: int = typeof(b)
	if ta == tb:
		return a == b
	if (ta == TYPE_INT or ta == TYPE_FLOAT) and (tb == TYPE_INT or tb == TYPE_FLOAT):
		return float(a) == float(b)
	if (ta == TYPE_STRING or ta == TYPE_STRING_NAME) and (tb == TYPE_STRING or tb == TYPE_STRING_NAME):
		return String(a) == String(b)
	return false


func _show(value: Variant) -> String:
	if value is String:
		return "\"%s\"" % str(value)
	if value is Array:
		return "Array(%d) %s" % [(value as Array).size(), str(value)]
	if value is Dictionary:
		return "Dict(%d) %s" % [(value as Dictionary).size(), str(value)]
	return str(value)
