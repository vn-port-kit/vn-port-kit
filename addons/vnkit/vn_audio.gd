class_name VNAudio
extends Node
## Lightweight audio manager for ported games:
## - Dedicated category buses (`BGM`, `BGS`, `SE`, `Voice`) under `Master`
## - Crossfading BGM with optional `loop_offset` (intro + loop point) & volume fades
## - Crossfading ambient loop BGS (rain, cicadas, room tone)
## - 8-voice one-shot SE pool + named/indexed SE channels (loop, fade, live volume/pitch)
## - Multi-channel voice players (simultaneous/chorus lines + per-character volume)
## - Full playback state snapshot (`export_state` / `restore_state`) and automatic exit cleanup

const _SE_VOICES: int = 8
const _SILENCE_DB: float = -60.0
const BUSES: Array[String] = ["BGM", "BGS", "SE", "Voice"]

var _bgm_players: Array[AudioStreamPlayer] = []
var _bgm_active: int = 0
var _bgm_id: String = ""
var _bgm_loop: bool = true
var _bgm_vol: float = 1.0
var _bgm_loop_offset: float = 0.0
var _bgm_start_pos: float = 0.0

var _bgs_players: Array[AudioStreamPlayer] = []
var _bgs_active: int = 0
var _bgs_id: String = ""
var _bgs_loop: bool = true
var _bgs_vol: float = 1.0
var _bgs_loop_offset: float = 0.0
var _bgs_start_pos: float = 0.0

var _se_players: Array[AudioStreamPlayer] = []
var _se_next: int = 0
var _se_channels: Dictionary = {}    # channel (String) -> Dictionary{player, id, loop, vol, pitch, loop_offset, start_pos, bus}
var _voice_players: Dictionary = {}  # channel (String) -> AudioStreamPlayer
var _tweens: Dictionary = {}         # AudioStreamPlayer -> Tween
var _bus_volumes: Dictionary = {
	"Master": 1.0, "BGM": 0.8, "BGS": 0.8, "SE": 0.9, "Voice": 1.0,
}


func _init() -> void:
	_ensure_buses()
	for i in range(2):
		var bgm := AudioStreamPlayer.new()
		bgm.name = "Bgm%d" % i
		bgm.bus = "BGM"
		bgm.finished.connect(_on_bgm_finished.bind(i))
		add_child(bgm)
		_bgm_players.append(bgm)
	for i in range(2):
		var bgs := AudioStreamPlayer.new()
		bgs.name = "Bgs%d" % i
		bgs.bus = "BGS"
		add_child(bgs)
		_bgs_players.append(bgs)
	for i in range(_SE_VOICES):
		var se := AudioStreamPlayer.new()
		se.name = "Se%d" % i
		se.bus = "SE"
		add_child(se)
		_se_players.append(se)
	_get_voice_player("default")
	apply_all_volumes()


func _exit_tree() -> void:
	cleanup()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for tw in _tweens.values():
			if tw != null and tw is Tween and (tw as Tween).is_valid():
				(tw as Tween).kill()
		_tweens.clear()
		for p in _all_players():
			if is_instance_valid(p):
				p.stop()
				p.stream = null


# --- Bus volumes -------------------------------------------------------------

## Sets a category bus volume (`"Master"`, `"BGM"`, `"BGS"`, `"SE"`, `"Voice"`)
## using a linear `0.0..1.0` value (mutes near zero).
func set_bus_volume(bus_name: String, linear: float) -> void:
	_ensure_buses()
	var v: float = clampf(linear, 0.0, 1.0)
	_bus_volumes[bus_name] = v
	var idx: int = 0 if bus_name == "Master" else AudioServer.get_bus_index(bus_name)
	if idx < 0 or idx >= AudioServer.bus_count:
		return
	AudioServer.set_bus_mute(idx, v <= 0.0001)
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(v, 0.0001)))


func get_bus_volume(bus_name: String) -> float:
	return float(_bus_volumes.get(bus_name, 1.0))


