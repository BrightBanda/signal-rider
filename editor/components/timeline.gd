extends Control
class_name Timeline

# ---------------------------------------------------------------------------
# Signal Rider — Timeline
# ---------------------------------------------------------------------------
# Main timeline canvas: draws waveform, beat grid, notes, playhead.
# Handles mouse interaction for note creation, selection, dragging, resizing.
# ---------------------------------------------------------------------------

signal note_created(beat: float, note_type: String)
signal note_moved(note: ChartNote, old_beat: float, new_beat: float)
signal note_deleted(note: ChartNote)
signal note_selected(note: ChartNote)
signal range_selected(start_beat: float, end_beat: float, additive: bool)
signal note_resized(note: ChartNote, old_duration: float, new_duration: float)
signal selection_changed
signal seek_requested(position_sec: float)
signal viewport_changed(start_beat: float, beats_visible: float)

# Colors
const COLOR_BG = Color(0.09, 0.10, 0.12, 1.0)
const COLOR_WAVEFORM = Color(0.3, 0.6, 1.0, 0.55)
const COLOR_WAVEFORM_CENTER = Color(0.2, 0.22, 0.28, 1.0)
const COLOR_BEAT_LINE = Color(0.4, 0.4, 0.5, 0.35)
const COLOR_BAR_LINE = Color(0.62, 0.65, 0.75, 0.65)
const COLOR_PLAYHEAD = Color(1.0, 0.3, 0.3, 1.0)
const COLOR_NOTE_SHORT = Color(0.3, 1.0, 0.5, 1.0)
const COLOR_NOTE_LONG = Color(1.0, 0.8, 0.2, 1.0)
const COLOR_NOTE_DOUBLE = Color(1.0, 0.4, 0.6, 1.0)
const COLOR_NOTE_SELECTED = Color(1.0, 1.0, 1.0, 1.0)
const COLOR_SELECTION_BOX = Color(0.3, 0.6, 1.0, 0.22)
const COLOR_SELECTION_BORDER = Color(0.3, 0.6, 1.0, 0.9)
const COLOR_RULER_BG = Color(0.06, 0.07, 0.09, 1.0)
const COLOR_RULER_TEXT = Color(0.7, 0.72, 0.8, 1.0)
const COLOR_RULER_TICK = Color(0.4, 0.42, 0.5, 1.0)
const COLOR_NOTE_ROW = Color(0.13, 0.15, 0.19, 1.0)
const COLOR_SECTION_TEXT = Color(0.45, 0.5, 0.6, 1.0)

# Layout
const RULER_HEIGHT: float = 30.0
const WAVE_Y: float = 38.0
const WAVE_HEIGHT: float = 50.0
const NOTE_HEIGHT: float = 26.0
const MIN_NOTE_WIDTH: float = 10.0
const RESIZE_HANDLE_WIDTH: float = 8.0

# One row per note type keeps long notes from hiding short or double notes
# that share the same beat range.
const NOTE_ROW_Y: Dictionary = {
	"short": 100.0,
	"long": 130.0,
	"double": 160.0,
}

# State
var _chart: ChartData = null
var _waveform_data: WaveformData = null
var _playhead_position_sec: float = 0.0
var _playing: bool = false
var _duration_sec: float = 0.0

# Viewport (in beats)
var _viewport_start_beat: float = 0.0
var _viewport_beats_visible: float = 32.0

# Snap settings
var _snap_enabled: bool = true
var _snap_division: int = 4

# Tool: "select", "short", "long", "double"
var tool_mode: String = "short"

# Interaction
var _dragging_note: ChartNote = null
var _drag_start_beat: float = 0.0
var _resizing_note: ChartNote = null
var _resize_start_duration: float = 0.0
var _selecting: bool = false
var _selection_start_beat: float = 0.0
var _selection_current_beat: float = 0.0
var _selection_additive: bool = false
var _hovered_note: ChartNote = null
var _mouse_beat: float = 0.0

