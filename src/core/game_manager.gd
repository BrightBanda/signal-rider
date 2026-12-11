class_name GameManager
extends Node

# ---------------------------------------------------------------------------
# Signal Rider — Game Manager (Phase 1 placeholder)
# ---------------------------------------------------------------------------
# Manages high-level game state and scene setup. In Phase 1 this is minimal;
# it will grow to handle run structure, segments, scoring, and win/lose flow
# in Phases 6-9.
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
	print("Signal Rider — Phase 1: Bicycle Movement & Steering")
	print("Controls: A/D = steer, P = pedal (Phase 2), Space = jump (Phase 2), R = restart")

	if bike:
		if bike.has_method("get_speed"):
			print("Bike speed: %f" % bike.get_speed())
	else:
		print("WARNING: Bike node not found — GameManager cannot reference it.")

func _process(_delta: float) -> void:
	# Placeholder for future game-state management.
	pass