func apply_all_volumes() -> void:
	for bus_name in _bus_volumes:
		set_bus_volume(str(bus_name), float(_bus_volumes[bus_name]))


# --- BGM ---------------------------------------------------------------------

func current_bgm() -> String:
	return _bgm_id


func is_bgm_playing() -> bool:
	return _bgm_id != "" and _bgm_players[_bgm_active].playing


func bgm_position() -> float:
	if _bgm_id == "":
		return 0.0
	var cur: AudioStreamPlayer = _bgm_players[_bgm_active]
	if cur.playing:
		return maxf(0.0, cur.get_playback_position())
	if not is_inside_tree():
		return _bgm_start_pos
	return 0.0


## Starts or crossfades to [param stream] on the `BGM` bus.
## [param loop_offset] sets the loop-start point in seconds for tracks with an intro.
## [param from_position] starts playback from the given offset in seconds (clamped).
func play_bgm(stream: AudioStream, id: String = "", loop: bool = true, fade: float = 0.5, vol: float = 1.0, loop_offset: float = 0.0, from_position: float = 0.0) -> void:
	if stream == null:
		stop_bgm(fade)
		return
	var track_id: String = id if id != "" else stream.resource_path
	var clamped_pos: float = _clamp_position(stream, from_position)
	if track_id != "" and _bgm_id == track_id and _bgm_players[_bgm_active].playing and from_position <= 0.0:
		_bgm_vol = vol
		_bgm_loop = loop
		_bgm_loop_offset = maxf(0.0, loop_offset)
		var cur: AudioStreamPlayer = _bgm_players[_bgm_active]
		_kill_tween(cur)
		if fade > 0.0 and is_inside_tree():
			_tween_volume(cur, _to_db(vol), fade, false)
		else:
			cur.volume_db = _to_db(vol)
		return
	_bgm_id = track_id
	_bgm_loop = loop
	_bgm_vol = vol
	_bgm_loop_offset = maxf(0.0, loop_offset)
	_bgm_start_pos = clamped_pos
	_bgm_active = _crossfade(_bgm_players, _bgm_active, stream, loop, _bgm_loop_offset, fade, vol, clamped_pos)


## Smoothly changes the active BGM volume without restarting the track.
func fade_bgm(vol: float, fade: float = 0.5) -> void:
	_bgm_vol = clampf(vol, 0.0, 1.0)
	if _bgm_id == "":
		return
	var cur: AudioStreamPlayer = _bgm_players[_bgm_active]
	_kill_tween(cur)
	if fade > 0.0 and is_inside_tree():
		_tween_volume(cur, _to_db(_bgm_vol), fade, false)
	else:
		cur.volume_db = _to_db(_bgm_vol)


func stop_bgm(fade: float = 0.5) -> void:
	_bgm_id = ""
	_bgm_start_pos = 0.0
	_stop_pair(_bgm_players, fade)


# --- BGS (ambient loop) ------------------------------------------------------

func current_bgs() -> String:
	return _bgs_id


func is_bgs_playing() -> bool:
	return _bgs_id != "" and _bgs_players[_bgs_active].playing


func bgs_position() -> float:
	if _bgs_id == "":
		return 0.0
	var cur: AudioStreamPlayer = _bgs_players[_bgs_active]
	if cur.playing:
		return maxf(0.0, cur.get_playback_position())
	if not is_inside_tree():
		return _bgs_start_pos
	return 0.0


