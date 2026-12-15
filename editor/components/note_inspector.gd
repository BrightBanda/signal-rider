extends VBoxContainer
class_name NoteInspector

# ---------------------------------------------------------------------------
# Signal Rider — Note Inspector
# ---------------------------------------------------------------------------
# Displays and edits properties of the selected note.
# ---------------------------------------------------------------------------

signal note_updated(note: ChartNote, property: String, old_value: Variant, new_value: Variant)
signal note_delete_requested(note: ChartNote)

const NOTE_TYPES: Array[String] = ["short", "long", "double"]

@onready var lbl_note_type: Label = $NoteType
@onready var type_row: HBoxContainer = $TypeRow
@onready var type_option: OptionButton = $TypeRow/TypeOption
@onready var lbl_beat: Label = $BeatLabel
@onready var spin_beat: SpinBox = $BeatSpin
@onready var lbl_duration: Label = $DurationLabel
@onready var spin_duration: SpinBox = $DurationSpin
@onready var lbl_spacing: Label = $SpacingLabel
@onready var spin_spacing: SpinBox = $SpacingSpin
@onready var btn_delete: Button = $DeleteBtn

var _current_note: ChartNote = null

func _ready() -> void:
	type_option.clear()
	for type_name in NOTE_TYPES:
		type_option.add_item(type_name.capitalize())
	type_option.item_selected.connect(_on_type_selected)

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
		type_option.disabled = true
		spin_beat.editable = false
		spin_duration.editable = false
		spin_spacing.editable = false
		spin_beat.set_value_no_signal(0)
		spin_duration.set_value_no_signal(0)
		spin_spacing.set_value_no_signal(0)
		_show_fields(false, "")
		return

	lbl_note_type.text = "%s Note (ID: %d)" % [note.note_type.capitalize(), note.id]
	type_option.disabled = false
	var type_index := NOTE_TYPES.find(note.note_type)
	type_option.select(type_index if type_index >= 0 else 0)

	spin_beat.editable = true
	spin_beat.set_value_no_signal(note.beat)
	_show_fields(true, note.note_type)

	match note.note_type:
		"long":
			spin_duration.editable = true
			spin_duration.set_value_no_signal(note.duration)
		"double":
			spin_spacing.editable = true
			spin_spacing.set_value_no_signal(note.spacing)

func set_multi_selection(count: int) -> void:
	_current_note = null
	lbl_note_type.text = "%d notes selected" % count
	type_option.disabled = true
	spin_beat.editable = false
	spin_duration.editable = false
	spin_spacing.editable = false
	_show_fields(false, "")

func _show_fields(has_note: bool, note_type: String) -> void:
	type_row.visible = has_note
	lbl_beat.visible = has_note
	spin_beat.visible = has_note
	lbl_duration.visible = has_note and note_type == "long"
	spin_duration.visible = has_note and note_type == "long"
	lbl_spacing.visible = has_note and note_type == "double"
	spin_spacing.visible = has_note and note_type == "double"
	btn_delete.visible = has_note

func _on_type_selected(index: int) -> void:
	if _current_note == null:
		return
	var new_type := NOTE_TYPES[clampi(index, 0, NOTE_TYPES.size() - 1)]
	var old_type := _current_note.note_type
	if new_type == old_type:
		return

	_current_note.note_type = new_type
	if new_type == "long" and _current_note.duration <= 0.0:
		_current_note.duration = 2.0
	if new_type == "double" and _current_note.spacing <= 0.0:
		_current_note.spacing = 0.5
	note_updated.emit(_current_note, "type", old_type, new_type)
	set_note(_current_note)

func _on_beat_changed(value: float) -> void:
	if _current_note == null:
		return
	var old = _current_note.beat
	if is_equal_approx(old, value):
		return
	_current_note.beat = value
	# Keep the note ID stable (see ChartEditorState move commands):
	# regenerating it from the beat breaks undo/redo lookups.
	note_updated.emit(_current_note, "beat", old, value)

func _on_duration_changed(value: float) -> void:
	if _current_note == null or _current_note.note_type != "long":
		return
	var old = _current_note.duration
	if is_equal_approx(old, value):
		return
	_current_note.duration = value
	note_updated.emit(_current_note, "duration", old, value)

func _on_spacing_changed(value: float) -> void:
	if _current_note == null or _current_note.note_type != "double":
		return
	var old = _current_note.spacing
	if is_equal_approx(old, value):
		return
	_current_note.spacing = value
	note_updated.emit(_current_note, "spacing", old, value)

func _on_delete_pressed() -> void:
	if _current_note:
		note_delete_requested.emit(_current_note)
		set_note(null)
