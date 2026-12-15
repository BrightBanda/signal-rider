extends Node
class_name ChartEditorState

# ---------------------------------------------------------------------------
# Signal Rider — Chart Editor State
# ---------------------------------------------------------------------------
# Manages editor state: undo/redo history, selection, snap settings,
# viewport, and other UI state.
# ---------------------------------------------------------------------------

signal undo_stack_changed(can_undo: bool, can_redo: bool)
signal selection_changed
signal snap_settings_changed
signal viewport_changed
signal dirty_changed(dirty: bool)

# Snap divisions: 1 = whole, 2 = half, 4 = quarter, 8 = eighth, 16 = sixteenth, 0 = free
@export var snap_division: int = 4  # Default to 1/4 notes
@export var snap_enabled: bool = true

# Viewport state (timeline scroll/zoom)
@export var viewport_start_beat: float = 0.0
@export var viewport_beats_visible: float = 32.0  # Beats visible in timeline

# Current chart reference (weak)
var _chart: ChartData = null

# Dirty state tracking
var _dirty: bool = false

# Undo/redo stacks
var _undo_stack: Array[Dictionary] = []
var _redo_stack: Array[Dictionary] = []
const MAX_HISTORY_SIZE: int = 100

func _init(p_chart: ChartData = null) -> void:
	_chart = p_chart
	_dirty = false

## Set the chart being edited
func set_chart(chart: ChartData) -> void:
	_chart = chart
	_clear_history()
	_dirty = false
	dirty_changed.emit(false)

## Get the current chart
func get_chart() -> ChartData:
	return _chart

## Check if chart has unsaved changes
func is_dirty() -> bool:
	return _dirty

## Mark chart as dirty (unsaved changes)
func set_dirty(dirty: bool) -> void:
	if _dirty != dirty:
		_dirty = dirty
		dirty_changed.emit(dirty)

## Mark chart as clean (saved)
func mark_clean() -> void:
	_dirty = false
	dirty_changed.emit(false)

# ---------------------------------------------------------------------------
# Snap Settings
# ---------------------------------------------------------------------------

## Set snap division (0 = free, 1 = whole, 2 = half, 4 = quarter, etc.)
func set_snap_division(division: int) -> void:
	var valid_divisions = [0, 1, 2, 4, 8, 16, 32]
	if division in valid_divisions:
		snap_division = division
		snap_settings_changed.emit()

## Toggle snap enabled
func set_snap_enabled(enabled: bool) -> void:
	snap_enabled = enabled
	snap_settings_changed.emit()

## Snap a beat position to the current grid
func snap_beat(beat: float) -> float:
	if not snap_enabled or snap_division == 0:
		return beat
	
	var grid_size = 1.0 / snap_division
	return round(beat / grid_size) * grid_size

## Get grid size in beats
func get_grid_size() -> float:
	if snap_division == 0:
		return 0.0
	return 1.0 / snap_division

## Get beat positions for grid lines in a range
func get_grid_lines(start_beat: float, end_beat: float, divisions: int = -1) -> Array[float]:
	var div = divisions if divisions > 0 else snap_division
	if div == 0:
		return []
	
	var grid_size = 1.0 / div
	var lines: Array[float] = []
	var first_line = ceil(start_beat / grid_size) * grid_size
	
	var beat = first_line
	var iterations := 0
	while beat <= end_beat and iterations < 100000:
		iterations += 1
		lines.append(beat)
		beat += grid_size
	
	return lines

## Check if a beat is on a bar boundary (for accent lines)
func is_bar_boundary(beat: float) -> bool:
	if _chart == null:
		return false
	var beats_per_bar = _chart.time_signature[0] if _chart.time_signature.size() > 0 else 4
	return abs(fmod(beat, beats_per_bar)) < 0.001 or abs(fmod(beat, beats_per_bar) - beats_per_bar) < 0.001

# ---------------------------------------------------------------------------
# Viewport
# ---------------------------------------------------------------------------