## Starts or crossfades a looping ambient track on the `BGS` bus.
func play_bgs(stream: AudioStream, id: String = "", fade: float = 0.5, vol: float = 1.0, loop_offset: float = 0.0, from_position: float = 0.0) -> void:
	if stream == null:
		stop_bgs(fade)
		return
	var track_id: String = id if id != "" else stream.resource_path
	var clamped_pos: float = _clamp_position(stream, from_position)
	if track_id != "" and _bgs_id == track_id and _bgs_players[_bgs_active].playing and from_position <= 0.0:
		_bgs_vol = vol
		_bgs_loop_offset = maxf(0.0, loop_offset)
		var cur: AudioStreamPlayer = _bgs_players[_bgs_active]
		_kill_tween(cur)
		if fade > 0.0 and is_inside_tree():
			_tween_volume(cur, _to_db(vol), fade, false)
		else:
			cur.volume_db = _to_db(vol)
		return
	_bgs_id = track_id
	_bgs_loop = true
	_bgs_vol = vol
	_bgs_loop_offset = maxf(0.0, loop_offset)
	_bgs_start_pos = clamped_pos
	_bgs_active = _crossfade(_bgs_players, _bgs_active, stream, true, _bgs_loop_offset, fade, vol, clamped_pos)


## Smoothly changes the active BGS volume without restarting the track.
func fade_bgs(vol: float, fade: float = 0.5) -> void:
	_bgs_vol = clampf(vol, 0.0, 1.0)
	if _bgs_id == "":
		return
	var cur: AudioStreamPlayer = _bgs_players[_bgs_active]
	_kill_tween(cur)
	if fade > 0.0 and is_inside_tree():
		_tween_volume(cur, _to_db(_bgs_vol), fade, false)
	else:
		cur.volume_db = _to_db(_bgs_vol)


func stop_bgs(fade: float = 0.5) -> void:
	_bgs_id = ""
	_bgs_start_pos = 0.0
	_stop_pair(_bgs_players, fade)


# --- SE (one-shot pool + managed buffer/channel SE) --------------------------

## Plays a one-shot sound effect on the SE pool and returns its player.
func play_se(stream: AudioStream, vol: float = 1.0, pitch: float = 1.0) -> AudioStreamPlayer:
	if stream == null:
		return null
	var player: AudioStreamPlayer = _se_players[_se_next]
	_se_next = (_se_next + 1) % _se_players.size()
	player.stream = stream
	player.volume_db = _to_db(vol)
	player.pitch_scale = maxf(0.01, pitch)
	if player.is_inside_tree():
		player.play()
	return player


## Plays a managed sound effect on buffer/channel [param channel] (e.g. `0`, `"rain"`).
## Supports looping, `loop_offset`, fade-in, live volume/pitch updates, per-channel
## stop, and state snapshot/restore.
func play_se_channel(
	channel: Variant,
	stream: AudioStream,
	id: String = "",
	loop: bool = false,
	fade: float = 0.0,
	vol: float = 1.0,
	pitch: float = 1.0,
	loop_offset: float = 0.0,
	from_position: float = 0.0,
	bus: String = "SE",
) -> AudioStreamPlayer:
	var key: String = _normalize_channel(channel)
	if stream == null:
		stop_se_channel(key, fade)
		return null
	var entry: Dictionary = _get_se_channel_entry(key)
	var player: AudioStreamPlayer = entry["player"] as AudioStreamPlayer
	var track_id: String = id if id != "" else stream.resource_path
	var clamped_vol: float = clampf(vol, 0.0, 1.0)
	var clamped_pitch: float = maxf(0.01, pitch)
	var clamped_offset: float = maxf(0.0, loop_offset)
	var clamped_pos: float = _clamp_position(stream, from_position)
	var target_bus: String = bus if AudioServer.get_bus_index(bus) != -1 else "SE"

	_kill_tween(player)
	player.stop()
	player.bus = target_bus
	player.stream = apply_loop(stream, loop, clamped_offset)
	player.pitch_scale = clamped_pitch
	player.volume_db = _SILENCE_DB if (fade > 0.0 and is_inside_tree()) else _to_db(clamped_vol)
	entry["id"] = track_id
	entry["loop"] = loop
	entry["vol"] = clamped_vol
	entry["pitch"] = clamped_pitch
	entry["loop_offset"] = clamped_offset
	entry["start_pos"] = clamped_pos
	entry["bus"] = target_bus

	if player.is_inside_tree():
		player.play(clamped_pos)
	if fade > 0.0 and is_inside_tree():
		_tween_volume(player, _to_db(clamped_vol), fade, false)
	else:
		player.volume_db = _to_db(clamped_vol)
	return player


