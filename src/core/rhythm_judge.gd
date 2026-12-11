extends Node

# ---------------------------------------------------------------------------
# Signal Rider — Rhythm Judge (Phase 3 foundation)
# ---------------------------------------------------------------------------
# Bridges the decoupled PedalInput and MusicConductor:
#   pedal press -> sample the audio clock -> compare with the beat grid.
#
# It does not move the bike and does not render anything. Phase 4's Beat Circle
# and scoring will consume the `MusicConductor.tap_evaluated` result (or call
# the conductor directly). Debug printing is temporary so the timing can be
# felt/tested without visuals.
# ---------------------------------------------------------------------------

## Node path to the MusicConductor (default: sibling in the Main scene).
@export var conductor_path: NodePath = ^"../MusicConductor"

## Node path to the Bike (default: sibling in the Main scene).
@export var bike_path: NodePath = ^"../Bike"

## Print each evaluated tap. Temporary; disable once the Beat Circle exists.
@export var debug_print: bool = true

var conductor
var pedal_input

func _ready() -> void:
	add_to_group("rhythm_judge")
	conductor = get_node_or_null(conductor_path)
	var bike = get_node_or_null(bike_path)
	if bike != null:
		pedal_input = bike.get_node_or_null("PedalInput")

	if pedal_input != null and not pedal_input.pedal_pressed.is_connected(_on_pedal_pressed):
		pedal_input.pedal_pressed.connect(_on_pedal_pressed)
	else:
		push_warning("RhythmJudge: PedalInput not found (pedal input will not be judged).")

	if conductor == null:
		push_warning("RhythmJudge: MusicConductor not found at %s." % conductor_path)

func _on_pedal_pressed() -> void:
	if conductor == null:
		return
	var result: Dictionary = conductor.register_tap()
	if debug_print:
		print("TAP beat=%d offset=%+.1fms %s (window %.0fms)" % [
			int(result.get("beat", -1)),
			float(result.get("offset_ms", 0.0)),
			"HIT" if bool(result.get("hit", false)) else "miss",
			float(result.get("window_ms", 0.0)),
		])
