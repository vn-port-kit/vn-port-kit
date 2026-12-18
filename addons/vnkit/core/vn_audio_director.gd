class_name VNAudioDirector
extends Node
## Owns all audio playback for a running title: BGM (with crossfade), SE pool,
## voice lines and gallery previews.
##
## Buses `BGM`, `SE` and `Voice` are created on demand and fed from settings
## (`*_volume`). Missing assets never crash playback; they log a warning so a port
## can run with placeholder audio while assets are still being mapped.

const _SE_VOICES: int = 6
const _SILENCE_DB: float = -60.0

var _ctx: VNContext = null
var _bgm_players: Array[AudioStreamPlayer] = []
var _bgm_active: int = 0
var _bgm_id: String = ""
var _se_players: Array[AudioStreamPlayer] = []
var _se_next: int = 0
var _voice_player: AudioStreamPlayer
var _preview_player: AudioStreamPlayer
var _preview_id: String = ""
var _tweens: Dictionary = {}     # AudioStreamPlayer -> Tween
var _buses_ready: bool = false


func _init() -> void:
	for i in range(2):
		var p := AudioStreamPlayer.new()
		p.name = "Bgm%d" % i
		add_child(p)
		_bgm_players.append(p)
	for i in range(_SE_VOICES):
		var s := AudioStreamPlayer.new()
		s.name = "Se%d" % i
		add_child(s)
		_se_players.append(s)
	_voice_player = AudioStreamPlayer.new()
	_voice_player.name = "Voice"
	add_child(_voice_player)
	_preview_player = AudioStreamPlayer.new()
	_preview_player.name = "Preview"
	add_child(_preview_player)


## Connects the director to [param ctx], creates buses and applies saved volumes.
func setup(ctx: VNContext) -> void:
	_ctx = ctx
	_ensure_buses()
	_assign_buses()
	_apply_volumes()
	if ctx != null and ctx.settings != null and not ctx.settings.changed.is_connected(_on_setting_changed):
		ctx.settings.changed.connect(_on_setting_changed)


## Id of the BGM currently requested through [method play_bgm] (empty when stopped).
func current_bgm() -> String:
	return _bgm_id


## Starts (or crossfades to) a BGM. Re-requesting the playing track only updates its volume.
func play_bgm(id: String, loop: bool = true, fade: float = 0.5, vol: float = 1.0) -> void:
	if id == "":
		stop_bgm(fade)
		return
	if _bgm_id == id and _bgm_players[_bgm_active].playing:
		_bgm_players[_bgm_active].volume_db = _to_db(vol)
		return
	_bgm_id = id
	var old_player: AudioStreamPlayer = _bgm_players[_bgm_active]
	_bgm_active = 1 - _bgm_active
	var player: AudioStreamPlayer = _bgm_players[_bgm_active]
	_kill_tween(old_player)

	# Fade out (or stop immediately) the previous track.
	if fade > 0.0 and old_player.playing and is_inside_tree():
		_tween_volume(old_player, _SILENCE_DB, fade, true)
	else:
		old_player.stop()

	# Resolve and start the new track.
	var stream: AudioStream = _stream("bgm/" + id)
	if stream == null:
		return
	player.stream = _apply_loop(stream, loop)
	player.volume_db = _SILENCE_DB if fade > 0.0 else _to_db(vol)
	player.play()
	if fade > 0.0 and is_inside_tree():
		_tween_volume(player, _to_db(vol), fade, false)
	else:
		player.volume_db = _to_db(vol)


## Stops the current BGM, optionally fading out over [param fade] seconds.
func stop_bgm(fade: float = 0.5) -> void:
	_bgm_id = ""
	for p in _bgm_players:
		_kill_tween(p)
		if fade > 0.0 and p.playing and is_inside_tree():
			_tween_volume(p, _SILENCE_DB, fade, true)
		else:
			p.stop()


## Plays a sound effect on the next free voice of the SE pool.
func play_se(id: String, vol: float = 1.0) -> void:
	var stream: AudioStream = _stream("se/" + id)
	if stream == null:
		return
	var player: AudioStreamPlayer = _se_players[_se_next]
	_se_next = (_se_next + 1) % _se_players.size()
	player.stream = stream
	player.volume_db = _to_db(vol)
	player.play()


## Plays a voice line, interrupting any previous one.
func play_voice(id: String) -> void:
	var stream: AudioStream = _stream("voice/" + id)
	if stream == null:
		return
	_voice_player.stop()
	_voice_player.stream = stream
	_voice_player.volume_db = 0.0
	_voice_player.play()


## Stops the currently playing voice line.
func stop_voice() -> void:
	_voice_player.stop()


