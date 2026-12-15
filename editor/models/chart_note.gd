extends RefCounted
class_name ChartNote

# ---------------------------------------------------------------------------
# Signal Rider — Chart Note Model
# ---------------------------------------------------------------------------
# Represents a single note in a chart. Uses beat-based positioning for
# BPM independence. IDs are deterministic hashes of beat position.
# ---------------------------------------------------------------------------

## Note type: "short", "long", "double"
@export var note_type: String = "short"

## Absolute beat position in the song (not wrapped)
@export var beat: float = 0.0

## Duration in beats (for long notes)
@export var duration: float = 0.0

## Spacing in beats between the two taps (for double notes)
@export var spacing: float = 0.5

## Deterministic ID based on beat position: round(beat * 1000)
@export var id: int = 0

## Whether this note is currently selected in the editor
var selected: bool = false

func _init(p_beat: float = 0.0, p_type: String = "short", p_duration: float = 0.0, p_spacing: float = 0.5) -> void:
	beat = p_beat
	note_type = p_type
	duration = p_duration
	spacing = p_spacing
	id = _generate_id(beat)
	selected = false

func _generate_id(p_beat: float) -> int:
	return int(round(p_beat * 1000.0))

## Create a copy of this note
func duplicate() -> ChartNote:
	var note = ChartNote.new(beat, note_type, duration, spacing)
	# Preserve the ID exactly: the constructor regenerates it from the beat,
	# which loses uniquified IDs (same-beat notes) and breaks the remove/
	# undo commands that look notes up by ID.
	note.id = id
	note.selected = selected
	return note

## Convert to dictionary for JSON serialization
func to_dict() -> Dictionary:
	var d: Dictionary = {
		"id": id,
		"beat": beat,
		"type": note_type,
	}
	if note_type == "long" and duration > 0.0:
		d["duration"] = duration
	if note_type == "double" and spacing > 0.0:
		d["spacing"] = spacing
	return d

## Create from dictionary (JSON deserialization)
static func from_dict(d: Dictionary) -> ChartNote:
	var note = ChartNote.new()
	note.id = d.get("id", _generate_id_static(d.get("beat", 0.0)))
	note.beat = d.get("beat", 0.0)
	note.note_type = d.get("type", "short")
	note.duration = d.get("duration", 0.0)
	note.spacing = d.get("spacing", 0.5)
	return note

static func _generate_id_static(p_beat: float) -> int:
	return int(round(p_beat * 1000.0))

## Get the end beat position (for long notes)
func get_end_beat() -> float:
	if note_type == "long":
		return beat + duration
	return beat

## Get the second tap beat (for double notes)
func get_second_beat() -> float:
	if note_type == "double":
		return beat + spacing
	return beat

## Check if a beat position is within this note's range (for selection)
func contains_beat(p_beat: float, p_tolerance: float = 0.05) -> bool:
	if note_type == "long":
		return p_beat >= beat - p_tolerance and p_beat <= get_end_beat() + p_tolerance
	elif note_type == "double":
		return abs(p_beat - beat) <= p_tolerance or abs(p_beat - get_second_beat()) <= p_tolerance
	else:
		return abs(p_beat - beat) <= p_tolerance