extends Control
class_name Timeline

# ---------------------------------------------------------------------------
# Signal Rider — Timeline
# ---------------------------------------------------------------------------
# Single-lane timeline: ruler (m:ss), waveform, beat grid, the note lane and a
# playhead. Notes are drawn with the in-game colours (short = cyan marker,
# long = gold head + tail, as on the Beat Circle).
#
# Mouse:
#   click ruler / waveform   seek (drag to scrub)
#   drag a note              move it (snaps to the grid)
#   drag a long note's end   resize it
#   double-click the lane    add a short note
#   drag in the lane         box select          right-click  delete note
#   wheel scroll / Ctrl+wheel  pan / zoom        middle-drag  pan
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
## Fired when a clip handle drag is released (end 0 = until the song ends).
signal clip_dragged(start_sec: float, end_sec: float)

# Palette (matches the mock-up; long notes use the Beat Circle's gold)
const COLOR_BG := Color(0.039, 0.024, 0.075, 1.0)
const COLOR_RULER_BG := Color(0.039, 0.024, 0.075, 1.0)
const COLOR_WAVE_BG := Color(0.055, 0.035, 0.102, 1.0)
const COLOR_LANE_BG := Color(0.075, 0.047, 0.125, 1.0)
const COLOR_WAVEFORM := Color(1.0, 0.68, 0.32, 1.0)
const COLOR_WAVEFORM_CENTER := Color(0.58, 0.34, 0.48, 0.55)
const COLOR_BEAT_LINE := Color(0.8, 0.62, 0.85, 0.14)
const COLOR_SUBDIV_LINE := Color(0.8, 0.62, 0.85, 0.07)
const COLOR_BAR_LINE := Color(0.9, 0.72, 0.9, 0.42)
const COLOR_PLAYHEAD := Color(1.0, 0.38, 0.66, 1.0)
const COLOR_NOTE_SHORT := Color(0.38, 0.93, 1.0, 1.0)
const COLOR_NOTE_LONG := Color(1.0, 0.78, 0.34, 1.0)     # == BeatCircle long note tail
const COLOR_NOTE_LONG_GLOW := Color(1.0, 0.32, 0.62, 0.28)
const COLOR_NOTE_DOUBLE := Color(0.38, 0.93, 1.0, 1.0)
const COLOR_NOTE_OUTLINE := Color(0.055, 0.025, 0.09, 0.9)
const COLOR_NOTE_SELECTED := Color(1.0, 0.97, 0.9, 1.0)
const COLOR_SELECTION_BOX := Color(1.0, 0.78, 0.36, 0.16)
const COLOR_SELECTION_BORDER := Color(1.0, 0.82, 0.45, 0.9)
const COLOR_RULER_TEXT := Color(1.0, 0.92, 0.84, 1.0)
const COLOR_RULER_TICK := Color(0.78, 0.66, 0.82, 0.8)
const COLOR_GUTTER := Color(0.039, 0.024, 0.075, 1.0)
const COLOR_FRAME := Color(0.36, 0.27, 0.42, 0.75)
const COLOR_CLIP_START := Color(0.40, 0.93, 1.0, 1.0)
const COLOR_CLIP_END := Color(1.0, 0.48, 0.36, 1.0)
const COLOR_CLIP_DIM := Color(0.02, 0.01, 0.045, 0.66)
const CLIP_HANDLE_GRAB: float = 8.0
const MIN_CLIP_SEC: float = 0.5

# Layout
const RULER_HEIGHT: float = 34.0
const LANE_HEIGHT: float = 96.0
const GUTTER_WIDTH: float = 64.0
const NOTE_SIZE: float = 22.0
const LONG_HEAD_RADIUS: float = 13.0
const LONG_TAIL_WIDTH: float = 12.0
const RESIZE_HANDLE_WIDTH: float = 9.0
const MIN_BEATS_VISIBLE: float = 2.0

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

# Tool: "select" is the default. The add tools are kept for the API.
var tool_mode: String = "select"

# Interaction
var _dragging_note: ChartNote = null
var _drag_start_beat: float = 0.0
var _drag_grab_offset: float = 0.0
var _resizing_note: ChartNote = null
var _resize_start_duration: float = 0.0
var _selecting: bool = false
var _selection_start_beat: float = 0.0
var _selection_current_beat: float = 0.0
var _selection_additive: bool = false
var _hovered_note: ChartNote = null
var _scrubbing: bool = false
# Clip (played section). _clip_end_sec == 0 means "until the song ends".
var _clip_start_sec: float = 0.0
var _clip_end_sec: float = 0.0
var _clip_drag: String = ""   # "", "start" or "end"