## Changes volume of a managed SE [param channel] without restarting playback.
func set_se_channel_volume(channel: Variant, vol: float, fade: float = 0.0) -> void:
	var key: String = _normalize_channel(channel)
	if not _se_channels.has(key):
		return
	var entry: Dictionary = _se_channels[key] as Dictionary
	var player: AudioStreamPlayer = entry["player"] as AudioStreamPlayer
	var clamped_vol: float = clampf(vol, 0.0, 1.0)
	entry["vol"] = clamped_vol
	_kill_tween(player)
	if fade > 0.0 and is_inside_tree():
		_tween_volume(player, _to_db(clamped_vol), fade, false)
	else:
		player.volume_db = _to_db(clamped_vol)


## Changes pitch scale of a managed SE [param channel].
func set_se_channel_pitch(channel: Variant, pitch: float) -> void:
	var key: String = _normalize_channel(channel)
	if not _se_channels.has(key):
		return
	var entry: Dictionary = _se_channels[key] as Dictionary
	var clamped_pitch: float = maxf(0.01, pitch)
	entry["pitch"] = clamped_pitch
	(entry["player"] as AudioStreamPlayer).pitch_scale = clamped_pitch


## Stops a managed SE [param channel], optionally fading out over [param fade] seconds.
func stop_se_channel(channel: Variant, fade: float = 0.0) -> void:
	var key: String = _normalize_channel(channel)
	if not _se_channels.has(key):
		return
	var entry: Dictionary = _se_channels[key] as Dictionary
	var player: AudioStreamPlayer = entry["player"] as AudioStreamPlayer
	entry["id"] = ""
	entry["loop"] = false
	entry["start_pos"] = 0.0
	_kill_tween(player)
	if fade > 0.0 and player.playing and is_inside_tree():
		_tween_volume(player, _SILENCE_DB, fade, true)
	else:
		player.stop()


## Returns `true` when [param channel] (or any SE channel when empty) is playing.
func is_se_channel_playing(channel: Variant = "") -> bool:
	var key: String = str(channel)
	if key != "":
		if not _se_channels.has(key):
			return false
		var entry: Dictionary = _se_channels[key] as Dictionary
		return (entry["player"] as AudioStreamPlayer).playing
	for entry_v in _se_channels.values():
		var entry: Dictionary = entry_v as Dictionary
		if (entry["player"] as AudioStreamPlayer).playing:
			return true
	return false


func se_channel_id(channel: Variant) -> String:
	var key: String = _normalize_channel(channel)
	if not _se_channels.has(key):
		return ""
	return str((_se_channels[key] as Dictionary).get("id", ""))


func se_channel_position(channel: Variant) -> float:
	var key: String = _normalize_channel(channel)
	if not _se_channels.has(key):
		return 0.0
	var entry: Dictionary = _se_channels[key] as Dictionary
	if str(entry.get("id", "")) == "":
		return 0.0
	var player: AudioStreamPlayer = entry["player"] as AudioStreamPlayer
	if player.playing:
		return maxf(0.0, player.get_playback_position())
	if not is_inside_tree():
		return float(entry.get("start_pos", 0.0))
	return 0.0


func active_se_channels() -> PackedStringArray:
	var out: Array[String] = []
	for key in _se_channels:
		var entry: Dictionary = _se_channels[key] as Dictionary
		if str(entry.get("id", "")) != "":
			out.append(str(key))
	out.sort()
	return PackedStringArray(out)


func stop_all_se(fade: float = 0.0) -> void:
	for p in _se_players:
		_kill_tween(p)
		p.stop()
	for key in _se_channels:
		stop_se_channel(key, fade)


# --- Voice (single or multi-channel chorus) ----------------------------------

