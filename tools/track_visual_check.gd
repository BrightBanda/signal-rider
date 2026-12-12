extends Node

# Temporary visual check for the flat/downhill/uphill test lanes.

var manager
var bike
var pedal

func _ready() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var main = get_tree().current_scene
	manager = main.get_node_or_null("TrackTest")
	bike = get_tree().get_first_node_in_group("bike")
	pedal = bike.get_node_or_null("PedalInput") if bike != null else null
	if manager == null or bike == null or pedal == null:
		print("VISUAL FAIL: missing manager/bike/pedal")
		get_tree().quit(1)
		return

	await _shot(0, "flat", "/tmp/opencode/track_flat.png")
	await _course_shot(-150.0, "flat_course_150", "/tmp/opencode/track_flat_course_150.png")
	await _course_shot(-290.0, "flat_course_290", "/tmp/opencode/track_flat_course_290.png")
	await _course_shot(-415.0, "flat_course_415", "/tmp/opencode/track_flat_course_415.png")
	await _shot(1, "downhill", "/tmp/opencode/track_downhill.png")
	await _shot(2, "uphill", "/tmp/opencode/track_uphill.png")
	print("VISUAL PASS")
	get_tree().quit(0)

func _tap_pedal() -> void:
	# `physics_frame` is emitted before the physics step, so wait for one full
	# step with the action pressed before releasing it.
	Input.action_press("pedal")
	await get_tree().physics_frame
	await get_tree().physics_frame
	Input.action_release("pedal")
	await get_tree().physics_frame

func _shot(index: int, label: String, path: String) -> void:
	manager.select_track(index)
	# One press = one stroke now. Tap once, then coast during the settle wait
	# so the screenshot reflects the current momentum model.
	await _tap_pedal()
	await get_tree().create_timer(0.8).timeout
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png(path)
	print("VISUAL %s track=%s speed=%.2f grade=%+.2f y=%.2f shot=%s size=%dx%d" % [
		label, manager.get_current_track_name(), float(bike.get_speed()),
		float(bike.get_grade()), float(bike.global_position.y), path,
		image.get_width(), image.get_height()])

func _course_shot(z: float, label: String, path: String) -> void:
	# Freeze movement, move down the authored course, and let the chase camera
	# settle so the screenshot shows the new obstacle section rather than only
	# the first hazard at the start line.
	bike.set_physics_process(false)
	Input.action_release("pedal")
	pedal.held = false
	bike.global_position = Vector3(0.0, 0.52, z)
	bike.rotation = Vector3.ZERO
	bike.velocity = Vector3.ZERO
	await get_tree().create_timer(0.35).timeout
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png(path)
	print("VISUAL %s track=%s z=%.1f shot=%s size=%dx%d" % [
		label, manager.get_current_track_name(), float(bike.global_position.z),
		path, image.get_width(), image.get_height()])
	bike.set_physics_process(true)
