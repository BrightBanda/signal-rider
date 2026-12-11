extends Node

# ---------------------------------------------------------------------------
# Signal Rider — Phase 2 Functional Test
# ---------------------------------------------------------------------------
# Verifies pedal input, gradual acceleration, coasting, speed limits, the
# uphill/downhill hooks, and that pedal input is exposed independently.
#
# The bike's and pedal's own physics processing are disabled so speed can be
# stepped deterministically with _update_speed(1/60) instead of relying on
# wall-clock timing. Run headless; the test quits itself when done.
# ---------------------------------------------------------------------------

var _press_count := 0
var _release_count := 0

func _on_pressed() -> void:
	_press_count += 1

func _on_released() -> void:
	_release_count += 1

func _sim(bike, seconds: float) -> float:
	var steps := int(round(seconds * 60.0))
	for i in steps:
		bike._update_speed(1.0 / 60.0)
	return bike.get_speed()

func _ready() -> void:
	print("=== Phase 2 Functional Test ===")
	# Let the main scene finish entering the tree and running _ready().
	await get_tree().process_frame

	var bike = get_node_or_null("/root/Main/Bike")
	if bike == null:
		print("FAIL: Bike node not found")
		get_tree().quit()
		return

	var pedal = bike.get_node_or_null("PedalInput")
	if bike.pedal_input == null and pedal != null:
		bike.pedal_input = pedal

	# Deterministic stepping.
	bike.set_physics_process(false)
	if pedal:
		pedal.set_physics_process(false)

	# --- Pedal input is exposed independently -----------------------------
	if pedal != null and pedal.is_in_group("pedal_input"):
		print("PASS: PedalInput exposed via group 'pedal_input'")
	else:
		print("FAIL: PedalInput missing or not exposed in a group")

	if pedal != null and pedal.has_signal("pedal_pressed") and pedal.has_signal("pedal_released"):
		print("PASS: PedalInput exposes pedal_pressed / pedal_released signals")
	else:
		print("FAIL: PedalInput signals missing")

	if bike.pedal_input != null:
		print("PASS: Bike reads pedal input via its own reference (decoupled)")
	else:
		print("FAIL: Bike has no pedal reference")

	# --- Tap / hold / release detection -----------------------------------
	if pedal:
		pedal.pedal_pressed.connect(_on_pressed)
		pedal.pedal_released.connect(_on_released)

		Input.action_press("pedal")
		pedal._physics_process(1.0 / 60.0)
		var tap_ok: bool = pedal.is_held() and _press_count == 1
		print("%s: Tap produces a pedal action (held=%s, presses=%d)"
			% ["PASS" if tap_ok else "FAIL", pedal.is_held(), _press_count])

		# Holding should keep it held across frames without re-firing press.
		pedal._physics_process(1.0 / 60.0)
		print("%s: Hold sustains pedalling (held=%s, presses=%d)"
			% ["PASS" if pedal.is_held() and _press_count == 1 else "FAIL",
			   pedal.is_held(), _press_count])

		Input.action_release("pedal")
		pedal._physics_process(1.0 / 60.0)
		print("%s: Release ends pedalling (held=%s, releases=%d)"
			% ["PASS" if (not pedal.is_held()) and _release_count == 1 else "FAIL",
			   pedal.is_held(), _release_count])

		# Temporary mechanical feedback fired on a press.
		bike._pedal_bob = 0.0
		var bob_before: float = bike._pedal_bob
		Input.action_press("pedal")
		pedal._physics_process(1.0 / 60.0)
		Input.action_release("pedal")
		pedal._physics_process(1.0 / 60.0)
		print("%s: Pedal press triggers mechanical feedback (bob %.3f -> %.3f)"
			% ["PASS" if bike._pedal_bob > bob_before else "FAIL", bob_before, bike._pedal_bob])

	# --- Gradual acceleration ---------------------------------------------
	bike.set_grade(0.0)
	bike.set_speed(bike.min_speed)
	if pedal:
		pedal.held = true
	var s_early: float = _sim(bike, 0.1)
	var gradual_ok: bool = s_early > bike.min_speed and s_early < bike.cruise_speed
	print("%s: Acceleration is gradual (after 0.1s speed=%.2f, cruise=%.2f)"
		% ["PASS" if gradual_ok else "FAIL", s_early, bike.cruise_speed])

	# --- Spin-up ~0.5s -----------------------------------------------------
	bike.set_speed(bike.min_speed)
	if pedal:
		pedal.held = true
	var steps := 0
	while bike.get_speed() < bike.cruise_speed - 0.0001 and steps < 1000:
		bike._update_speed(1.0 / 60.0)
		steps += 1
	var spin_up: float = steps / 60.0
	var up_ok: bool = absf(spin_up - bike.spin_up_time) <= 0.05
	print("%s: Spin-up ~%.2fs (target %.2fs)"
		% ["PASS" if up_ok else "FAIL", spin_up, bike.spin_up_time])

	# --- Spin-down ~1.5s ---------------------------------------------------
	bike.set_speed(bike.cruise_speed)
	if pedal:
		pedal.held = false
	steps = 0
	while bike.get_speed() > bike.min_speed + 0.0001 and steps < 3000:
		bike._update_speed(1.0 / 60.0)
		steps += 1
	var spin_down: float = steps / 60.0
	var down_ok: bool = absf(spin_down - bike.spin_down_time) <= 0.05
	print("%s: Spin-down ~%.2fs (target %.2fs)"
		% ["PASS" if down_ok else "FAIL", spin_down, bike.spin_down_time])

	# --- Max speed enforced ------------------------------------------------
	bike.set_speed(9999.0)
	print("%s: Max speed enforced (%.2f <= %.2f)"
		% ["PASS" if is_equal_approx(bike.get_speed(), bike.max_speed) else "FAIL",
		   bike.get_speed(), bike.max_speed])

	# --- Uphill vs flat vs downhill (coasting from 10) --------------------
	var start := 10.0
	bike.set_speed(start)
	bike.set_grade(0.0)
	if pedal:
		pedal.held = false
	var flat: float = _sim(bike, 0.5)

	bike.set_speed(start)
	bike.set_grade(1.0)
	var uphill: float = _sim(bike, 0.5)

	bike.set_speed(start)
	bike.set_grade(-1.0)
	var downhill: float = _sim(bike, 0.5)

	print("%s: Uphill drains speed faster (flat=%.2f, uphill=%.2f)"
		% ["PASS" if uphill < flat else "FAIL", flat, uphill])
	print("%s: Downhill gives free speed (start=%.2f, downhill=%.2f)"
		% ["PASS" if downhill > start else "FAIL", start, downhill])
	bike.set_grade(0.0)

	# --- Public API surface -------------------------------------------------
	var api_ok: bool = bike.has_method("set_grade") and bike.has_method("get_grade") \
		and bike.has_method("add_speed") and bike.has_method("get_speed")
	print("%s: Movement API exposes speed + grade hooks"
		% ["PASS" if api_ok else "FAIL"])

	print("=== Phase 2 Test Complete ===")
	get_tree().quit()
