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
#   - a miss costs orb signal; a broken long note penalises speed
#   - starting a long hold does not pay the completion reward twice
#   - a pedal press is one discrete stroke; holding it does not add power
#   - repeated perfect strokes build more speed than repeated early strokes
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
	_check("Bike exposes the discrete stroke impulse hook", bike.has_method("apply_speed_impulse"))
	_check("Bike has a positive base stroke impulse", float(bike.stroke_impulse) > 0.0,
		"impulse=%.2f" % float(bike.stroke_impulse))

	# --- Reward table ------------------------------------------------------
	var table: Dictionary = rewards.get_reward_table()
	_check("Reward table defines all six judgement results",
		table.size() == 6 and table.has("perfect") and table.has("early")
			and table.has("late") and table.has("miss")
			and table.has("complete") and table.has("early_release"),
		"keys=%d" % table.size())
	_check("Perfect short note: +8% speed, +2% orb", _table_matches(table, "perfect", 8.0, 2.0))
	_check("Early short note: +2% speed, -3% orb", _table_matches(table, "early", 2.0, -3.0))
	_check("Late short note: +2% speed, -3% orb", _table_matches(table, "late", 2.0, -3.0))
	_check("Missed note: 0% speed, -5% orb", _table_matches(table, "miss", 0.0, -5.0))
	_check("Completed long note: +20% speed, +8% orb", _table_matches(table, "complete", 20.0, 8.0))
	_check("Broken long note: -5% speed, -3% orb", _table_matches(table, "early_release", -5.0, -3.0))

	# --- Reward applications (base speed 10.0, scene cruise) --------------
	_check_reward("Perfect short -> +8% of cruise, +8% signal, +2% orb",
		"short", "perfect", 8.0, 2.0)
	_check_reward("Early short -> +2% of cruise, +2% signal, -3% orb",
		"short", "early", 2.0, -3.0)
	_check_reward("Late short -> +2% of cruise, +2% signal, -3% orb",
		"short", "late", 2.0, -3.0)
	_check_reward("Missed note -> no speed gain, -5% orb",
		"short", "miss", 0.0, -5.0)
	_check_reward("Completed long -> +20% of cruise, +8% orb",
		"long", "complete", 20.0, 8.0)
	_check_reward("Broken long -> -5% of cruise, -3% orb",
		"long", "early_release", -5.0, -3.0)

	# --- Unmatched press / spam ------------------------------------------
	bike.set_speed(10.0)
	_speed_events.clear()
	_orb_events.clear()
	var speed_before_spam := float(bike.get_speed())
	judge.tap_ignored.emit(2.0)
	var spam_last: Dictionary = rewards.get_last_reward()
	var spam_pct := float(rewards.tap_spam_orb_pct)
	var spam_ok := _speed_events.is_empty() \
		and _orb_events.size() == 1 \
		and absf(float(_orb_events[0].get("percent", 999.0)) - spam_pct) < 0.001 \
		and String(_orb_events[0].get("result", "")) == "spam" \
		and String(spam_last.get("result", "")) == "spam" \
		and absf(float(spam_last.get("orb_pct", 999.0)) - spam_pct) < 0.001 \
		and absf(float(spam_last.get("speed_after", 0.0)) - speed_before_spam) < 0.001
	_check("Unmatched/spam press costs -2% orb without a speed reward", spam_ok,
		"orb_sig=%.1f speed_events=%d" % [spam_pct, _speed_events.size()])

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
	var expected_complete := 10.0 + float(bike.cruise_speed) * 0.20
	_check("Completing the held long note then pays +20%",
		absf(float(bike.get_speed()) - expected_complete) < 0.001,
		"speed=%.2f want %.2f" % [float(bike.get_speed()), expected_complete])

	# --- Pedal stroke still works independently of rhythm rewards ----------
	bike.set_grade(0.0)
	bike.set_speed(10.0)
	var before_stroke := float(bike.get_speed())
	bike._on_pedal_pressed()
	var accelerated := float(bike.get_speed())
	pedal.held = true
	bike._update_speed(0.1)
	var coasted := float(bike.get_speed())
	pedal.held = false
	_check("Pedal stroke adds one impulse; holding it then coasts",
		absf((accelerated - before_stroke) - float(bike.stroke_impulse)) < 0.001
			and coasted < accelerated,
		"before=%.2f accelerated=%.2f coasted=%.3f impulse=%.2f" % [
			before_stroke, accelerated, coasted, float(bike.stroke_impulse)])

	# --- Rhythm accuracy makes the stroke stronger ------------------------
	# Same number of presses and the same base stroke each time. The perfect
	# series should end clearly faster than the early series.
	bike.set_grade(0.0)
	var perfect_speed := _stroke_series("perfect", 5)
	var early_speed := _stroke_series("early", 5)
	_check("Five perfect strokes build more speed than five early strokes",
		perfect_speed > early_speed + 3.0,
		"perfect=%.2f early=%.2f" % [perfect_speed, early_speed])
	_check("Repeated strokes build momentum above the starting speed",
		perfect_speed > 10.0 and early_speed > 10.0,
		"perfect=%.2f early=%.2f" % [perfect_speed, early_speed])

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

func _stroke_series(result: String, count: int) -> float:
	bike.set_speed(10.0)
	for i in range(count):
		bike._on_pedal_pressed()
		judge.note_resolved.emit(_make_note("short", 4.0 + float(i) * 0.75), result)
		for _step in range(45):
			bike._update_speed(1.0 / 60.0)
	return float(bike.get_speed())

func _table_matches(table: Dictionary, key: String, speed_pct: float, orb_pct: float) -> bool:
	if not table.has(key):
		return false
	var entry: Dictionary = table[key]
	return absf(float(entry.get("speed_pct", 999.0)) - speed_pct) < 0.001 \
		and absf(float(entry.get("orb_pct", 999.0)) - orb_pct) < 0.001

func _check_reward(label: String, note_type: String, result: String,
		expected_speed_pct: float, expected_orb_pct: float) -> void:
	var base_speed := 10.0
	var expected_speed := base_speed + float(bike.cruise_speed) * expected_speed_pct / 100.0
	bike.set_speed(base_speed)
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
