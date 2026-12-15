extends SceneTree

# ---------------------------------------------------------------------------
# Signal Rider — Clock separation test (Gameplay Events plan, Phase 1)
# ---------------------------------------------------------------------------
# Proves music time (MusicConductor) is independent of world movement (Bike).
# Run:  godot --headless --path . -s tools/clock_test.gd
# ---------------------------------------------------------------------------

var main: Node
var conductor: MusicConductor
var judge
var bike
var _pass := 0
var _fail := 0
var _frame := 0
var _phase := 0
var _phase_start_wall := 0.0
var _phase_start_song := 0.0
var _rates: Array = []
var _spawned: Array = []
var _bpm0 := 0.0
var _dist0 := 0.0
var _z0 := 0.0
var _chart_snapshot: String = ""

const PHASE_SECONDS := 1.2

func _check(ok: bool, label: String) -> void:
	if ok:
		_pass += 1
		print("PASS: ", label)
	else:
		_fail += 1
		print("FAIL: ", label)

func _initialize() -> void:
	main = load("res://src/main.tscn").instantiate()
	root.add_child(main)

func _wall() -> float:
	return float(Time.get_ticks_msec()) / 1000.0

func _begin_phase() -> void:
	_phase_start_wall = _wall()
	_phase_start_song = conductor.get_absolute_song_position()

func _end_phase(label: String) -> void:
	var dw := _wall() - _phase_start_wall
	var ds: float = conductor.get_absolute_song_position() - _phase_start_song
	var rate: float = ds / maxf(dw, 0.001)
	_rates.append(rate)
	_check(absf(rate - 1.0) < 0.08, "%s: song clock runs at 1.00x wall time (measured %.3fx)" % [label, rate])

func _process(_delta: float) -> bool:
	_frame += 1
	if _frame == 3:
		conductor = main.get_node("MusicConductor")
		judge = main.get_node("RhythmJudge")
		bike = main.get_node("Bike")
		_bpm0 = conductor.bpm
		_chart_snapshot = JSON.stringify(judge._chart)
		judge.note_spawned.connect(func(n): _spawned.append(n.duplicate()))
		_z0 = bike.global_position.z
		_dist0 = bike.get_distance()
		_begin_phase()
		bike.set_speed(bike.min_speed)
		_phase = 1
	if _frame < 3:
		return false

	var elapsed := _wall() - _phase_start_wall
	if elapsed < PHASE_SECONDS:
		_hold_state()
		return false

	match _phase:
		1:
			_end_phase("Bike at minimum speed, no pedalling (notes missed)")
			bike.set_speed(bike.max_speed)
			_phase = 2
			_begin_phase()
		2:
			_end_phase("Bike at maximum speed")
			# Collision + stun + crash-music-cut, the full crash feedback chain.
			bike.crashed.emit(null)
			bike.stun(0.5)
			conductor.cut_for(0.5)
			_phase = 3
			_begin_phase()
		3:
			_end_phase("During a crash (stun + 0.5s music cut)")
			_check(not conductor.stream_paused, "Crash music cut does not pause the stream")
			_check(conductor.playing, "Conductor is still playing after the crash")
			_phase = 4
			return _finish()
	return false

func _hold_state() -> void:
	# The song must never be paused or retimed by gameplay.
	if conductor.stream_paused:
		_fail += 1
		print("FAIL: stream was paused by gameplay at frame ", _frame)
		quit(1)

func _finish() -> bool:
	_check(is_equal_approx(conductor.bpm, _bpm0), "BPM unchanged by gameplay")
	_check(JSON.stringify(judge._chart) == _chart_snapshot, "Chart data not modified by misses / collisions")
	_check(_spawned.size() > 0, "Notes were spawned and (unpressed) missed during the test (%d spawned)" % _spawned.size())

	# Every spawned note sits exactly on a chart beat (offset by whole loops).
	var pattern: float = judge.get_pattern_beats()
	var chart_beats: Array = []
	for entry in judge._chart:
		chart_beats.append(float(entry.get("beat", 0.0)))
		if String(entry.get("type", "")) == "double":
			chart_beats.append(float(entry.get("beat", 0.0)) + float(entry.get("spacing", 0.5)))
	var all_on_grid := true
	for n in _spawned:
		var local := fposmod(float(n["target_beat"]), pattern)
		var found := false
		for b in chart_beats:
			if absf(local - b) < 0.001 or absf(local - b - pattern) < 0.001:
				found = true
		if not found:
			all_on_grid = false
	_check(all_on_grid, "Every spawned note is on an authored chart beat (no shifted notes)")

	# World distance is a measured world quantity.
	var moved_z: float = absf(bike.global_position.z - _z0)
	var dist: float = bike.get_distance() - _dist0
	_check(dist > 0.0, "Bike reports travelled distance (%.2f)" % dist)
	_check(absf(dist - moved_z) < maxf(0.05 * moved_z, 0.1), "Distance matches actual movement (distance %.2f vs displacement %.2f)" % [dist, moved_z])
	_check(is_equal_approx(bike.get_track_position(), -bike.global_position.z), "Track position is the forward world coordinate")

	print("\nClock test: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
	return true
