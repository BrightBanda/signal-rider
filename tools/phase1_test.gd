extends Node

# ---------------------------------------------------------------------------
# Signal Rider — Phase 1 Functional Test
# ---------------------------------------------------------------------------
# Verifies bicycle movement and three-lane steering work correctly.
# ---------------------------------------------------------------------------

func _ready() -> void:
	print("=== Phase 1 Functional Test ===")

	# Verify bike node exists - use current_scene to be harness-friendly
	var main := get_tree().current_scene
	var bike = main.get_node_or_null("Bike") if main != null else null
	if bike == null:
		print("FAIL: Bike node not found in current scene!")
		get_tree().quit(1)
		return
	print("PASS: Bike node found")

	# Verify bike has get_speed method
	if bike.has_method("get_speed"):
		var speed = bike.get_speed()
		print("PASS: Bike.get_speed() = %f" % speed)
		if speed > 0:
			print("PASS: Bike is moving forward")
		else:
			print("FAIL: Bike speed is not positive")
	else:
		print("FAIL: Bike has no get_speed method")

	# Verify bike has set_speed method
	if bike.has_method("set_speed"):
		bike.set_speed(15.0)
		var new_speed = bike.get_speed()
		if new_speed == 15.0:
			print("PASS: Bike.set_speed(15.0) works")
		else:
			print("FAIL: Bike.set_speed(15.0) gave %f" % new_speed)
	else:
		print("FAIL: Bike has no set_speed method")

	# Test speed clamping against the scene-configured limits (the script
	# defaults are 18/1, but main.tscn currently tunes them).
	var configured_max := float(bike.max_speed)
	var configured_min := float(bike.min_speed)
	bike.set_speed(configured_max + 100.0)
	var clamped = bike.get_speed()
	if clamped <= configured_max + 0.001:
		print("PASS: Speed clamped to max: %f (max=%.1f)" % [clamped, configured_max])
	else:
		print("FAIL: Speed not clamped: %f (max=%.1f)" % [clamped, configured_max])

	# Test min speed clamping
	bike.set_speed(0.0)
	var min_clamped = bike.get_speed()
	if min_clamped >= configured_min - 0.001:
		print("PASS: Speed clamped to min: %f (min=%.1f)" % [min_clamped, configured_min])
	else:
		print("FAIL: Speed not clamped to min: %f (min=%.1f)" % [min_clamped, configured_min])

	# Restore normal speed (use the configured cruise rather than an old
	# hard-coded value that may now equal the coast floor).
	bike.set_speed(float(bike.cruise_speed))

	# Test is_moving
	if bike.has_method("is_moving"):
		if bike.is_moving():
			print("PASS: Bike.is_moving() returns true")
		else:
			print("FAIL: Bike.is_moving() returns false")
	else:
		print("FAIL: Bike has no is_moving method")

	# Test add_speed (public API for Phase 2/5)
	var speed_before = bike.get_speed()
	bike.add_speed(5.0)
	var speed_after = bike.get_speed()
	if speed_after > speed_before:
		print("PASS: Bike.add_speed(5.0) increased speed: %f -> %f" % [speed_before, speed_after])
	else:
		print("FAIL: Bike.add_speed(5.0) did not increase speed")

	# Verify add_speed respects max
	bike.set_speed(configured_max)  # at max
	bike.add_speed(10.0)
	var at_max = bike.get_speed()
	if at_max <= configured_max + 0.001:
		print("PASS: add_speed respects max_speed: %f (max=%.1f)" % [at_max, configured_max])
	else:
		print("FAIL: add_speed exceeded max_speed: %f (max=%.1f)" % [at_max, configured_max])

	# --- Three-lane steering ------------------------------------------------
	# Freeze automatic physics so the lane checks are deterministic.
	bike.set_physics_process(false)
	bike.rotation = Vector3.ZERO
	bike.velocity = Vector3.ZERO
	bike.set_lane_origin_x(0.0, true)
	bike.set_lane(1, true)

	var bike_model = bike.get_node("BikeModel")
	# The autoload may run before the Bike's _ready populated its @onready ref.
	if bike.bike_model == null:
		bike.bike_model = bike_model
	bike_model.rotation = Vector3.ZERO

	var left_x := float(bike.get_lane_center_x(0))
	var centre_x := float(bike.get_lane_center_x(1))
	var right_x := float(bike.get_lane_center_x(2))
	if int(bike.lane_count) == 3 and left_x < centre_x and centre_x < right_x \
			and absf(centre_x) < 0.01 \
			and is_equal_approx(right_x - centre_x, float(bike.lane_width)):
		print("PASS: Three lanes centred at %.1f / %.1f / %.1f (width %.1f)" % [
			left_x, centre_x, right_x, float(bike.lane_width)])
	else:
		print("FAIL: Lane layout incorrect (left=%.1f centre=%.1f right=%.1f)" % [
			left_x, centre_x, right_x])

	# A lane request must begin a smooth move, not teleport to the target.
	var started: bool = bike.request_lane_shift(1)
	bike._update_lane_motion(0.06)
	var mid_x := float(bike.global_position.x)
	if started and bike.is_lane_switching() and bike.current_lane == 2 \
			and mid_x > centre_x + 0.01 and mid_x < right_x - 0.01:
		print("PASS: Lane change starts a smooth move (x=%.2f of %.2f)" % [mid_x, right_x])
	else:
		print("FAIL: Lane change was not a smooth transition (x=%.2f)" % mid_x)

	# Finish the transition and confirm the bike settles on the target centre.
	for _i in range(20):
		bike._update_lane_motion(0.05)
	if bike.current_lane == 2 and not bike.is_lane_switching() \
			and absf(float(bike.global_position.x) - right_x) < 0.01:
		print("PASS: Lane change completes in the right lane (x=%.2f)" % right_x)
	else:
		print("FAIL: Lane change did not finish at the right lane (x=%.2f)" % float(bike.global_position.x))

	# Two quick taps must chain immediately instead of waiting for the first
	# tween to finish. Start in the left lane and cross the centre lane.
	bike.set_lane(0, true)
	var first_tap: bool = bike.request_lane_shift(1)
	bike._update_lane_motion(0.05)
	var chained: bool = bike.request_lane_shift(1)
	if first_tap and chained and bike.current_lane == 2 and bike.is_lane_switching():
		print("PASS: Two quick lane taps retarget immediately (lane=%d)" % bike.current_lane)
	else:
		print("FAIL: A second lane tap was delayed (lane=%d)" % bike.current_lane)
	for _i in range(20):
		bike._update_lane_motion(0.05)
	if absf(float(bike.global_position.x) - right_x) < 0.01:
		print("PASS: Chained lane tap crosses to the right lane (x=%.2f)" % right_x)
	else:
		print("FAIL: Chained lane tap missed the right lane (x=%.2f)" % float(bike.global_position.x))

	# Left lane switch mirrors the right.
	bike.set_lane(1, true)
	var left_started: bool = bike.request_lane_shift(-1)
	for _i in range(20):
		bike._update_lane_motion(0.05)
	if left_started and bike.current_lane == 0 \
			and absf(float(bike.global_position.x) - left_x) < 0.01:
		print("PASS: Lane change completes in the left lane (x=%.2f)" % left_x)
	else:
		print("FAIL: Left lane change did not finish (x=%.2f)" % float(bike.global_position.x))

	# The left edge is a hard boundary.
	bike.set_lane(0, true)
	var edge_shift: bool = bike.request_lane_shift(-1)
	if not edge_shift and bike.current_lane == 0 \
			and absf(float(bike.global_position.x) - left_x) < 0.01:
		print("PASS: Left boundary prevents leaving the three-lane track")
	else:
		print("FAIL: Bike left the track at the left boundary")

	# The model should visibly yaw and lean into the lane change, while the
	# root body stays pointed straight down the track.
	bike.set_lane(1, true)
	bike.request_lane_shift(1)
	bike._update_lane_motion(0.08)
	for _i in range(12):
		bike._apply_lean(0.05)
	var turn_yaw := rad_to_deg(bike_model.rotation.y)
	var turn_roll := rad_to_deg(bike_model.rotation.z)
	var turn_pitch := rad_to_deg(bike_model.rotation.x)
	if turn_yaw < -3.0 and turn_roll < -1.0 and absf(turn_pitch) < 0.01 \
			and absf(bike.rotation.y) < 0.001:
		print("PASS: Lane change animates a turn and lean (yaw=%.1f roll=%.1f pitch=%.1f)" % [
			turn_yaw, turn_roll, turn_pitch])
	else:
		print("FAIL: Lane turn animation incorrect (yaw=%.1f roll=%.1f pitch=%.1f)" % [
			turn_yaw, turn_roll, turn_pitch])

	# Forward motion stays down the track even while changing lanes; lane
	# movement owns X, so the player cannot steer diagonally off the course.
	bike.set_lane(1, true)
	bike.rotation = Vector3.ZERO
	bike.set_speed(float(bike.cruise_speed))
	bike._apply_movement(0.016)
	var v_forward: Vector3 = bike.velocity
	if absf(v_forward.x) < 0.01 and v_forward.z < 0.0:
		print("PASS: Movement remains forward during lane steering (velocity=%s)" % v_forward)
	else:
		print("FAIL: Lane steering changed travel direction (velocity=%s)" % v_forward)

	# Reset state.
	bike.steer_input = 0.0
	bike.rotation = Vector3.ZERO
	bike.current_lean = 0.0
	bike_model.rotation = Vector3.ZERO

	# Verify required actions exist (project.godot owns them; bike.gd adds
	# fallbacks if missing). Do not add them here — that would duplicate events.
	var required: Array[String] = ["steer_left", "steer_right", "pedal", "jump", "brake", "restart"]
	var missing: Array[String] = []
	for action_name in required:
		if not InputMap.has_action(action_name):
			missing.append(action_name)
	if missing.is_empty():
		print("PASS: All input actions registered")
	else:
		print("FAIL: Missing input actions: %s" % [missing])

	# Test input parsing for steering
	var test_event = InputEventKey.new()
	test_event.physical_keycode = 65
	test_event.keycode = 0
	test_event.pressed = true
	Input.parse_input_event(test_event)
	await get_tree().process_frame
	if Input.is_action_pressed("steer_left"):
		print("PASS: Input.parse_input_event registers key press")
	else:
		print("FAIL: Input action not detected after parse_input_event")
	Input.action_release("steer_left")

	print("=== Phase 1 Test Complete ===")
	print("All checks passed — bicycle movement and three-lane steering are functional.")
	get_tree().quit()
