extends Node
class_name EditorAudioPlayer

# ---------------------------------------------------------------------------
# Signal Rider — Editor Audio Player
# ---------------------------------------------------------------------------
# Standalone audio playback service for the chart editor.
# Provides play/pause/stop, seeking, speed control, and position tracking.
# Separate from MusicConductor to avoid contaminating gameplay code.
# ---------------------------------------------------------------------------

signal playback_started
signal playback_paused
signal playback_stopped
signal position_changed(position_sec: float)
signal duration_changed(duration_sec: float)
signal audio_loaded(stream: AudioStream)
signal error_occurred(message: String)

@export var loop_enabled: bool = false
@export var default_playback_speed: float = 1.0

var _player: AudioStreamPlayer
var _stream: AudioStream
var _duration_cache: float = 0.0
var _last_reported_position: float = -1.0
var _position_report_threshold: float = 0.016  # ~60fps reporting
var _is_seeking: bool = false
var _target_seek_position: float = 0.0

func _ready() -> void:
	_player = AudioStreamPlayer.new()
	add_child(_player)
	_player.finished.connect(_on_finished)
	set_process(true)

func _process(_delta: float) -> void:
	if _player.playing and not _is_seeking:
		var pos = get_playback_position()
		if abs(pos - _last_reported_position) >= _position_report_threshold:
			_last_reported_position = pos
			position_changed.emit(pos)

## Load an audio stream (AudioStreamWAV, AudioStreamOggVorbis, etc.)
func load_audio(p_stream: AudioStream) -> void:
	stop()
	_stream = p_stream
	_player.stream = _stream
	
	if _stream:
		_duration_cache = _stream.get_length()
		duration_changed.emit(_duration_cache)
		audio_loaded.emit(_stream)
	else:
		_duration_cache = 0.0
		duration_changed.emit(0.0)
		audio_loaded.emit(null)

## Load audio from a file path
func load_audio_from_path(file_path: String) -> Error:
	var stream = ResourceLoader.load(file_path)
	
	# If ResourceLoader fails (e.g. newly copied file not yet imported),
	# try loading OGG/WAV directly using AudioStream classes
	if stream == null:
		var ext = file_path.get_extension().to_lower()
		if ext == "ogg":
			stream = _load_ogg_direct(file_path)
		elif ext == "wav":
			stream = _load_wav_direct(file_path)
	
	if stream == null:
		var err_msg = "Failed to load audio: %s" % file_path
		error_occurred.emit(err_msg)
		return ERR_FILE_NOT_FOUND
	
	if stream is AudioStream:
		load_audio(stream)
		return OK
	else:
		var err_msg = "Resource is not an AudioStream: %s" % file_path
		error_occurred.emit(err_msg)
		return ERR_INVALID_DATA

## Load OGG file directly by reading raw bytes
func _load_ogg_direct(file_path: String) -> AudioStream:
	var file = FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		return null
	var data = file.get_as_bytes()
	file.close()
	
	var stream = AudioStreamOggVorbis.new()
	stream.data = data
	return stream

## Load WAV file directly by reading raw bytes
func _load_wav_direct(file_path: String) -> AudioStream:
	var file = FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		return null
	var data = file.get_as_bytes()
	file.close()
	
	var stream = AudioStreamWAV.new()
	# AudioStreamWAV expects RIFF WAV format in data
	stream.data = data
	return stream

## Play from current position (or start if stopped)
func play() -> void:
	if _stream == null:
		error_occurred.emit("No audio loaded")
		return
	
	if _player.playing:
		return
	
	# AudioStreamPlayer.play() takes a start position, NOT a speed.
	# Godot 4.6 has no separate playback_speed property; pitch_scale
	# scales pitch and speed together, which is what editor practice
	# speed needs. Apply it via pitch_scale instead.
	_player.pitch_scale = default_playback_speed
	_player.play(0.0)
	playback_started.emit()
	_last_reported_position = get_playback_position()
	position_changed.emit(_last_reported_position)

## Pause playback
func pause() -> void:
	if not _player.playing:
		return
	
	_player.stream_paused = true
	playback_paused.emit()

## Resume from pause
func resume() -> void:
	if not _player.stream_paused:
		return
	
	_player.stream_paused = false
	playback_started.emit()