## Returns `true` while a voice line is playing.
func is_voice_playing() -> bool:
	return _voice_player.playing


## Restores BGM playback from a saved audio snapshot without replaying history.
func sync_from_state(audio: Dictionary) -> void:
	for p in _bgm_players:
		_kill_tween(p)
		p.stop()
	stop_voice()
	stop_preview()
	_bgm_id = ""
	var id: String = str(audio.get("bgm", ""))
	if id != "":
		play_bgm(id, bool(audio.get("bgm_loop", true)), 0.0, float(audio.get("bgm_vol", 1.0)))


## Plays a BGM on the preview player (used by the gallery) without touching game state.
func preview_bgm(id: String) -> void:
	if _preview_id == id and _preview_player.playing:
		return
	var stream: AudioStream = _stream("bgm/" + id)
	if stream == null:
		return
	_preview_id = id
	_preview_player.stop()
	_preview_player.stream = _apply_loop(stream, true)
	_preview_player.volume_db = 0.0
	_preview_player.play()


## Stops gallery preview playback.
func stop_preview() -> void:
	_preview_player.stop()
	_preview_id = ""


## Returns `true` while a gallery preview is playing.
func is_preview_playing() -> bool:
	return _preview_player.playing


## Stops every player immediately (BGM, SE pool, voice and gallery preview).
func stop_all() -> void:
	for p in _bgm_players + _se_players + [_voice_player, _preview_player]:
		_kill_tween(p)
		p.stop()
	_bgm_id = ""
	_preview_id = ""


## Stops playback and disconnects from the context (called by [method VNContext.dispose]).
func detach() -> void:
	if _ctx != null and _ctx.settings != null and _ctx.settings.changed.is_connected(_on_setting_changed):
		_ctx.settings.changed.disconnect(_on_setting_changed)
	stop_all()
	for p in _bgm_players + _se_players + [_voice_player, _preview_player]:
		p.stream = null
	_ctx = null


# --- Internals ---------------------------------------------------------------

func _stream(key: String) -> AudioStream:
	if _ctx == null or _ctx.assets == null:
		return null
	var stream: AudioStream = _ctx.assets.audio(key)
	if stream == null:
		VNLog.warn("VNAudioDirector: missing audio asset '%s'" % key)
	return stream


func _apply_loop(stream: AudioStream, loop: bool) -> AudioStream:
	var dup: AudioStream = stream.duplicate() as AudioStream
	if dup == null:
		return stream
	if dup is AudioStreamOggVorbis:
		(dup as AudioStreamOggVorbis).loop = loop
	elif dup is AudioStreamMP3:
		(dup as AudioStreamMP3).loop = loop
	elif dup is AudioStreamWAV:
		var wav: AudioStreamWAV = dup as AudioStreamWAV
		if loop:
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_begin = 0
			wav.loop_end = maxi(1, int(wav.get_length() * float(wav.mix_rate)))
		else:
			wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	return dup


func _ensure_buses() -> void:
	if _buses_ready:
		return
	for bus_name in ["BGM", "SE", "Voice"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			var idx: int = AudioServer.bus_count
			AudioServer.add_bus(idx)
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")
	_buses_ready = true


func _assign_buses() -> void:
	# Players are created on Master in _init(); route them to the category buses
	# once those exist so the per-category volume settings take effect.
	for p in _bgm_players:
		p.bus = "BGM"
	_preview_player.bus = "BGM"
	for p in _se_players:
		p.bus = "SE"
	_voice_player.bus = "Voice"


func _apply_volumes() -> void:
	if _ctx == null or _ctx.settings == null:
		return
	_set_bus_volume(0, float(_ctx.settings.get_value("master_volume", 1.0)))
	_set_bus_volume(AudioServer.get_bus_index("BGM"), float(_ctx.settings.get_value("bgm_volume", 0.8)))
	_set_bus_volume(AudioServer.get_bus_index("SE"), float(_ctx.settings.get_value("se_volume", 0.9)))
	_set_bus_volume(AudioServer.get_bus_index("Voice"), float(_ctx.settings.get_value("voice_volume", 1.0)))


func _set_bus_volume(bus_idx: int, linear: float) -> void:
	if bus_idx < 0 or bus_idx >= AudioServer.bus_count:
		return
	var v: float = clampf(linear, 0.0, 1.0)
	AudioServer.set_bus_mute(bus_idx, v <= 0.0001)
	AudioServer.set_bus_volume_db(bus_idx, linear_to_db(maxf(v, 0.0001)))


func _to_db(linear: float) -> float:
	return linear_to_db(clampf(linear, 0.0001, 1.0))


func _on_setting_changed(key: String) -> void:
	if key.ends_with("_volume"):
		_apply_volumes()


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
