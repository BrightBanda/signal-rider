extends VBoxContainer
class_name NoteInspector

# ---------------------------------------------------------------------------
# Signal Rider — Note Inspector
# ---------------------------------------------------------------------------
# Displays and edits properties of the selected note.
# ---------------------------------------------------------------------------

signal note_updated(note: ChartNote, property: String, old_value: Variant, new_value: Variant)
signal note_delete_requested(note: ChartNote)

@onready var lbl_note_type: Label = $NoteType
@onready var spin_beat: SpinBox = $BeatSpin
@onready var spin_duration: SpinBox = $DurationSpin
@onready var spin_spacing: SpinBox = $SpacingSpin
@onready var btn_delete: Button = $DeleteBtn

var _current_note: ChartNote = null

func _ready() -> void:
	spin_beat.min_value = 0.0
	spin_beat.max_value = 100000.0
	spin_beat.step = 0.01
	spin_beat.value_changed.connect(_on_beat_changed)
	
	spin_duration.min_value = 0.01
	spin_duration.max_value = 100.0
	spin_duration.step = 0.01
	spin_duration.value_changed.connect(_on_duration_changed)
	
	spin_spacing.min_value = 0.01
	spin_spacing.max_value = 10.0
	spin_spacing.step = 0.01
	spin_spacing.value_changed.connect(_on_spacing_changed)
	
	btn_delete.pressed.connect(_on_delete_pressed)
	
	set_note(null)

func set_note(note: ChartNote) -> void:
	_current_note = note
	
	# Use set_value_no_signal so displaying a note never looks like a
	# user edit (which would create spurious undo commands).
	if note == null:
		lbl_note_type.text = "No note selected"
		spin_beat.editable = false
		spin_duration.editable = false
		spin_spacing.editable = false
		spin_beat.set_value_no_signal(0)
		spin_duration.set_value_no_signal(0)
		spin_spacing.set_value_no_signal(0)
		spin_duration.visible = false
		spin_spacing.visible = false
		btn_delete.disabled = true
		return
	
	lbl_note_type.text = "%s Note (ID: %d)" % [note.note_type.capitalize(), note.id]
	spin_beat.editable = true
	spin_beat.set_value_no_signal(note.beat)
	btn_delete.disabled = false
	
	match note.note_type:
		"long":
			spin_duration.visible = true
			spin_spacing.visible = false
			spin_duration.editable = true
			spin_duration.set_value_no_signal(note.duration)
		"double":
			spin_duration.visible = false
			spin_spacing.visible = true
			spin_spacing.editable = true
			spin_spacing.set_value_no_signal(note.spacing)
		_:
			spin_duration.visible = false
			spin_spacing.visible = false

func _on_beat_changed(value: float) -> void:
	if _current_note == null:
		return
	var old = _current_note.beat
	_current_note.beat = value
	# Keep the note ID stable (see ChartEditorState move commands):
	# regenerating it from the beat breaks undo/redo lookups.
	note_updated.emit(_current_note, "beat", old, value)

func _on_duration_changed(value: float) -> void:
	if _current_note == null or _current_note.note_type != "long":
		return
	var old = _current_note.duration
	_current_note.duration = value
	note_updated.emit(_current_note, "duration", old, value)

func _on_spacing_changed(value: float) -> void:
	if _current_note == null or _current_note.note_type != "double":
		return
	var old = _current_note.spacing
	_current_note.spacing = value
	note_updated.emit(_current_note, "spacing", old, value)

func _on_delete_pressed() -> void:
	if _current_note:
		note_delete_requested.emit(_current_note)
		set_note(null)