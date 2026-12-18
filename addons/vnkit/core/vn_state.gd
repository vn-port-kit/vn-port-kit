class_name VNGameState
extends RefCounted
## Complete, serialisable state of a play session.
##
## Everything needed to restore a save lives here: the script cursor, call stack,
## flags, RNG state, stage (background/characters/CG/movie) and audio state. The
## runtime never relies on replaying the script to restore a save.

const SCHEMA_VERSION: int = 1
const BACKLOG_LIMIT: int = 200

## Id of the script currently executing.
var script_id: String = "main"
## Index of the next instruction to execute.
var pc: int = 0
## Return addresses for `call` instructions.
var call_stack: Array[int] = []
## Mutable story variables and flags.
var flags: Dictionary = {}
## Serialised [VNRNG] state.
var rng_state: int = 0
## Stage snapshot: `{bg, chars: {id: {pose, pos, layer, flip}}, cg, movie, fx}`.
var stage: Dictionary = _empty_stage()
## Audio snapshot: `{bgm, bgm_loop, bgm_vol}`.
var audio: Dictionary = _empty_audio()
## Text id of the current chapter title (empty when unset).
var chapter: String = ""
## Recent dialogue lines: `[{speaker, text}]` (text ids, localised on display).
var backlog: Array[Dictionary] = []
## Accumulated play time in seconds.
var playtime: float = 0.0
## Snapshot of the instruction the runtime is currently waiting on.
## `{kind: ""|"input"|"choice"|"timer"|"plugin", pc: int, remaining: float}`.
var wait: Dictionary = _empty_wait()


static func _empty_stage() -> Dictionary:
	return {"bg": "", "chars": {}, "cg": "", "movie": "", "fx": {}}


static func _empty_audio() -> Dictionary:
	return {"bgm": "", "bgm_loop": true, "bgm_vol": 1.0}


static func _empty_wait() -> Dictionary:
	return {"kind": "", "pc": -1, "remaining": 0.0}


## Resets the state to the beginning of [param p_script_id].
func reset(p_script_id: String = "main") -> void:
	script_id = p_script_id
	pc = 0
	call_stack = []
	flags = {}
	rng_state = 0
	stage = _empty_stage()
	audio = _empty_audio()
	chapter = ""
	backlog = []
	playtime = 0.0
	wait = _empty_wait()


## Appends a line reference to the backlog, trimming to [constant BACKLOG_LIMIT].
## Optional [param voice_id] and [param vars_snapshot] are stored only when non-empty
## so plain lines remain compact and backwards-compatible with older saves.
func add_backlog(speaker_id: String, text_id: String, voice_id: String = "", vars_snapshot: Dictionary = {}) -> void:
	var entry: Dictionary = {"speaker": speaker_id, "text": text_id}
	if voice_id != "":
		entry["voice"] = voice_id
	if not vars_snapshot.is_empty():
		entry["vars"] = vars_snapshot.duplicate(true)
	backlog.append(entry)
	while backlog.size() > BACKLOG_LIMIT:
		backlog.pop_front()


## Returns a deep, JSON-safe copy of the state.
func to_dict() -> Dictionary:
	return {
		"schema": SCHEMA_VERSION,
		"script_id": script_id,
		"pc": pc,
		"call_stack": call_stack.duplicate(),
		"flags": flags.duplicate(true),
		"rng_state": rng_state,
		"stage": stage.duplicate(true),
		"audio": audio.duplicate(true),
		"chapter": chapter,
		"backlog": backlog.duplicate(true),
		"playtime": playtime,
		"wait": wait.duplicate(true),
	}


## Replaces this state with the contents of [param data], filling missing fields
## with defaults so older or newer saves still load.
func from_dict(data: Dictionary) -> void:
	script_id = str(data.get("script_id", "main"))
	pc = int(data.get("pc", 0))
	call_stack = []
	for entry in data.get("call_stack", []):
		call_stack.append(int(entry))
	flags = {}
	var raw_flags: Variant = data.get("flags", {})
	if raw_flags is Dictionary:
		flags = (raw_flags as Dictionary).duplicate(true)
	rng_state = int(data.get("rng_state", 0))
	stage = _empty_stage()
	var raw_stage: Variant = data.get("stage", {})
	if raw_stage is Dictionary:
		for key in ["bg", "cg", "movie"]:
			stage[key] = str((raw_stage as Dictionary).get(key, ""))
		if (raw_stage as Dictionary).has("movie_loop"):
			stage["movie_loop"] = bool((raw_stage as Dictionary).get("movie_loop", false))
		var raw_chars: Variant = (raw_stage as Dictionary).get("chars", {})
		if raw_chars is Dictionary:
			for cid in (raw_chars as Dictionary):
				var c: Variant = (raw_chars as Dictionary)[cid]
				if c is Dictionary:
					stage["chars"][str(cid)] = {
						"pose": str((c as Dictionary).get("pose", "")),
						"pos": (c as Dictionary).get("pos", "center"),
						"layer": int((c as Dictionary).get("layer", 0)),
						"flip": bool((c as Dictionary).get("flip", false)),
					}
		var raw_fx: Variant = (raw_stage as Dictionary).get("fx", {})
		if raw_fx is Dictionary:
			stage["fx"] = (raw_fx as Dictionary).duplicate(true)
	audio = _empty_audio()
	var raw_audio: Variant = data.get("audio", {})
	if raw_audio is Dictionary:
		audio["bgm"] = str((raw_audio as Dictionary).get("bgm", ""))
		audio["bgm_loop"] = bool((raw_audio as Dictionary).get("bgm_loop", true))
		audio["bgm_vol"] = float((raw_audio as Dictionary).get("bgm_vol", 1.0))
	chapter = str(data.get("chapter", ""))
	backlog = []
	for entry in data.get("backlog", []):
		if entry is Dictionary:
			var raw_entry: Dictionary = entry as Dictionary
			var item: Dictionary = {
				"speaker": str(raw_entry.get("speaker", "")),
				"text": str(raw_entry.get("text", "")),
			}
			var voice: String = str(raw_entry.get("voice", ""))
			if voice != "":
				item["voice"] = voice
			var raw_vars: Variant = raw_entry.get("vars", null)
			if raw_vars is Dictionary and not (raw_vars as Dictionary).is_empty():
				item["vars"] = (raw_vars as Dictionary).duplicate(true)
			backlog.append(item)
	playtime = float(data.get("playtime", 0.0))
	wait = _empty_wait()
	var raw_wait: Variant = data.get("wait", {})
	if raw_wait is Dictionary:
		wait["kind"] = str((raw_wait as Dictionary).get("kind", ""))
		wait["pc"] = int((raw_wait as Dictionary).get("pc", -1))
		wait["remaining"] = float((raw_wait as Dictionary).get("remaining", 0.0))


## Creates a new state from a dictionary.
static func from_dict_new(data: Dictionary) -> VNGameState:
	var s := VNGameState.new()
	s.from_dict(data)
	return s
