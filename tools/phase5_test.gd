extends Node

# ---------------------------------------------------------------------------
# Signal Rider — Phase 5 Functional Test
# ---------------------------------------------------------------------------
# Verifies the rhythm reward bridge in isolation from wall-clock/audio timing by
# emitting `RhythmJudge.note_resolved` directly:
#   - the bridge is wired to the judge and the bike, and is the only layer
#     that knows both systems
#   - every documented judgement maps to the documented speed/orb percentages
#   - rewards are a percentage of current speed, clamped to max_speed
#   - a miss gives no gain, a broken long note penalises speed
#   - starting a long hold does not pay the completion reward twice
#   - pedal acceleration still works independently of rhythm rewards
#   - rhythm boosts decay at above_cruise_decay, not at the coast rate
#   - the GDD's +15% mashing-advantage target is retained as a tuning value
# ---------------------------------------------------------------------------

var conductor
var judge
var rewards
var bike
var pedal
var circle

var _pass: int = 0
var _fail: int = 0
var _synthetic_id: int = 0
var _speed_events: Array = []
var _orb_events: Array = []

func _ready() -> void:
	print("=== Phase 5 Functional Test ===")
	await get_tree().process_frame

	var main = get_tree().current_scene
	conductor = main.get_node_or_null("MusicConductor")
	judge = main.get_node_or_null("RhythmJudge")
	rewards = main.get_node_or_null("RhythmRewards")
	bike = main.get_node_or_null("Bike")
	circle = main.get_node_or_null("HUD/BeatCircle")
	pedal = bike.get_node_or_null("PedalInput") if bike != null else null

	if conductor == null or judge == null or rewards == null or bike == null or pedal == null:
		print("FAIL: missing node (conductor=%s judge=%s rewards=%s bike=%s pedal=%s)" % [
			str(conductor != null), str(judge != null), str(rewards != null),
			str(bike != null), str(pedal != null)])
		get_tree().quit(1)
		return

	# Deterministic test: freeze movement, note scheduling and UI updates. The
	# bridge itself has no _process, so emitting signals is enough.
	judge.set_process(false)
	bike.set_physics_process(false)
	bike.set_process(false)
	pedal.set_physics_process(false)
	if circle != null:
		circle.set_process(false)
	judge.debug_print = false
	rewards.debug_print = false

	rewards.speed_reward_applied.connect(_on_speed_reward)
	rewards.orb_reward_requested.connect(_on_orb_reward)

	# --- Wiring ------------------------------------------------------------
	_check("MusicConductor, RhythmJudge, RhythmRewards, Bike and PedalInput present", true)
	_check("RhythmRewards is in the rhythm_rewards group", rewards.is_in_group("rhythm_rewards"))
	_check("RhythmRewards resolved the judge and bike references",
		rewards.judge == judge and rewards.bike == bike)
	_check("RhythmRewards listens to judge.note_resolved", _is_connected(judge, rewards))
	_check("Bike exposes the generic apply_speed_percent() hook", bike.has_method("apply_speed_percent"))
	_check("GDD +15% mashing advantage retained as a tuning target",
		absf(float(rewards.mashing_advantage_target_pct) - 15.0) < 0.001,
		"target=%.1f%%" % float(rewards.mashing_advantage_target_pct))

	# --- Reward table ------------------------------------------------------
	var table: Dictionary = rewards.get_reward_table()
	_check("Reward table defines all six judgement results",
		table.size() == 6 and table.has("perfect") and table.has("early")
			and table.has("late") and table.has("miss")
			and table.has("complete") and table.has("early_release"),
		"keys=%d" % table.size())
	_check("Perfect short note: +8% speed, +2% orb", _table_matches(table, "perfect", 8.0, 2.0))
	_check("Early short note: +2% speed, 0% orb", _table_matches(table, "early", 2.0, 0.0))
	_check("Late short note: +2% speed, 0% orb", _table_matches(table, "late", 2.0, 0.0))
	_check("Missed note: 0% speed, 0% orb", _table_matches(table, "miss", 0.0, 0.0))
	_check("Completed long note: +20% speed, +8% orb", _table_matches(table, "complete", 20.0, 8.0))
	_check("Broken long note: -5% speed, -3% orb", _table_matches(table, "early_release", -5.0, -3.0))

	# --- Reward applications (base speed 10.0, cruise 12.0) ---------------
	_check_reward("Perfect short -> 10.96 speed, +8% signal, +2% orb",
		"short", "perfect", 10.96, 8.0, 2.0)
	_check_reward("Early short -> 10.24 speed, +2% signal, no orb",
		"short", "early", 10.24, 2.0, 0.0)
	_check_reward("Late short -> 10.24 speed, +2% signal, no orb",
		"short", "late", 10.24, 2.0, 0.0)
	_check_reward("Missed note -> no speed gain, no orb",
		"short", "miss", 10.0, 0.0, 0.0)
	_check_reward("Completed long -> 12.40 speed, +20% signal, +8% orb",
		"long", "complete", 12.4, 20.0, 8.0)
	_check_reward("Broken long -> 9.40 speed, -5% signal, -3% orb",
		"long", "early_release", 9.4, -5.0, -3.0)

	# --- Clamping ----------------------------------------------------------
	# Start just below the scene-configured max so the +8% perfect reward would
	# overshoot it regardless of whether max_speed is the script default or tuned.
	bike.set_speed(float(bike.max_speed) - 0.1)
	_speed_events.clear()
	_orb_events.clear()
	judge.note_resolved.emit(_make_note("short", 4.0), "perfect")
	_check("Perfect reward is clamped to max_speed",
		absf(float(bike.get_speed()) - float(bike.max_speed)) < 0.001,
		"speed=%.2f max=%.2f" % [float(bike.get_speed()), float(bike.max_speed)])

	# --- Long notes are paid on completion, not on hold start -------------
	bike.set_speed(10.0)
	_speed_events.clear()
	_orb_events.clear()
	var hold_note: Dictionary = _make_note("long", 6.0, 2.0)
	judge.note_hold_started.emit(hold_note)
	_check("Starting a long hold does not pay the completion reward",
		absf(float(bike.get_speed()) - 10.0) < 0.001
			and _speed_events.is_empty() and _orb_events.is_empty(),
		"speed=%.2f events=%d" % [float(bike.get_speed()), _speed_events.size()])
	judge.note_resolved.emit(hold_note, "complete")
	_check("Completing the held long note then pays +20%",
		absf(float(bike.get_speed()) - 12.4) < 0.001,
		"speed=%.2f" % float(bike.get_speed()))

	# --- Pedal input still works independently of rhythm rewards ----------
	bike.set_grade(0.0)
	bike.set_speed(1.0)
	pedal.held = true
	bike._update_speed(0.1)
	var accelerated := float(bike.get_speed())
	pedal.held = false
	bike._update_speed(0.1)
	var coasted := float(bike.get_speed())
	_check("Pedal acceleration still works independently of rhythm rewards",
		accelerated > 1.0 and coasted < accelerated,
		"accelerated=%.3f coasted=%.3f" % [accelerated, coasted])

	# --- Rhythm boosts linger (above_cruise_decay) ------------------------
	var coast_rate := (float(bike.cruise_speed) - float(bike.min_speed)) / maxf(float(bike.spin_down_time), 0.001)
	_check("Above-cruise decay is slower than the coast rate",
		float(bike.above_cruise_decay) < coast_rate,
		"above=%.2f coast=%.2f" % [float(bike.above_cruise_decay), coast_rate])
	bike.set_speed(13.0)
	pedal.held = true
	bike._update_speed(0.1)
	var expected_decay := 13.0 - float(bike.above_cruise_decay) * 0.1
	_check("Rhythm boost decays at above_cruise_decay",
		absf(float(bike.get_speed()) - expected_decay) < 0.001,
		"speed=%.3f expected=%.3f" % [float(bike.get_speed()), expected_decay])
	pedal.held = false

	# --- GDD balancing target: rhythm play beats mashing ------------------
	# A masher who simply holds the pedal settles at cruise_speed. Simulate a
	# player holding the pedal and hitting five perfect shorts one beat apart:
	# the +8% rewards must accumulate past the GDD's +15% target rather than
	# washing out between notes.
	bike.set_grade(0.0)
	bike.set_speed(float(bike.cruise_speed))
	pedal.held = true
	for i in range(5):
		judge.note_resolved.emit(_make_note("short", 4.0 + float(i) * 0.75), "perfect")
		for step in range(75):
			bike._update_speed(0.01)
	var rhythm_speed := float(bike.get_speed())
	var mashing_speed := float(bike.cruise_speed)
	var advantage := (rhythm_speed - mashing_speed) / mashing_speed * 100.0
	_check("Five perfect shorts exceed the GDD +15% mashing baseline",
		advantage >= 15.0,
		"rhythm=%.2f mash=%.2f advantage=%+.1f%%" % [rhythm_speed, mashing_speed, advantage])
	pedal.held = false

	print("=== Phase 5 Test Complete: %d passed, %d failed ===" % [_pass, _fail])
	get_tree().quit(0 if _fail == 0 else 1)

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _check(label: String, ok: bool, extra: String = "") -> void:
	if ok:
		_pass += 1
		print("PASS: %s%s" % [label, (" (" + extra + ")") if extra != "" else ""])
	else:
		_fail += 1
		print("FAIL: %s%s" % [label, (" (" + extra + ")") if extra != "" else ""])