## Plays a voice stream on [param channel] (default `"default"`).
## Passing distinct channel names allows simultaneous/chorus voices; [param vol]
## supports per-character linear volume multipliers (`0.0..1.0`).
func play_voice(stream: AudioStream, channel: String = "default", vol: float = 1.0) -> void:
	if stream == null:
		return
	var player: AudioStreamPlayer = _get_voice_player(channel)
	player.stop()
	player.stream = stream
	player.volume_db = _to_db(vol)
	if player.is_inside_tree():
		player.play()


## Stops a specific voice [param channel], or all voice channels when empty.
func stop_voice(channel: String = "") -> void:
	if channel != "":
		var p: AudioStreamPlayer = _voice_players.get(channel, null) as AudioStreamPlayer
		if p != null:
			p.stop()
		return
	for p in _voice_players.values():
		(p as AudioStreamPlayer).stop()


## Returns `true` when [param channel] (or any voice channel when empty) is playing.
func is_voice_playing(channel: String = "") -> bool:
	if channel != "":
		var p: AudioStreamPlayer = _voice_players.get(channel, null) as AudioStreamPlayer
		return p != null and p.playing
	for p in _voice_players.values():
		if (p as AudioStreamPlayer).playing:
			return true
	return false


# --- Lifecycle & save state --------------------------------------------------

func stop_all() -> void:
	for p in _bgm_players + _bgs_players + _se_players:
		_kill_tween(p)
		p.stop()
	for key in _se_channels:
		stop_se_channel(key, 0.0)
	stop_voice()
	_bgm_id = ""
	_bgm_start_pos = 0.0
	_bgs_id = ""
	_bgs_start_pos = 0.0


## Stops every player, kills active fade tweens, and releases all [AudioStream]
## references so engine exit never leaks duplicated audio resources.
func cleanup() -> void:
	stop_all()
	for tw in _tweens.values():
		if tw != null and tw is Tween and (tw as Tween).is_valid():
			(tw as Tween).kill()
	_tweens.clear()
	for p in _all_players():
		if is_instance_valid(p):
			p.stop()
			p.stream = null


## Returns a JSON-safe snapshot of active BGM, BGS, and managed SE channel state,
## including playback positions and loop parameters.
func export_state() -> Dictionary:
	var se_snapshot: Dictionary = {}
	for key in active_se_channels():
		var entry: Dictionary = _se_channels[key] as Dictionary
		se_snapshot[key] = {
			"id": str(entry.get("id", "")),
			"loop": bool(entry.get("loop", false)),
			"vol": float(entry.get("vol", 1.0)),
			"pitch": float(entry.get("pitch", 1.0)),
			"loop_offset": float(entry.get("loop_offset", 0.0)),
			"pos": se_channel_position(key),
			"bus": str(entry.get("bus", "SE")),
		}
	return {
		"bgm": _bgm_id,
		"bgm_loop": _bgm_loop,
		"bgm_vol": _bgm_vol,
		"bgm_loop_offset": _bgm_loop_offset,
		"bgm_pos": bgm_position(),
		"bgs": _bgs_id,
		"bgs_loop": _bgs_loop,
		"bgs_vol": _bgs_vol,
		"bgs_loop_offset": _bgs_loop_offset,
		"bgs_pos": bgs_position(),
		"se_channels": se_snapshot,
	}