## Set viewport range in beats
func set_viewport(start_beat: float, beats_visible: float) -> void:
	viewport_start_beat = max(0.0, start_beat)
	viewport_beats_visible = max(1.0, beats_visible)
	viewport_changed.emit()

## Scroll viewport by delta beats
func scroll_viewport(delta_beats: float) -> void:
	set_viewport(viewport_start_beat + delta_beats, viewport_beats_visible)

## Zoom viewport around a center beat
func zoom_viewport(zoom_factor: float, center_beat: float = -1.0) -> void:
	if center_beat < 0.0:
		center_beat = viewport_start_beat + viewport_beats_visible * 0.5
	
	var new_visible = viewport_beats_visible * zoom_factor
	new_visible = clamp(new_visible, 0.5, 1024.0)
	
	var ratio = (center_beat - viewport_start_beat) / viewport_beats_visible
	var new_start = center_beat - new_visible * ratio
	
	set_viewport(new_start, new_visible)

## Check if a beat is visible in current viewport
func is_beat_visible(beat: float) -> bool:
	return beat >= viewport_start_beat and beat <= viewport_start_beat + viewport_beats_visible

# ---------------------------------------------------------------------------
# Selection
# ---------------------------------------------------------------------------

## Get currently selected notes
func get_selection() -> Array[ChartNote]:
	if _chart == null:
		return []
	return _chart.get_selected_notes()

## Select a single note (clears others)
func select_note(note: ChartNote, add_to_selection: bool = false) -> void:
	if _chart == null or note == null:
		return
	
	if not add_to_selection:
		_chart.clear_selection()
	
	note.selected = true
	selection_changed.emit()

## Toggle note selection
func toggle_note_selection(note: ChartNote) -> void:
	if _chart == null or note == null:
		return
	
	note.selected = not note.selected
	selection_changed.emit()

## Clear all selection
func clear_selection() -> void:
	if _chart == null:
		return
	_chart.clear_selection()
	selection_changed.emit()

## Select all notes
func select_all() -> void:
	if _chart == null:
		return
	for note in _chart.notes:
		note.selected = true
	selection_changed.emit()

## Select notes in a beat range
func select_range(start_beat: float, end_beat: float, add_to_selection: bool = false) -> void:
	if _chart == null:
		return
	
	if not add_to_selection:
		_chart.clear_selection()
	
	# NOTE: ChartData.select_range() clears the selection itself, so it
	# cannot be used when add_to_selection is true. Select inline instead.
	var start = min(start_beat, end_beat)
	var end = max(start_beat, end_beat)
	for note in _chart.notes:
		if note.beat >= start and note.beat <= end:
			note.selected = true
	selection_changed.emit()

# ---------------------------------------------------------------------------
# Undo/Redo
# ---------------------------------------------------------------------------

## Record a command for undo/redo
## command dict should have: "type", "description", "execute" (callable), "undo" (callable)
func record_command(command: Dictionary) -> void:
	_undo_stack.append(command)
	if _undo_stack.size() > MAX_HISTORY_SIZE:
		_undo_stack.remove_at(0)
	_redo_stack.clear()
	undo_stack_changed.emit(true, false)
	set_dirty(true)

## Undo last command
func undo() -> bool:
	if _undo_stack.is_empty():
		return false
	
	var command = _undo_stack.pop_back()
	if command.has("undo") and command["undo"] is Callable:
		command["undo"].call()
	
	_redo_stack.append(command)
	undo_stack_changed.emit(_undo_stack.size() > 0, true)
	set_dirty(true)
	return true

## Redo last undone command
func redo() -> bool:
	if _redo_stack.is_empty():
		return false
	
	var command = _redo_stack.pop_back()
	if command.has("execute") and command["execute"] is Callable:
		command["execute"].call()
	
	_undo_stack.append(command)
	undo_stack_changed.emit(true, _redo_stack.size() > 0)
	set_dirty(true)
	return true

## Check if can undo
func can_undo() -> bool:
	return _undo_stack.size() > 0

## Check if can redo
func can_redo() -> bool:
	return _redo_stack.size() > 0

## Clear history
func _clear_history() -> void:
	_undo_stack.clear()
	_redo_stack.clear()
	undo_stack_changed.emit(false, false)
	set_dirty(false)