func _table_matches(table: Dictionary, key: String, speed_pct: float, orb_pct: float) -> bool:
	if not table.has(key):
		return false
	var entry: Dictionary = table[key]
	return absf(float(entry.get("speed_pct", 999.0)) - speed_pct) < 0.001 \
		and absf(float(entry.get("orb_pct", 999.0)) - orb_pct) < 0.001

func _check_reward(label: String, note_type: String, result: String,
		expected_speed: float, expected_speed_pct: float, expected_orb_pct: float) -> void:
	bike.set_speed(10.0)
	_speed_events.clear()
	_orb_events.clear()
	judge.note_resolved.emit(_make_note(note_type, 4.0, 2.0 if note_type == "long" else 0.0), result)

	var actual_speed := float(bike.get_speed())
	var speed_ok := absf(actual_speed - expected_speed) < 0.001
	var speed_signal_ok := _speed_events.size() == 1 \
		and absf(float(_speed_events[0].get("percent", 999.0)) - expected_speed_pct) < 0.001
	var orb_signal_ok := _orb_events.size() == 1 \
		and absf(float(_orb_events[0].get("percent", 999.0)) - expected_orb_pct) < 0.001
	var last: Dictionary = rewards.get_last_reward()
	var last_ok := String(last.get("result", "")) == result \
		and absf(float(last.get("speed_pct", 999.0)) - expected_speed_pct) < 0.001 \
		and absf(float(last.get("orb_pct", 999.0)) - expected_orb_pct) < 0.001 \
		and absf(float(last.get("reference_speed", 0.0)) - float(bike.cruise_speed)) < 0.001

	var actual_speed_signal := float(_speed_events[0].get("percent", 999.0)) if _speed_events.size() == 1 else 999.0
	var actual_orb_signal := float(_orb_events[0].get("percent", 999.0)) if _orb_events.size() == 1 else 999.0
	_check(label, speed_ok and speed_signal_ok and orb_signal_ok and last_ok,
		"speed=%.2f (want %.2f) speed_sig=%.1f orb_sig=%.1f" % [
			actual_speed, expected_speed, actual_speed_signal, actual_orb_signal])

func _make_note(note_type: String, target_beat: float, duration_beats: float = 0.0) -> Dictionary:
	_synthetic_id += 1
	return {
		"id": 990000 + _synthetic_id,
		"pattern_index": 0,
		"type": note_type,
		"target_beat": target_beat,
		"duration_beats": duration_beats,
		"spawn_beat": target_beat - 2.0,
		"approach_beats": 2.667,
		"state": "resolved",
	}

func _on_speed_reward(percent: float, result: String, note_type: String) -> void:
	_speed_events.append({"percent": percent, "result": result, "note_type": note_type})

func _on_orb_reward(percent: float, result: String, note_type: String) -> void:
	_orb_events.append({"percent": percent, "result": result, "note_type": note_type})

func _is_connected(source, target) -> bool:
	for c in source.note_resolved.get_connections():
		var callable: Callable = c["callable"]
		if callable.get_object() == target:
			return true
	return false