# Smooth playhead interpolation
var _playhead_target_sec: float = 0.0
var _playhead_smooth_speed: float = 10.0  # interpolation speed

# Pan
var _panning: bool = false
var _pan_start_x: float = 0.0
var _pan_start_viewport: float = 0.0

func _ready() -> void:
	set_process(true)
	mouse_filter = MOUSE_FILTER_STOP
	focus_mode = FOCUS_CLICK
	mouse_default_cursor_shape = CURSOR_CROSS

func _process(_delta: float) -> void:
	# Smoothly interpolate the playhead during playback.
	if _playing:
		var diff = _playhead_target_sec - _playhead_position_sec
		if abs(diff) > 0.001:
			_playhead_position_sec += diff * min(_delta * _playhead_smooth_speed, 1.0)
			queue_redraw()
		_auto_scroll_to_playhead()
	elif _playhead_position_sec != _playhead_target_sec:
		_playhead_position_sec = _playhead_target_sec
		queue_redraw()

func _auto_scroll_to_playhead() -> void:
	if _chart == null or _duration_sec <= 0.0:
		return
	var beat = _time_to_beat(_playhead_position_sec)
	var left_edge = _viewport_start_beat + 1.0
	var right_edge = _viewport_start_beat + _viewport_beats_visible - 2.0
	if beat > right_edge:
		_viewport_start_beat = max(0.0, beat - _viewport_beats_visible * 0.2)
		viewport_changed.emit(_viewport_start_beat, _viewport_beats_visible)
	elif beat < left_edge and _viewport_start_beat > 0.0:
		_viewport_start_beat = max(0.0, beat - _viewport_beats_visible * 0.5)
		viewport_changed.emit(_viewport_start_beat, _viewport_beats_visible)

func _gui_input(event: InputEvent) -> void:
	# Mouse coordinates must be local to this Control. Use _gui_input rather
	# than _unhandled_input so clicks land on the correct beat.
	if event is InputEventMouseButton:
		_handle_mouse_button(event)
		accept_event()
	elif event is InputEventMouseMotion:
		_handle_mouse_motion(event)
		accept_event()
	elif event is InputEventPanGesture:
		_handle_pan_gesture(event)
		accept_event()
	elif event is InputEventMagnifyGesture:
		_handle_zoom_gesture(event)
		accept_event()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		_handle_key(event)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func set_chart(chart: ChartData) -> void:
	var had_chart = _chart != null
	_chart = chart
	if chart != null:
		_duration_sec = chart.song_length_sec
		# Start with a comfortable edit window instead of squeezing the whole
		# song into the viewport.
		if not had_chart:
			_viewport_start_beat = 0.0
			_viewport_beats_visible = 32.0
	queue_redraw()

func reset_view() -> void:
	_viewport_start_beat = 0.0
	_viewport_beats_visible = 32.0
	queue_redraw()

func set_waveform_data(data: WaveformData) -> void:
	_waveform_data = data
	queue_redraw()

func set_playhead_position(position_sec: float) -> void:
	_playhead_target_sec = position_sec
	if not _playing:
		_playhead_position_sec = position_sec
	queue_redraw()

func set_playing(playing: bool) -> void:
	_playing = playing

func set_duration(duration_sec: float) -> void:
	_duration_sec = duration_sec
	queue_redraw()

func set_viewport(start_beat: float, beats_visible: float) -> void:
	_viewport_start_beat = max(0.0, start_beat)
	_viewport_beats_visible = clampf(beats_visible, 1.0, 4096.0)
	queue_redraw()

func set_snap_settings(enabled: bool, division: int) -> void:
	_snap_enabled = enabled
	_snap_division = clampi(division, 0, 32)
	queue_redraw()

func set_tool_mode(mode: String) -> void:
	if mode not in ["select", "short", "long", "double"]:
		return
	tool_mode = mode
	mouse_default_cursor_shape = CURSOR_ARROW if mode == "select" else CURSOR_CROSS
	queue_redraw()