## Create a command for adding a note
## Binds the note itself (not a copy) so the object added to the chart is
## the same object the editor/inspector/timeline hold references to.
## The chart only ever holds one instance per note via this path.
func create_add_note_command(note: ChartNote) -> Dictionary:
	return {
		"type": "add_note",
		"description": "Add %s note at beat %.2f" % [note.note_type, note.beat],
		"execute": _on_execute_add_note.bind(note),
		"undo": _on_undo_add_note.bind(note.id),
		"note_id": note.id,
	}

## Create a command for removing a note
func create_remove_note_command(note: ChartNote) -> Dictionary:
	var note_copy = note.duplicate()
	return {
		"type": "remove_note",
		"description": "Remove %s note at beat %.2f" % [note.note_type, note.beat],
		"execute": _on_execute_remove_note.bind(note_copy),
		"undo": _on_undo_remove_note.bind(note_copy),
		"note_data": note_copy,
		"note_id": note_copy.id,
	}

## Create a command for moving a note
func create_move_note_command(note: ChartNote, old_beat: float, new_beat: float) -> Dictionary:
	return {
		"type": "move_note",
		"description": "Move %s note from beat %.2f to %.2f" % [note.note_type, old_beat, new_beat],
		"execute": _on_execute_move_note.bind(note.id, new_beat),
		"undo": _on_undo_move_note.bind(note.id, old_beat),
		"note_id": note.id,
		"old_beat": old_beat,
		"new_beat": new_beat,
	}

## Create a command for changing note properties
func create_change_note_command(note: ChartNote, old_data: Dictionary, new_data: Dictionary) -> Dictionary:
	return {
		"type": "change_note",
		"description": "Change %s note at beat %.2f" % [note.note_type, note.beat],
		"execute": _on_execute_change_note.bind(note.id, new_data),
		"undo": _on_undo_change_note.bind(note.id, old_data),
		"note_id": note.id,
		"old_data": old_data,
		"new_data": new_data,
	}

# ---------------------------------------------------------------------------
# Command Execution Helpers
# ---------------------------------------------------------------------------

func _on_execute_add_note(note: ChartNote) -> void:
	if _chart:
		_chart.add_note(note)

func _on_undo_add_note(note_id: int) -> void:
	if _chart:
		_chart.remove_note_by_id(note_id)

func _on_execute_remove_note(note_data: ChartNote) -> void:
	if _chart:
		_chart.remove_note_by_id(note_data.id)

func _on_undo_remove_note(note_data: ChartNote) -> void:
	if _chart:
		var note = ChartNote.from_dict(note_data.to_dict())
		_chart.add_note(note)

func _on_execute_move_note(note_id: int, new_beat: float) -> void:
	if _chart:
		var note = _chart.find_note_by_id(note_id)
		if note:
			note.beat = new_beat
			# Keep the note ID stable across moves: undo/redo look the note
			# up by the ID captured when the command was created, so
			# regenerating the ID from the new beat would break undo.
			_chart.sort_notes()

func _on_undo_move_note(note_id: int, old_beat: float) -> void:
	if _chart:
		var note = _chart.find_note_by_id(note_id)
		if note:
			note.beat = old_beat
			_chart.sort_notes()

func _apply_note_dict(note: ChartNote, data: Dictionary) -> void:
	if data.has("beat"):
		note.beat = float(data["beat"])
	if data.has("type"):
		note.note_type = str(data["type"])
	if data.has("duration"):
		note.duration = float(data["duration"])
	if data.has("spacing"):
		note.spacing = float(data["spacing"])
	_chart.sort_notes()

func _on_execute_change_note(note_id: int, new_data: Dictionary) -> void:
	if _chart:
		var note = _chart.find_note_by_id(note_id)
		if note:
			_apply_note_dict(note, new_data)

func _on_undo_change_note(note_id: int, old_data: Dictionary) -> void:
	if _chart:
		var note = _chart.find_note_by_id(note_id)
		if note:
			_apply_note_dict(note, old_data)