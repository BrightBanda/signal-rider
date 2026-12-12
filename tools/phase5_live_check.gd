extends Node

# Temporary Phase 5 live check: drives real pedal taps through the running
# audio clock and confirms the reward bridge changes the bike's speed.

var conductor
var rewards
var bike

var _applied: Array = []

func _ready() -> void:
	print("=== Phase 5 Live Check ===")
	await get_tree().process_frame

	var main = get_tree().current_scene
	conductor = main.get_node_or_null("MusicConductor")
	rewards = main.get_node_or_null("RhythmRewards")
	bike = main.get_node_or_null("Bike")
	if conductor == null or rewards == null or bike == null:
		print("LIVE FAIL: missing node")
		get_tree().quit(1)
		return

	rewards.debug_print = true
	rewards.speed_reward_applied.connect(_on_speed_reward)

	var now := float(conductor.get_beat_position())
	var base := floorf(now / 16.0) * 16.0
	if now > base + 3.5:
		base += 16.0
	print("LIVE clock start=%.2f base=%.1f speed=%.2f" % [now, base, float(bike.get_speed())])

	var ok := true
	ok = ok and await _tap_at(base + 4.0, "beat 4")
	ok = ok and await _tap_at(base + 5.0, "beat 5")
	ok = ok and await _hold_until(base + 6.0, base + 8.05, "long 6-8")
	ok = ok and await _tap_at(base + 9.0, "beat 9")
	ok = ok and await _hold_until(base + 13.0, base + 14.05, "long 13-14")

	var hits := 0
	var completes := 0
	for e in _applied:
		if String(e.get("result", "")) != "miss":
			hits += 1
			if String(e.get("result", "")) == "complete":
				completes += 1
	var final_speed := float(bike.get_speed())
	var speed_ok := final_speed > 12.0
	print("LIVE non-miss rewards=%d long_completes=%d final_speed=%.2f" % [hits, completes, final_speed])

	ok = ok and hits >= 5 and completes >= 2 and speed_ok
	print("LIVE %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

func _tap_at(beat: float, label: String) -> bool:
	var reached: bool = await _wait_until_beat(beat, 6.0)
	if not reached:
		print("LIVE FAIL: clock did not reach %s (%.2f)" % [label, beat])
		return false
	Input.action_press("pedal")
	await get_tree().create_timer(0.04).timeout
	Input.action_release("pedal")
	await get_tree().create_timer(0.12).timeout
	print("LIVE %s done speed=%.2f" % [label, float(bike.get_speed())])
	return true

func _hold_until(start_beat: float, end_beat: float, label: String) -> bool:
	var reached: bool = await _wait_until_beat(start_beat, 6.0)
	if not reached:
		print("LIVE FAIL: clock did not reach %s start (%.2f)" % [label, start_beat])
		return false
	Input.action_press("pedal")
	var held: bool = await _wait_until_beat(end_beat, 6.0)
	Input.action_release("pedal")
	if not held:
		print("LIVE FAIL: clock did not reach %s end (%.2f)" % [label, end_beat])
		return false
	await get_tree().create_timer(0.12).timeout
	print("LIVE %s done speed=%.2f" % [label, float(bike.get_speed())])
	return true

func _wait_until_beat(target: float, max_seconds: float) -> bool:
	var start := Time.get_ticks_msec()
	while float(conductor.get_beat_position()) < target - 0.02:
		if Time.get_ticks_msec() - start > int(max_seconds * 1000.0):
			return false
		await get_tree().process_frame
	return true

func _on_speed_reward(percent: float, result: String, note_type: String) -> void:
	_applied.append({"percent": percent, "result": result, "note_type": note_type})