func zoom_in() -> void:
	_apply_zoom(0.75)

func zoom_out() -> void:
	_apply_zoom(1.33)

func _apply_zoom(zoom_factor: float) -> void:
	var center_beat = _viewport_start_beat + _viewport_beats_visible * 0.5
	var new_visible = _viewport_beats_visible * zoom_factor
	new_visible = clampf(new_visible, 1.0, 4096.0)
	var ratio = (center_beat - _viewport_start_beat) / _viewport_beats_visible
	var new_start = center_beat - new_visible * ratio
	_viewport_start_beat = max(0.0, new_start)
	_viewport_beats_visible = new_visible
	queue_redraw()
	viewport_changed.emit(_viewport_start_beat, _viewport_beats_visible)

func set_selection(_notes: Array[ChartNote]) -> void:
	# Selection lives in ChartEditorState; the note flags are authoritative.
	queue_redraw()

func add_note(_note: ChartNote) -> void:
	queue_redraw()

func remove_note(_note: ChartNote) -> void:
	queue_redraw()

func update_note(_note: ChartNote) -> void:
	queue_redraw()

func get_playhead_position() -> float:
	return _playhead_position_sec

func get_playhead_beat() -> float:
	return _time_to_beat(_playhead_position_sec)

# ---------------------------------------------------------------------------
# Coordinate Conversion
# ---------------------------------------------------------------------------

func _beat_to_x(beat: float) -> float:
	if size.x <= 0.0 or _viewport_beats_visible <= 0.0:
		return 0.0
	var relative = beat - _viewport_start_beat
	return relative / _viewport_beats_visible * size.x

func _x_to_beat(x: float) -> float:
	if size.x <= 0.0:
		return _viewport_start_beat
	return _viewport_start_beat + (x / size.x) * _viewport_beats_visible

func _time_to_beat(time_sec: float) -> float:
	if _chart == null or _chart.bpm <= 0.0:
		return 0.0
	return (time_sec - _chart.offset_sec) * _chart.bpm / 60.0

func _beat_to_time(beat: float) -> float:
	if _chart == null or _chart.bpm <= 0.0:
		return 0.0
	return beat * 60.0 / _chart.bpm + _chart.offset_sec

func _snap_beat_value(beat: float) -> float:
	if _snap_enabled and _snap_division > 0:
		var grid = 1.0 / _snap_division
		return round(beat / grid) * grid
	return beat

func _grid_size() -> float:
	if _snap_enabled and _snap_division > 0:
		return 1.0 / _snap_division
	return 0.0

func _note_row_y(note: ChartNote) -> float:
	return float(NOTE_ROW_Y.get(note.note_type, NOTE_ROW_Y["short"]))

func _get_note_rect(note: ChartNote) -> Rect2:
	var x = _beat_to_x(note.beat)
	var y = _note_row_y(note)
	var width = MIN_NOTE_WIDTH
	if note.note_type == "long" and note.duration > 0.0:
		var end_x = _beat_to_x(note.get_end_beat())
		width = max(MIN_NOTE_WIDTH, end_x - x)
	elif note.note_type == "double":
		var second_x = _beat_to_x(note.get_second_beat())
		width = max(MIN_NOTE_WIDTH, second_x - x + MIN_NOTE_WIDTH)
	return Rect2(x, y, width, NOTE_HEIGHT)

func _get_note_hit_rects(note: ChartNote) -> Array[Rect2]:
	var rects: Array[Rect2] = []
	var y = _note_row_y(note)
	if note.note_type == "double":
		var first_x = _beat_to_x(note.beat)
		var second_x = _beat_to_x(note.get_second_beat())
		rects.append(Rect2(first_x, y, MIN_NOTE_WIDTH, NOTE_HEIGHT))
		rects.append(Rect2(second_x, y, MIN_NOTE_WIDTH, NOTE_HEIGHT))
	else:
		rects.append(_get_note_rect(note))
	return rects

