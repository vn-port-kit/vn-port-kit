class_name VNText
extends RefCounted
## Neutral text markup helpers shared by the runtime, UI and tooling.
##
## Original engines each use their own inline markup. Adapters normalise that into
## the small neutral markup understood here; [VNText] resolves variables, converts
## to Godot BBCode (including ruby tags rendered by `VNTextLabel`) and produces a
## typing plan for the typewriter effect.
##
## Neutral markup reference:
## [codeblock]
## [br]                     line break
## [w=300]                  pause typing for 300 ms
## [wc]                     pause typing until the player clicks
## [ruby=かんじ]漢字[/ruby]  ruby (furigana) annotation
## [b]...[/b] [i]...[/i] [color=#ffcc00]...[/color]
## [name] / [var=key]       variable interpolation (escaped for safe display)
## \[  \]                   literal brackets
## [/codeblock]
## Anything else in brackets is shown literally.

const _FORMAT_TAGS: Array = ["b", "/b", "i", "/i", "/color"]
const _ESCAPED_OPEN: String = "[lb]"
const _ESCAPED_CLOSE: String = "[rb]"


## Resolves variable tags (`[name]`, `[var=key]`) using [param vars].
##
## Values are escaped so brackets inside user-supplied strings cannot inject markup.
## Unknown variables resolve to an empty string. Escaped brackets (`\[`) are kept
## escaped for the downstream helpers.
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
		var close: int = markup.find("]", i + 1)
		if close < 0:
			out += markup.substr(i)
			break
		var inner: String = markup.substr(i + 1, close - i - 1)
		if inner == "name":
			out += _escape_value(str(vars.get("name", "")))
		elif inner.begins_with("var="):
			var key: String = inner.substr(4)
			out += _escape_value(str(vars.get(key, "")))
		else:
			out += "[" + inner + "]"
		i = close + 1
	return out


## Converts neutral markup into Godot BBCode for [VNTextLabel].
static func to_bbcode(resolved: String) -> String:
	return str(typing_plan(resolved)["bbcode"])


## Strips all neutral markup and returns plain text.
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
		var close: int = resolved.find("]", i + 1)
		if close < 0:
			out += resolved.substr(i)
			break
		var inner: String = resolved.substr(i + 1, close - i - 1)
		match _classify(inner):
			"br":
				out += "\n"
			"w", "wc", "ruby_open", "ruby_close", "format", "format_color":
				pass
			"lb":
				out += "["
			"rb":
				out += "]"
			_:
				out += "[" + inner + "]"
		i = close + 1
	return out


## Builds the BBCode and the typing plan for [param resolved] markup.
##
## Returns a dictionary with:
## - `bbcode`: Godot BBCode string for [VNTextLabel].
## - `total`: number of visible characters (newlines included, ruby readings excluded).
## - `pauses`: array of `{"at": int, "ms": int}` entries; `ms == -1` waits for a click.
##   `at` is the number of visible characters revealed before the pause triggers.
static func typing_plan(resolved: String) -> Dictionary:
	var bb: String = ""
	var total: int = 0
	var pauses: Array[Dictionary] = []
	var i: int = 0
	var n: int = resolved.length()
	while i < n:
		var ch: String = resolved[i]
		# Escaped brackets become literal characters.
		if ch == "\\" and i + 1 < n and (resolved[i + 1] == "[" or resolved[i + 1] == "]"):
			if resolved[i + 1] == "[":
				bb += _ESCAPED_OPEN
			else:
				bb += _ESCAPED_CLOSE
			total += 1
			i += 2
			continue
		if ch != "[":
			bb += ch
			total += 1
			i += 1
			continue
		var close: int = resolved.find("]", i + 1)
		if close < 0:
			bb += _ESCAPED_OPEN
			total += 1
			i += 1
			continue
		var inner: String = resolved.substr(i + 1, close - i - 1)
		var kind: String = _classify(inner)
		match kind:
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
			"format":
				bb += "[" + inner + "]"
			"format_color":
				bb += "[" + inner + "]"
			"lb":
				bb += _ESCAPED_OPEN
				total += 1
			"rb":
				bb += _ESCAPED_CLOSE
				total += 1
			_:
				# Unknown tag: display literally, escaping the opening bracket.
				bb += _ESCAPED_OPEN + inner + "]"
				total += inner.length() + 2
		i = close + 1
	return {"bbcode": bb, "total": total, "pauses": pauses}


## Counts visible characters in resolved markup without building BBCode.
static func visible_length(resolved: String) -> int:
	return int(typing_plan(resolved)["total"])


## Returns the distinct variable keys referenced by `[name]` / `[var=key]` in [param markup].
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
		var close: int = markup.find("]", i + 1)
		if close < 0:
			break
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

static func _classify(inner: String) -> String:
	if inner == "br":
		return "br"
	if inner == "wc":
		return "wc"
	if inner == "w" or inner.begins_with("w="):
		return "w"
	if inner.begins_with("ruby="):
		return "ruby_open"
	if inner == "/ruby":
		return "ruby_close"
	if inner == "lb":
		return "lb"
	if inner == "rb":
		return "rb"
	if inner in _FORMAT_TAGS:
		return "format"
	if inner.begins_with("color="):
		return "format_color"
	return "unknown"


static func _escape_value(value: String) -> String:
	# Single pass: replacing in two steps would re-escape the brackets of the escapes.
	var out: String = ""
	for i in range(value.length()):
		var ch: String = value[i]
		if ch == "[":
			out += _ESCAPED_OPEN
		elif ch == "]":
			out += _ESCAPED_CLOSE
		else:
			out += ch
	return out


static func _sanitize_attr(value: String) -> String:
	return value.replace("]", "］").replace(" ", "　").replace("\n", "")
