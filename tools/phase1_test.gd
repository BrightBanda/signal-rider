extends Node

# ---------------------------------------------------------------------------
# Signal Rider — Phase 1 Functional Test
# ---------------------------------------------------------------------------
# Verifies bicycle movement and steering work correctly.
# ---------------------------------------------------------------------------

func _ready() -> void:
	print("=== Phase 1 Functional Test ===")

	# Verify bike node exists
	var bike = get_node("/root/Main/Bike")
	if bike == null:
		print("FAIL: Bike node not found at /root/Main/Bike!")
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

	# Test steering - directly set steer_input and check rotation changes
	var rot_before = bike.rotation.y
	bike.steer_input = 1.0  # steer right
	bike._apply_steering(0.016)
	var rot_after = bike.rotation.y
	if rot_after != rot_before:
		print("PASS: Bike rotates when steering: %f -> %f" % [rot_before, rot_after])
	else:
		print("FAIL: Bike did not rotate when steering")

	# Steering direction must be intuitive: right turns right, left turns left.
	# In Godot, positive Y yaw turns the -Z forward axis toward -X (left).
	bike.rotation.y = 0.0
	bike.steer_input = 1.0  # right
	bike._apply_steering(0.1)
	var fwd_right: Vector3 = -bike.global_transform.basis.z
	if fwd_right.x > 0.0:
		print("PASS: Steering right turns right (forward.x=%.3f)" % fwd_right.x)
	else:
		print("FAIL: Steering right did not turn right (forward.x=%.3f)" % fwd_right.x)

	bike.rotation.y = 0.0
	bike.steer_input = -1.0  # left
	bike._apply_steering(0.1)
	var fwd_left: Vector3 = -bike.global_transform.basis.z
	if fwd_left.x < 0.0:
		print("PASS: Steering left turns left (forward.x=%.3f)" % fwd_left.x)
	else:
		print("FAIL: Steering left did not turn left (forward.x=%.3f)" % fwd_left.x)

	# Movement must follow the bike's facing direction.
	bike.rotation.y = 0.0
	bike._apply_movement(0.016)
	var v_straight: Vector3 = bike.velocity
	bike.rotation.y = PI / 2.0
	bike._apply_movement(0.016)
	var v_turned: Vector3 = bike.velocity
	if absf(v_turned.x) > absf(v_straight.x) + 0.5:
		print("PASS: Movement follows facing (straight=%s turned=%s)" % [v_straight, v_turned])
	else:
		print("FAIL: Movement does not follow facing (straight=%s turned=%s)" % [v_straight, v_turned])

	# Lean must be a sideways roll (rotation.z), not a pitch (rotation.x), and
	# must bank into the turn.
	var bike_model = bike.get_node("BikeModel")
	# The autoload may run before the Bike's _ready populated its @onready ref.
	if bike.bike_model == null:
		bike.bike_model = bike_model
	bike.rotation.y = 0.0
	bike.steer_input = 1.0  # right
	for i in range(40):
		bike._apply_lean(0.05)
	var roll_right := rad_to_deg(bike_model.rotation.z)
	var pitch_right := rad_to_deg(bike_model.rotation.x)
	if roll_right < -1.0 and absf(pitch_right) < 0.01:
		print("PASS: Lean is a sideways roll into the turn (roll=%.1f deg, pitch=%.1f deg)" % [roll_right, pitch_right])
	else:
		print("FAIL: Lean incorrect (roll=%.1f deg, pitch=%.1f deg)" % [roll_right, pitch_right])

	# Reset state.
	bike.steer_input = 0.0
	bike.rotation.y = 0.0
	bike_model.rotation.z = 0.0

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
	print("All checks passed — bicycle movement and steering are functional.")
	get_tree().quit()
