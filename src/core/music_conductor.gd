class_name MusicConductor
extends AudioStreamPlayer

# ---------------------------------------------------------------------------
# Signal Rider — Music Conductor (Phase 3)
# ---------------------------------------------------------------------------
# Owns music playback and turns the *audio* clock into beat timing. All beat
# positions are derived from the audio playback position (DSP time), never from
# frame time, so they do not drift with the frame rate.
#
# Until real music assets exist, a placeholder loop is synthesised at runtime
# into an AudioStreamWAV (kick + timing tick + a simple mbira-ish pluck). It
# loops seamlessly because each loop is an exact whole number of beats. Set
# `use_generated_track = false` and assign a real AudioStream in the Inspector
# to use proper music later.
#
# This node does NOT decide gameplay outcomes. It reports beat times and, for a
# pedal press, the offset from the nearest beat and whether it fell inside the
# timing window. The rhythm/score system (Phase 4+) consumes that result.
# ---------------------------------------------------------------------------

## Tempo in beats per minute. GDD segments: Village 80, Tea Fields 100, Summit 120.
@export var bpm: float = 80.0

## Beats per bar (used for the `bar` signal and accents).
@export var beats_per_bar: int = 4

## Audio/visual calibration offset in milliseconds. Shift the comparison so
## early/late-feeling setups line up. Clamped to ±200 ms per the GDD.
@export_range(-200.0, 200.0, 1.0) var calibration_offset_ms: float = 0.0

## Chart lead-in in seconds: beat 0 occurs this far into the audio file. This
## is chart metadata, separate from the player's calibration offset.
@export var chart_offset_sec: float = 0.0

## Timing window (ms) for a pedal press to count as "on beat" (input buffer).
## 100 ms was the original GDD value; 150 ms is the shipped playtest tuning so
## steering/dodging does not make taps feel unfairly tight.
@export_range(0.0, 300.0, 5.0) var input_buffer_ms: float = 150.0

## Volume for the generated placeholder track. Real music can use the node's
## own volume_db instead.
@export var generated_volume_db: float = -8.0

## Build the placeholder loop at runtime. Disable to use a real music stream.
@export var use_generated_track: bool = true

## Beats in the generated placeholder loop.
@export var generated_beats: int = 8

## Start playing automatically when the scene is ready.
@export var auto_start: bool = true

## Fired once for every beat crossed, with the absolute beat index.
signal beat(beat_index: int)

## Fired at the start of each bar.
signal bar(bar_index: int)

## Fired when a tap is evaluated, with the result dictionary (see
## evaluate_position()).
signal tap_evaluated(result: Dictionary)

## Fired once when playback reaches `clip_end_sec` (authored charts only).
signal clip_ended

## Played section of an authored chart. clip_end_sec == 0 means "to the end".
var clip_start_sec: float = 0.0
var clip_end_sec: float = 0.0
var _clip_done: bool = false

var _beat_emitted: int = -1
# Monotonic beat tracking across loop wraps. Beat timing still comes from the
# audio position; these only keep beat indices continuous over repeated loops.
var _loop_index: int = 0
var _last_pos: float = -1.0
# Wall-clock anchor used only to sanity-clamp the very first audio frames.
var _clock_anchor_msec: int = 0

func _ready() -> void:
	add_to_group("music_conductor")
	if use_generated_track:
		_rebuild_stream()
	if auto_start:
		play()
		_clock_anchor_msec = Time.get_ticks_msec()
		hold_if_loading()
	set_process(true)

func _exit_tree() -> void:
	# Release the stream/playback before teardown so quitting while the music
	# plays does not report leaked audio instances.
	stop()
	if use_generated_track:
		stream = null

func _process(_delta: float) -> void:
	# Beat *timing* comes from the audio position, not this delta. The frame is
	# only used as a moment to check whether a new beat has been crossed.
	_update_beats(get_absolute_song_position())
	if clip_end_sec > 0.0 and not _clip_done and playing and get_song_position() >= clip_end_sec:
		_clip_done = true
		clip_ended.emit()

# ---------------------------------------------------------------------------
# Audio clock
# ---------------------------------------------------------------------------

## Current position in the music, in seconds, compensated for the audio mix
## pipeline and output latency. This is the DSP-based clock; it does not use
## frame delta. The value is always within one loop: [0, loop_length).
func get_song_position() -> float:
	var raw := get_playback_position()
	var length := get_loop_length()

	# Immediately after play(), a looping stream can report a position at the
	# loop end. Treat that as the start of the loop.
	if length > 0.0 and raw >= length - 0.001:
		raw = 0.0

	var pos := raw + AudioServer.get_time_since_last_mix()
	pos -= AudioServer.get_output_latency()
	pos = maxf(pos, 0.0)

	# Startup guard: until the audio thread has produced a real position the
	# stream can report near its end. The playhead cannot be further along than
	# wall time since play, so clamp for the first moment only. This is a
	# sanity bound, not the timing source.
	if _clock_anchor_msec > 0:
		var elapsed := float(Time.get_ticks_msec() - _clock_anchor_msec) / 1000.0
		if elapsed < 1.5:
			pos = minf(pos, clip_start_sec + elapsed + 0.05)

	if length > 0.0:
		pos = fmod(pos, length)
		if pos < 0.0:
			pos += length
	return maxf(pos, 0.0)

