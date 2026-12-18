class_name VNText
extends RefCounted
## Neutral inline text markup helpers for dialogue, ruby and typewriter pacing.
##
## Supported markup:
## [codeblock]
## [br]                     line break
## [w=300] / [w]            pause typing for N ms (default 300 ms)
## [wc]                     pause typing until the player clicks
## [ruby=かんじ]漢字[/ruby]  ruby (furigana) rendered by VNTextLabel
## [b]...[/b] [i]...[/i] [color=#ffcc00]...[/color] [size=36]...[/size]
## [name] / [var=key]       variable interpolation (brackets escaped safely)
## \[  \]  /  [lb] [rb] [bs]  literal brackets and backslash
## [/codeblock]
## Anything else in brackets is displayed literally.

const _FORMAT_TAGS: Array = ["b", "/b", "i", "/i", "/color"]
const _ESCAPED_OPEN: String = "[lb]"
const _ESCAPED_CLOSE: String = "[rb]"
const _ESCAPED_BACKSLASH: String = "[bs]"


## Resolves `[name]` and `[var=key]` placeholders using [param vars].
## Inserted brackets and backslashes are escaped so player-supplied strings cannot inject markup.
static func resolve(markup: String, vars: Dictionary) -> String:
	var out: String = ""
	var i: int = 0
	var n: int = markup.length()
	while i < n:
		var ch: String = markup[i]
		if ch == "\\" and i + 1 < n and (markup[i + 1] == "[" or markup[i + 1] == "]"):
			out += markup.substr(i, 2)
			i += 2
			continue
		if ch != "[":
			out += ch
			i += 1
			continue
		var close: int = _find_tag_close(markup, i)
		if close < 0:
			out += "["
			i += 1
			continue
		var inner: String = markup.substr(i + 1, close - i - 1)
		if inner == "name":
			out += _escape_value(_format_var(vars.get("name", "")))
		elif inner.begins_with("var="):
			var key: String = inner.substr(4)
			out += _escape_value(_format_var(vars.get(key, "")))
		else:
			out += "[" + inner + "]"
		i = close + 1
	return out


## Converts resolved neutral markup into Godot BBCode for [VNTextLabel].
static func to_bbcode(resolved: String) -> String:
	return str(typing_plan(resolved)["bbcode"])


## Strips all recognised neutral markup and returns plain text.
static func plain_text(resolved: String) -> String:
	var out: String = ""
	var i: int = 0
	var n: int = resolved.length()
	while i < n:
		var ch: String = resolved[i]
		if ch == "\\" and i + 1 < n and (resolved[i + 1] == "[" or resolved[i + 1] == "]"):
			out += resolved[i + 1]
			i += 2
			continue
		if ch != "[":
			out += ch
			i += 1
			continue
		var close: int = _find_tag_close(resolved, i)
		if close < 0:
			out += "["
			i += 1
			continue
		var inner: String = resolved.substr(i + 1, close - i - 1)
		match _classify(inner):
			"br":
				out += "\n"
			"w", "wc", "ruby_open", "ruby_close", "format", "format_color", "size_open", "size_close":
				pass
			"lb":
				out += "["
			"rb":
				out += "]"
			"bs":
				out += "\\"
			_:
				out += "[" + inner + "]"
		i = close + 1
	return out