func _get_note_at_position(x: float, y: float) -> ChartNote:
	if _chart == null:
		return null
	for i in range(_chart.notes.size() - 1, -1, -1):
		var note = _chart.notes[i]
		for rect in _get_note_hit_rects(note):
			if rect.grow(4.0).has_point(Vector2(x, y)):
				return note
	return null

func _is_resize_handle(note: ChartNote, pos: Vector2) -> bool:
	if note.note_type != "long":
		return false
	var rect = _get_note_rect(note)
	return absf(pos.x - rect.end.x) <= RESIZE_HANDLE_WIDTH and pos.y >= rect.position.y - 4.0 and pos.y <= rect.end.y + 4.0

# ---------------------------------------------------------------------------
# Input Handling
# ---------------------------------------------------------------------------

func _handle_mouse_button(event: InputEventMouseButton) -> void:
	var pos = event.position

	if event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_on_left_press(pos, event)
		else:
			_on_left_release(pos)
	elif event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed:
			_on_right_press(pos)
	elif event.button_index == MOUSE_BUTTON_MIDDLE:
		if event.pressed:
			_panning = true
			_pan_start_x = pos.x
			_pan_start_viewport = _viewport_start_beat
		else:
			_panning = false
	elif event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		if not event.pressed:
			return
		if event.ctrl_pressed:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				zoom_in()
			else:
				zoom_out()
			return
		var scroll_amount = 2.0
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			scroll_amount = -scroll_amount
		_viewport_start_beat = max(0.0, _viewport_start_beat + scroll_amount)
		queue_redraw()
		viewport_changed.emit(_viewport_start_beat, _viewport_beats_visible)

func _on_left_press(pos: Vector2, event: InputEventMouseButton) -> void:
	if pos.y < RULER_HEIGHT:
		seek_requested.emit(_beat_to_time(maxf(0.0, _x_to_beat(pos.x))))
		return

	var note = _get_note_at_position(pos.x, pos.y)
	if note:
		note_selected.emit(note)
		if _is_resize_handle(note, pos):
			_resizing_note = note
			_resize_start_duration = note.duration
		else:
			_dragging_note = note
			_drag_start_beat = note.beat
		return

	# Empty space: Shift-drag always box-selects. The Select tool also
	# box-selects, while the add tools create a note on click.
	if tool_mode == "select" or event.shift_pressed:
		_selecting = true
		_selection_start_beat = maxf(0.0, _x_to_beat(pos.x))
		_selection_current_beat = _selection_start_beat
		_selection_additive = event.shift_pressed
		queue_redraw()
	else:
		var click_beat = maxf(0.0, _x_to_beat(pos.x))
		note_created.emit(click_beat, tool_mode)

func _on_left_release(pos: Vector2) -> void:
	if _dragging_note:
		var new_beat = maxf(0.0, _snap_beat_value(_x_to_beat(pos.x)))
		_dragging_note.beat = new_beat
		if abs(new_beat - _drag_start_beat) > 0.001:
			note_moved.emit(_dragging_note, _drag_start_beat, new_beat)
		_dragging_note = null
	elif _resizing_note:
		var end_beat = maxf(0.0, _snap_beat_value(_x_to_beat(pos.x)))
		var min_duration = _grid_size() if _grid_size() > 0.0 else 0.05
		var new_duration = maxf(min_duration, end_beat - _resizing_note.beat)
		_resizing_note.duration = new_duration
		if abs(new_duration - _resize_start_duration) > 0.001:
			note_resized.emit(_resizing_note, _resize_start_duration, new_duration)
		_resizing_note = null
	elif _selecting:
		_selecting = false
		_selection_current_beat = maxf(0.0, _x_to_beat(pos.x))
		var min_width = _grid_size() * 0.5 if _grid_size() > 0.0 else 0.05
		if abs(_selection_current_beat - _selection_start_beat) <= min_width:
			range_selected.emit(_selection_start_beat, _selection_start_beat, _selection_additive)
		else:
			range_selected.emit(_selection_start_beat, _selection_current_beat, _selection_additive)
	queue_redraw()

