class_name GameManager
extends Node

# ---------------------------------------------------------------------------
# Signal Rider — Game Manager (placeholder through Phase 5)
# ---------------------------------------------------------------------------
# Manages high-level game state and scene setup. Through Phase 5 this is
# minimal; it will grow to own the Signal Orb and then run structure, segments,
# scoring, and win/lose flow in Phases 6-9.
# ---------------------------------------------------------------------------

@onready var bike: CharacterBody3D = _find_bike()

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
	print("Signal Rider — Phases 1–5: Bicycle + Rhythm + Speed Rewards")
	print("Controls: A/D = steer, P = pedal stroke on the beat (hold for long notes), R = restart")
	print("Track test: 1 = flat, 2 = downhill, 3 = uphill")

	if bike:
		if bike.has_method("get_speed"):
			print("Bike speed: %f" % bike.get_speed())
	else:
		print("WARNING: Bike node not found — GameManager cannot reference it.")

func _process(_delta: float) -> void:
	# Placeholder for future game-state management.
	pass
