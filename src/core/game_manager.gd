class_name GameManager
extends Node

# ---------------------------------------------------------------------------
# Signal Rider — Game Manager (Phases 1–6)
# ---------------------------------------------------------------------------
# Owns high-level scene state. Phase 6 adds the Signal Orb / run-end flow;
# later phases will grow run structure, segments and scoring here.
# ---------------------------------------------------------------------------

@onready var bike: CharacterBody3D = _find_bike()

var signal_system: Node = null
var game_over_label: Label = null
var music: AudioStreamPlayer = null

var _game_over: bool = false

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
	game_over_label = get_node_or_null("../HUD/GameOverLabel") as Label
	music = get_node_or_null("../MusicConductor") as AudioStreamPlayer
	if music == null:
		music = get_tree().get_first_node_in_group("music_conductor") as AudioStreamPlayer

	if signal_system != null and signal_system.has_signal("died"):
		signal_system.died.connect(_on_signal_died)
	else:
		push_warning("GameManager: SignalSystem not found; run-end flow is inactive.")

	if game_over_label != null:
		game_over_label.visible = false

	print("Signal Rider — Phases 1–6: Bicycle + Rhythm + Signal Orb")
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
	print("SIGNAL LOST — run ended. Press R to restart.")
	if bike != null:
		bike.set_physics_process(false)
	if music != null and music.has_method("stop"):
		music.stop()
	if game_over_label != null:
		game_over_label.visible = true

func is_game_over() -> bool:
	return _game_over
