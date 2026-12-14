extends Node

# ---------------------------------------------------------------------------
# Signal Rider — Grade Track Test
# ---------------------------------------------------------------------------
# Verifies the flat/downhill/uphill selector, the visible lane geometry, and
# that the grade values actually change speed in the expected direction.
# ---------------------------------------------------------------------------

var _pass: int = 0
var _fail: int = 0

func _check(label: String, ok: bool, extra: String = "") -> void:
	if ok:
		_pass += 1
		print("PASS: %s%s" % [label, (" (" + extra + ")") if extra != "" else ""])
	else:
		_fail += 1
		print("FAIL: %s%s" % [label, (" (" + extra + ")") if extra != "" else ""])

func _ready() -> void:
	print("=== Grade Track Test ===")
	await get_tree().process_frame
	await get_tree().process_frame

	var main = get_tree().current_scene
	var bike = get_tree().get_first_node_in_group("bike")
	var manager = main.get_node_or_null("TrackTest")
	var downhill = main.get_node_or_null("DownhillTrack")
	var uphill = main.get_node_or_null("UphillTrack")
	var hud = main.get_node_or_null("HUD")
	var pedal = bike.get_node_or_null("PedalInput") if bike != null else null
	var track_collision = main.get_node_or_null("Track/TrackCollision")
	var obstacles_root = main.get_node_or_null("Obstacles")

	if bike == null or manager == null or downhill == null or uphill == null \
			or hud == null or pedal == null or track_collision == null \
			or obstacles_root == null:
		_check("Bike, TrackTest, DownhillTrack, UphillTrack, HUD, PedalInput, track collision and Obstacles exist", false)
		print("=== Grade Track Test Complete: %d passed, %d failed ===" % [_pass, _fail])
		get_tree().quit(1)
		return

	# Deterministic: stop the bike, pedal and lane rails from moving on their own.
	bike.set_physics_process(false)
	bike.set_process(false)
	pedal.set_physics_process(false)
	downhill.set_physics_process(false)
	uphill.set_physics_process(false)

	_check("All three track selectors and grade lanes exist", true)
	_check("HUD is present", hud != null)
	var track_shape := track_collision.shape as BoxShape3D
	var track_length := float(track_shape.size.z) if track_shape != null else 0.0
	_check("Flat track is the longer test course (>= 600 units)", track_length >= 600.0,
		"collision_length=%.1f" % track_length)
	_check("Both grade lanes are at least 300 units long",
		float(downhill.get("length")) >= 300.0 and float(uphill.get("length")) >= 300.0,
		"down=%.1f up=%.1f" % [float(downhill.get("length")), float(uphill.get("length"))])

	var obstacle_nodes: Array = []
	for child in obstacles_root.get_children():
		if child is CSGBox3D:
			obstacle_nodes.append(child)
	var all_collidable := not obstacle_nodes.is_empty()
	for obstacle in obstacle_nodes:
		if not bool(obstacle.get("use_collision")):
			all_collidable = false
	_check("Obstacle course has at least 15 collidable hazard boxes",
		obstacle_nodes.size() >= 15 and all_collidable,
		"count=%d all_collidable=%s" % [obstacle_nodes.size(), str(all_collidable)])

	_check("Downhill lane exports a -1 grade and a negative slope",
		is_equal_approx(float(downhill.get("grade")), -1.0)
			and float(downhill.get("slope_degrees")) < 0.0,
		"grade=%+.1f slope=%+.1f" % [float(downhill.get("grade")), float(downhill.get("slope_degrees"))])
	_check("Uphill lane exports a +1 grade and a positive slope",
		is_equal_approx(float(uphill.get("grade")), 1.0)
			and float(uphill.get("slope_degrees")) > 0.0,
		"grade=%+.1f slope=%+.1f" % [float(uphill.get("grade")), float(uphill.get("slope_degrees"))])
	_check("Lanes are separated from the flat track",
		absf(float(downhill.get("lane_x")) - float(uphill.get("lane_x"))) > 16.0,
		"down_x=%.1f up_x=%.1f" % [float(downhill.get("lane_x")), float(uphill.get("lane_x"))])

	# --- Flat selection ----------------------------------------------------
	_check("Flat selection starts on the gameplay lane", manager.select_track(0))
	_check("Flat track is active at x=0 with grade 0",
		absf(float(bike.global_position.x)) < 0.01 and is_equal_approx(float(bike.get_grade()), 0.0),
		"x=%.1f grade=%+.2f" % [float(bike.global_position.x), float(bike.get_grade())])
	_check("Track selector reports the flat track", String(manager.get_current_track_name()) == "Flat", String(manager.get_current_track_name()))
	var down_visual = downhill.get_node_or_null("Visual")
	var up_visual = uphill.get_node_or_null("Visual")
	_check("Flat hides both grade lanes",
		down_visual != null and up_visual != null
			and not down_visual.visible and not up_visual.visible)

	# --- Downhill selection ------------------------------------------------
	_check("Downhill selection succeeds", manager.select_track(1))
	var down_z := float(bike.global_position.z)
	_check("Downhill track becomes active and uphill becomes inactive",
		downhill.is_active() and not uphill.is_active())
	_check("Downhill applies grade -1 and moves to its own lane",
		is_equal_approx(float(bike.get_grade()), -1.0)
			and absf(float(bike.global_position.x) - float(downhill.get("lane_x"))) < 0.01,
		"x=%.1f grade=%+.2f" % [float(bike.global_position.x), float(bike.get_grade())])
	_check("Bike sits on the downhill lane surface",
		absf(float(bike.global_position.y) - (float(downhill.surface_y(down_z)) + 0.52)) < 0.01,
		"y=%.2f surface=%.2f" % [float(bike.global_position.y), float(downhill.surface_y(down_z))])
	_check("Bike model pitches down with the downhill lane",
		absf(float(bike.bike_model.rotation.x) - deg_to_rad(-3.0)) < 0.001,
		"pitch=%.1f deg" % rad_to_deg(float(bike.bike_model.rotation.x)))
	_check("Downhill lane has a visible sloped mesh", _lane_mesh_matches(downhill),
		_lane_mesh_note(downhill))
	_check("Track selector reports the downhill track", String(manager.get_current_track_name()).contains("Downhill"), String(manager.get_current_track_name()))
	_check("Downhill only shows its own lane", down_visual.visible and not up_visual.visible)

	# --- Uphill selection --------------------------------------------------
	_check("Uphill selection succeeds", manager.select_track(2))
	var up_z := float(bike.global_position.z)
	_check("Uphill track becomes active and downhill becomes inactive",
		uphill.is_active() and not downhill.is_active())
	_check("Uphill applies grade +1 and moves to its own lane",
		is_equal_approx(float(bike.get_grade()), 1.0)
			and absf(float(bike.global_position.x) - float(uphill.get("lane_x"))) < 0.01,
		"x=%.1f grade=%+.2f" % [float(bike.global_position.x), float(bike.get_grade())])
	_check("Bike sits on the uphill lane surface",
		absf(float(bike.global_position.y) - (float(uphill.surface_y(up_z)) + 0.52)) < 0.01,
		"y=%.2f surface=%.2f" % [float(bike.global_position.y), float(uphill.surface_y(up_z))])
	_check("Bike model pitches up with the uphill lane",
		absf(float(bike.bike_model.rotation.x) - deg_to_rad(3.0)) < 0.001,
		"pitch=%.1f deg" % rad_to_deg(float(bike.bike_model.rotation.x)))
	_check("Uphill lane has a visible sloped mesh", _lane_mesh_matches(uphill),
		_lane_mesh_note(uphill))
	_check("Track selector reports the uphill track", String(manager.get_current_track_name()).contains("Uphill"), String(manager.get_current_track_name()))
	_check("Uphill only shows its own lane", up_visual.visible and not down_visual.visible)

	# --- Speed response ----------------------------------------------------
	# One stroke, same starting speed: downhill must gain more, flat should
	# rise above cruise after the impulse, and uphill should lose more to the
	# climb. Use the scene-configured values so this follows tuning changes.
	var cruise := float(bike.cruise_speed)
	pedal.held = false

	bike.set_speed(cruise)
	bike.set_grade(0.0)
	bike.apply_speed_impulse(float(bike.stroke_impulse))
	bike._update_speed(0.5)
	var flat_speed := float(bike.get_speed())

	bike.set_speed(cruise)
	bike.set_grade(-1.0)
	bike.apply_speed_impulse(float(bike.stroke_impulse))
	bike._update_speed(0.5)
	var downhill_speed := float(bike.get_speed())

	bike.set_speed(cruise)
	bike.set_grade(1.0)
	bike.apply_speed_impulse(float(bike.stroke_impulse))
	bike._update_speed(0.5)
	var uphill_speed := float(bike.get_speed())

	_check("A flat stroke pushes speed above cruise",
		flat_speed > cruise + 1.0,
		"flat=%.2f cruise=%.2f" % [flat_speed, cruise])
	_check("Downhill speed exceeds the flat stroke", downhill_speed > flat_speed + 1.0,
		"flat=%.2f downhill=%.2f" % [flat_speed, downhill_speed])
	_check("Uphill speed drains below the flat stroke", uphill_speed < flat_speed - 1.0,
		"flat=%.2f uphill=%.2f" % [flat_speed, uphill_speed])
	_check("Downhill > flat > uphill after the same stroke time",
		downhill_speed > flat_speed and flat_speed > uphill_speed,
		"down=%.2f flat=%.2f up=%.2f" % [downhill_speed, flat_speed, uphill_speed])

	# Repeated strokes must keep the grade difference readable instead of an
	# old continuous-pedal model flattening every lane to cruise.
	var sustained_flat := _stroke_run(bike, 0.0, 5)
	var sustained_uphill := _stroke_run(bike, 1.0, 5)
	var sustained_downhill := _stroke_run(bike, -1.0, 5)

	_check("Repeated strokes uphill settle below flat",
		sustained_uphill < sustained_flat - 1.0,
		"flat=%.2f uphill=%.2f" % [sustained_flat, sustained_uphill])
	_check("Repeated strokes downhill stay above flat",
		sustained_downhill > sustained_flat + 1.0,
		"flat=%.2f downhill=%.2f" % [sustained_flat, sustained_downhill])
	_check("Repeated strokes keep downhill > flat > uphill",
		sustained_downhill > sustained_flat and sustained_flat > sustained_uphill,
		"down=%.2f flat=%.2f up=%.2f" % [sustained_downhill, sustained_flat, sustained_uphill])

	# --- Obstacle collision ------------------------------------------------
	# Put the bike directly in front of the first hazard and drive at it. With
	# CSG collision enabled the bike must stop instead of passing through the
	# full 680-unit course.
	var wall = obstacles_root.get_node_or_null("CSGBox3D")
	if wall != null:
		var wall_z := float(wall.global_position.z)
		# The wall sits in the left lane; select flat and line up with that
		# lane centre rather than teleporting the bike outside the lane grid.
		manager.select_track(0)
		bike.set_physics_process(true)
		bike.set_process(false)
		pedal.held = false
		bike.set_lane(0, true)
		bike.global_position = Vector3(bike.get_lane_center_x(0), 0.52, wall_z + 1.7)
		bike.rotation = Vector3.ZERO
		bike.velocity = Vector3.ZERO
		bike.steer_input = 0.0
		bike.set_speed(cruise)
		bike.set_grade(0.0)
		for _i in range(30):
			bike._physics_process(1.0 / 60.0)
		var stopped := float(bike.global_position.z) > wall_z + 0.5
		_check("Collidable obstacle stops the bike", stopped and bike.is_on_wall(),
			"bike_z=%.2f wall_z=%.2f on_wall=%s" % [
				float(bike.global_position.z), wall_z, str(bike.is_on_wall())])
		bike.set_physics_process(false)
	else:
		_check("Collidable obstacle stops the bike", false, "missing first obstacle")

	# Return to flat for a clean scene state.
	manager.select_track(0)
	_check("Selector returns to flat and clears the grade",
		manager.get_current_track_name() == "Flat"
			and is_equal_approx(float(bike.get_grade()), 0.0)
			and not downhill.is_active() and not uphill.is_active()
			and not down_visual.visible and not up_visual.visible)

	print("=== Grade Track Test Complete: %d passed, %d failed ===" % [_pass, _fail])
	get_tree().quit(0 if _fail == 0 else 1)