var _panning: bool = false
var _pan_start_x: float = 0.0
var _pan_start_viewport: float = 0.0

# Smooth playhead interpolation
var _playhead_target_sec: float = 0.0
const PLAYHEAD_SMOOTH_SPEED: float = 14.0


func _ready() -> void:
	set_process(true)
	clip_contents = true
	mouse_filter = MOUSE_FILTER_STOP
	focus_mode = FOCUS_CLICK
	mouse_default_cursor_shape = CURSOR_ARROW


func _process(delta: float) -> void:
	if _playing:
		var diff := _playhead_target_sec - _playhead_position_sec
		if absf(diff) > 0.001:
			_playhead_position_sec += diff * minf(delta * PLAYHEAD_SMOOTH_SPEED, 1.0)
			queue_redraw()
		_auto_scroll_to_playhead()
	elif _playhead_position_sec != _playhead_target_sec:
		_playhead_position_sec = _playhead_target_sec
		queue_redraw()


func _auto_scroll_to_playhead() -> void:
	if _chart == null or _duration_sec <= 0.0:
		return
	var beat := _time_to_beat(_playhead_position_sec)
	var right_edge := _viewport_start_beat + _viewport_beats_visible * 0.92
	if beat > right_edge or beat < _viewport_start_beat:
		_viewport_start_beat = maxf(0.0, beat - _viewport_beats_visible * 0.1)
		viewport_changed.emit(_viewport_start_beat, _viewport_beats_visible)


func _gui_input(event: InputEvent) -> void:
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
	_chart = chart
	if chart != null:
		_duration_sec = chart.song_length_sec
	queue_redraw()


func reset_view() -> void:
	_viewport_start_beat = 0.0
	_viewport_beats_visible = 32.0
	queue_redraw()


func get_total_beats() -> float:
	if _chart == null:
		return 64.0
	var total := _chart.song_length_beats
	if total <= 0.0 and _duration_sec > 0.0:
		total = _time_to_beat(_duration_sec)
	for note in _chart.notes:
		total = maxf(total, note.get_end_beat() if note.note_type == "long" else note.get_second_beat())
	return maxf(total, 8.0)


func fit_to_song() -> void:
	set_viewport(0.0, get_total_beats())
	viewport_changed.emit(_viewport_start_beat, _viewport_beats_visible)


func set_clip(start_sec: float, end_sec: float) -> void:
	if _clip_drag != "":
		return
	_clip_start_sec = maxf(start_sec, 0.0)
	_clip_end_sec = maxf(end_sec, 0.0)
	queue_redraw()


func _effective_clip_end() -> float:
	return _clip_end_sec if _clip_end_sec > _clip_start_sec else _duration_sec


func get_beats_visible() -> float:
	return _viewport_beats_visible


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
	_viewport_start_beat = maxf(0.0, start_beat)
	_viewport_beats_visible = clampf(beats_visible, MIN_BEATS_VISIBLE, 8192.0)
	queue_redraw()


func set_snap_settings(enabled: bool, division: int) -> void:
	_snap_enabled = enabled
	_snap_division = clampi(division, 0, 32)
	queue_redraw()


func set_tool_mode(mode: String) -> void:
	if mode not in ["select", "short", "long", "double"]:
		return
	tool_mode = mode
	queue_redraw()


func zoom_in() -> void:
	_apply_zoom(0.75, _viewport_start_beat + _viewport_beats_visible * 0.5)


func zoom_out() -> void:
	_apply_zoom(1.33, _viewport_start_beat + _viewport_beats_visible * 0.5)


func _apply_zoom(zoom_factor: float, anchor_beat: float) -> void:
	var new_visible := clampf(_viewport_beats_visible * zoom_factor, MIN_BEATS_VISIBLE, 8192.0)
	var ratio := (anchor_beat - _viewport_start_beat) / _viewport_beats_visible
	_viewport_start_beat = maxf(0.0, anchor_beat - new_visible * ratio)
	_viewport_beats_visible = new_visible
	queue_redraw()
	viewport_changed.emit(_viewport_start_beat, _viewport_beats_visible)


func set_selection(_notes: Array[ChartNote]) -> void:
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
# Coordinates
# ---------------------------------------------------------------------------

func _content_width() -> float:
	return maxf(1.0, size.x - GUTTER_WIDTH)


func _lane_top() -> float:
	return size.y - LANE_HEIGHT


func _lane_center_y() -> float:
	return size.y - LANE_HEIGHT * 0.5