## Stop playback and reset to start
func stop() -> void:
	if not _player.playing and not _player.stream_paused:
		return
	
	_player.stop()
	_player.stream_paused = false
	_last_reported_position = -1.0
	playback_stopped.emit()
	position_changed.emit(0.0)

## Seek to absolute position in seconds
func seek(position_sec: float) -> void:
	if _stream == null:
		return
	
	position_sec = clampf(position_sec, 0.0, get_duration())
	
	var was_playing = _player.playing
	_is_seeking = true
	_target_seek_position = position_sec
	
	# Godot's seek works best when playing
	if not was_playing:
		if not is_inside_tree():
			_is_seeking = false
			_last_reported_position = position_sec
			position_changed.emit(position_sec)
			return
		_player.pitch_scale = default_playback_speed
		_player.play(position_sec)
	
	# Use call_deferred to ensure seek happens on audio thread.
	# NOTE: this must be deferred on `self` (the service owns
	# _seek_internal); deferring on _player fails with Method not found.
	call_deferred("_seek_internal", position_sec)
	
	if not was_playing:
		# Will pause after seek completes
		await get_tree().process_frame
		_player.stream_paused = true
	
	_is_seeking = false
	_last_reported_position = position_sec
	position_changed.emit(position_sec)

## Internal seek (called on audio thread via call_deferred)
func _seek_internal(position_sec: float) -> void:
	_player.seek(position_sec)

## Set playback speed (0.25 to 2.0 typical range)
func set_playback_speed(speed: float) -> void:
	speed = clampf(speed, 0.01, 4.0)
	default_playback_speed = speed
	if _player:
		_player.pitch_scale = speed

## Get current playback position in seconds (audio-clock accurate)
func get_playback_position() -> float:
	if _stream == null:
		return 0.0
	
	var raw = _player.get_playback_position()
	var length = get_duration()
	
	# Handle loop-end reporting quirk
	if length > 0.0 and raw >= length - 0.001:
		raw = 0.0
	
	# Compensate for audio pipeline latency (same as MusicConductor)
	var pos = raw + AudioServer.get_time_since_last_mix()
	pos -= AudioServer.get_output_latency()
	pos = maxf(pos, 0.0)
	
	if length > 0.0 and loop_enabled:
		pos = fmod(pos, length)
		if pos < 0.0:
			pos += length
	
	return maxf(pos, 0.0)

## Get total duration in seconds
func get_duration() -> float:
	return _duration_cache

## Check if currently playing
func is_playing() -> bool:
	if _player == null:
		return false
	return _player.playing and not _player.stream_paused

## Check if paused
func is_paused() -> bool:
	if _player == null:
		return false
	return _player.stream_paused

## Get current playback speed
func get_playback_speed() -> float:
	if _player:
		return _player.pitch_scale
	return default_playback_speed

## Set loop enabled/disabled
func set_loop_enabled(enabled: bool) -> void:
	loop_enabled = enabled
	if _stream and _stream is AudioStreamWAV:
		_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD if enabled else AudioStreamWAV.LOOP_DISABLED

## Toggle play/pause
func toggle_play_pause() -> void:
	if is_playing():
		pause()
	elif is_paused():
		resume()
	else:
		play()

## Get normalized playback position (0.0 to 1.0)
func get_playback_ratio() -> float:
	var dur = get_duration()
	if dur <= 0.0:
		return 0.0
	return get_playback_position() / dur

## Set playback position by ratio (0.0 to 1.0)
func seek_ratio(ratio: float) -> void:
	ratio = clampf(ratio, 0.0, 1.0)
	seek(ratio * get_duration())

func _on_finished() -> void:
	if loop_enabled and _stream and get_duration() > 0.0:
		# WAV loop mode handles looping internally; for other stream types
		# (OGG/MP3) restart manually so looping works for every format.
		if not (_stream is AudioStreamWAV):
			_player.pitch_scale = default_playback_speed
			_player.play(0.0)
			_last_reported_position = 0.0
			position_changed.emit(0.0)
	else:
		# The player is no longer "playing" here, so stop() would return early
		# and leave the UI thinking audio is still running. Reset explicitly.
		_player.stop()
		_player.stream_paused = false
		_last_reported_position = -1.0
		playback_stopped.emit()
		position_changed.emit(0.0)