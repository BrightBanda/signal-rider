extends Node

# ---------------------------------------------------------------------------
# Signal Rider — Phase 7 Near-Miss Test
# ---------------------------------------------------------------------------
# Verifies the lane-change near-miss rule:
#   - arming only when a hazard in the old lane is close
#   - target lane must be clear
#   - a completed dodge refills +15% orb and emits once
#   - a crash cancels the candidate
# ---------------------------------------------------------------------------

var _pass: int = 0
var _fail: int = 0
var _near_count: int = 0

func _check(label: String, ok: bool, extra: String = "") -> void:
	if ok:
		_pass += 1
		print("PASS: %s%s" % [label, (" (" + extra + ")") if extra != "" else ""])
	else:
		_fail += 1
		print("FAIL: %s%s" % [label, (" (" + extra + ")") if extra != "" else ""])

func _ready() -> void:
	print("=== Phase 7 Near-Miss Test ===")
	await get_tree().process_frame
	await get_tree().process_frame

	var main = get_tree().current_scene
	var bike = get_tree().get_first_node_in_group("bike")
	var signal_system = get_tree().get_first_node_in_group("signal_system")
	var obstacles = main.get_node_or_null("Obstacles")
	var wall = obstacles.get_node_or_null("CSGBox3D") if obstacles != null else null
	var near = bike.get_node_or_null("NearMissSystem") if bike != null else null

	if bike == null or signal_system == null or obstacles == null \
			or wall == null or near == null:
		_check("Bike, SignalSystem, obstacles and NearMissSystem exist", false)
		print("=== Phase 7 Near-Miss Test Complete: %d passed, %d failed ===" % [_pass, _fail])
		get_tree().quit(1)
		return

	_check("NearMissSystem is attached to the bike", true)

	# Deterministic movement and no orb drain between checks.
	bike.set_physics_process(false)
	bike.set_process(false)
	near.set_physics_process(false)
	signal_system.set_drain_enabled(false)
	bike.set_lane_origin_x(0.0, true)
	bike.set_lane(0, true)
	bike.set_speed(float(bike.cruise_speed))

	near.near_miss.connect(func(_obstacle): _near_count += 1)

	# --- Just-in-time dodge from the hazard lane --------------------------
	var wall_z := float(wall.global_position.z)
	bike.global_position = Vector3(bike.get_lane_center_x(0), 0.52, wall_z + 3.0)
	signal_system.reset_signal(50.0)
	var started: bool = bike.request_lane_shift(1)
	var armed: bool = near.has_candidate()
	bike._update_lane_motion(0.2)
	near._physics_process(0.016)
	_check("A lane change just before a hazard arms a near miss",
		started and armed, "gap=3.0 candidate=%s" % str(armed))
	_check("The completed dodge refills the orb by +15%",
		is_equal_approx(signal_system.get_signal(), 65.0),
		"signal=%.2f" % signal_system.get_signal())
	_check("The near miss emits exactly once", _near_count == 1,
		"count=%d" % _near_count)

	# --- A chained double-tap still counts as one dodge -------------------
	bike.set_lane(0, true)
	bike.global_position = Vector3(bike.get_lane_center_x(0), 0.52, wall_z + 3.0)
	signal_system.reset_signal(50.0)
	bike.request_lane_shift(1)
	var first_armed: bool = near.has_candidate()
	bike.request_lane_shift(1)
	var chain_kept: bool = near.has_candidate()
	bike._update_lane_motion(0.2)
	near._physics_process(0.016)
	_check("A chained double-tap keeps the near miss",
		first_armed and chain_kept and is_equal_approx(signal_system.get_signal(), 65.0),
		"signal=%.2f" % signal_system.get_signal())

	# --- Too early is a normal lane change --------------------------------
	bike.set_lane(0, true)
	bike.global_position = Vector3(bike.get_lane_center_x(0), 0.52, wall_z + 10.0)
	signal_system.reset_signal(50.0)
	bike.request_lane_shift(1)
	var early_armed: bool = near.has_candidate()
	bike._update_lane_motion(0.2)
	near._physics_process(0.016)
	_check("An early lane change is not a near miss",
		not early_armed and is_equal_approx(signal_system.get_signal(), 50.0),
		"signal=%.2f" % signal_system.get_signal())

	# --- Switching into a blocked lane is not a near miss -----------------
	var blocker := CSGBox3D.new()
	blocker.name = "NearMissTestBlocker"
	blocker.size = Vector3(2.0, 1.0, 2.0)
	blocker.use_collision = true
	blocker.position = Vector3(0.0, float(wall.global_position.y), wall_z)
	obstacles.add_child(blocker)

	bike.set_lane(0, true)
	bike.global_position = Vector3(bike.get_lane_center_x(0), 0.52, wall_z + 3.0)
	signal_system.reset_signal(50.0)
	bike.request_lane_shift(1)
	var blocked_armed: bool = near.has_candidate()
	bike._update_lane_motion(0.2)
	near._physics_process(0.016)
	_check("Switching into another hazard is not a near miss",
		not blocked_armed and is_equal_approx(signal_system.get_signal(), 50.0),
		"signal=%.2f" % signal_system.get_signal())
	blocker.queue_free()

	# --- A crash cancels the pending reward -------------------------------
	await get_tree().process_frame
	bike.set_lane(0, true)
	bike.global_position = Vector3(bike.get_lane_center_x(0), 0.52, wall_z + 3.0)
	signal_system.reset_signal(50.0)
	bike.request_lane_shift(1)
	var crash_armed: bool = near.has_candidate()
	near._on_bike_crashed(wall)
	bike._update_lane_motion(0.2)
	near._physics_process(0.016)
	_check("A crash cancels the pending near-miss reward",
		crash_armed and not near.has_candidate()
			and is_equal_approx(signal_system.get_signal(), 50.0),
		"signal=%.2f" % signal_system.get_signal())

	# Reset the scene state.
	bike.set_lane(1, true)
	bike.global_position = Vector3(0.0, 0.52, 0.0)
	signal_system.reset_signal(100.0)
	signal_system.set_drain_enabled(true)

	print("=== Phase 7 Near-Miss Test Complete: %d passed, %d failed ===" % [_pass, _fail])
	get_tree().quit(0 if _fail == 0 else 1)