func _beat_to_x(beat: float) -> float:
	return GUTTER_WIDTH + (beat - _viewport_start_beat) / _viewport_beats_visible * _content_width()


func _x_to_beat(x: float) -> float:
	return _viewport_start_beat + (x - GUTTER_WIDTH) / _content_width() * _viewport_beats_visible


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
		var grid := 1.0 / _snap_division
		return roundf(beat / grid) * grid
	return beat


func _grid_size() -> float:
	if _snap_enabled and _snap_division > 0:
		return 1.0 / _snap_division
	return 0.0


# ---------------------------------------------------------------------------
# Note geometry
# ---------------------------------------------------------------------------

func _marker_rect(beat: float) -> Rect2:
	var x := _beat_to_x(beat)
	var cy := _lane_center_y()
	return Rect2(x - NOTE_SIZE * 0.5, cy - NOTE_SIZE * 0.5, NOTE_SIZE, NOTE_SIZE)


func _long_end_x(note: ChartNote) -> float:
	return maxf(_beat_to_x(note.beat) + 4.0, _beat_to_x(note.get_end_beat()))


func _get_note_rect(note: ChartNote) -> Rect2:
	if note.note_type == "long":
		var x := _beat_to_x(note.beat)
		var cy := _lane_center_y()
		return Rect2(x - LONG_HEAD_RADIUS, cy - LONG_HEAD_RADIUS, _long_end_x(note) - x + LONG_HEAD_RADIUS, LONG_HEAD_RADIUS * 2.0)
	if note.note_type == "double":
		var a := _marker_rect(note.beat)
		var b := _marker_rect(note.get_second_beat())
		return a.merge(b)
	return _marker_rect(note.beat)


func _get_note_hit_rects(note: ChartNote) -> Array[Rect2]:
	var rects: Array[Rect2] = []
	if note.note_type == "double":
		rects.append(_marker_rect(note.beat))
		rects.append(_marker_rect(note.get_second_beat()))
	else:
		rects.append(_get_note_rect(note))
	return rects


func _get_note_at_position(x: float, y: float) -> ChartNote:
	if _chart == null or x < GUTTER_WIDTH:
		return null
	# Topmost first: short/double markers sit on top of long tails.
	for pass_index in 2:
		for i in range(_chart.notes.size() - 1, -1, -1):
			var note := _chart.notes[i]
			var is_long := note.note_type == "long"
			if (pass_index == 0) == is_long:
				continue
			for rect in _get_note_hit_rects(note):
				if rect.grow(4.0).has_point(Vector2(x, y)):
					return note
	return null


func _is_resize_handle(note: ChartNote, pos: Vector2) -> bool:
	if note.note_type != "long":
		return false
	var end_x := _long_end_x(note)
	var cy := _lane_center_y()
	return absf(pos.x - end_x) <= RESIZE_HANDLE_WIDTH and absf(pos.y - cy) <= LONG_HEAD_RADIUS + 4.0


# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

func _handle_mouse_button(event: InputEventMouseButton) -> void:
	var pos := event.position
	match event.button_index:
		MOUSE_BUTTON_LEFT:
			if event.pressed:
				_on_left_press(pos, event)
			else:
				_on_left_release(pos)
		MOUSE_BUTTON_RIGHT:
			if event.pressed:
				var note := _get_note_at_position(pos.x, pos.y)
				if note:
					note_deleted.emit(note)
		MOUSE_BUTTON_MIDDLE:
			_panning = event.pressed
			_pan_start_x = pos.x
			_pan_start_viewport = _viewport_start_beat
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			if not event.pressed:
				return
			var up := event.button_index == MOUSE_BUTTON_WHEEL_UP
			if event.ctrl_pressed:
				_apply_zoom(0.8 if up else 1.25, _x_to_beat(pos.x))
				return
			var amount := _viewport_beats_visible * 0.1
			_viewport_start_beat = maxf(0.0, _viewport_start_beat + (-amount if up else amount))
			queue_redraw()
			viewport_changed.emit(_viewport_start_beat, _viewport_beats_visible)


