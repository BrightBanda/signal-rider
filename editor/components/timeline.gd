extends Control
class_name Timeline

# ---------------------------------------------------------------------------
# Signal Rider — Timeline
# ---------------------------------------------------------------------------
# Main timeline canvas: draws waveform, beat grid, notes, playhead.
# Handles mouse interaction for note creation, selection, dragging.
# ---------------------------------------------------------------------------

signal note_created(beat: float, note_type: String)
signal note_moved(note: ChartNote, old_beat: float, new_beat: float)
signal note_deleted(note: ChartNote)
signal note_selected(note: ChartNote)
signal selection_changed
signal seek_requested(position_sec: float)
signal viewport_changed(start_beat: float, beats_visible: float)

# Colors
const COLOR_BG = Color(0.12, 0.12, 0.14, 1.0)
const COLOR_WAVEFORM = Color(0.3, 0.6, 1.0, 0.7)
const COLOR_WAVEFORM_CENTER = Color(0.2, 0.2, 0.25, 1.0)
const COLOR_BEAT_LINE = Color(0.4, 0.4, 0.5, 0.5)
const COLOR_BAR_LINE = Color(0.6, 0.6, 0.7, 0.8)
const COLOR_PLAYHEAD = Color(1.0, 0.3, 0.3, 1.0)
const COLOR_NOTE_SHORT = Color(0.3, 1.0, 0.5, 1.0)
const COLOR_NOTE_LONG = Color(1.0, 0.8, 0.2, 1.0)
const COLOR_NOTE_DOUBLE = Color(1.0, 0.4, 0.6, 1.0)
const COLOR_NOTE_SELECTED = Color(1.0, 1.0, 1.0, 1.0)
const COLOR_SELECTION_BOX = Color(0.3, 0.6, 1.0, 0.3)
const COLOR_SELECTION_BORDER = Color(0.3, 0.6, 1.0, 0.8)
const COLOR_RULER_BG = Color(0.08, 0.08, 0.1, 1.0)
const COLOR_RULER_TEXT = Color(0.7, 0.7, 0.75, 1.0)
const COLOR_RULER_TICK = Color(0.4, 0.4, 0.45, 1.0)

# Note rendering
const NOTE_HEIGHT: float = 24.0
const NOTE_Y_OFFSET: float = 60.0  # Space for ruler
const MIN_NOTE_WIDTH: float = 8.0

# Ruler
const RULER_HEIGHT: float = 40.0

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

# Interaction
var _dragging_note: ChartNote = null
var _drag_start_beat: float = 0.0
var _drag_start_mouse_x: float = 0.0
var _selecting: bool = false
var _selection_start_beat: float = 0.0
var _selection_start_x: float = 0.0
var _hovered_note: ChartNote = null
var _mouse_beat: float = 0.0

# Default note type for mouse placement on empty space
var default_note_type: String = "short"

# Smooth playhead interpolation
var _playhead_target_sec: float = 0.0
var _playhead_smooth_speed: float = 10.0  # beats per second interpolation speed

# Zoom/pan
var _panning: bool = false
var _pan_start_x: float = 0.0
var _pan_start_viewport: float = 0.0

func _ready() -> void:
	set_process(true)
	set_process_unhandled_input(true)
	mouse_filter = MOUSE_FILTER_STOP

func _process(_delta: float) -> void:
	# Smoothly interpolate playhead during playback
	if _playing:
		var diff = _playhead_target_sec - _playhead_position_sec
		if abs(diff) > 0.001:
			_playhead_position_sec += diff * min(_delta * _playhead_smooth_speed, 1.0)
			queue_redraw()
	elif _playhead_position_sec != _playhead_target_sec:
		_playhead_position_sec = _playhead_target_sec
		queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		_handle_mouse_button(event)
	elif event is InputEventMouseMotion:
		_handle_mouse_motion(event)
	elif event is InputEventKey:
		_handle_key(event)
	elif event is InputEventPanGesture:
		_handle_pan_gesture(event)
	elif event is InputEventMagnifyGesture:
		_handle_zoom_gesture(event)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func set_chart(chart: ChartData) -> void:
	_chart = chart
	if chart:
		_viewport_start_beat = 0.0
		_viewport_beats_visible = clampf(maxf(32.0, chart.song_length_beats), 32.0, 4096.0)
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

