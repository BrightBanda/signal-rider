class_name GameManager
extends Node

# ---------------------------------------------------------------------------
# Signal Rider — Game Manager (Phases 1–6)
# ---------------------------------------------------------------------------
# Owns high-level scene state. Phase 6 adds the Signal Orb / run-end flow;
# later phases will grow run structure, segments and scoring here.
# ---------------------------------------------------------------------------

signal game_over(stats: Dictionary)
signal restart_requested
signal main_menu_requested

@onready var bike: CharacterBody3D = _find_bike()

var signal_system: Node = null
var music: AudioStreamPlayer = null
var rewards: Node = null

var _game_over: bool = false
var _run_start_time: float = 0.0

func _find_bike() -> CharacterBody3D:
	var b = get_node("../Bike")
	if b:
		return b as CharacterBody3D
	# Fallback: search the tree
	var found = get_tree().get_first_node_in_group("bike")
	if found:
		return found as CharacterBody3D
	return null

func _ready() -> void:
	signal_system = get_node_or_null("../SignalSystem")
	# Fallback: find by group if node path fails (e.g., scene recovery)
	if signal_system == null:
		signal_system = get_tree().get_first_node_in_group("signal_system")
	
	music = get_node_or_null("../MusicConductor") as AudioStreamPlayer
	if music == null:
		music = get_tree().get_first_node_in_group("music_conductor") as AudioStreamPlayer
	
	rewards = get_node_or_null("../RhythmRewards")

	var hud = get_node_or_null("../HUD")
	if hud != null:
		if hud.has_signal("retry_requested"):
			hud.retry_requested.connect(restart)
		if hud.has_signal("main_menu_requested"):
			hud.main_menu_requested.connect(go_to_main_menu)
	
	if signal_system != null and signal_system.has_signal("died"):
		signal_system.died.connect(_on_signal_died)
	else:
		push_warning("GameManager: SignalSystem not found; run-end flow is inactive.")
	
	_run_start_time = Time.get_ticks_msec() / 1000.0

	print("Signal Rider — Phases 1–7: Bicycle + Rhythm + Signal Orb")
	print("Controls: A/D = change lane, P = pedal stroke on the beat (hold for long notes), R = restart")
	print("Track test: 1 = flat, 2 = downhill, 3 = uphill")

	if bike:
		if bike.has_method("get_speed"):
			print("Bike speed: %f" % bike.get_speed())
	else:
		print("WARNING: Bike node not found — GameManager cannot reference it.")

func _process(_delta: float) -> void:
	# Phase 6 owns the Signal Orb; run flow stays here for later phases.
	pass

func _on_signal_died() -> void:
	if _game_over:
		return
	_game_over = true
	
	var run_time = Time.get_ticks_msec() / 1000.0 - _run_start_time
	
	# Collect stats
	var stats = {
		"score": 0,
		"max_combo": 0,
		"accuracy": 0.0,
		"signal_collected": 0,
		"signal_total": 0,
		"distance": 0.0,
		"time": run_time,
	}
	
	if rewards != null:
		if rewards.has_method("get_score"):
			stats["score"] = rewards.get_score()
		if rewards.has_method("get_max_combo"):
			stats["max_combo"] = rewards.get_max_combo()
		if rewards.has_method("get_accuracy"):
			stats["accuracy"] = rewards.get_accuracy()
	
	if signal_system != null:
		if signal_system.has_method("get_collected_count"):
			stats["signal_collected"] = signal_system.get_collected_count()
		if signal_system.has_method("get_total_count"):
			stats["signal_total"] = signal_system.get_total_count()
	
	if bike != null:
		if bike.has_method("get_distance"):
			stats["distance"] = bike.get_distance()
	
	print("SIGNAL LOST — run ended.")
	
	if bike != null:
		bike.set_physics_process(false)
	if music != null and music.has_method("stop"):
		music.stop()
	
	game_over.emit(stats)

func is_game_over() -> bool:
	return _game_over

func restart() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()

func go_to_main_menu() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file("res://src/ui/menus/main_menu.tscn")
