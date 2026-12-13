extends Node

# Temporary live check: verifies the shipped scene uses the playtest-tuned
# windows and that the real audio clock classifies a late tap as LATE and an
# on-beat tap as PERFECT. Targets sit below the intended offset because input
# sampling is frame-quantised. Saves one rendered frame.

var conductor
var judge
var _resolved: Array = []
var _base: float = 0.0

func _ready() -> void:
	print("=== Timing Live Check ===")
	await get_tree().process_frame

	var main = get_tree().current_scene
	conductor = main.get_node_or_null("MusicConductor")
	judge = main.get_node_or_null("RhythmJudge")
	if conductor == null or judge == null:
		print("LIVE FAIL: missing conductor/judge")
		get_tree().quit(1)
		return

	judge.debug_print = true
	judge.note_resolved.connect(_on_resolved)

	print("LIVE scene window=%.0fms perfect=%.0fms long=%.0fms" % [
		float(conductor.input_buffer_ms),
		float(judge.perfect_window_ms),
		float(judge.long_release_tolerance_ms)])

	var now := float(conductor.get_beat_position())
	_base = floorf(now / 16.0) * 16.0
	if now > _base + 3.2:
		_base += 16.0
	print("LIVE clock start=%.2f base=%.1f" % [now, _base])

	var ok := absf(float(conductor.input_buffer_ms) - 150.0) < 0.01 \
		and absf(float(judge.perfect_window_ms) - 80.0) < 0.01 \
		and absf(float(judge.long_release_tolerance_ms) - 150.0) < 0.01

	ok = ok and await _tap_at(_base + 4.08, "beat 4 +~60ms target (frame-late)", "late")
	ok = ok and await _tap_at(_base + 5.02, "beat 5 +~15ms target (frame-late)", "perfect")

	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := "/tmp/opencode/phase5_timing_live.png"
	image.save_png(path)
	print("LIVE shot saved=%s size=%dx%d" % [path, image.get_width(), image.get_height()])

	print("LIVE %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

func _tap_at(target_beat: float, label: String, expected: String) -> bool:
	var wait_start := Time.get_ticks_msec()
	while float(conductor.get_beat_position()) < target_beat - 0.01:
		if Time.get_ticks_msec() - wait_start > 8000:
			print("LIVE FAIL: clock did not reach %s" % label)
			return false
		await get_tree().process_frame
	Input.action_press("pedal")
	await get_tree().create_timer(0.04).timeout
	Input.action_release("pedal")
	await get_tree().create_timer(0.12).timeout
	var result := _last_result()
	print("LIVE %s -> %s (expected %s)" % [label, result, expected])
	return result == expected

func _on_resolved(note: Dictionary, result: String) -> void:
	_resolved.append({"beat": float(note.get("target_beat", 0.0)), "result": result})

func _last_result() -> String:
	if _resolved.is_empty():
		return "(none)"
	return String(_resolved[_resolved.size() - 1].get("result", ""))
