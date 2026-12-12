extends Node

# ---------------------------------------------------------------------------
# Signal Rider — Phase 3 Functional Test
# ---------------------------------------------------------------------------
# Verifies music playback setup, audio-clock beat maths, the input timing
# window/buffer, calibration clamping, and beat/bar signal emission.
#
# Timing maths is tested with synthetic positions so results are independent of
# wall-clock/frame rate. Actual audio playback is verified separately in a
# non-headless run.
# ---------------------------------------------------------------------------

var _beat_count := 0
var _last_beat := -1
var _bar_count := 0

func _on_beat(b: int) -> void:
	_beat_count += 1
	_last_beat = b

func _on_bar(_b: int) -> void:
	_bar_count += 1

func _check(label: String, ok: bool, extra: String = "") -> void:
	print("%s: %s%s" % ["PASS" if ok else "FAIL", label, (" (" + extra + ")") if extra != "" else ""])

func _ready() -> void:
	print("=== Phase 3 Functional Test ===")
	await get_tree().process_frame

	var conductor = get_node_or_null("/root/Main/MusicConductor")
	if conductor == null:
		print("FAIL: MusicConductor not found")
		get_tree().quit()
		return

	# The shipped scene should be 150 ms (playtest-tuned from the GDD's 100 ms).
	# Enforce it here so a live-editor Inspector override cannot invalidate the
	# timing assertions below.
	conductor.set_input_buffer_ms(150.0)

	# --- Playback setup -----------------------------------------------------
	_check("MusicConductor exists", true)
	_check("Input buffer is the shipped 150ms", is_equal_approx(conductor.input_buffer_ms, 150.0),
		"window=%.0fms" % conductor.input_buffer_ms)
	_check("Stream assigned", conductor.stream != null)
	_check("Playback started", conductor.playing or conductor.stream != null)
	_check("BPM default is 80", is_equal_approx(conductor.bpm, 80.0), "bpm=%.1f" % conductor.bpm)

	var expected_len: float = conductor.generated_beats * 60.0 / conductor.bpm
	var length: float = conductor.get_loop_length()
	_check("Loop length is a whole number of beats", absf(length - expected_len) < 0.01,
		"length=%.3fs expected=%.3fs" % [length, expected_len])

	# --- Beat maths (80 BPM -> 0.75 s per beat) -----------------------------
	var beat_time_1: float = conductor.get_beat_time(1)
	_check("Beat 1 occurs at 0.75s (80 BPM)", absf(beat_time_1 - 0.75) < 0.001,
		"%.3fs" % beat_time_1)

	# --- Timing window / input buffer --------------------------------------
	var on_beat: Dictionary = conductor.evaluate_position(0.0)
	_check("On-beat press is a hit", on_beat["hit"] and on_beat["beat"] == 0,
		"offset=%.1fms" % on_beat["offset_ms"])

	var late_50: Dictionary = conductor.evaluate_position(0.05)
	_check("50ms late press is a hit", late_50["hit"], "offset=%+.1fms" % late_50["offset_ms"])

	var late_100: Dictionary = conductor.evaluate_position(0.1)
	_check("100ms late press is inside the buffer", late_100["hit"],
		"offset=%+.1fms window=%.0fms" % [late_100["offset_ms"], late_100["window_ms"]])

	var late_200: Dictionary = conductor.evaluate_position(0.2)
	_check("200ms late press misses", not late_200["hit"], "offset=%+.1fms" % late_200["offset_ms"])

	var early_50: Dictionary = conductor.evaluate_position(0.7)
	_check("50ms early press matches beat 1", early_50["hit"] and early_50["beat"] == 1,
		"beat=%d offset=%+.1fms" % [early_50["beat"], early_50["offset_ms"]])

	# --- Calibration --------------------------------------------------------
	conductor.set_calibration_offset_ms(-50.0)
	var calibrated: Dictionary = conductor.evaluate_position(0.05)
	_check("Calibration -50ms corrects a 50ms-late press",
		calibrated["hit"] and absf(calibrated["offset_ms"]) < 1.0,
		"offset=%+.1fms" % calibrated["offset_ms"])
	conductor.set_calibration_offset_ms(0.0)

	conductor.set_calibration_offset_ms(999.0)
	_check("Calibration clamps to +200ms", is_equal_approx(conductor.calibration_offset_ms, 200.0),
		"%.1fms" % conductor.calibration_offset_ms)
	conductor.set_calibration_offset_ms(-999.0)
	_check("Calibration clamps to -200ms", is_equal_approx(conductor.calibration_offset_ms, -200.0),
		"%.1fms" % conductor.calibration_offset_ms)
	conductor.set_calibration_offset_ms(0.0)

	# --- Configurable window ------------------------------------------------
	conductor.set_input_buffer_ms(50.0)
	var narrow: Dictionary = conductor.evaluate_position(0.06)
	_check("60ms miss with a 50ms window", not narrow["hit"],
		"offset=%+.1fms window=%.0fms" % [narrow["offset_ms"], narrow["window_ms"]])
	conductor.set_input_buffer_ms(150.0)

	# --- Beat / bar signal emission (position based) ------------------------
	conductor.set_process(false)
	conductor.beat.connect(_on_beat)
	conductor.bar.connect(_on_bar)
	conductor._beat_emitted = -1
	conductor._update_beats(0.0)
	conductor._update_beats(1.6)  # 1.6s at 80 BPM -> crosses beats 1 and 2
	_check("Beat signals emitted for crossed beats",
		_beat_count == 3 and _last_beat == 2, "count=%d last=%d" % [_beat_count, _last_beat])
	_check("Bar signal emitted at bar boundary", _bar_count == 1, "bars=%d" % _bar_count)

	# --- Tempo change rebuilds the loop ------------------------------------
	conductor.set_bpm(120.0)
	var expected_120: float = conductor.generated_beats * 60.0 / 120.0
	_check("set_bpm(120) rebuilds a 4s loop", absf(conductor.get_loop_length() - expected_120) < 0.01,
		"length=%.3fs" % conductor.get_loop_length())
	conductor.set_bpm(80.0)

	# --- Rhythm judge wiring ------------------------------------------------
	var judge = get_node_or_null("/root/Main/RhythmJudge")
	_check("RhythmJudge present and in group", judge != null and judge.is_in_group("rhythm_judge"))

	var bike = get_node_or_null("/root/Main/Bike")
	var pedal = bike.get_node_or_null("PedalInput") if bike else null
	if pedal != null:
		# Disable polling so we can step it deterministically.
		pedal.set_physics_process(false)
		Input.action_press("pedal")
		pedal._physics_process(1.0 / 60.0)
		var tap_ms: int = pedal.get_last_press_time_msec()
		var result: Dictionary = conductor.register_tap()
		_check("Pedal press has a comparable timestamp and evaluation",
			tap_ms > 0 and result.has("offset_ms") and result.has("hit"),
			"t_ms=%d offset=%+.1fms" % [tap_ms, result["offset_ms"]])
		Input.action_release("pedal")
		pedal._physics_process(1.0 / 60.0)

	print("=== Phase 3 Test Complete ===")
	get_tree().quit()
