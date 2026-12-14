extends Node

# ---------------------------------------------------------------------------
# Signal Rider — Phase 6 test (Signal Orb)
# ---------------------------------------------------------------------------
# Deterministic headless checks for drain, speed sustain, crashes/grace,
# refills, rhythm rewards, state thresholds and the run-end orb shatter.
# ---------------------------------------------------------------------------

var _pass: int = 0
var _fail: int = 0

func _game_over_overlay_visible(hud: Node) -> bool:
	if hud == null:
		return false
	for child in hud.get_children():
		if child is Control and child.visible and String(child.name).begins_with("GameOver"):
			return true
	return false

func _check(label: String, ok: bool, extra: String = "") -> void:
	if ok:
		_pass += 1
		print("PASS: %s%s" % [label, (" (" + extra + ")") if extra != "" else ""])
	else:
		_fail += 1
		print("FAIL: %s%s" % [label, (" (" + extra + ")") if extra != "" else ""])

func _ready() -> void:
	print("=== Phase 6 Signal Orb Test ===")
	await get_tree().process_frame
	await get_tree().process_frame

	var main = get_tree().current_scene
	var bike = get_tree().get_first_node_in_group("bike")
	var signal_system = main.get_node_or_null("SignalSystem")
	var orb = main.get_node_or_null("SignalOrbView")
	var manager = main.get_node_or_null("GameManager")
	var hud = main.get_node_or_null("HUD")
	var rewards = main.get_node_or_null("RhythmRewards")
	var judge = main.get_node_or_null("RhythmJudge")
	var pickups = main.get_node_or_null("Pickups")

	if bike == null or signal_system == null or orb == null or manager == null \
			or hud == null or rewards == null or judge == null or pickups == null:
		_check("Bike, SignalSystem, SignalOrbView, GameManager, HUD, rewards, judge and Pickups exist", false)
		print("=== Phase 6 Signal Orb Test Complete: %d passed, %d failed ===" % [_pass, _fail])
		get_tree().quit(1)
		return

	# Keep the test deterministic: the test drives the real SignalSystem with
	# explicit deltas instead of relying on frame timing.
	bike.set_physics_process(false)
	bike.set_process(false)
	signal_system.set_process(false)
	orb.set_process(false)

	signal_system.reset_signal(100.0)
	_check("Signal Orb starts at full health and is alive", signal_system.is_alive() and is_equal_approx(signal_system.get_signal(), 100.0))
	_check("Starting state is Healthy", signal_system.get_state() == "healthy")
	_check("Game-over overlay is hidden during play", not _game_over_overlay_visible(hud))
	_check("Signal fragments are placed on the course", pickups.get_child_count() >= 3,
		"count=%d" % pickups.get_child_count())
	_check("Orb floats behind and beside the rider",
		orb.global_position.z > float(bike.global_position.z) + 1.0
			and absf(orb.global_position.x) > 0.2,
		"orb=%s bike=%s" % [str(orb.global_position), str(bike.global_position)])

	# --- Drain scales with speed ------------------------------------------
	signal_system.reset_signal(100.0)
	bike.set_speed(float(bike.cruise_speed))
	var cruise_drain: float = signal_system.get_drain_per_second()
	signal_system._process(10.0)
	var after_cruise: float = signal_system.get_signal()

	signal_system.reset_signal(100.0)
	bike.set_speed(float(bike.max_speed))
	var fast_drain: float = signal_system.get_drain_per_second()
	signal_system._process(10.0)
	var after_fast: float = signal_system.get_signal()

	signal_system.reset_signal(100.0)
	bike.set_speed(float(bike.min_speed))
	var slow_drain: float = signal_system.get_drain_per_second()
	signal_system._process(10.0)
	var after_slow: float = signal_system.get_signal()

	signal_system.reset_signal(100.0)
	bike.speed = 0.0
	var stopped_drain: float = signal_system.get_drain_per_second()
	signal_system._process(10.0)
	var after_stopped: float = signal_system.get_signal()

	_check("Fast movement drains slower than cruise", fast_drain < cruise_drain,
		"fast=%.3f cruise=%.3f" % [fast_drain, cruise_drain])
	_check("Slow movement drains faster than cruise", slow_drain > cruise_drain,
		"slow=%.3f cruise=%.3f" % [slow_drain, cruise_drain])
	_check("Stopping drains fastest", stopped_drain > slow_drain,
		"stopped=%.3f slow=%.3f" % [stopped_drain, slow_drain])
	_check("Ten seconds of cruise drain matches the tuning",
		is_equal_approx(after_cruise, 85.0),
		"after=%.2f" % after_cruise)
	_check("Ten seconds of fast drain matches the tuning",
		is_equal_approx(after_fast, 90.625),
		"after=%.2f" % after_fast)
	_check("Ten seconds of slow drain matches the tuning",
		is_equal_approx(after_slow, 62.5),
		"after=%.2f" % after_slow)
	_check("Ten seconds of stopped drain matches the tuning",
		is_equal_approx(after_stopped, 25.0),
		"after=%.2f" % after_stopped)

	# --- Crash damage, stun and grace -------------------------------------
	bike.set_speed(float(bike.cruise_speed))
	signal_system.reset_signal(100.0)
	signal_system.apply_crash()
	_check("Crash removes 25% signal", is_equal_approx(signal_system.get_signal(), 75.0),
		"signal=%.2f" % signal_system.get_signal())
	_check("Crash starts 1.5 s grace", is_equal_approx(signal_system.get_grace_remaining(), 1.5),
		"grace=%.2f" % signal_system.get_grace_remaining())
	_check("Crash stuns the rider for 0.5 s", bike.is_stunned())

	signal_system._process(1.0)
	_check("Grace blocks drain for its duration", is_equal_approx(signal_system.get_signal(), 75.0),
		"signal=%.2f grace=%.2f" % [signal_system.get_signal(), signal_system.get_grace_remaining()])
	signal_system._process(0.6)
	_check("Grace is fully consumed after 1.5 s", is_zero_approx(signal_system.get_grace_remaining()),
		"grace=%.2f" % signal_system.get_grace_remaining())
	signal_system._process(1.0)
	_check("Drain resumes immediately after grace", signal_system.get_signal() < 75.0,
		"signal=%.2f" % signal_system.get_signal())

	# The stun countdown is advanced by the bike's physics tick; the test bike
	# is otherwise stopped, so this does not move it across the track.
	bike._physics_process(0.6)
	_check("Stun expires after its duration", not bike.is_stunned())

	# --- Refills -----------------------------------------------------------
	signal_system.reset_signal(50.0)
	signal_system.register_near_miss()
	_check("Near miss refills +15%", is_equal_approx(signal_system.get_signal(), 65.0),
		"signal=%.2f" % signal_system.get_signal())
	signal_system.collect_fragment()
	_check("Pickup refills +10%", is_equal_approx(signal_system.get_signal(), 75.0),
		"signal=%.2f" % signal_system.get_signal())
	signal_system.reset_signal(95.0)
	signal_system.register_near_miss()
	_check("Refills clamp at maximum", is_equal_approx(signal_system.get_signal(), 100.0),
		"signal=%.2f" % signal_system.get_signal())

	var first_pickup = pickups.get_child(0)
	signal_system.reset_signal(50.0)
	first_pickup._on_body_entered(bike)
	_check("Signal fragment pickup refills +10% and consumes itself",
		is_equal_approx(signal_system.get_signal(), 60.0) and first_pickup.is_queued_for_deletion(),
		"signal=%.2f queued=%s" % [signal_system.get_signal(), str(first_pickup.is_queued_for_deletion())])

	# --- Rhythm rewards ----------------------------------------------------
	signal_system.reset_signal(50.0)
	rewards.orb_reward_requested.emit(8.0, "complete", "long")
	_check("Completed long-note reward reaches the orb", is_equal_approx(signal_system.get_signal(), 58.0),
		"signal=%.2f" % signal_system.get_signal())
	rewards.orb_reward_requested.emit(-3.0, "early_release", "long")
	_check("Broken long-note penalty reaches the orb", is_equal_approx(signal_system.get_signal(), 55.0),
		"signal=%.2f" % signal_system.get_signal())
	rewards.orb_reward_requested.emit(2.0, "perfect", "short")
	_check("Perfect short-note reward reaches the orb", is_equal_approx(signal_system.get_signal(), 57.0),
		"signal=%.2f" % signal_system.get_signal())

	# --- Existing obstacle crash wiring ----------------------------------
	var wall = main.get_node_or_null("Obstacles/CSGBox3D")
	if wall != null:
		bike.set_physics_process(false)
		bike.set_lane_origin_x(0.0, true)
		bike.set_lane(0, true)
		bike.global_position = Vector3(bike.get_lane_center_x(0), 0.52, float(wall.global_position.z) + 1.7)
		bike.rotation = Vector3.ZERO
		bike.velocity = Vector3.ZERO
		bike.set_speed(float(bike.cruise_speed))
		bike.set_grade(0.0)
		signal_system.reset_signal(100.0)
		for _i in range(30):
			bike._physics_process(1.0 / 60.0)
		_check("Existing obstacle collision sends crash damage to the orb",
			is_equal_approx(signal_system.get_signal(), signal_system.crash_damage * 3.0),
			"signal=%.2f" % signal_system.get_signal())
		bike.set_lane(1, true)
		bike.global_position = Vector3(0.0, 0.52, 0.0)
		bike.rotation = Vector3.ZERO
		bike.velocity = Vector3.ZERO
		bike.set_speed(float(bike.cruise_speed))
		signal_system.reset_signal(100.0)
	else:
		_check("Existing obstacle collision sends crash damage to the orb", false, "missing first obstacle")

	# --- Misses and spam through the real rhythm bridge -------------------
	signal_system.reset_signal(50.0)
	judge.note_resolved.emit({"type": "short", "target_beat": 4.0}, "miss")
	_check("A missed note drains the orb", is_equal_approx(signal_system.get_signal(), 45.0),
		"signal=%.2f" % signal_system.get_signal())
	signal_system.reset_signal(50.0)
	judge.tap_ignored.emit(2.0)
	_check("An unmatched spam press drains the orb", is_equal_approx(signal_system.get_signal(), 48.0),
		"signal=%.2f" % signal_system.get_signal())

	# --- State thresholds and orb visuals ---------------------------------
	var states := [
		[100.0, "healthy"],
		[70.0, "healthy"],
		[69.9, "stable"],
		[40.0, "stable"],
		[39.9, "low"],
		[10.1, "low"],
		[10.0, "critical"],
		[0.1, "critical"],
	]
	var all_states_ok := true
	for pair in states:
		signal_system.reset_signal(float(pair[0]))
		if signal_system.get_state() != String(pair[1]):
			all_states_ok = false
			print("  state mismatch at %.1f: got=%s expected=%s" % [float(pair[0]), signal_system.get_state(), pair[1]])
	_check("State thresholds match the orb states", all_states_ok)

	signal_system.reset_signal(100.0)
	orb._apply_visuals(100.0, "healthy", 0.0)
	var healthy_color: Color = orb.get_visual_state_color()
	var healthy_trail: int = orb.get_trail_count()
	signal_system.reset_signal(9.0)
	orb._apply_visuals(9.0, "critical", 0.0)
	var critical_color: Color = orb.get_visual_state_color()
	var critical_trail: int = orb.get_trail_count()

	_check("Healthy orb is white-gold with a long trail",
		healthy_color.r > 0.9 and healthy_color.g > 0.7 and healthy_trail == 4,
		"color=%s trail=%d" % [str(healthy_color), healthy_trail])
	_check("Critical orb is red with a short trail",
		critical_color.r > 0.9 and critical_color.g < 0.2 and critical_trail == 1,
		"color=%s trail=%d" % [str(critical_color), critical_trail])

	# --- Death / shatter / run end ----------------------------------------
	var death_count := [0]
	signal_system.died.connect(func() -> void: death_count[0] += 1)
	signal_system.reset_signal(5.0)
	signal_system.add_signal(-10.0, "test")
	_check("Signal at zero ends the run", not signal_system.is_alive() and signal_system.get_state() == "dead")
	_check("Death is emitted once", death_count[0] == 1, "count=%d" % death_count[0])
	await get_tree().process_frame
	_check("Run-end overlay becomes visible", _game_over_overlay_visible(hud))
	_check("GameManager records game over", manager.is_game_over())
	_check("Orb shatters into fragments", orb.get_fragment_count() >= 8,
		"fragments=%d" % orb.get_fragment_count())
	_check("Orb visual is hidden after shattering",
		not orb.get_node("Visual/Orb").visible,
		"visible=%s" % str(orb.get_node("Visual/Orb").visible))

	print("=== Phase 6 Signal Orb Test Complete: %d passed, %d failed ===" % [_pass, _fail])
	get_tree().quit(0 if _fail == 0 else 1)