## Builds Godot BBCode and a typewriter plan for [param resolved] markup.
##
## Returns `{bbcode: String, total: int, pauses: Array[{at: int, ms: int}]}` where
## `ms == -1` represents a click-wait (`[wc]`).
static func typing_plan(resolved: String) -> Dictionary:
	var bb: String = ""
	var total: int = 0
	var pauses: Array[Dictionary] = []
	var i: int = 0
	var n: int = resolved.length()
	while i < n:
		var ch: String = resolved[i]
		if ch == "\\" and i + 1 < n and (resolved[i + 1] == "[" or resolved[i + 1] == "]"):
			bb += _ESCAPED_OPEN if resolved[i + 1] == "[" else _ESCAPED_CLOSE
			total += 1
			i += 2
			continue
		if ch != "[":
			bb += ch
			total += 1
			i += 1
			continue
		var close: int = _find_tag_close(resolved, i)
		if close < 0:
			bb += _ESCAPED_OPEN
			total += 1
			i += 1
			continue
		var inner: String = resolved.substr(i + 1, close - i - 1)
		match _classify(inner):
			"br":
				bb += "\n"
				total += 1
			"w":
				var ms: int = 300
				if inner.begins_with("w="):
					ms = maxi(0, str(inner.substr(2)).to_int())
				pauses.append({"at": total, "ms": ms})
			"wc":
				pauses.append({"at": total, "ms": -1})
			"ruby_open":
				var reading: String = _sanitize_attr(inner.substr(5))
				bb += "[vrruby reading=%s]" % reading
			"ruby_close":
				bb += "[/vrruby]"
			"format", "format_color":
				bb += "[" + inner + "]"
			"size_open":
				var px: int = maxi(1, inner.substr(5).to_int())
				bb += "[font_size=%d]" % px
			"size_close":
				bb += "[/font_size]"
			"lb":
				bb += _ESCAPED_OPEN
				total += 1
			"rb":
				bb += _ESCAPED_CLOSE
				total += 1
			"bs":
				bb += "\\"
				total += 1
			_:
				bb += _ESCAPED_OPEN + inner + "]"
				total += inner.length() + 2
		i = close + 1
	return {"bbcode": bb, "total": total, "pauses": pauses}


static func visible_length(resolved: String) -> int:
	return int(typing_plan(resolved)["total"])


## Returns sorted distinct variable keys referenced by `[name]` / `[var=key]`.
static func referenced_vars(markup: String) -> PackedStringArray:
	var found: Dictionary = {}
	var i: int = 0
	var n: int = markup.length()
	while i < n:
		var ch: String = markup[i]
		if ch == "\\" and i + 1 < n and (markup[i + 1] == "[" or markup[i + 1] == "]"):
			i += 2
			continue
		if ch != "[":
			i += 1
			continue
		var close: int = _find_tag_close(markup, i)
		if close < 0:
			i += 1
			continue
		var inner: String = markup.substr(i + 1, close - i - 1)
		if inner == "name":
			found["name"] = true
		elif inner.begins_with("var="):
			var key: String = inner.substr(4)
			if key != "":
				found[key] = true
		i = close + 1
	var keys: PackedStringArray = PackedStringArray(found.keys())
	keys.sort()
	return keys


# --- Internals ---------------------------------------------------------------

static func _find_tag_close(text: String, open_idx: int) -> int:
	var close: int = text.find("]", open_idx + 1)
	if close < 0:
		return -1
	var next_open: int = text.find("[", open_idx + 1)
	if next_open >= 0 and next_open < close:
		return -1
	return close


static func _is_digits(value: String) -> bool:
	if value.is_empty():
		return false
	for i in range(value.length()):
		var c: String = value[i]
		if c < "0" or c > "9":
			return false
	return true


static func _classify(inner: String) -> String:
	if inner == "br":
		return "br"
	if inner == "wc":
		return "wc"
	if inner == "w" or (inner.begins_with("w=") and _is_digits(inner.substr(2))):
		return "w"
	if inner.begins_with("ruby=") and inner.length() > 5:
		return "ruby_open"
	if inner == "/ruby":
		return "ruby_close"
	if inner.begins_with("size=") and _is_digits(inner.substr(5)) and inner.substr(5).to_int() > 0:
		return "size_open"
	if inner == "/size":
		return "size_close"
	if inner == "lb":
		return "lb"
	if inner == "rb":
		return "rb"
	if inner == "bs":
		return "bs"
	if inner in _FORMAT_TAGS:
		return "format"
	if inner.begins_with("color=") and inner.length() > 6:
		return "format_color"
	return "unknown"


static func _format_var(value: Variant) -> String:
	if typeof(value) == TYPE_FLOAT:
		var f: float = float(value)
		if is_finite(f) and f == floor(f) and absf(f) <= 9007199254740991.0:
			return str(int(f))
	return str(value)


static func _escape_value(value: String) -> String:
	var out: String = ""
	for i in range(value.length()):
		var ch: String = value[i]
		if ch == "[":
			out += _ESCAPED_OPEN
		elif ch == "]":
			out += _ESCAPED_CLOSE
		elif ch == "\\":
			out += _ESCAPED_BACKSLASH
		else:
			out += ch
	return out


static func _sanitize_attr(value: String) -> String:
	return (
		value
		.replace("[", "［")
		.replace("]", "］")
		.replace("=", "＝")
		.replace(" ", "　")
		.replace("\t", "　")
		.replace("\r", "")
		.replace("\n", "")
	)
