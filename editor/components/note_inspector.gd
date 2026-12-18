extends VBoxContainer
class_name NoteInspector

# ---------------------------------------------------------------------------
# Signal Rider — Note Inspector
# ---------------------------------------------------------------------------
# Edits the selected note (beat, type, length) and hosts the snap controls.
# ---------------------------------------------------------------------------

signal note_updated(note: ChartNote, property: String, old_value: Variant, new_value: Variant)
signal duplicate_requested
signal delete_requested
signal snap_toggled(enabled: bool)
signal grid_division_selected(division: int)

const NOTE_TYPES: Array[String] = ["short", "long", "double"]
const GRID_DIVISIONS: Array[int] = [1, 2, 4, 8, 16, 32, 0]
const GRID_LABELS: Array[String] = ["1/1", "1/2", "1/4", "1/8", "1/16", "1/32", "Free"]
# Same colours the timeline draws with (long = the Beat Circle's gold).
const TYPE_COLORS: Dictionary = {
	"short": Color(0.38, 0.93, 1.0),
	"long": Color(1.0, 0.78, 0.34),
	"double": Color(0.38, 0.93, 1.0),
}

@onready var swatch: ColorRect = $TitleRow/Swatch
@onready var lbl_note_type: Label = $TitleRow/NoteType
@onready var fields: VBoxContainer = $Fields
@onready var spin_beat: SpinBox = $Fields/BeatSpin
@onready var edit_time: LineEdit = $Fields/TimeEdit
@onready var type_option: OptionButton = $Fields/TypeOption
@onready var lbl_duration: Label = $Fields/DurationLabel
@onready var spin_duration: SpinBox = $Fields/DurationSpin
@onready var lbl_spacing: Label = $Fields/SpacingLabel
@onready var spin_spacing: SpinBox = $Fields/SpacingSpin
@onready var btn_duplicate: Button = $DuplicateBtn
@onready var btn_delete: Button = $DeleteBtn
@onready var snap_check: CheckButton = $SnapRow/SnapCheck
@onready var snap_option: OptionButton = $GridRow/GridOption

var _current_note: ChartNote = null
var _chart: ChartData = null


func _ready() -> void:
	type_option.clear()
	for type_name in NOTE_TYPES:
		type_option.add_item("%s" % type_name.capitalize())
	type_option.item_selected.connect(_on_type_selected)

	spin_beat.min_value = 0.0
	spin_beat.max_value = 100000.0
	spin_beat.step = 0.001
	spin_beat.value_changed.connect(_on_beat_changed)

	spin_duration.min_value = 0.05
	spin_duration.max_value = 64.0
	spin_duration.step = 0.01
	spin_duration.suffix = "beats"
	spin_duration.value_changed.connect(_on_duration_changed)

	spin_spacing.min_value = 0.05
	spin_spacing.max_value = 16.0
	spin_spacing.step = 0.01
	spin_spacing.suffix = "beats"
	spin_spacing.value_changed.connect(_on_spacing_changed)

	edit_time.editable = false

	btn_duplicate.pressed.connect(duplicate_requested.emit)
	btn_delete.pressed.connect(delete_requested.emit)

	snap_option.clear()
	for i in GRID_DIVISIONS.size():
		snap_option.add_item(GRID_LABELS[i], GRID_DIVISIONS[i])
	snap_check.toggled.connect(snap_toggled.emit)
	snap_option.item_selected.connect(func(i: int): grid_division_selected.emit(snap_option.get_item_id(i)))
	set_note(null)


func set_chart(chart: ChartData) -> void:
	_chart = chart


func sync_snap(enabled: bool, division: int) -> void:
	snap_check.set_pressed_no_signal(enabled)
	for i in snap_option.item_count:
		if snap_option.get_item_id(i) == division:
			snap_option.select(i)
			return


func set_note(note: ChartNote) -> void:
	_current_note = note
	# set_value_no_signal: showing a note must never look like a user edit.
	if note == null:
		lbl_note_type.text = "No note selected"
		swatch.color = Color(0.32, 0.25, 0.38)
		fields.visible = false
		btn_duplicate.disabled = true
		btn_delete.disabled = true
		return

	fields.visible = true
	btn_duplicate.disabled = false
	btn_delete.disabled = false
	swatch.color = TYPE_COLORS.get(note.note_type, TYPE_COLORS["short"])
	lbl_note_type.text = "%s Note" % note.note_type.capitalize()
	var type_index := NOTE_TYPES.find(note.note_type)
	type_option.select(type_index if type_index >= 0 else 0)
	spin_beat.set_value_no_signal(note.beat)
	edit_time.text = _format_time(_beat_to_time(note.beat))
	lbl_duration.visible = note.note_type == "long"
	spin_duration.visible = note.note_type == "long"
	lbl_spacing.visible = note.note_type == "double"
	spin_spacing.visible = note.note_type == "double"
	if note.note_type == "long":
		spin_duration.set_value_no_signal(note.duration)
	elif note.note_type == "double":
		spin_spacing.set_value_no_signal(note.spacing)


func set_multi_selection(count: int) -> void:
	_current_note = null
	lbl_note_type.text = "%d notes selected" % count
	swatch.color = Color(0.74, 0.66, 0.80)
	fields.visible = false
	btn_duplicate.disabled = false
	btn_delete.disabled = false


func _beat_to_time(beat: float) -> float:
	if _chart == null or _chart.bpm <= 0.0:
		return 0.0
	return beat * 60.0 / _chart.bpm + _chart.offset_sec


func _format_time(sec: float) -> String:
	var ms := int(roundf(maxf(sec, 0.0) * 1000.0))
	return "%d:%02d.%03d" % [ms / 60000, (ms / 1000) % 60, ms % 1000]


func _on_type_selected(index: int) -> void:
	if _current_note == null:
		return
	var new_type := NOTE_TYPES[clampi(index, 0, NOTE_TYPES.size() - 1)]
	var old_type := _current_note.note_type
	if new_type == old_type:
		return
	_current_note.note_type = new_type
	if new_type == "long" and _current_note.duration <= 0.0:
		_current_note.duration = 1.0
	if new_type == "double" and _current_note.spacing <= 0.0:
		_current_note.spacing = 0.5
	note_updated.emit(_current_note, "type", old_type, new_type)
	set_note(_current_note)


func _on_beat_changed(value: float) -> void:
	if _current_note == null:
		return
	var old := _current_note.beat
	if is_equal_approx(old, value):
		return
	_current_note.beat = value
	note_updated.emit(_current_note, "beat", old, value)


func _on_duration_changed(value: float) -> void:
	if _current_note == null or _current_note.note_type != "long":
		return
	var old := _current_note.duration
	if is_equal_approx(old, value):
		return
	_current_note.duration = value
	note_updated.emit(_current_note, "duration", old, value)


func _on_spacing_changed(value: float) -> void:
	if _current_note == null or _current_note.note_type != "double":
		return
	var old := _current_note.spacing
	if is_equal_approx(old, value):
		return
	_current_note.spacing = value
	note_updated.emit(_current_note, "spacing", old, value)