func _on_right_press(pos: Vector2) -> void:
	var note = _get_note_at_position(pos.x, pos.y)
	if note:
		note_deleted.emit(note)

func _handle_mouse_motion(event: InputEventMouseMotion) -> void:
	var pos = event.position
	_mouse_beat = _x_to_beat(pos.x)

	if _panning:
		if size.x <= 0.0:
			return
		var delta_x = pos.x - _pan_start_x
		var delta_beats = -delta_x / size.x * _viewport_beats_visible
		_viewport_start_beat = max(0.0, _pan_start_viewport + delta_beats)
		queue_redraw()
		viewport_changed.emit(_viewport_start_beat, _viewport_beats_visible)
	elif _dragging_note:
		_dragging_note.beat = maxf(0.0, _snap_beat_value(_x_to_beat(pos.x)))
		queue_redraw()
	elif _resizing_note:
		var end_beat = maxf(0.0, _snap_beat_value(_x_to_beat(pos.x)))
		var min_duration = _grid_size() if _grid_size() > 0.0 else 0.05
		_resizing_note.duration = maxf(min_duration, end_beat - _resizing_note.beat)
		queue_redraw()
	elif _selecting:
		_selection_current_beat = maxf(0.0, _x_to_beat(pos.x))
		queue_redraw()
	else:
		var new_hover = _get_note_at_position(pos.x, pos.y)
		if new_hover != _hovered_note:
			_hovered_note = new_hover
			queue_redraw()
		if _hovered_note != null and _is_resize_handle(_hovered_note, pos):
			mouse_default_cursor_shape = CURSOR_HSIZE
		elif tool_mode == "select":
			mouse_default_cursor_shape = CURSOR_ARROW
		else:
			mouse_default_cursor_shape = CURSOR_CROSS

func _handle_key(event: InputEventKey) -> void:
	if not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_ESCAPE:
			_cancel_interaction()
		KEY_EQUAL, KEY_KP_ADD:
			zoom_in()
		KEY_MINUS, KEY_KP_SUBTRACT:
			zoom_out()
		KEY_HOME:
			reset_view()

func _cancel_interaction() -> void:
	if _dragging_note:
		_dragging_note.beat = _drag_start_beat
	if _resizing_note:
		_resizing_note.duration = _resize_start_duration
	_dragging_note = null
	_resizing_note = null
	_selecting = false
	queue_redraw()

func _handle_pan_gesture(event: InputEventPanGesture) -> void:
	if size.x <= 0.0:
		return
	var delta_beats = -event.delta.x / size.x * _viewport_beats_visible
	_viewport_start_beat = max(0.0, _viewport_start_beat + delta_beats)
	queue_redraw()
	viewport_changed.emit(_viewport_start_beat, _viewport_beats_visible)

func _handle_zoom_gesture(event: InputEventMagnifyGesture) -> void:
	if event.factor <= 0.0:
		return
	var zoom_factor = 1.0 / event.factor
	var mouse_beat = _x_to_beat(event.position.x)

	var new_visible = _viewport_beats_visible * zoom_factor
	new_visible = clampf(new_visible, 1.0, 4096.0)

	var ratio = (mouse_beat - _viewport_start_beat) / _viewport_beats_visible
	var new_start = mouse_beat - new_visible * ratio

	_viewport_start_beat = max(0.0, new_start)
	_viewport_beats_visible = new_visible
	queue_redraw()
	viewport_changed.emit(_viewport_start_beat, _viewport_beats_visible)

# ---------------------------------------------------------------------------
# Drawing
# ---------------------------------------------------------------------------

