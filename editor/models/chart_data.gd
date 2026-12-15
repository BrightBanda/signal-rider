extends Resource
class_name ChartData

# ---------------------------------------------------------------------------
# Signal Rider — Chart Data Model
# ---------------------------------------------------------------------------
# Complete chart metadata and note collection. Serializes to/from JSON.
# Linear (non-repeating) chart structure with absolute beat positions.
# ---------------------------------------------------------------------------

## Chart format version (increment when schema changes)
@export var version: int = 1

## Referenced audio file (project-relative path)
@export var song_path: String = ""

## Song duration in seconds (for timeline scaling)
@export var song_length_sec: float = 0.0

## Song duration in beats (derived from BPM and length, or manual)
@export var song_length_beats: float = 0.0

## Beats per minute
@export var bpm: float = 120.0

## Time signature [numerator, denominator]
@export var time_signature: Array = [4, 4]

## Audio offset in seconds (compensates for lead-in silence)
@export var offset_sec: float = 0.0

## Clip: the part of the song that is played. clip_end_sec == 0 means "until
## the song ends". Notes outside the clip are kept but not played.
@export var clip_start_sec: float = 0.0
@export var clip_end_sec: float = 0.0

## All notes in the chart, sorted by beat position
var notes: Array[ChartNote] = []

## Chart author/editor metadata
@export var author: String = ""
@export var created_timestamp: int = 0
@export var modified_timestamp: int = 0

func _init() -> void:
	notes = []
	var now = Time.get_unix_time_from_system()
	created_timestamp = now
	modified_timestamp = now

## Add a note and keep the array sorted by beat
func add_note(note: ChartNote) -> void:
	ensure_unique_note_id(note)
	notes.append(note)
	sort_notes()
	modified_timestamp = Time.get_unix_time_from_system()

## Ensure a note's ID does not collide with another note in the chart.
## IDs are derived from beat position, so two notes at the same beat
## would otherwise share an ID and break undo/redo lookups.
func ensure_unique_note_id(note: ChartNote) -> void:
	if note == null:
		return
	var existing = find_note_by_id(note.id)
	while existing != null and existing != note:
		note.id += 1
		existing = find_note_by_id(note.id)

## Remove a note by reference
func remove_note(note: ChartNote) -> bool:
	var idx = notes.find(note)
	if idx != -1:
		notes.remove_at(idx)
		modified_timestamp = Time.get_unix_time_from_system()
		return true
	return false

## Remove a note by ID
func remove_note_by_id(note_id: int) -> bool:
	for i in notes.size():
		if notes[i].id == note_id:
			notes.remove_at(i)
			modified_timestamp = Time.get_unix_time_from_system()
			return true
	return false

## Find a note by ID
func find_note_by_id(note_id: int) -> ChartNote:
	for note in notes:
		if note.id == note_id:
			return note
	return null

## Find notes at or near a beat position
func find_notes_at_beat(p_beat: float, p_tolerance: float = 0.05) -> Array[ChartNote]:
	var result: Array[ChartNote] = []
	for note in notes:
		if note.contains_beat(p_beat, p_tolerance):
			result.append(note)
	return result

## Sort notes by beat position (and type for consistent ordering)
func sort_notes() -> void:
	notes.sort_custom(Callable(self, "_compare_notes"))

func _compare_notes(a: ChartNote, b: ChartNote) -> bool:
	# Array.sort_custom expects a bool comparator (true if a sorts before b),
	# not a qsort-style int. Returning -1/1/0 ints here meant sorting never
	# actually ordered anything.
	if a.beat != b.beat:
		return a.beat < b.beat
	# Same beat: sort by type priority (short < long < double)
	var type_order = {"short": 0, "long": 1, "double": 2}
	var a_order: int = int(type_order.get(a.note_type, 99))
	var b_order: int = int(type_order.get(b.note_type, 99))
	return a_order < b_order

## Get all selected notes
func get_selected_notes() -> Array[ChartNote]:
	var result: Array[ChartNote] = []
	for note in notes:
		if note.selected:
			result.append(note)
	return result

## Clear selection on all notes
func clear_selection() -> void:
	for note in notes:
		note.selected = false

