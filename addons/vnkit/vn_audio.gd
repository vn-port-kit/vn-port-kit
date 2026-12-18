class_name VNAudio
extends Node
## Lightweight audio manager for ported games:
## - Dedicated category buses (`BGM`, `BGS`, `SE`, `Voice`) under `Master`
## - Crossfading BGM with optional `loop_offset` (intro + loop point)
## - Crossfading ambient loop BGS (rain, cicadas, room tone)
## - 8-voice SE pool
## - Multi-channel voice players (supports both single-voice interruption and
##   simultaneous/chorus lines plus per-character linear volume multipliers)

const _SE_VOICES: int = 8
const _SILENCE_DB: float = -60.0
const BUSES: Array[String] = ["BGM", "BGS", "SE", "Voice"]

var _bgm_players: Array[AudioStreamPlayer] = []
var _bgm_active: int = 0
var _bgm_id: String = ""
var _bgm_loop: bool = true
var _bgm_vol: float = 1.0
var _bgm_loop_offset: float = 0.0

var _bgs_players: Array[AudioStreamPlayer] = []
var _bgs_active: int = 0
var _bgs_id: String = ""
var _bgs_vol: float = 1.0
var _bgs_loop_offset: float = 0.0

var _se_players: Array[AudioStreamPlayer] = []
var _se_next: int = 0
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


## Starts or crossfades to [param stream] on the `BGM` bus.
## [param loop_offset] sets the loop-start point in seconds for tracks with an intro.
func play_bgm(stream: AudioStream, id: String = "", loop: bool = true, fade: float = 0.5, vol: float = 1.0, loop_offset: float = 0.0) -> void:
	if stream == null:
		stop_bgm(fade)
		return
	var track_id: String = id if id != "" else stream.resource_path
	if track_id != "" and _bgm_id == track_id and _bgm_players[_bgm_active].playing:
		_bgm_vol = vol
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
	_bgm_active = _crossfade(_bgm_players, _bgm_active, stream, loop, _bgm_loop_offset, fade, vol)


func stop_bgm(fade: float = 0.5) -> void:
	_bgm_id = ""
	_stop_pair(_bgm_players, fade)


# --- BGS (ambient loop) ------------------------------------------------------

func current_bgs() -> String:
	return _bgs_id


## Starts or crossfades a looping ambient track on the `BGS` bus.
func play_bgs(stream: AudioStream, id: String = "", fade: float = 0.5, vol: float = 1.0, loop_offset: float = 0.0) -> void:
	if stream == null:
		stop_bgs(fade)
		return
	var track_id: String = id if id != "" else stream.resource_path
	if track_id != "" and _bgs_id == track_id and _bgs_players[_bgs_active].playing:
		_bgs_vol = vol
		var cur: AudioStreamPlayer = _bgs_players[_bgs_active]
		_kill_tween(cur)
		if fade > 0.0 and is_inside_tree():
			_tween_volume(cur, _to_db(vol), fade, false)
		else:
			cur.volume_db = _to_db(vol)
		return
	_bgs_id = track_id
	_bgs_vol = vol
	_bgs_loop_offset = maxf(0.0, loop_offset)
	_bgs_active = _crossfade(_bgs_players, _bgs_active, stream, true, _bgs_loop_offset, fade, vol)


func stop_bgs(fade: float = 0.5) -> void:
	_bgs_id = ""
	_stop_pair(_bgs_players, fade)


# --- SE ----------------------------------------------------------------------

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


func stop_all_se() -> void:
	for p in _se_players:
		p.stop()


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
	stop_voice()
	_bgm_id = ""
	_bgs_id = ""


## Returns a JSON-safe snapshot of currently active BGM and BGS metadata.
func export_state() -> Dictionary:
	return {
		"bgm": _bgm_id,
		"bgm_loop": _bgm_loop,
		"bgm_vol": _bgm_vol,
		"bgm_loop_offset": _bgm_loop_offset,
		"bgs": _bgs_id,
		"bgs_vol": _bgs_vol,
		"bgs_loop_offset": _bgs_loop_offset,
	}


# --- Internals ---------------------------------------------------------------

func _on_bgm_finished(idx: int) -> void:
	if idx == _bgm_active and not _bgm_loop:
		_bgm_id = ""


func _crossfade(players: Array[AudioStreamPlayer], active: int, stream: AudioStream, loop: bool, loop_offset: float, fade: float, vol: float) -> int:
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
		player.play()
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