## Restores BGM, BGS, and managed SE channels from a snapshot produced by
## [method export_state]. [param resolver] receives `(kind: String, id: String)`
## where `kind` is `"bgm"`, `"bgs"`, or `"se"` and returns an [AudioStream] or `null`.
func restore_state(state: Dictionary, resolver: Callable, fade: float = 0.0, restore_position: bool = true) -> void:
	if not resolver.is_valid():
		VNLog.error("VNAudio.restore_state: invalid stream resolver")
		return

	var bgm_id: String = str(state.get("bgm", ""))
	if bgm_id != "":
		var bgm_stream: AudioStream = resolver.call("bgm", bgm_id) as AudioStream
		if bgm_stream != null:
			var bgm_pos: float = float(state.get("bgm_pos", 0.0)) if restore_position else 0.0
			play_bgm(
				bgm_stream,
				bgm_id,
				bool(state.get("bgm_loop", true)),
				fade,
				float(state.get("bgm_vol", 1.0)),
				float(state.get("bgm_loop_offset", 0.0)),
				bgm_pos,
			)
		else:
			stop_bgm(fade)
	else:
		stop_bgm(fade)

	var bgs_id: String = str(state.get("bgs", ""))
	if bgs_id != "":
		var bgs_stream: AudioStream = resolver.call("bgs", bgs_id) as AudioStream
		if bgs_stream != null:
			var bgs_pos: float = float(state.get("bgs_pos", 0.0)) if restore_position else 0.0
			play_bgs(
				bgs_stream,
				bgs_id,
				fade,
				float(state.get("bgs_vol", 1.0)),
				float(state.get("bgs_loop_offset", 0.0)),
				bgs_pos,
			)
		else:
			stop_bgs(fade)
	else:
		stop_bgs(fade)

	var saved_se_raw: Variant = state.get("se_channels", {})
	var saved_se: Dictionary = saved_se_raw as Dictionary if saved_se_raw is Dictionary else {}
	for existing_key in _se_channels.keys():
		if not saved_se.has(existing_key):
			stop_se_channel(existing_key, fade)
	for ch_key in saved_se:
		var entry_raw: Variant = saved_se[ch_key]
		if not (entry_raw is Dictionary):
			stop_se_channel(ch_key, fade)
			continue
		var entry: Dictionary = entry_raw as Dictionary
		var se_id: String = str(entry.get("id", ""))
		if se_id == "":
			stop_se_channel(ch_key, fade)
			continue
		var se_stream: AudioStream = resolver.call("se", se_id) as AudioStream
		if se_stream != null:
			var se_pos: float = float(entry.get("pos", 0.0)) if restore_position else 0.0
			play_se_channel(
				ch_key,
				se_stream,
				se_id,
				bool(entry.get("loop", false)),
				fade,
				float(entry.get("vol", 1.0)),
				float(entry.get("pitch", 1.0)),
				float(entry.get("loop_offset", 0.0)),
				se_pos,
				str(entry.get("bus", "SE")),
			)
		else:
			stop_se_channel(ch_key, fade)


# --- Internals ---------------------------------------------------------------

func _on_bgm_finished(idx: int) -> void:
	if idx == _bgm_active and not _bgm_loop:
		_bgm_id = ""
		_bgm_start_pos = 0.0


func _on_se_channel_finished(key: String) -> void:
	if not _se_channels.has(key):
		return
	var entry: Dictionary = _se_channels[key] as Dictionary
	if not bool(entry.get("loop", false)):
		entry["id"] = ""
		entry["start_pos"] = 0.0


func _crossfade(players: Array[AudioStreamPlayer], active: int, stream: AudioStream, loop: bool, loop_offset: float, fade: float, vol: float, from_position: float = 0.0) -> int:
	var old_player: AudioStreamPlayer = players[active]
	var next_idx: int = 1 - active
	var player: AudioStreamPlayer = players[next_idx]
	_kill_tween(old_player)
	_kill_tween(player)
	if fade > 0.0 and old_player.playing and is_inside_tree():
		_tween_volume(old_player, _SILENCE_DB, fade, true)
	else:
		old_player.stop()
	player.stream = apply_loop(stream, loop, loop_offset)
	player.volume_db = _SILENCE_DB if (fade > 0.0 and is_inside_tree()) else _to_db(vol)
	if player.is_inside_tree():
		player.play(from_position)
	if fade > 0.0 and is_inside_tree():
		_tween_volume(player, _to_db(vol), fade, false)
	else:
		player.volume_db = _to_db(vol)
	return next_idx


func _stop_pair(players: Array[AudioStreamPlayer], fade: float) -> void:
	for p in players:
		_kill_tween(p)
		if fade > 0.0 and p.playing and is_inside_tree():
			_tween_volume(p, _SILENCE_DB, fade, true)
		else:
			p.stop()


