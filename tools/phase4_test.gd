extends Node

# ---------------------------------------------------------------------------
# Signal Rider — Phase 4 Functional Test
# ---------------------------------------------------------------------------
# Verifies the Beat Circle note system end-to-end at 80 BPM using explicit beat
# positions (so results do not depend on wall-clock or audio timing):
#   chart types, spawning, configurable hit/miss windows and capture/miss
#   radii, early/late/perfect/miss, long holds (complete / early release /
#   miss), double notes, rests, visual geometry, and perfect-hit feedback.
# ---------------------------------------------------------------------------

var _resolved: Array = []

func _ready() -> void:
	print("=== Phase 4 Functional Test ===")
	await get_tree().process_frame

	var main = get_tree().current_scene
	var conductor = main.get_node_or_null("MusicConductor")
	var judge = main.get_node_or_null("RhythmJudge")
	var circle = main.get_node_or_null("HUD/BottomCenter/BeatCircle")

	if conductor == null or judge == null or circle == null:
		print("FAIL: missing node (conductor=%s judge=%s circle=%s)" % [
			str(conductor != null), str(judge != null), str(circle != null)])
		get_tree().quit()
		return

	# Deterministic: drive the system with explicit beats.
	judge.set_process(false)
	circle.set_process(false)
	judge.debug_print = false
	judge.note_resolved.connect(_on_resolved)
	# Shipped playtest tuning: 150 ms outer, 80 ms perfect, 150 ms long grace.
	# Enforce it so a live-editor Inspector override cannot change the assertions.
	conductor.set_input_buffer_ms(150.0)
	judge.perfect_window_ms = 80.0
	judge.miss_grace_ms = 140.0
	judge.long_release_tolerance_ms = 150.0
	circle.layout_size_override = Vector2(960.0, 540.0)

	_check("MusicConductor present", conductor != null)
	_check("RhythmJudge present and in group", judge.is_in_group("rhythm_judge"))
	_check("BeatCircle present and in group", circle.is_in_group("beat_circle"))

	# --- Chart -------------------------------------------------------------
	var entries: Array = judge.get_chart_entries()
	var types: Dictionary = {}
	for e in entries:
		types[String(e.get("type", ""))] = true
	_check("Chart defines short notes", types.has("short"))
	_check("Chart defines long notes", types.has("long"))
	_check("Chart defines double notes", types.has("double"))
	_check("Chart defines rests", types.has("rest"))
	_check("Chart pattern is 16 beats", absf(judge.get_pattern_beats() - 16.0) < 0.001,
		"pattern=%.1f" % judge.get_pattern_beats())

	# --- Layout ------------------------------------------------------------
	var screen := Vector2(960.0, 540.0)
	var target: Vector2 = circle.get_target_center()
	var target_radius: float = circle.get_target_radius()
	_check("Target circle sits near screen centre, not at the bottom",
		absf(target.x - screen.x * 0.5) < 2.0
			and target.y > screen.y * 0.45 and target.y < screen.y * 0.7,
		"target=(%.1f, %.1f) screen=(%.1f, %.1f)" % [target.x, target.y, screen.x, screen.y])
	_check("Target circle stays small",
		target_radius >= 16.0 and target_radius <= 24.0,
		"radius=%.1fpx" % target_radius)

	var hit_radius: float = circle.get_hit_radius()
	var miss_radius: float = circle.get_miss_radius()
	_check("Capture ring is wider than the target ring",
		hit_radius > target_radius + 4.0,
		"target=%.1fpx hit=%.1fpx" % [target_radius, hit_radius])
	_check("Miss radius sits beyond the capture ring",
		miss_radius > hit_radius + 4.0,
		"hit=%.1fpx miss=%.1fpx" % [hit_radius, miss_radius])

	_check("Timing window is the conductor's 150ms",
		absf(float(conductor.input_buffer_ms) - 150.0) < 0.01,
		"window=%.0fms" % conductor.input_buffer_ms)
	conductor.set_input_buffer_ms(200.0)
	var wide_hit_radius: float = circle.get_hit_radius()
	conductor.set_input_buffer_ms(150.0)
	var restored_hit_radius: float = circle.get_hit_radius()
	_check("Capture ring follows the configurable input window",
		wide_hit_radius > restored_hit_radius + 5.0
			and absf(restored_hit_radius - hit_radius) < 0.5,
		"wide=%.1fpx normal=%.1fpx" % [wide_hit_radius, restored_hit_radius])
	_check("Perfect window is 80ms",
		absf(float(judge.perfect_window_ms) - 80.0) < 0.01,
		"perfect=%.0fms" % judge.perfect_window_ms)
	_check("Long release tolerance is 150ms",
		absf(float(judge.long_release_tolerance_ms) - 150.0) < 0.01,
		"grace=%.0fms" % judge.long_release_tolerance_ms)

	# --- Short note spawn --------------------------------------------------
	_reset(judge)
	judge.schedule_at(1.5)
	var active: Array = judge.get_active_notes()
	_check("Short note spawns inside the 2s approach window",
		active.size() == 1 and String(active[0].get("type", "")) == "short",
		"active=%d" % active.size())
	_check("Short note targets beat 4", active.size() == 1 and absf(float(active[0].get("target_beat", 0.0)) - 4.0) < 0.001)

	# --- Perfect / early / late -------------------------------------------
	var r: Dictionary = judge.judge_press_at(4.0)
	_check("On-beat press is PERFECT", bool(r.get("matched", false)) and String(r.get("judgement", "")) == "perfect",
		"offset=%+.1fms" % float(r.get("offset_ms", 0.0)))
	_check("Short note is removed after a hit", judge.get_active_notes().is_empty())
	_check("Perfect hit spawns expanding ripples from the target",
		circle.get_ripple_count() > 0, "ripples=%d" % circle.get_ripple_count())

	_reset(judge)
	judge.schedule_at(1.5)
	var late_note = _find_active(judge, 4.0)
	var late_pos := Vector2.ZERO
	if late_note != null:
		late_pos = circle.get_note_position(late_note, 4.15)
	_check("A press just outside the target ring is still inside the capture ring",
		late_note != null and late_pos.distance_to(target) > target_radius
			and late_pos.distance_to(target) <= hit_radius,
		"distance=%.1fpx target=%.1fpx hit=%.1fpx" % [
			late_pos.distance_to(target), target_radius, hit_radius])
	r = judge.judge_press_at(4.15)
	_check("112ms late press is LATE", bool(r.get("matched", false)) and String(r.get("judgement", "")) == "late",
		"offset=%+.1fms" % float(r.get("offset_ms", 0.0)))
	_check("Late hit does not spawn perfect ripples", circle.get_ripple_count() == 0,
		"ripples=%d" % circle.get_ripple_count())

	_reset(judge)
	judge.schedule_at(1.5)
	r = judge.judge_press_at(3.88)
	_check("90ms early press is EARLY", bool(r.get("matched", false)) and String(r.get("judgement", "")) == "early",
		"offset=%+.1fms" % float(r.get("offset_ms", 0.0)))

	_reset(judge)
	judge.schedule_at(1.5)
	r = judge.judge_press_at(4.04)
	_check("30ms press is still PERFECT", bool(r.get("matched", false)) and String(r.get("judgement", "")) == "perfect")

	_reset(judge)
	judge.schedule_at(1.5)
	r = judge.judge_press_at(4.24)
	_check("180ms press is outside the +/-150ms window", not bool(r.get("matched", false)))

	# --- Miss --------------------------------------------------------------
	_reset(judge)
	judge.schedule_at(1.5)
	judge.schedule_at(4.25)
	_check("A note is not missed while it is still inside the miss radius",
		_last_result(4.0) == "", "result=%s" % _last_result(4.0))
	var miss_note = _find_active(judge, 4.0)
	var miss_pos := Vector2.ZERO
	if miss_note != null:
		miss_pos = circle.get_note_position(miss_note, 4.25)
	_check("Pending note travels past the capture ring before miss",
		miss_note != null and miss_pos.distance_to(target) > hit_radius,
		"distance=%.1fpx hit=%.1fpx" % [miss_pos.distance_to(target), hit_radius])
	judge.schedule_at(4.4)
	_check("Unpressed short note is MISSED after leaving the miss radius",
		_last_result(4.0) == "miss", "result=%s" % _last_result(4.0))

	# --- Long note ---------------------------------------------------------
	_reset(judge)
	judge.schedule_at(3.5)
	var long_note = _find_active(judge, 6.0)
	_check("Long note spawns with a 2-beat tail",
		long_note != null and String(long_note.get("type", "")) == "long"
			and absf(float(long_note.get("duration_beats", 0.0)) - 2.0) < 0.001)
	r = judge.judge_press_at(6.0)
	_check("Press on a long note starts the HOLD",
		bool(r.get("matched", false)) and bool(r.get("holding", false)))
	judge.judge_release_at(7.84)
	_check("Release 120ms before the tail end COMPLETES the long note", _last_result(6.0) == "complete",
		"result=%s" % _last_result(6.0))

	_reset(judge)
	judge.schedule_at(3.5)
	judge.judge_press_at(6.0)
	judge.judge_release_at(7.0)
	_check("Early release BREAKS the long note", _last_result(6.0) == "early_release",
		"result=%s" % _last_result(6.0))

	_reset(judge)
	judge.schedule_at(3.5)
	judge.judge_press_at(6.0)
	judge.schedule_at(8.0)
	_check("Holding through the tail COMPLETES the long note", _last_result(6.0) == "complete",
		"result=%s" % _last_result(6.0))

	_reset(judge)
	judge.schedule_at(3.5)
	judge.schedule_at(6.4)
	_check("Unpressed long note is MISSED", _last_result(6.0) == "miss",
		"result=%s" % _last_result(6.0))

	# --- Double note -------------------------------------------------------
	_reset(judge)
	judge.schedule_at(8.0)
	judge.judge_press_at(9.0)  # clear the single note at beat 9
	var d1 = _find_active(judge, 10.0)
	var d2 = _find_active(judge, 10.5)
	_check("Double note spawns two dots", d1 != null and d2 != null)
	var r1: Dictionary = judge.judge_press_at(10.0)
	var r2: Dictionary = judge.judge_press_at(10.5)
	_check("Double note requires two taps",
		bool(r1.get("matched", false)) and bool(r2.get("matched", false))
			and judge.get_active_notes().is_empty())

	# --- Rest --------------------------------------------------------------
	_reset(judge)
	judge.schedule_at(0.5)
	_check("Lead-in rest spawns no dots", judge.get_active_notes().is_empty())
	r = judge.judge_press_at(1.0)
	_check("Tap during a rest is ignored", not bool(r.get("matched", false)))

	# --- Visual geometry ---------------------------------------------------
	_reset(judge)
	judge.schedule_at(1.5)
	var note: Dictionary = judge.get_active_notes()[0]
	var edge_pos: Vector2 = circle.get_note_position(note, float(note.get("spawn_beat", 0.0)))
	var target_pos: Vector2 = circle.get_note_position(note, float(note.get("target_beat", 0.0)))
	_check("Dot travels from the edge to the target",
		edge_pos.distance_to(target_pos) > 100.0 and target_pos.distance_to(target) < 1.0,
		"travel=%.1fpx" % edge_pos.distance_to(target_pos))

	_reset(judge)
	judge.schedule_at(3.5)
	var ln = _find_active(judge, 6.0)
	var tail_start: Vector2 = circle.get_tail_position(ln, 6.0)
	var tail_end: Vector2 = circle.get_tail_position(ln, 8.0)
	_check("Long tail passes through the target",
		tail_start.distance_to(target) > 20.0 and tail_end.distance_to(target) < 1.0,
		"tail_start=%.1fpx tail_end=%.1fpx" % [tail_start.distance_to(target), tail_end.distance_to(target)])

	# --- Horizontal left/right lanes (user-requested layout) ---------------
	_reset(judge)
	judge.schedule_at(2.5)
	var left_note = _find_active(judge, 4.0)
	var right_note = _find_active(judge, 5.0)
	if left_note != null and right_note != null:
		var left_edge: Vector2 = circle.get_note_position(left_note, float(left_note.get("spawn_beat", 0.0)))
		var right_edge: Vector2 = circle.get_note_position(right_note, float(right_note.get("spawn_beat", 0.0)))
		_check("Notes run horizontally at the target's level",
			absf(left_edge.y - target.y) < 0.5 and absf(right_edge.y - target.y) < 0.5,
			"left_y=%.1f right_y=%.1f target_y=%.1f" % [left_edge.y, right_edge.y, target.y])
		_check("Notes alternate from the left and right sides",
			left_edge.x < target.x and right_edge.x > target.x,
			"left_x=%.1f right_x=%.1f target_x=%.1f" % [left_edge.x, right_edge.x, target.x])
	else:
		_check("Notes alternate from the left and right sides", false)

	print("=== Phase 4 Test Complete ===")
	get_tree().quit()

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _check(label: String, ok: bool, extra: String = "") -> void:
	print("%s: %s%s" % ["PASS" if ok else "FAIL", label,
		(" (" + extra + ")") if extra != "" else ""])

func _on_resolved(note: Dictionary, result: String) -> void:
	_resolved.append({"beat": float(note.get("target_beat", 0.0)), "result": result})

func _reset(judge) -> void:
	_resolved.clear()
	judge.reset_notes()

func _find_active(judge, beat: float) -> Variant:
	for note in judge.get_active_notes():
		if absf(float(note.get("target_beat", 0.0)) - beat) < 0.001:
			return note
	return null

func _last_result(beat: float) -> String:
	var result := ""
	for e in _resolved:
		if absf(float(e["beat"]) - beat) < 0.001:
			result = String(e["result"])
	return result