func _on_left_press(pos: Vector2, event: InputEventMouseButton) -> void:
	grab_focus()
	var note := _get_note_at_position(pos.x, pos.y)
	if note:
		note_selected.emit(note)
		if _is_resize_handle(note, pos):
			_resizing_note = note
			_resize_start_duration = note.duration
		else:
			_dragging_note = note
			_drag_start_beat = note.beat
			_drag_grab_offset = note.beat - _x_to_beat(pos.x)
		return

	# Clip handles (notes take priority above).
	var handle := _clip_handle_at(pos)
	if handle != "":
		_clip_drag = handle
		return

	# Ruler and waveform area scrub the playhead.
	if pos.y < _lane_top():
		_scrubbing = true
		seek_requested.emit(_beat_to_time(maxf(0.0, _x_to_beat(pos.x))))
		return

	if event.double_click and pos.x >= GUTTER_WIDTH:
		var beat := maxf(0.0, _snap_beat_value(_x_to_beat(pos.x)))
		note_created.emit(beat, "long" if event.shift_pressed else "short")
		return

	_selecting = true
	_selection_start_beat = maxf(0.0, _x_to_beat(pos.x))
	_selection_current_beat = _selection_start_beat
	_selection_additive = event.shift_pressed or event.ctrl_pressed
	queue_redraw()


func _on_left_release(pos: Vector2) -> void:
	if _clip_drag != "":
		_clip_drag = ""
		var end_out := _clip_end_sec if _clip_end_sec > 0.0 and _clip_end_sec < _duration_sec - 0.001 else 0.0
		clip_dragged.emit(_clip_start_sec, end_out)
	elif _scrubbing:
		_scrubbing = false
	elif _dragging_note:
		var new_beat := maxf(0.0, _snap_beat_value(_x_to_beat(pos.x) + _drag_grab_offset))
		_dragging_note.beat = new_beat
		if absf(new_beat - _drag_start_beat) > 0.001:
			note_moved.emit(_dragging_note, _drag_start_beat, new_beat)
		_dragging_note = null
	elif _resizing_note:
		var new_duration := _resize_duration_for(_resizing_note, pos.x)
		_resizing_note.duration = new_duration
		if absf(new_duration - _resize_start_duration) > 0.001:
			note_resized.emit(_resizing_note, _resize_start_duration, new_duration)
		_resizing_note = null
	elif _selecting:
		_selecting = false
		_selection_current_beat = maxf(0.0, _x_to_beat(pos.x))
		if absf(_selection_current_beat - _selection_start_beat) * _content_width() / _viewport_beats_visible < 4.0:
			range_selected.emit(_selection_start_beat, _selection_start_beat, _selection_additive)
		else:
			range_selected.emit(_selection_start_beat, _selection_current_beat, _selection_additive)
	queue_redraw()


func _resize_duration_for(note: ChartNote, mouse_x: float) -> float:
	var end_beat := maxf(0.0, _snap_beat_value(_x_to_beat(mouse_x)))
	var min_duration := _grid_size() if _grid_size() > 0.0 else 0.05
	return maxf(min_duration, end_beat - note.beat)


func _handle_mouse_motion(event: InputEventMouseMotion) -> void:
	var pos := event.position
	if _panning:
		var delta_beats := -(pos.x - _pan_start_x) / _content_width() * _viewport_beats_visible
		_viewport_start_beat = maxf(0.0, _pan_start_viewport + delta_beats)
		queue_redraw()
		viewport_changed.emit(_viewport_start_beat, _viewport_beats_visible)
	elif _clip_drag != "":
		_drag_clip_handle(pos.x)
	elif _scrubbing:
		seek_requested.emit(_beat_to_time(maxf(0.0, _x_to_beat(pos.x))))
	elif _dragging_note:
		_dragging_note.beat = maxf(0.0, _snap_beat_value(_x_to_beat(pos.x) + _drag_grab_offset))
		queue_redraw()
	elif _resizing_note:
		_resizing_note.duration = _resize_duration_for(_resizing_note, pos.x)
		queue_redraw()
	elif _selecting:
		_selection_current_beat = maxf(0.0, _x_to_beat(pos.x))
		queue_redraw()
	else:
		var new_hover := _get_note_at_position(pos.x, pos.y)
		if new_hover != _hovered_note:
			_hovered_note = new_hover
			queue_redraw()
		if _hovered_note != null and _is_resize_handle(_hovered_note, pos):
			mouse_default_cursor_shape = CURSOR_HSIZE
		elif _hovered_note != null:
			mouse_default_cursor_shape = CURSOR_DRAG
		elif _clip_handle_at(pos) != "":
			mouse_default_cursor_shape = CURSOR_HSIZE
		elif pos.y < _lane_top():
			mouse_default_cursor_shape = CURSOR_HSIZE
		else:
			mouse_default_cursor_shape = CURSOR_ARROW


func _clip_x(sec: float) -> float:
	return _beat_to_x(_time_to_beat(sec))


