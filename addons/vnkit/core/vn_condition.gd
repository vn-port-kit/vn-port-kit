class_name VNCondition
extends RefCounted
## Evaluator for the small, side-effect-free condition language used by IR `if`
## instructions and conditional choice options.
##
## Grammar (lowest to highest precedence):
## [codeblock]
## expr    := or
## or      := and ( ("||" | "or") and )*
## and     := not ( ("&&" | "and") not )*
## not     := ("!" | "not") not | compare
## compare := primary ( ("==" | "!=" | ">=" | "<=" | ">" | "<") primary )?
## primary := "(" expr ")" | number | string | "true" | "false" | identifier
## [/codeblock]
## Identifiers are looked up in the flag dictionary; missing flags evaluate to `false`.
## Adapters compile original engine expressions (for example KAG `f.trust >= 2`) into
## this syntax so that no scripting runtime is needed at play time.

## Last error produced while parsing/evaluating (empty when successful).
var error: String = ""

var _tokens: Array[Dictionary] = []
var _pos: int = 0
var _flags: Dictionary = {}


## Evaluates [param expr] against [param flags]. Returns `false` on any error.
static func evaluate(expr: String, flags: Dictionary) -> bool:
	var parser := VNCondition.new()
	return parser.eval(expr, flags)


## Returns an error message when [param expr] is invalid, or an empty string when valid.
static func validate(expr: String) -> String:
	var parser := VNCondition.new()
	parser.eval(expr, {})
	return parser.error


## Evaluates [param expr] against [param flags]; check [member error] afterwards.
func eval(expr: String, flags: Dictionary) -> bool:
	error = ""
	_flags = flags
	_tokens = _tokenize(expr)
	_pos = 0
	if error != "":
		return false
	if _tokens.is_empty():
		error = "empty condition"
		return false
	var value: Variant = _parse_or()
	if error == "" and _pos < _tokens.size():
		error = "unexpected token '%s' at position %d" % [str(_tokens[_pos].get("v", "?")), _pos]
	if error != "":
		return false
	return _truthy(value)


# --- Tokenizer -------------------------------------------------------------

