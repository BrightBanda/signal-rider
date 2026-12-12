extends Node

# Rendered check for the Phase 6 Signal Orb states and death shatter.
# Run with a display at 960x540.

func _ready() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var main = get_tree().current_scene
	var signal_system = main.get_node_or_null("SignalSystem")
	var orb = main.get_node_or_null("SignalOrbView")
	var bike = get_tree().get_first_node_in_group("bike")
	if signal_system == null or orb == null or bike == null:
		print("VISUAL FAIL: missing SignalSystem, SignalOrbView or Bike")
		get_tree().quit(1)
		return

	signal_system.set_process(false)
	# Freeze at the starting line so pickups and drain cannot change the state
	# while the state screenshots are being taken.
	bike.set_physics_process(false)
	bike.speed = 0.0
	# Let the chase camera and orb settle at the starting line.
	await get_tree().create_timer(0.35).timeout

	await _shot(signal_system, "healthy", 100.0, "/tmp/opencode/signal_orb_healthy.png")
	await _shot(signal_system, "stable", 55.0, "/tmp/opencode/signal_orb_stable.png")
	await _shot(signal_system, "low", 25.0, "/tmp/opencode/signal_orb_low.png")
	await _shot(signal_system, "critical", 8.0, "/tmp/opencode/signal_orb_critical.png")

	signal_system.reset_signal(3.0)
	signal_system.add_signal(-5.0, "visual_check")
	await get_tree().create_timer(0.15).timeout
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png("/tmp/opencode/signal_orb_death.png")
	print("VISUAL death state=%s shards=%d shot=/tmp/opencode/signal_orb_death.png size=%dx%d" % [
		signal_system.get_state(), orb.get_fragment_count(), image.get_width(), image.get_height()])

	print("VISUAL PASS")
	get_tree().quit(0)

func _shot(signal_system, label: String, value: float, path: String) -> void:
	signal_system.reset_signal(value)
	await get_tree().create_timer(0.12).timeout
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png(path)
	print("VISUAL %s state=%s signal=%.1f shot=%s size=%dx%d" % [
		label, signal_system.get_state(), signal_system.get_signal(), path,
		image.get_width(), image.get_height()])