func _clip_handle_at(pos: Vector2) -> String:
	if _chart == null or pos.x < GUTTER_WIDTH:
		return ""
	var dist_start := absf(pos.x - _clip_x(_clip_start_sec))
	var dist_end := absf(pos.x - _clip_x(_effective_clip_end()))
	if _duration_sec <= 0.0:
		return ""
	if dist_start <= CLIP_HANDLE_GRAB and dist_start <= dist_end:
		return "start"
	if dist_end <= CLIP_HANDLE_GRAB:
		return "end"
	return ""


func _drag_clip_handle(mouse_x: float) -> void:
	var beat := _x_to_beat(mouse_x)
	var sec := _beat_to_time(_snap_beat_value(beat))
	sec = clampf(sec, 0.0, _duration_sec)
	if _clip_drag == "start":
		_clip_start_sec = clampf(sec, 0.0, _effective_clip_end() - MIN_CLIP_SEC)
	else:
		_clip_end_sec = clampf(sec, _clip_start_sec + MIN_CLIP_SEC, _duration_sec)
	queue_redraw()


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
			viewport_changed.emit(_viewport_start_beat, _viewport_beats_visible)


func _cancel_interaction() -> void:
	if _dragging_note:
		_dragging_note.beat = _drag_start_beat
	if _resizing_note:
		_resizing_note.duration = _resize_start_duration
	_dragging_note = null
	_resizing_note = null
	_selecting = false
	_scrubbing = false
	queue_redraw()


func _handle_pan_gesture(event: InputEventPanGesture) -> void:
	var delta_beats := -event.delta.x / _content_width() * _viewport_beats_visible
	_viewport_start_beat = maxf(0.0, _viewport_start_beat + delta_beats)
	queue_redraw()
	viewport_changed.emit(_viewport_start_beat, _viewport_beats_visible)


func _handle_zoom_gesture(event: InputEventMagnifyGesture) -> void:
	if event.factor <= 0.0:
		return
	_apply_zoom(1.0 / event.factor, _x_to_beat(event.position.x))


# ---------------------------------------------------------------------------
# Drawing
# ---------------------------------------------------------------------------

func _draw() -> void:
	_draw_background()
	_draw_waveform()
	_draw_beat_grid()
	_draw_notes()
	_draw_clip()
	_draw_selection_box()
	_draw_hover_info()
	_draw_gutter()
	_draw_ruler()
	_draw_clip_flags()
	_draw_playhead()
	draw_rect(Rect2(Vector2.ZERO, size), COLOR_FRAME, false, 1.0)


func _draw_background() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), COLOR_BG)
	draw_rect(Rect2(GUTTER_WIDTH, RULER_HEIGHT, size.x - GUTTER_WIDTH, _lane_top() - RULER_HEIGHT), COLOR_WAVE_BG)
	draw_rect(Rect2(GUTTER_WIDTH, _lane_top(), size.x - GUTTER_WIDTH, LANE_HEIGHT), COLOR_LANE_BG)
	draw_line(Vector2(GUTTER_WIDTH, _lane_top()), Vector2(size.x, _lane_top()), COLOR_FRAME, 1.0)
	# The note lane: the line the notes sit on.
	var cy := _lane_center_y()
	draw_line(Vector2(GUTTER_WIDTH, cy), Vector2(size.x, cy), Color(COLOR_NOTE_SHORT, 0.55), 2.0)


func _draw_waveform() -> void:
	var top := RULER_HEIGHT + 6.0
	var bottom := _lane_top() - 6.0
	var center_y := (top + bottom) * 0.5
	var half := (bottom - top) * 0.5
	draw_line(Vector2(GUTTER_WIDTH, center_y), Vector2(size.x, center_y), COLOR_WAVEFORM_CENTER, 1.0)
	if _waveform_data == null or _waveform_data.peaks.is_empty() or _waveform_data.window_size_sec <= 0.0:
		var font := get_theme_default_font()
		draw_string(font, Vector2(GUTTER_WIDTH + 12, center_y - 8), "No waveform for this track (OGG/MP3 need ffmpeg installed)", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.72, 0.62, 0.78, 0.7))
		return

	var peaks := _waveform_data.peaks
	var window := _waveform_data.window_size_sec
	var step := 2.0
	var x := GUTTER_WIDTH
	while x < size.x:
		var t0 := _beat_to_time(_x_to_beat(x))
		var t1 := _beat_to_time(_x_to_beat(x + step))
		var i0 := int(floorf(t0 / window))
		var i1 := int(floorf(t1 / window))
		if i1 >= 0 and i0 < peaks.size():
			var peak := 0.0
			for i in range(maxi(i0, 0), mini(maxi(i1, i0), peaks.size() - 1) + 1):
				peak = maxf(peak, peaks[i])
			var h := maxf(1.0, peak * half)
			draw_line(Vector2(x + 1.0, center_y - h), Vector2(x + 1.0, center_y + h), COLOR_WAVEFORM, step)
		x += step