func _tokenize(expr: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var i: int = 0
	var n: int = expr.length()
	while i < n:
		var c: String = expr[i]
		if c == " " or c == "\t" or c == "\n" or c == "\r":
			i += 1
			continue
		# Two-character operators first.
		if i + 1 < n:
			var two: String = expr.substr(i, 2)
			if two in ["||", "&&", "==", "!=", ">=", "<="]:
				out.append({"t": "op", "v": two})
				i += 2
				continue
		# Single-character operators and parentheses.
		if c in ["!", ">", "<", "(", ")"]:
			out.append({"t": "op", "v": c})
			i += 1
			continue
		# Numbers (including a leading minus sign).
		if _is_digit(c) or (c == "-" and i + 1 < n and _is_digit(expr[i + 1])):
			var start: int = i
			i += 1
			var is_float: bool = false
			while i < n and (_is_digit(expr[i]) or (expr[i] == "." and not is_float and i + 1 < n and _is_digit(expr[i + 1]))):
				if expr[i] == ".":
					is_float = true
				i += 1
			var raw: String = expr.substr(start, i - start)
			out.append({"t": "num", "v": raw.to_float() if is_float else raw.to_int()})
			continue
		# Quoted strings.
		if c == "\"" or c == "'":
			var quote: String = c
			i += 1
			var buf: String = ""
			var closed: bool = false
			while i < n:
				var ch: String = expr[i]
				if ch == "\\" and i + 1 < n:
					var esc: String = expr[i + 1]
					match esc:
						"n":
							buf += "\n"
						"t":
							buf += "\t"
						_:
							buf += esc
					i += 2
					continue
				if ch == quote:
					closed = true
					i += 1
					break
				buf += ch
				i += 1
			if not closed:
				error = "unterminated string literal"
				return out
			out.append({"t": "str", "v": buf})
			continue
		# Identifiers and keywords.
		if _is_ident_start(c):
			var start: int = i
			i += 1
			while i < n and _is_ident_part(expr[i]):
				i += 1
			out.append({"t": "ident", "v": expr.substr(start, i - start)})
			continue
		error = "unexpected character '%s'" % c
		return out
	return out


func _is_digit(c: String) -> bool:
	return c >= "0" and c <= "9"


func _is_ident_start(c: String) -> bool:
	return (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or c == "_"


func _is_ident_part(c: String) -> bool:
	return _is_ident_start(c) or _is_digit(c) or c == "." or c == ":" or c >= "\u0080"


# --- Recursive descent parser ------------------------------------------------

func _peek() -> Dictionary:
	if _pos < _tokens.size():
		return _tokens[_pos]
	return {}


func _match_op(values: Array) -> String:
	var tok: Dictionary = _peek()
	if tok.get("t", "") == "op" and tok.get("v", "") in values:
		_pos += 1
		return str(tok["v"])
	return ""


func _match_keyword(word: String) -> bool:
	var tok: Dictionary = _peek()
	if tok.get("t", "") == "ident" and str(tok.get("v", "")).to_lower() == word:
		_pos += 1
		return true
	return false


func _parse_or() -> Variant:
	var left: Variant = _parse_and()
	while error == "":
		if _match_op(["||"]) != "" or _match_keyword("or"):
			var right: Variant = _parse_and()
			left = _truthy(left) or _truthy(right)
		else:
			break
	return left


func _parse_and() -> Variant:
	var left: Variant = _parse_not()
	while error == "":
		if _match_op(["&&"]) != "" or _match_keyword("and"):
			var right: Variant = _parse_not()
			left = _truthy(left) and _truthy(right)
		else:
			break
	return left


func _parse_not() -> Variant:
	if _match_op(["!"]) != "" or _match_keyword("not"):
		return not _truthy(_parse_not())
	return _parse_compare()


func _parse_compare() -> Variant:
	var left: Variant = _parse_primary()
	if error != "":
		return false
	var op: String = _match_op(["==", "!=", ">=", "<=", ">", "<"])
	if op == "":
		return left
	var right: Variant = _parse_primary()
	if error != "":
		return false
	match op:
		"==":
			return _equals(left, right)
		"!=":
			return not _equals(left, right)
		">=":
			return _compare(left, right) >= 0 if _comparable(left, right) else false
		"<=":
			return _compare(left, right) <= 0 if _comparable(left, right) else false
		">":
			return _compare(left, right) > 0 if _comparable(left, right) else false
		"<":
			return _compare(left, right) < 0 if _comparable(left, right) else false
	return false


func _parse_primary() -> Variant:
	var tok: Dictionary = _peek()
	if tok.is_empty():
		error = "unexpected end of expression"
		return false
	var t: String = tok.get("t", "")
	var v: Variant = tok.get("v")
	if t == "op" and v == "(":
		_pos += 1
		var inner: Variant = _parse_or()
		if _match_op([")"]) == "" and error == "":
			error = "missing closing parenthesis"
		return inner
	if t == "num" or t == "str":
		_pos += 1
		return v
	if t == "ident":
		_pos += 1
		var lower: String = str(v).to_lower()
		if lower == "true":
			return true
		if lower == "false":
			return false
		if _flags.has(v):
			return _flags[v]
		return false
	error = "unexpected token '%s'" % str(v)
	return false


# --- Value semantics ---------------------------------------------------------

func _truthy(value: Variant) -> bool:
	match typeof(value):
		TYPE_BOOL:
			return value
		TYPE_INT, TYPE_FLOAT:
			return float(value) != 0.0
		TYPE_STRING, TYPE_STRING_NAME:
			return str(value) != ""
		TYPE_NIL:
			return false
	return true


func _is_number(value: Variant) -> bool:
	return typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT


func _equals(a: Variant, b: Variant) -> bool:
	if _is_number(a) and _is_number(b):
		return float(a) == float(b)
	if typeof(a) == TYPE_BOOL or typeof(b) == TYPE_BOOL:
		return _truthy(a) == _truthy(b) and (typeof(a) == TYPE_BOOL and typeof(b) == TYPE_BOOL)
	if (typeof(a) == TYPE_STRING or typeof(a) == TYPE_STRING_NAME) and (typeof(b) == TYPE_STRING or typeof(b) == TYPE_STRING_NAME):
		return str(a) == str(b)
	return false


func _comparable(a: Variant, b: Variant) -> bool:
	if _is_number(a) and _is_number(b):
		return true
	return (typeof(a) == TYPE_STRING or typeof(a) == TYPE_STRING_NAME) and (typeof(b) == TYPE_STRING or typeof(b) == TYPE_STRING_NAME)


func _compare(a: Variant, b: Variant) -> int:
	if _is_number(a) and _is_number(b):
		var fa: float = float(a)
		var fb: float = float(b)
		if fa < fb:
			return -1
		return 1 if fa > fb else 0
	var sa: String = str(a)
	var sb: String = str(b)
	if sa < sb:
		return -1
	return 1 if sa > sb else 0