func set_viewport(start_beat: float, beats_visible: float) -> void:
	_viewport_start_beat = max(0.0, start_beat)
	_viewport_beats_visible = clampf(beats_visible, 1.0, 4096.0)
	queue_redraw()

func set_snap_settings(enabled: bool, division: int) -> void:
	_snap_enabled = enabled
	_snap_division = clampi(division, 0, 32)
	queue_redraw()

func set_default_note_type(note_type: String) -> void:
	default_note_type = note_type

func zoom_in() -> void:
	_apply_zoom(0.75)

func zoom_out() -> void:
	_apply_zoom(1.33)

func _apply_zoom(zoom_factor: float) -> void:
	var center_beat = _viewport_start_beat + _viewport_beats_visible * 0.5
	var new_visible = _viewport_beats_visible * zoom_factor
	new_visible = clamp(new_visible, 0.5, 1024.0)
	var ratio = (center_beat - _viewport_start_beat) / _viewport_beats_visible
	var new_start = center_beat - new_visible * ratio
	_viewport_start_beat = max(0.0, new_start)
	_viewport_beats_visible = new_visible
	queue_redraw()
	viewport_changed.emit(_viewport_start_beat, _viewport_beats_visible)

func set_selection(notes: Array[ChartNote]) -> void:
	# Selection is managed by ChartEditorState, just redraw
	queue_redraw()

func add_note(note: ChartNote) -> void:
	queue_redraw()

func remove_note(note: ChartNote) -> void:
	queue_redraw()

func update_note(note: ChartNote) -> void:
	queue_redraw()

func get_playhead_position() -> float:
	return _playhead_position_sec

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

func _get_note_rect(note: ChartNote) -> Rect2:
	var x = _beat_to_x(note.beat)
	var y = NOTE_Y_OFFSET
	var width = MIN_NOTE_WIDTH
	
	if note.note_type == "long" and note.duration > 0.0:
		var end_x = _beat_to_x(note.beat + note.duration)
		width = max(MIN_NOTE_WIDTH, end_x - x)
	elif note.note_type == "double":
		# Double notes show as two short marks
		width = MIN_NOTE_WIDTH * 2.5
	
	return Rect2(x, y, width, NOTE_HEIGHT)

func _get_note_at_position(x: float, y: float) -> ChartNote:
	if _chart == null:
		return null
	
	# Check in reverse order (top-most first)
	for i in range(_chart.notes.size() - 1, -1, -1):
		var note = _chart.notes[i]
		var rect = _get_note_rect(note)
		# Expand hitbox slightly for easier selection
		var hit_rect = rect.grow(4.0)
		if hit_rect.has_point(Vector2(x, y)):
			return note
	return null

# ---------------------------------------------------------------------------
# Input Handling
# ---------------------------------------------------------------------------

func _handle_mouse_button(event: InputEventMouseButton) -> void:
	var pos = event.position
	
	if event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_on_left_press(pos)
		else:
			_on_left_release(pos)
	elif event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed:
			_on_right_press(pos)
		else:
			_on_right_release(pos)
	elif event.button_index == MOUSE_BUTTON_MIDDLE:
		if event.pressed:
			_panning = true
			_pan_start_x = pos.x
			_pan_start_viewport = _viewport_start_beat
		else:
			_panning = false
	elif event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		# Horizontal scroll with mouse wheel (Shift+wheel for horizontal)
		if not event.pressed:
			return
		var scroll_amount = 2.0  # beats per wheel tick
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			scroll_amount = -scroll_amount
		_viewport_start_beat = max(0.0, _viewport_start_beat + scroll_amount)
		queue_redraw()
		viewport_changed.emit(_viewport_start_beat, _viewport_beats_visible)

func _on_left_press(pos: Vector2) -> void:
	var note = _get_note_at_position(pos.x, pos.y)
	
	if note:
		# Start dragging note
		_dragging_note = note
		_drag_start_beat = note.beat
		_drag_start_mouse_x = pos.x
		note_selected.emit(note)
	elif pos.y < RULER_HEIGHT:
		# Click on ruler - seek
		var seek_beat = _x_to_beat(pos.x)
		var seek_time = _beat_to_time(seek_beat)
		seek_requested.emit(seek_time)
	else:
		# Click on empty timeline space - create a note
		if _chart:
			var click_beat = _x_to_beat(pos.x)
			click_beat = max(0.0, click_beat)
			note_created.emit(click_beat, default_note_type)