func _sanitized_beats_per_bar() -> int:
	if _chart == null or not (_chart.time_signature is Array) or _chart.time_signature.size() == 0:
		return 4
	var value := int(_chart.time_signature[0])
	return value if value > 0 else 4


func _draw_beat_grid() -> void:
	if _chart == null:
		return
	var bpb := _sanitized_beats_per_bar()
	var ppb := _content_width() / maxf(_viewport_beats_visible, 0.001)
	# Beat lines: thin out when zoomed far out.
	var beat_step := 1.0
	while beat_step * ppb < 7.0:
		beat_step *= 2.0
	var first := floorf(_viewport_start_beat / beat_step) * beat_step
	var beat := first
	var guard := 0
	while beat <= _viewport_start_beat + _viewport_beats_visible and guard < 20000:
		guard += 1
		var x := _beat_to_x(beat)
		if x >= GUTTER_WIDTH:
			var is_bar := absf(fmod(beat, float(bpb))) < 0.001
			draw_line(Vector2(x, RULER_HEIGHT), Vector2(x, size.y), COLOR_BAR_LINE if is_bar else COLOR_BEAT_LINE, 1.5 if is_bar else 1.0)
		beat += beat_step
	# Snap subdivisions inside the lane when readable.
	if _snap_enabled and _snap_division > 1:
		var sub := 1.0 / _snap_division
		if sub * ppb >= 8.0:
			beat = floorf(_viewport_start_beat / sub) * sub
			guard = 0
			while beat <= _viewport_start_beat + _viewport_beats_visible and guard < 40000:
				guard += 1
				var x2 := _beat_to_x(beat)
				if x2 >= GUTTER_WIDTH:
					draw_line(Vector2(x2, _lane_top()), Vector2(x2, size.y), COLOR_SUBDIV_LINE, 1.0)
				beat += sub


func _format_clock(sec: float) -> String:
	var total := int(maxf(sec, 0.0))
	return "%d:%02d" % [total / 60, total % 60]


func _draw_ruler() -> void:
	draw_rect(Rect2(GUTTER_WIDTH, 0, size.x - GUTTER_WIDTH, RULER_HEIGHT), COLOR_RULER_BG)
	draw_line(Vector2(GUTTER_WIDTH, RULER_HEIGHT), Vector2(size.x, RULER_HEIGHT), COLOR_FRAME, 1.0)
	if _chart == null:
		return
	var font := get_theme_default_font()
	var start_sec := _beat_to_time(_viewport_start_beat)
	var end_sec := _beat_to_time(_viewport_start_beat + _viewport_beats_visible)
	var px_per_sec := _content_width() / maxf(end_sec - start_sec, 0.001)
	var step := 1.0
	for candidate in [0.5, 1.0, 2.0, 5.0, 10.0, 15.0, 30.0, 60.0, 120.0, 300.0]:
		step = candidate
		if candidate * px_per_sec >= 90.0:
			break
	var sec := ceilf(maxf(start_sec, 0.0) / step) * step
	var guard := 0
	while sec <= end_sec and guard < 5000:
		guard += 1
		var x := _beat_to_x(_time_to_beat(sec))
		if x >= GUTTER_WIDTH:
			draw_line(Vector2(x, RULER_HEIGHT - 8), Vector2(x, RULER_HEIGHT), COLOR_RULER_TICK, 1.0)
			var label := _format_clock(sec) if step >= 1.0 else "%.1fs" % sec
			draw_string(font, Vector2(x + 5, RULER_HEIGHT - 12), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, COLOR_RULER_TEXT)
		sec += step


func _draw_gutter() -> void:
	draw_rect(Rect2(0, 0, GUTTER_WIDTH, size.y), COLOR_GUTTER)
	draw_line(Vector2(GUTTER_WIDTH, 0), Vector2(GUTTER_WIDTH, size.y), COLOR_FRAME, 1.0)
	_draw_bike_icon(Vector2(GUTTER_WIDTH * 0.5, _lane_center_y()))