func _draw() -> void:
	_draw_background()
	_draw_waveform()
	_draw_beat_grid()
	_draw_ruler()
	_draw_notes()
	_draw_playhead()
	_draw_selection_box()
	_draw_hover_info()

func _draw_background() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), COLOR_BG)
	draw_rect(Rect2(0, 0, size.x, RULER_HEIGHT), COLOR_RULER_BG)
	draw_rect(Rect2(0, WAVE_Y, size.x, WAVE_HEIGHT), Color(0.11, 0.13, 0.17, 1.0))
	var font = get_theme_font("font", "Label")
	draw_string(font, Vector2(6, WAVE_Y + 10), "WAVEFORM", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, COLOR_SECTION_TEXT)
	draw_string(font, Vector2(6, 96), "NOTES", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, COLOR_SECTION_TEXT)
	for type_name in NOTE_ROW_Y.keys():
		var y = float(NOTE_ROW_Y[type_name])
		draw_rect(Rect2(0, y - 5.0, size.x, NOTE_HEIGHT + 10.0), COLOR_NOTE_ROW)
		draw_string(font, Vector2(6, y + NOTE_HEIGHT - 8.0), String(type_name).to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 8, COLOR_SECTION_TEXT)

func _draw_waveform() -> void:
	if _waveform_data == null or _waveform_data.peaks.is_empty():
		return

	var peaks = _waveform_data.peaks
	var window_size = _waveform_data.window_size_sec
	if window_size <= 0.0:
		return
	var center_y = WAVE_Y + WAVE_HEIGHT * 0.5
	var max_height = WAVE_HEIGHT * 0.42

	var start_time = _beat_to_time(_viewport_start_beat)
	var end_time = _beat_to_time(_viewport_start_beat + _viewport_beats_visible)

	var start_idx = max(0, int(start_time / window_size))
	var end_idx = min(peaks.size() - 1, int(end_time / window_size) + 1)

	if start_idx >= end_idx:
		return

	var points: Array[Vector2] = []
	var points_mirror: Array[Vector2] = []

	for i in range(start_idx, end_idx + 1):
		var time = i * window_size
		var beat = _time_to_beat(time)
		var x = _beat_to_x(beat)
		if x < 0 or x > size.x:
			continue
		var peak = peaks[i]
		var h = peak * max_height
		points.append(Vector2(x, center_y - h))
		points_mirror.append(Vector2(x, center_y + h))

	if points.size() >= 2:
		var poly_points = points.duplicate()
		for i in range(points_mirror.size() - 1, -1, -1):
			poly_points.append(points_mirror[i])
		draw_polygon(poly_points, [COLOR_WAVEFORM])
	draw_line(Vector2(0, center_y), Vector2(size.x, center_y), COLOR_WAVEFORM_CENTER, 1.0)

func _sanitized_beats_per_bar() -> int:
	if _chart == null or not (_chart.time_signature is Array) or _chart.time_signature.size() == 0:
		return 4
	var value: int = int(_chart.time_signature[0])
	return value if value > 0 else 4

func _draw_beat_grid() -> void:
	if _chart == null:
		return

	var beats_per_bar: int = _sanitized_beats_per_bar()
	var grid_size := 1.0
	if _snap_enabled and _snap_division > 0:
		var snap_size = 1.0 / _snap_division
		var pixels_per_beat = size.x / maxf(_viewport_beats_visible, 0.001)
		# Show subdivisions only when they are readable; otherwise fall back
		# to half-beats or whole beats so the grid never becomes noise.
		if snap_size * pixels_per_beat >= 9.0:
			grid_size = snap_size
		elif 0.5 * pixels_per_beat >= 9.0:
			grid_size = 0.5
		else:
			grid_size = 1.0
	var start_beat = floor(_viewport_start_beat / grid_size) * grid_size
	var beat = start_beat

	var iterations := 0
	while beat <= _viewport_start_beat + _viewport_beats_visible and iterations < 100000:
		iterations += 1
		var x = _beat_to_x(beat)
		if x >= 0 and x <= size.x:
			var is_bar = abs(fmod(beat, beats_per_bar)) < 0.001
			var color = COLOR_BAR_LINE if is_bar else COLOR_BEAT_LINE
			var width = 2.0 if is_bar else 1.0
			draw_line(Vector2(x, RULER_HEIGHT), Vector2(x, size.y), color, width)
		beat += grid_size