## Select notes in a beat range
func select_range(start_beat: float, end_beat: float) -> void:
	clear_selection()
	var start = min(start_beat, end_beat)
	var end = max(start_beat, end_beat)
	for note in notes:
		if note.beat >= start and note.beat <= end:
			note.selected = true

## Convert to dictionary for JSON serialization
func to_dict() -> Dictionary:
	var notes_data: Array = []
	for note in notes:
		notes_data.append(note.to_dict())
	
	return {
		"version": version,
		"song": song_path.get_file(),  # Just filename, not full path
		"song_path": song_path,         # Full path for loading
		"song_length_sec": song_length_sec,
		"song_length_beats": song_length_beats,
		"bpm": bpm,
		"time_signature": time_signature,
		"offset_sec": offset_sec,
		"clip_start_sec": clip_start_sec,
		"clip_end_sec": clip_end_sec,
		"notes": notes_data,
		"author": author,
		"created_timestamp": created_timestamp,
		"modified_timestamp": modified_timestamp,
	}

## Create from dictionary (JSON deserialization)
static func from_dict(d: Dictionary) -> ChartData:
	var chart = ChartData.new()
	chart.version = int(d.get("version", 1))
	chart.song_path = str(d.get("song_path", d.get("song", "")))
	chart.song_length_sec = float(d.get("song_length_sec", 0.0))
	chart.song_length_beats = float(d.get("song_length_beats", 0.0))
	chart.bpm = float(d.get("bpm", 120.0))
	var ts = d.get("time_signature", [4, 4])
	chart.time_signature = ts if ts is Array else [4, 4]
	chart.offset_sec = float(d.get("offset_sec", 0.0))
	chart.clip_start_sec = maxf(float(d.get("clip_start_sec", 0.0)), 0.0)
	chart.clip_end_sec = maxf(float(d.get("clip_end_sec", 0.0)), 0.0)
	chart.author = str(d.get("author", ""))
	chart.created_timestamp = int(d.get("created_timestamp", 0))
	chart.modified_timestamp = int(d.get("modified_timestamp", 0))
	
	chart.notes.clear()
	var notes_data = d.get("notes", [])
	if notes_data is Array:
		for note_data in notes_data:
			if note_data is Dictionary:
				var note = ChartNote.from_dict(note_data)
				chart.notes.append(note)
	
	chart.sort_notes()
	return chart

## Validate chart data integrity
func validate() -> Array[String]:
	var errors: Array[String] = []
	
	if song_path.is_empty():
		errors.append("Missing song path")
	
	if bpm <= 0.0:
		errors.append("Invalid BPM: must be > 0")
	
	if not (time_signature is Array) or time_signature.size() != 2 or int(time_signature[0]) <= 0 or int(time_signature[1]) <= 0:
		errors.append("Invalid time signature")
	
	if clip_end_sec > 0.0 and clip_end_sec <= clip_start_sec + 0.5:
		errors.append("Clip end must be at least 0.5s after the clip start")

	# Check for duplicate IDs
	var seen_ids: Dictionary = {}
	for note in notes:
		if seen_ids.has(note.id):
			errors.append("Duplicate note ID: %d" % note.id)
		seen_ids[note.id] = true
		
		# Validate note-specific fields
		if note.note_type == "long" and note.duration <= 0.0:
			errors.append("Long note at beat %.2f has invalid duration: %.2f" % [note.beat, note.duration])
		if note.note_type == "double" and note.spacing <= 0.0:
			errors.append("Double note at beat %.2f has invalid spacing: %.2f" % [note.beat, note.spacing])
	
	return errors

## End of the played section in seconds (the song end when no clip end is set).
func get_clip_end_sec() -> float:
	if clip_end_sec > clip_start_sec:
		return clip_end_sec
	return song_length_sec

func has_clip() -> bool:
	return clip_start_sec > 0.001 or (clip_end_sec > 0.0 and clip_end_sec < song_length_sec - 0.001)

## Calculate song_length_beats from BPM and song_length_sec
func update_song_length_beats() -> void:
	if bpm > 0.0 and song_length_sec > 0.0:
		song_length_beats = song_length_sec * bpm / 60.0

## Duplicate the chart (deep copy)
func duplicate_chart() -> ChartData:
	var chart = ChartData.from_dict(to_dict())
	return chart