func _on_left_release(pos: Vector2) -> void:
	if _dragging_note:
		var new_beat = _x_to_beat(pos.x)
		if _snap_enabled and _snap_division > 0:
			var grid = 1.0 / _snap_division
			new_beat = round(new_beat / grid) * grid
		new_beat = max(0.0, new_beat)
		
		if abs(new_beat - _drag_start_beat) > 0.001:
			note_moved.emit(_dragging_note, _drag_start_beat, new_beat)
		
		_dragging_note = null
	
	queue_redraw()

func _on_right_press(pos: Vector2) -> void:
	var note = _get_note_at_position(pos.x, pos.y)
	if note:
		note_deleted.emit(note)

func _on_right_release(pos: Vector2) -> void:
	pass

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
		# Continuous drag update - emit move with current snapped position
		var current_beat = _x_to_beat(pos.x)
		if _snap_enabled and _snap_division > 0:
			var grid = 1.0 / _snap_division
			current_beat = round(current_beat / grid) * grid
		current_beat = max(0.0, current_beat)
		
		if abs(current_beat - _drag_start_beat) > 0.001:
			note_moved.emit(_dragging_note, _drag_start_beat, current_beat)
			_drag_start_beat = current_beat  # Update start for next delta
		
		queue_redraw()
	elif _selecting:
		queue_redraw()
	else:
		# Update hover
		var new_hover = _get_note_at_position(pos.x, pos.y)
		if new_hover != _hovered_note:
			_hovered_note = new_hover
			queue_redraw()

func _handle_key(event: InputEventKey) -> void:
	if event.pressed:
		if event.keycode == KEY_ESCAPE:
			_dragging_note = null
			_selecting = false
			queue_redraw()
		elif event.keycode == KEY_EQUAL or event.keycode == KEY_KP_ADD:
			zoom_in()
		elif event.keycode == KEY_MINUS or event.keycode == KEY_KP_SUBTRACT:
			zoom_out()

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
	new_visible = clamp(new_visible, 0.5, 1024.0)
	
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
	# Ruler background
	draw_rect(Rect2(0, 0, size.x, RULER_HEIGHT), COLOR_RULER_BG)
	# Center line for waveform
	var center_y = NOTE_Y_OFFSET + NOTE_HEIGHT * 0.5
	draw_line(Vector2(0, center_y), Vector2(size.x, center_y), COLOR_WAVEFORM_CENTER, 1.0)

func _draw_waveform() -> void:
	if _waveform_data == null or _waveform_data.peaks.is_empty():
		return
	
	var peaks = _waveform_data.peaks
	var window_size = _waveform_data.window_size_sec
	if window_size <= 0.0:
		return
	var center_y = NOTE_Y_OFFSET + NOTE_HEIGHT * 0.5
	var max_height = NOTE_HEIGHT * 0.4
	
	# Calculate visible time range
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
	
	# Draw filled waveform (top edge left->right, bottom edge right->left
	# so the polygon is simple and triangulates correctly)
	if points.size() >= 2:
		var poly_points = points.duplicate()
		for i in range(points_mirror.size() - 1, -1, -1):
			poly_points.append(points_mirror[i])
		draw_polygon(poly_points, [COLOR_WAVEFORM])

func _sanitized_beats_per_bar() -> int:
	if _chart == null or not (_chart.time_signature is Array) or _chart.time_signature.size() == 0:
		return 4
	var value: int = int(_chart.time_signature[0])
	return value if value > 0 else 4