func _draw_ruler() -> void:
	if _chart == null:
		return

	var beats_per_bar: int = _sanitized_beats_per_bar()
	var font = get_theme_font("font", "Label")
	var font_size = 12

	var start_bar = floor(_viewport_start_beat / beats_per_bar) * beats_per_bar
	var beat = start_bar

	var iterations := 0
	while beat <= _viewport_start_beat + _viewport_beats_visible and iterations < 100000:
		iterations += 1
		var x = _beat_to_x(beat)
		if x >= 0 and x <= size.x:
			var bar_num = int(beat / beats_per_bar) + 1
			draw_string(font, Vector2(x + 4, RULER_HEIGHT - 4), "%d" % bar_num, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, COLOR_RULER_TEXT)
			for i in range(1, beats_per_bar):
				var sub_beat = beat + i
				if sub_beat > _viewport_start_beat + _viewport_beats_visible:
					break
				var sub_x = _beat_to_x(sub_beat)
				if sub_x >= 0 and sub_x <= size.x:
					draw_line(Vector2(sub_x, RULER_HEIGHT - 8), Vector2(sub_x, RULER_HEIGHT), COLOR_RULER_TICK, 1.0)
		beat += beats_per_bar

	var start_sec = _beat_to_time(_viewport_start_beat)
	var end_sec = _beat_to_time(_viewport_start_beat + _viewport_beats_visible)
	var sec_per_tick = 1.0
	if _viewport_beats_visible > 64:
		sec_per_tick = 5.0
	elif _viewport_beats_visible > 32:
		sec_per_tick = 2.0

	var start_tick = ceil(start_sec / sec_per_tick) * sec_per_tick
	var sec = start_tick
	var sec_iterations := 0
	while sec <= end_sec and sec_iterations < 100000:
		sec_iterations += 1
		var beat_pos = _time_to_beat(sec)
		var x = _beat_to_x(beat_pos)
		if x >= 0 and x <= size.x:
			draw_line(Vector2(x, 0), Vector2(x, 8), COLOR_RULER_TICK, 1.0)
			draw_string(font, Vector2(x + 2, 18), "%.1fs" % sec, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, COLOR_RULER_TEXT)
		sec += sec_per_tick

func _draw_notes() -> void:
	if _chart == null:
		return

	for note in _chart.notes:
		var rect = _get_note_rect(note)
		if rect.end.x < 0 or rect.position.x > size.x:
			continue

		var color: Color
		match note.note_type:
			"short": color = COLOR_NOTE_SHORT
			"long": color = COLOR_NOTE_LONG
			"double": color = COLOR_NOTE_DOUBLE
			_: color = COLOR_NOTE_SHORT

		if note.selected:
			color = COLOR_NOTE_SELECTED
		elif note == _hovered_note:
			color = color.lerp(COLOR_NOTE_SELECTED, 0.3)

		if note.note_type == "long":
			_draw_long_note(rect, color, note)
		elif note.note_type == "double":
			_draw_double_note(rect, color, note)
		else:
			_draw_short_note(rect, color, note)

		if note.selected:
			draw_rect(rect.grow(2.0), COLOR_SELECTION_BORDER, false, 2.0)

func _draw_short_note(rect: Rect2, color: Color, _note: ChartNote) -> void:
	var points = [
		Vector2(rect.position.x + rect.size.x * 0.5, rect.position.y),
		Vector2(rect.position.x, rect.position.y + rect.size.y),
		Vector2(rect.position.x + rect.size.x, rect.position.y + rect.size.y),
	]
	draw_polygon(points, [color])
	var outline_color = color.darkened(0.3)
	draw_polyline(points, outline_color, 1.0)
	draw_line(points[2], points[0], outline_color, 1.0)