func _draw_bike_icon(c: Vector2) -> void:
	var col := COLOR_NOTE_SHORT
	draw_arc(c + Vector2(-12, 5), 7.0, 0.0, TAU, 20, col, 2.0, true)
	draw_arc(c + Vector2(12, 5), 7.0, 0.0, TAU, 20, col, 2.0, true)
	draw_polyline(PackedVector2Array([c + Vector2(-12, 5), c + Vector2(-3, -5), c + Vector2(6, -5), c + Vector2(12, 5)]), col, 2.0, true)
	draw_line(c + Vector2(-3, -5), c + Vector2(2, 5), col, 2.0, true)
	draw_line(c + Vector2(6, -5), c + Vector2(4, -10), col, 2.0, true)
	draw_line(c + Vector2(-5, -6), c + Vector2(-1, -6), col, 2.0, true)


func _draw_notes() -> void:
	if _chart == null:
		return
	# Long tails underneath, markers on top.
	for pass_index in 2:
		for note in _chart.notes:
			var is_long := note.note_type == "long"
			if (pass_index == 0) != is_long:
				continue
			var rect := _get_note_rect(note)
			if rect.end.x < GUTTER_WIDTH or rect.position.x > size.x:
				continue
			var lit := note.selected or note == _hovered_note
			match note.note_type:
				"long":
					_draw_long_note(note, lit)
				"double":
					_draw_double_note(note, lit)
				_:
					_draw_short_note(_marker_rect(note.beat), note.selected, note == _hovered_note)


func _draw_marker(rect: Rect2, base: Color, selected: bool, hovered: bool) -> void:
	var fill := base.lerp(Color.WHITE, 0.3) if hovered else base
	draw_rect(rect.grow(2.0), COLOR_NOTE_OUTLINE)
	draw_rect(rect, fill)
	if selected:
		draw_rect(rect.grow(3.0), COLOR_NOTE_SELECTED, false, 2.0)


func _draw_short_note(rect: Rect2, selected: bool, hovered: bool) -> void:
	_draw_marker(rect, COLOR_NOTE_SHORT, selected, hovered)


func _draw_long_note(note: ChartNote, lit: bool) -> void:
	var x := _beat_to_x(note.beat)
	var end_x := _long_end_x(note)
	var cy := _lane_center_y()
	var gold := COLOR_NOTE_LONG.lerp(Color.WHITE, 0.25) if lit and not note.selected else COLOR_NOTE_LONG
	# Same look as the Beat Circle: a soft glow, a gold tail and a big gold head.
	draw_line(Vector2(x, cy), Vector2(end_x, cy), COLOR_NOTE_LONG_GLOW, LONG_TAIL_WIDTH + 8.0)
	draw_line(Vector2(x, cy), Vector2(end_x, cy), COLOR_NOTE_OUTLINE, LONG_TAIL_WIDTH + 3.0)
	draw_line(Vector2(x, cy), Vector2(end_x, cy), gold, LONG_TAIL_WIDTH)
	draw_circle(Vector2(x, cy), LONG_HEAD_RADIUS + 2.0, COLOR_NOTE_OUTLINE)
	draw_circle(Vector2(x, cy), LONG_HEAD_RADIUS, gold)
	# Resize grip at the end of the tail.
	var grip := Rect2(end_x - 3.0, cy - LONG_TAIL_WIDTH * 0.5 - 3.0, 6.0, LONG_TAIL_WIDTH + 6.0)
	draw_rect(grip, COLOR_NOTE_OUTLINE)
	draw_rect(grip.grow(-1.0), gold.lightened(0.45))
	if note.selected:
		draw_arc(Vector2(x, cy), LONG_HEAD_RADIUS + 4.0, 0.0, TAU, 32, COLOR_NOTE_SELECTED, 2.0, true)
		draw_rect(Rect2(x, cy - LONG_TAIL_WIDTH * 0.5 - 3.0, end_x - x, LONG_TAIL_WIDTH + 6.0), COLOR_NOTE_SELECTED, false, 2.0)
	if end_x - x > 70.0:
		var font := get_theme_default_font()
		draw_string(font, Vector2(x + LONG_HEAD_RADIUS + 6.0, cy + 5.0), "%s beats" % String.num(note.duration, 2), HORIZONTAL_ALIGNMENT_LEFT, end_x - x - LONG_HEAD_RADIUS - 12.0, 12, Color(0.1, 0.07, 0.0, 0.9))


func _draw_double_note(note: ChartNote, lit: bool) -> void:
	var a := _marker_rect(note.beat)
	var b := _marker_rect(note.get_second_beat())
	var cy := _lane_center_y()
	draw_line(Vector2(a.get_center().x, cy), Vector2(b.get_center().x, cy), COLOR_NOTE_DOUBLE.darkened(0.2), 3.0)
	_draw_marker(a, COLOR_NOTE_DOUBLE, note.selected, note == _hovered_note)
	_draw_marker(b, COLOR_NOTE_DOUBLE, note.selected, note == _hovered_note)