func _get_se_channel_entry(key: String) -> Dictionary:
	if _se_channels.has(key):
		return _se_channels[key] as Dictionary
	var p := AudioStreamPlayer.new()
	p.name = "SeCh_" + key
	p.bus = "SE"
	p.finished.connect(_on_se_channel_finished.bind(key))
	add_child(p)
	var entry: Dictionary = {
		"player": p,
		"id": "",
		"loop": false,
		"vol": 1.0,
		"pitch": 1.0,
		"loop_offset": 0.0,
		"start_pos": 0.0,
		"bus": "SE",
	}
	_se_channels[key] = entry
	return entry


func _get_voice_player(channel: String) -> AudioStreamPlayer:
	var key: String = channel if channel != "" else "default"
	if _voice_players.has(key):
		return _voice_players[key] as AudioStreamPlayer
	var p := AudioStreamPlayer.new()
	p.name = "Voice_" + key
	p.bus = "Voice"
	add_child(p)
	_voice_players[key] = p
	return p


func _all_players() -> Array[AudioStreamPlayer]:
	var out: Array[AudioStreamPlayer] = []
	out.append_array(_bgm_players)
	out.append_array(_bgs_players)
	out.append_array(_se_players)
	for entry_v in _se_channels.values():
		var p: AudioStreamPlayer = (entry_v as Dictionary).get("player", null) as AudioStreamPlayer
		if p != null:
			out.append(p)
	for v in _voice_players.values():
		var p: AudioStreamPlayer = v as AudioStreamPlayer
		if p != null:
			out.append(p)
	return out


static func _normalize_channel(channel: Variant) -> String:
	var key: String = str(channel).strip_edges()
	return key if key != "" else "0"


static func _clamp_position(stream: AudioStream, pos: float) -> float:
	if stream == null or pos <= 0.0:
		return 0.0
	var length: float = stream.get_length()
	if length <= 0.0:
		return 0.0
	return clampf(pos, 0.0, maxf(0.0, length - 0.01))


## Duplicates [param stream] and configures looping and optional [param loop_offset] (seconds).
static func apply_loop(stream: AudioStream, loop: bool, loop_offset: float = 0.0) -> AudioStream:
	var dup: AudioStream = stream.duplicate() as AudioStream
	if dup == null:
		return stream
	var offset: float = maxf(0.0, loop_offset)
	if dup is AudioStreamOggVorbis:
		var ogg: AudioStreamOggVorbis = dup as AudioStreamOggVorbis
		ogg.loop = loop
		ogg.loop_offset = offset
	elif dup is AudioStreamMP3:
		var mp3: AudioStreamMP3 = dup as AudioStreamMP3
		mp3.loop = loop
		mp3.loop_offset = offset
	elif dup is AudioStreamWAV:
		var wav: AudioStreamWAV = dup as AudioStreamWAV
		if loop:
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			var end_sample: int = maxi(1, int(wav.get_length() * float(wav.mix_rate)))
			wav.loop_begin = clampi(int(offset * float(wav.mix_rate)), 0, maxi(0, end_sample - 1))
			wav.loop_end = end_sample
		else:
			wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	return dup


func _ensure_buses() -> void:
	for bus_name in BUSES:
		if AudioServer.get_bus_index(bus_name) == -1:
			var idx: int = AudioServer.bus_count
			AudioServer.add_bus(idx)
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")


static func _to_db(linear: float) -> float:
	return linear_to_db(clampf(linear, 0.0001, 1.0))


func _kill_tween(player: AudioStreamPlayer) -> void:
	if _tweens.has(player):
		var tw: Tween = _tweens[player]
		if tw != null and tw.is_valid():
			tw.kill()
		_tweens.erase(player)


func _tween_volume(player: AudioStreamPlayer, target_db: float, duration: float, stop_after: bool) -> void:
	_kill_tween(player)
	var tw: Tween = create_tween()
	tw.tween_property(player, "volume_db", target_db, maxf(duration, 0.001))
	if stop_after:
		tw.tween_callback(player.stop)
	_tweens[player] = tw
