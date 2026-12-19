class_name SfxPlayer
extends Node

# Plays the SfxBank effects in response to game signals. One node per run; it
# finds the systems it listens to by group/path, so nothing else needs to know
# about it. Voices come from a small pool so overlapping effects never cut off.

const POOL := 8
const BUS := "SFX"

var _voices: Array[AudioStreamPlayer] = []
var _next := 0
var _hold_active := false
var _hold_timer := 0.0
var _hold_step := 0
const HOLD_INTERVAL := 0.16
const HOLD_PITCHES := [1.0, 1.12, 1.26, 1.12]
var _heartbeat_t := 0.0
var _signal_system: Node
var _last_state := ""

func _ready() -> void:
	if AudioServer.get_bus_index(BUS) < 0:
		AudioServer.add_bus()
		var idx := AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, BUS)
		AudioServer.set_bus_send(idx, "Master")
		SettingsStore.apply_audio(get_tree())
	for i in POOL:
		var p := AudioStreamPlayer.new()
		p.bus = BUS
		add_child(p)
		_voices.append(p)
	# Everything below is wired after the scene's own _ready calls.
	_wire.call_deferred()

func play(sfx_name: String, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	var stream := SfxBank.get_stream(sfx_name)
	if stream == null:
		return
	if sfx_name == "note_hit":
		var level := float(SettingsStore.get_value("note_hit_volume"))
		if level <= 0.001:
			return
		volume_db += linear_to_db(level / 0.8)   # 80 % is the authored level
	var p := _voices[_next]
	_next = (_next + 1) % POOL
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.play()

func _wire() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var bike := scene.get_node_or_null("Bike") as Bike
	if bike != null:
		bike.crashed.connect(func(_c: Node) -> void: play("glass_break"))
		bike.jumped.connect(func(_s: float) -> void: play("jump_spring"))
		bike.stunned.connect(func(_s: float) -> void: play("brake_squeal", -6.0))
	var pedal := scene.get_node_or_null("PedalInput")
	if pedal == null and bike != null:
		pedal = bike.get_node_or_null("PedalInput")
	if pedal != null and pedal.has_signal("pedal_pressed"):
		pedal.pedal_pressed.connect(func() -> void: play("pedal_click", -4.0))
	var judge := scene.get_node_or_null("RhythmJudge") as RhythmJudge
	if judge != null:
		judge.note_resolved.connect(_on_note)
		judge.note_hold_started.connect(_on_hold_started)
		judge.tap_ignored.connect(func(_b: float) -> void: play("muffled_click", -2.0))
	_signal_system = scene.get_node_or_null("SignalSystem")
	if _signal_system != null:
		_signal_system.near_miss.connect(func() -> void: play("ching"))
		_signal_system.picked_up.connect(func() -> void: play("pickup_chime", -12.0))
		_signal_system.fragment_collected.connect(func() -> void: play("pickup_chime", -16.0, 1.3))
		_signal_system.died.connect(func() -> void:
			_hold_active = false
			play("death_shatter"))
	var runtime := get_tree().get_first_node_in_group("level_runtime")
	if runtime != null:
		if runtime.wind != null:
			runtime.wind.wind_started.connect(func(_e: LevelEvent) -> void: play("wind_gust", 6.0))
		if runtime.has_signal("event_started"):
			runtime.event_started.connect(func(ev: LevelEvent) -> void:
				if ev.type == "checkpoint":
					play("checkpoint")
	)

func _on_hold_started(_note: Dictionary) -> void:
	_hold_active = true
	_hold_timer = HOLD_INTERVAL
	_hold_step = 0
	play("note_hit")

func _on_note(note: Dictionary, result: String) -> void:
	var is_hold := String(note.get("type", "short")) != "short"
	if is_hold:
		_hold_active = false
	match result:
		"perfect", "good", "early", "late":
			play("note_hit", 0.0 if result == "perfect" else -3.0, 1.0 if result == "perfect" else 0.93)
		"complete":
			play("note_hit", 0.0, 1.5)
			play("cymbal", -10.0)
		"early_release":
			play("record_scratch")

func _process(delta: float) -> void:
	_update_car_passes()
	if _hold_active:
		_hold_timer -= delta
		if _hold_timer <= 0.0:
			_hold_timer += HOLD_INTERVAL
			_hold_step += 1
			play("note_hit", -5.0, HOLD_PITCHES[_hold_step % HOLD_PITCHES.size()])
	# The orb's heartbeat: steady while the signal is critical.
	if _signal_system == null or not _signal_system.has_method("get_state"):
		return
	if _signal_system.get_state() == "critical":
		_heartbeat_t -= delta
		if _heartbeat_t <= 0.0:
			_heartbeat_t = 0.8
			play("heartbeat", -2.0)
	else:
		_heartbeat_t = 0.0

# Oncoming cars and trucks carry their own 3D sound, started a moment before
# they reach the bike so the pass-by peaks as they go past, panning with them.
const PASS_LEAD := 2.4        # seconds before the pass at which the clip starts
var _passing: Dictionary = {}

func _update_car_passes() -> void:
	var runtime := get_tree().get_first_node_in_group("level_runtime")
	var bike := get_tree().current_scene.get_node_or_null("Bike") as Node3D if get_tree().current_scene != null else null
	if runtime == null or bike == null or not ("vehicles" in runtime) or runtime.vehicles == null:
		return
	for body in runtime.vehicles.get_children():
		if not (body is Node3D) or not body.has_meta("closing_speed") or "deer" in String(body.name):
			continue
		var id: int = body.get_instance_id()
		if _passing.has(id):
			continue
		var ahead: float = bike.global_position.z - body.global_position.z   # metres still to go
		if ahead < 0.0:
			continue
		var closing: float = float(body.get_meta("closing_speed"))
		if closing > 0.0 and ahead / closing <= PASS_LEAD:
			_passing[id] = true
			var p := AudioStreamPlayer3D.new()
			p.stream = SfxBank.get_stream("car_pass")
			p.bus = BUS
			p.unit_size = 14.0
			p.max_distance = 90.0
			p.volume_db = 3.0
			body.add_child(p)
			p.play()
			p.finished.connect(p.queue_free)