func _draw_beat_grid() -> void:
	if _chart == null:
		return
	
	var beats_per_bar: int = _sanitized_beats_per_bar()
	var grid_size = 1.0 / _snap_division if _snap_enabled and _snap_division > 0 else 1.0
	
	# Beat lines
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
	
	# Draw beat numbers at bar boundaries
	var start_bar = floor(_viewport_start_beat / beats_per_bar) * beats_per_bar
	var beat = start_bar
	
	var iterations := 0
	while beat <= _viewport_start_beat + _viewport_beats_visible and iterations < 100000:
		iterations += 1
		var x = _beat_to_x(beat)
		if x >= 0 and x <= size.x:
			# Bar line (already drawn in grid)
			# Bar number
			var bar_num = int(beat / beats_per_bar) + 1
			var text = "%d" % bar_num
			draw_string(font, Vector2(x + 4, RULER_HEIGHT - 4), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, COLOR_RULER_TEXT)
			
			# Beat subdivisions (small ticks)
			for i in range(1, beats_per_bar):
				var sub_beat = beat + i
				if sub_beat > _viewport_start_beat + _viewport_beats_visible:
					break
				var sub_x = _beat_to_x(sub_beat)
				if sub_x >= 0 and sub_x <= size.x:
					draw_line(Vector2(sub_x, RULER_HEIGHT - 10), Vector2(sub_x, RULER_HEIGHT), COLOR_RULER_TICK, 1.0)
		beat += beats_per_bar
	
	# Time ruler (seconds) at top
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
			var text = "%.1fs" % sec
			draw_string(font, Vector2(x + 2, 20), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, COLOR_RULER_TEXT)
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
		
		# Draw note shape
		if note.note_type == "long":
			_draw_long_note(rect, color, note)
		elif note.note_type == "double":
			_draw_double_note(rect, color, note)
		else:
			_draw_short_note(rect, color, note)
		
		# Selection highlight
		if note.selected:
			draw_rect(rect.grow(2.0), COLOR_SELECTION_BORDER, false, 2.0)

func _draw_short_note(rect: Rect2, color: Color, note: ChartNote) -> void:
	# Triangle pointing up
	var points = [
		Vector2(rect.position.x + rect.size.x * 0.5, rect.position.y),
		Vector2(rect.position.x, rect.position.y + rect.size.y),
		Vector2(rect.position.x + rect.size.x, rect.position.y + rect.size.y),
	]
	draw_polygon(points, [color])
	# Outline
	var outline_color = color.darkened(0.3)
	draw_polyline(points, outline_color, 1.0)
	draw_line(points[2], points[0], outline_color, 1.0)

func _draw_long_note(rect: Rect2, color: Color, note: ChartNote) -> void:
	# Rectangle with rounded ends
	draw_rect(rect, color)
	draw_rect(rect, color.darkened(0.3), false, 1.0)
	
	# Duration text
	if rect.size.x > 40:
		var font = get_theme_font("font", "Label")
		var text = "%.1f" % note.duration
		draw_string(font, rect.position + Vector2(4, rect.size.y * 0.5 + 4), text, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 8, 11, Color(0,0,0,0.8))

func _draw_double_note(rect: Rect2, color: Color, note: ChartNote) -> void:
	# Two triangles side by side
	var w = rect.size.x * 0.4
	var gap = rect.size.x * 0.1
	var left_rect = Rect2(rect.position.x, rect.position.y, w, rect.size.y)
	var right_rect = Rect2(rect.position.x + w + gap, rect.position.y, w, rect.size.y)
	
	_draw_short_note(left_rect, color, note)
	_draw_short_note(right_rect, color, note)

func _draw_playhead() -> void:
	if _duration_sec <= 0.0:
		return
	
	var playhead_beat = _time_to_beat(_playhead_position_sec)
	var x = _beat_to_x(playhead_beat)
	
	if x >= 0 and x <= size.x:
		# Playhead line
		draw_line(Vector2(x, 0), Vector2(x, size.y), COLOR_PLAYHEAD, 2.0)
		# Playhead triangle at top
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
	
	var end_beat = _mouse_beat
	var start_x = _beat_to_x(_selection_start_beat)
	var end_x_pos = _beat_to_x(end_beat)
	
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
	
	var text_size = font.get_string_size(text, 11)
	var tooltip_rect = Rect2(rect.position.x, rect.position.y - 24, text_size.x + 8, 20)
	tooltip_rect.position.x = clamp(tooltip_rect.position.x, 0, size.x - tooltip_rect.size.x)
	
	draw_rect(tooltip_rect, Color(0, 0, 0, 0.8))
	draw_string(font, tooltip_rect.position + Vector2(4, 14), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 1, 1))