func _stroke_run(bike, grade: float, strokes: int) -> float:
	bike.set_speed(float(bike.cruise_speed))
	bike.set_grade(grade)
	for _i in range(strokes):
		bike.apply_speed_impulse(float(bike.stroke_impulse))
		for _step in range(45):
			bike._update_speed(1.0 / 60.0)
	return float(bike.get_speed())

func _lane_mesh_matches(track) -> bool:
	var visual = track.get_node_or_null("Visual")
	if visual == null or visual.mesh == null:
		return false
	var half: float = float(track.get("length")) * 0.5
	var thickness: float = 0.15
	var basis: Basis = visual.transform.basis
	var center: Vector3 = visual.transform.origin
	var start_face: Vector3 = center + basis.y * thickness + basis.z * half
	var end_face: Vector3 = center + basis.y * thickness - basis.z * half
	# 5 cm is below visible tolerance; the longer 300-unit lanes accumulate a
	# few millimetres of float/trig rounding at their far end.
	return absf(start_face.y - float(track.surface_y(float(track.get("start_z"))))) < 0.05 \
		and absf(end_face.y - float(track.surface_y(float(track.get("start_z")) - float(track.get("length"))))) < 0.05

func _lane_mesh_note(track) -> String:
	var visual = track.get_node_or_null("Visual")
	if visual == null:
		return "no Visual child"
	return "mesh=%s" % str(visual.mesh != null)