## Monotonic song position: like get_song_position(), but keeps counting across
## loop repeats instead of wrapping. Used for continuous beat indices.
func get_absolute_song_position() -> float:
	var pos := get_song_position()
	var length := get_loop_length()
	if length <= 0.0:
		return pos
	# A large backwards jump means the stream wrapped to the start.
	if _last_pos >= 0.0 and pos < _last_pos - length * 0.5:
		_loop_index += 1
	_last_pos = pos
	return float(_loop_index) * length + pos

## Length of the current stream in seconds (0 if no stream).
func get_loop_length() -> float:
	if stream == null:
		return 0.0
	return stream.get_length()

# ---------------------------------------------------------------------------
# Beat maths (pure functions of a position in seconds)
# ---------------------------------------------------------------------------

## Fractional beat position at the given song time (defaults to now).
func get_beat_position(position_sec: float = -1.0) -> float:
	var pos := position_sec if position_sec >= 0.0 else get_absolute_song_position()
	return (pos - chart_offset_sec) * bpm / 60.0

## Absolute time (seconds) at which a given beat occurs.
func get_beat_time(beat_index: int) -> float:
	return beat_index * 60.0 / bpm + chart_offset_sec

## The integral index of the next beat after the current position.
func get_next_beat_index() -> int:
	return int(floor(get_beat_position())) + 1

## Seconds until the next beat from the current position.
func time_until_next_beat() -> float:
	var beat_pos := get_beat_position()
	var next_beat: float = floor(beat_pos) + 1.0
	return (next_beat - beat_pos) * 60.0 / bpm

## Nearest whole beat to the given song time.
func get_nearest_beat(position_sec: float) -> int:
	return int(round((position_sec - chart_offset_sec) * bpm / 60.0))

# ---------------------------------------------------------------------------
# Input evaluation
# ---------------------------------------------------------------------------

## Evaluate a pedal press that happened at `position_sec` against the beat grid.
## Returns:
##   hit            bool   inside the timing window
##   beat           int    nearest beat index
##   offset_ms      float  signed distance from that beat (negative = early)
##   abs_offset_ms  float  absolute distance
##   window_ms      float  current timing window
func evaluate_position(position_sec: float) -> Dictionary:
	# Positive calibration treats the press as slightly later, which moves a
	# consistently-early player's input onto the beat. Clamp to the GDD range.
	var calib := clampf(calibration_offset_ms, -200.0, 200.0)
	var window := clampf(input_buffer_ms, 0.0, 300.0)
	var adjusted := position_sec + calib / 1000.0 - chart_offset_sec
	var beat_pos := adjusted * bpm / 60.0
	var nearest := int(round(beat_pos))
	var offset_beats := beat_pos - float(nearest)
	var offset_ms := offset_beats * (60.0 / bpm) * 1000.0
	var abs_offset := absf(offset_ms)
	return {
		"hit": abs_offset <= window,
		"beat": nearest,
		"offset_ms": offset_ms,
		"abs_offset_ms": abs_offset,
		"window_ms": window,
	}

## Evaluate a pedal press that is happening right now. Call this from the pedal
## press signal so the rhythm system samples the audio clock at press time.
func register_tap() -> Dictionary:
	var result := evaluate_position(get_song_position())
	tap_evaluated.emit(result)
	return result

# ---------------------------------------------------------------------------
# Beat signal emission (uses positions, so it is testable)
# ---------------------------------------------------------------------------

## Emit `beat`/`bar` for every beat crossed up to `position_sec`. Safe to call
## with synthetic values in tests. `_process` calls this with the audio clock.
func _update_beats(position_sec: float) -> void:
	if bpm <= 0.0:
		return
	var beat_index := int(floor((position_sec - chart_offset_sec) * bpm / 60.0))
	if beat_index <= _beat_emitted:
		return
	for b in range(_beat_emitted + 1, beat_index + 1):
		if b >= 0:
			beat.emit(b)
			if b % maxi(beats_per_bar, 1) == 0:
				bar.emit(int(b / maxi(beats_per_bar, 1)))
	_beat_emitted = beat_index

# ---------------------------------------------------------------------------
# Music control hooks
# ---------------------------------------------------------------------------