func _draw_long_note(rect: Rect2, color: Color, note: ChartNote) -> void:
	draw_rect(rect, color)
	draw_rect(rect, color.darkened(0.3), false, 1.0)
	# Resize grip at the tail.
	draw_rect(Rect2(rect.end.x - 4.0, rect.position.y, 4.0, rect.size.y), color.lightened(0.35), false, 1.0)
	if rect.size.x > 40:
		var font = get_theme_font("font", "Label")
		var text = "%.1f" % note.duration
		draw_string(font, rect.position + Vector2(4, rect.size.y * 0.5 + 4), text, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 8, 11, Color(0, 0, 0, 0.8))

func _draw_double_note(rect: Rect2, color: Color, note: ChartNote) -> void:
	var first_x = _beat_to_x(note.beat)
	var second_x = _beat_to_x(note.get_second_beat())
	# The bounding rect covers both taps; draw two independent triangles so
	# the spacing value is visible on the timeline.
	var first_rect = Rect2(first_x, rect.position.y, MIN_NOTE_WIDTH, rect.size.y)
	var second_rect = Rect2(second_x, rect.position.y, MIN_NOTE_WIDTH, rect.size.y)
	draw_line(Vector2(first_x + MIN_NOTE_WIDTH * 0.5, rect.position.y + rect.size.y * 0.5), Vector2(second_x + MIN_NOTE_WIDTH * 0.5, rect.position.y + rect.size.y * 0.5), color.darkened(0.2), 2.0)
	_draw_short_note(first_rect, color, note)
	_draw_short_note(second_rect, color, note)

func _draw_playhead() -> void:
	if _duration_sec <= 0.0:
		return

	var playhead_beat = _time_to_beat(_playhead_position_sec)
	var x = _beat_to_x(playhead_beat)

	if x >= 0 and x <= size.x:
		draw_line(Vector2(x, 0), Vector2(x, size.y), COLOR_PLAYHEAD, 2.0)
		var tri_size = 8.0
		var tri_points = [
			Vector2(x, 0),
			Vector2(x - tri_size * 0.5, tri_size),
			Vector2(x + tri_size * 0.5, tri_size),
		]
		draw_polygon(tri_points, [COLOR_PLAYHEAD])

func _draw_selection_box() -> void:
	if not _selecting:
		return

	var start_x = _beat_to_x(_selection_start_beat)
	var end_x_pos = _beat_to_x(_selection_current_beat)
	var rect = Rect2(
		Vector2(min(start_x, end_x_pos), RULER_HEIGHT),
		Vector2(abs(end_x_pos - start_x), size.y - RULER_HEIGHT)
	)
	draw_rect(rect, COLOR_SELECTION_BOX)
	draw_rect(rect, COLOR_SELECTION_BORDER, false, 1.0)

func _draw_hover_info() -> void:
	if _hovered_note == null:
		return

	var rect = _get_note_rect(_hovered_note)
	var font = get_theme_font("font", "Label")
	var text = "%s @ %.2f" % [_hovered_note.note_type.capitalize(), _hovered_note.beat]
	if _hovered_note.note_type == "long":
		text += " (%.1f beats)" % _hovered_note.duration
	elif _hovered_note.note_type == "double":
		text += " (%.2f spacing)" % _hovered_note.spacing

	var text_size = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11)
	var tooltip_rect = Rect2(rect.position.x, rect.position.y - 26, text_size.x + 8, 20)
	tooltip_rect.position.x = clampf(tooltip_rect.position.x, 0, maxf(0.0, size.x - tooltip_rect.size.x))

	draw_rect(tooltip_rect, Color(0, 0, 0, 0.85))
	draw_string(font, tooltip_rect.position + Vector2(4, 14), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 1, 1))