func _draw_clip() -> void:
	if _chart == null or _duration_sec <= 0.0:
		return
	var x0 := maxf(GUTTER_WIDTH, _clip_x(_clip_start_sec))
	var x1 := minf(size.x, _clip_x(_effective_clip_end()))
	var top := RULER_HEIGHT
	if x0 > GUTTER_WIDTH:
		draw_rect(Rect2(GUTTER_WIDTH, top, minf(x0, size.x) - GUTTER_WIDTH, size.y - top), COLOR_CLIP_DIM)
	if x1 < size.x:
		draw_rect(Rect2(maxf(x1, GUTTER_WIDTH), top, size.x - maxf(x1, GUTTER_WIDTH), size.y - top), COLOR_CLIP_DIM)
	# Region after the song audio ends.
	var song_end_x := _clip_x(_duration_sec)
	if song_end_x < size.x:
		draw_line(Vector2(song_end_x, top), Vector2(song_end_x, size.y), Color(1, 0.92, 0.82, 0.22), 1.0)


func _draw_clip_flags() -> void:
	if _chart == null or _duration_sec <= 0.0:
		return
	var sx := _clip_x(_clip_start_sec)
	var ex := _clip_x(_effective_clip_end())
	var font := get_theme_default_font()
	if sx >= GUTTER_WIDTH and sx <= size.x:
		draw_line(Vector2(sx, 0), Vector2(sx, size.y), COLOR_CLIP_START, 2.0)
		draw_rect(Rect2(sx, 0, 40, 18), COLOR_CLIP_START)
		draw_string(font, Vector2(sx + 6, 14), "START", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.03, 0.02, 0.06))
	if ex >= GUTTER_WIDTH and ex <= size.x:
		draw_line(Vector2(ex, 0), Vector2(ex, size.y), COLOR_CLIP_END, 2.0)
		draw_rect(Rect2(ex - 32, 0, 32, 18), COLOR_CLIP_END)
		draw_string(font, Vector2(ex - 28, 14), "END", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.15, 0.035, 0.03))


func _draw_playhead() -> void:
	if _chart == null:
		return
	var x := _beat_to_x(_time_to_beat(_playhead_position_sec))
	if x < GUTTER_WIDTH or x > size.x:
		return
	draw_line(Vector2(x, RULER_HEIGHT - 4), Vector2(x, size.y), Color(COLOR_PLAYHEAD, 0.25), 7.0)
	draw_line(Vector2(x, RULER_HEIGHT - 4), Vector2(x, size.y), COLOR_PLAYHEAD, 2.0)
	draw_colored_polygon(PackedVector2Array([Vector2(x - 8, RULER_HEIGHT - 16), Vector2(x + 8, RULER_HEIGHT - 16), Vector2(x, RULER_HEIGHT - 3)]), COLOR_PLAYHEAD)


func _draw_selection_box() -> void:
	if not _selecting:
		return
	var sx := _beat_to_x(_selection_start_beat)
	var ex := _beat_to_x(_selection_current_beat)
	var rect := Rect2(Vector2(minf(sx, ex), _lane_top()), Vector2(absf(ex - sx), LANE_HEIGHT))
	draw_rect(rect, COLOR_SELECTION_BOX)
	draw_rect(rect, COLOR_SELECTION_BORDER, false, 1.0)


func _draw_hover_info() -> void:
	if _hovered_note == null or _dragging_note != null or _resizing_note != null:
		return
	var rect := _get_note_rect(_hovered_note)
	var font := get_theme_default_font()
	var text := "%s @ beat %.2f" % [_hovered_note.note_type.capitalize(), _hovered_note.beat]
	if _hovered_note.note_type == "long":
		text += "  (%.2f beats)" % _hovered_note.duration
	elif _hovered_note.note_type == "double":
		text += "  (spacing %.2f)" % _hovered_note.spacing
	var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
	var tip := Rect2(rect.position.x, rect.position.y - 30.0, text_size.x + 12.0, 22.0)
	tip.position.x = clampf(tip.position.x, GUTTER_WIDTH, maxf(GUTTER_WIDTH, size.x - tip.size.x))
	draw_rect(tip, Color(0.055, 0.03, 0.095, 0.94))
	draw_rect(tip, COLOR_FRAME, false, 1.0)
	draw_string(font, tip.position + Vector2(6, 15), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)