## Change tempo. Rebuilds the placeholder loop and restarts playback from the
## top so the beat grid stays aligned (used at segment transitions).
func set_bpm(new_bpm: float) -> void:
	new_bpm = maxf(new_bpm, 1.0)
	bpm = new_bpm
	if use_generated_track:
		_rebuild_stream()
	_reset_clock()
	if auto_start:
		play()
		_clock_anchor_msec = Time.get_ticks_msec()
		hold_if_loading()

## While the loading screen is up the song must stay silent and frozen. Call
## right after play(); GameLoader calls release_hold() when the screen is gone.
var _held: bool = false
func hold_if_loading() -> void:
	if GameLoader.holding and playing:
		stream_paused = true
		_held = true

func release_hold() -> void:
	if not _held:
		return
	_held = false
	stream_paused = false
	if clip_start_sec > 0.0:
		seek(clip_start_sec)   # a seek into an mp3 is slow, so only when the clip starts later
	_last_pos = -1.0
	if clip_start_sec > 0.0:
		_beat_emitted = int(floor((clip_start_sec - chart_offset_sec) * bpm / 60.0)) - 1
	_clock_anchor_msec = Time.get_ticks_msec()

## Start an authored chart's clip: jump to `start_sec` and stop at `end_sec`
## (0 = song end). Call after play(); beats before the start are not replayed.
func begin_clip(start_sec: float, end_sec: float) -> void:
	clip_start_sec = maxf(start_sec, 0.0)
	clip_end_sec = end_sec if end_sec > clip_start_sec else 0.0
	_clip_done = false
	if clip_start_sec > 0.0:
		seek(clip_start_sec)
		_beat_emitted = int(floor((clip_start_sec - chart_offset_sec) * bpm / 60.0)) - 1
		_last_pos = -1.0
		_clock_anchor_msec = Time.get_ticks_msec()

## Set the calibration offset, clamped to ±200 ms.
func set_calibration_offset_ms(value: float) -> void:
	calibration_offset_ms = clampf(value, -200.0, 200.0)

## Set the input timing window, clamped to 0…300 ms.
func set_input_buffer_ms(value: float) -> void:
	input_buffer_ms = clampf(value, 0.0, 300.0)

## Temporarily silence the music (e.g. 0.5 s on a crash). The stream keeps
## playing underneath, so the audio clock and the chart stay in sync: a crash
## must never move or pause song time. (This used to set stream_paused, which
## froze the clock for the duration of the cut.)
var _cut_token: int = 0
var _cut_restore_db: float = 0.0
func cut_for(seconds: float) -> void:
	if not playing:
		return
	_cut_token += 1
	var token := _cut_token
	if volume_db > -60.0:
		_cut_restore_db = volume_db   # overlapping cuts keep the first volume
	volume_db = -80.0
	await get_tree().create_timer(seconds).timeout
	if token == _cut_token:
		volume_db = _cut_restore_db

# ---------------------------------------------------------------------------
# Placeholder track synthesis
# ---------------------------------------------------------------------------

func _rebuild_stream() -> void:
	stream = _build_click_track(bpm, generated_beats)
	volume_db = generated_volume_db
	_reset_clock()

## Clear beat/loop bookkeeping (used on start and tempo changes).
func _reset_clock() -> void:
	_beat_emitted = -1
	_loop_index = 0
	_last_pos = -1.0

func _build_click_track(track_bpm: float, beat_count: int) -> AudioStreamWAV:
	var rate := 44100
	# Samples per beat. At 80/100/120 BPM this is a whole number, so the loop
	# length is exactly N beats and the beat grid never drifts across loops.
	var spb := int(round(rate * 60.0 / track_bpm))
	var total := spb * beat_count
	var data := PackedByteArray()
	data.resize(total * 2)

	for i in total:
		var beat_index := int(i / spb)
		var in_beat := float(i - beat_index * spb) / float(rate)
		var t := float(i) / float(rate)
		var bar_pos := beat_index % maxi(beats_per_bar, 1)
		var accent := 1.0 if bar_pos == 0 else 0.7

		var sample := 0.0
		# Kick drum: decaying low sine on every beat.
		sample += sin(TAU * 80.0 * in_beat) * exp(-in_beat * 22.0) * 0.55 * accent
		# Short high tick for unambiguous timing clarity.
		sample += sin(TAU * 1800.0 * in_beat) * exp(-in_beat * 120.0) * 0.16
		# Mbira-ish pluck on the first and third beat of each bar.
		if bar_pos == 0 or bar_pos == 2:
			var freq := 392.0 if bar_pos == 0 else 494.0
			sample += sin(TAU * freq * t) * exp(-in_beat * 6.0) * 0.12

		sample = clampf(sample, -1.0, 1.0)
		data.encode_s16(i * 2, int(sample * 32767.0))

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = total
	return wav
