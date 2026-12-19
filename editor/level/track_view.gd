extends Control
class_name LevelTrackView

# ---------------------------------------------------------------------------
# Signal Rider — Level editor: track view
# ---------------------------------------------------------------------------
# Top-down strip of the track. X is distance in metres, the three rows are the
# three lanes. World events (obstacles, wind zones, animal crossings, sprint
# jumps) are placed and moved here. Music events are NOT shown here: they live
# on the beat strip, so a physical object never looks tied to a beat.
#
# Mouse: click = select / place with a palette tool, drag = move, drag the
# end of a wind zone = resize, wheel = zoom, Shift+wheel = pan, middle-drag =
# pan, right-click = delete.
# ---------------------------------------------------------------------------

signal place_requested(type_name: String, distance: float, lane: int)
signal event_selected(ev: LevelEvent)
signal edit_started          # emitted once before an edit changes data (for undo)
signal edit_changed          # emitted while data changes (move / resize)
signal delete_requested(ev: LevelEvent)
signal cursor_info(text: String)
signal seek_requested(distance: float)   # click on the ruler to move the song position

const GUTTER: float = 70.0
const RULER_H: float = 30.0
const HANDLE_GRAB: float = 8.0

const C_BG := Color(0.039, 0.026, 0.075)
const C_LANE_A := Color(0.075, 0.051, 0.125)
const C_LANE_B := Color(0.095, 0.062, 0.155)
const C_GRID := Color(0.78, 0.62, 0.84, 0.14)
const C_GRID_MAJOR := Color(0.88, 0.7, 0.9, 0.36)
const C_TEXT := Color(1.0, 0.92, 0.84)
const C_FRAME := Color(0.34, 0.25, 0.4, 0.8)
const C_SEL := Color(1, 0.97, 0.9)
const C_PLAYHEAD := Color(1.0, 0.36, 0.66)
const C_TIME := Color(0.72, 0.52, 0.9, 0.16)
const C_TIME_TEXT := Color(0.4, 0.9, 0.95, 0.75)
const C_NOTE_DOT := Color(1.0, 0.82, 0.45, 0.32)

var level: LevelData = null
## Where the chart's notes fall along the track, in metres (faint guide dots).
var note_starts: PackedFloat32Array = PackedFloat32Array()
var note_ends: PackedFloat32Array = PackedFloat32Array()
var selected: LevelEvent = null
var tool: String = "select"      # "select" or an event type name
var snap_m: float = 1.0
## Metres per second, used only to draw time lines (the bike's cruise speed).
var time_speed: float = 20.0
## Where the song is playing, as a track distance (-1 = hidden).
var playhead: float = -1.0
## Music-timed events (environment shifts) are shown on the track too, at the
## distance their beat falls. The editor supplies the two conversions.
var distance_of_beat: Callable = Callable()
var speed_bands: Callable = Callable()   # -> [[d0, d1, speed0, speed1]] in track metres
var beat_of_distance: Callable = Callable()

var _start: float = 0.0           # first visible metre
var _visible: float = 200.0       # metres across the view
var _drag: LevelEvent = null
var _drag_mode: String = ""       # "move" | "resize"
var _drag_offset: float = 0.0
var _drag_started: bool = false
var _hover: LevelEvent = null
var _mouse: Vector2 = Vector2(-1.0, -1.0)   # for the sprint jump placement preview
var _panning: bool = false
var _pan_x: float = 0.0
var _pan_start: float = 0.0

func _ready() -> void:
	clip_contents = true
	mouse_filter = MOUSE_FILTER_STOP
	focus_mode = FOCUS_CLICK

## Move the playhead, paging the view along while the song plays.
func set_playhead(distance: float, follow: bool) -> void:
	playhead = distance
	if follow and (distance < _start or distance > _start + _visible * 0.9):
		_start = clampf(distance - _visible * 0.1, 0.0, maxf(0.0, _max_start()))
	queue_redraw()

func set_note_marks(starts: PackedFloat32Array, ends: PackedFloat32Array) -> void:
	note_starts = starts
	note_ends = ends
	queue_redraw()

func set_level(l: LevelData) -> void:
	level = l
	queue_redraw()

func set_selected(ev: LevelEvent) -> void:
	selected = ev
	queue_redraw()

func set_tool(t: String) -> void:
	tool = t
	mouse_default_cursor_shape = CURSOR_ARROW if t == "select" else CURSOR_CROSS
	queue_redraw()

func fit_all() -> void:
	if level == null:
		return
	_start = 0.0
	_visible = maxf(level.track_length, 20.0)
	queue_redraw()

const MIN_VISIBLE: float = 8.0

## Zoom about a screen x (factor < 1 zooms in). Keeps that point under the mouse.
func zoom(factor: float, anchor_x: float = -1.0) -> void:
	if level == null:
		return
	if anchor_x < GUTTER:
		anchor_x = GUTTER + _view_w() * 0.5
	var anchor := _dist(anchor_x)
	var ratio := (anchor - _start) / _visible
	_visible = clampf(_visible * factor, MIN_VISIBLE, maxf(level.track_length, MIN_VISIBLE))
	_start = clampf(anchor - _visible * ratio, 0.0, maxf(0.0, _max_start()))
	queue_redraw()

func show_distance(d: float) -> void:
	if d < _start or d > _start + _visible:
		_start = clampf(d - _visible * 0.5, 0.0, maxf(0.0, _max_start()))
		queue_redraw()

# --- scrolling (used by the editor's scrollbar) ------------------------------

func get_view() -> Vector2:
	return Vector2(_start, _visible)

func set_view(start: float, visible_m: float) -> void:
	_visible = maxf(visible_m, MIN_VISIBLE)
	set_start(start)

func set_start(start: float) -> void:
	_start = clampf(start, 0.0, maxf(0.0, _max_start()))
	queue_redraw()

# --- coordinates -----------------------------------------------------------

func _view_w() -> float:
	return maxf(1.0, size.x - GUTTER)

func _x(dist: float) -> float:
	return GUTTER + (dist - _start) / _visible * _view_w()

func _dist(x: float) -> float:
	return _start + (x - GUTTER) / _view_w() * _visible

func _snap(d: float) -> float:
	return roundf(d / snap_m) * snap_m if snap_m > 0.0 else d

func _lane_h() -> float:
	return (size.y - RULER_H) / 3.0

func _lane_y(lane: int) -> float:
	return RULER_H + lane * _lane_h()

func _lane_at(y: float) -> int:
	return clampi(int((y - RULER_H) / _lane_h()), 0, 2)

func _max_start() -> float:
	return (level.track_length if level else 1000.0) - _visible

# --- hit testing -------------------------------------------------------------

func _distance_of(ev: LevelEvent) -> float:
	if ev.is_music_event():
		return float(distance_of_beat.call(ev.beat)) if distance_of_beat.is_valid() else 0.0
	return ev.distance

func _rect_of(ev: LevelEvent) -> Rect2:
	var x := _x(_distance_of(ev))
	var lh := _lane_h()
	match ev.type:
		"obstacle":
			var w := 26.0
			var row := 0.0
			var n := int(ev.params.get("count", 1))
			if n > 1:
				row = maxf(_x(ev.distance + float(ev.params.get("spacing", 14.0)) * (n - 1)) - x, 0.0)
			if String(ev.params.get("kind", "")) in ["caravan", "dead_tree"]:   # blocks two lanes
				return Rect2(x - w * 0.5, _lane_y(mini(ev.lane, 1)) + 6.0, w + row, lh * 2.0 - 12.0)
			return Rect2(x - w * 0.5, _lane_y(ev.lane) + lh * 0.5 - 14.0, w + row, 28.0)
		"fragment":
			var row := maxf(_x(ev.distance + float(ev.params.get("spacing", 6.0)) * (int(ev.params.get("count", 5)) - 1)) - x, 0.0)
			return Rect2(x - 10.0, _lane_y(ev.lane) + lh * 0.5 - 11.0, row + 20.0, 22.0)
		"wind_zone":
			return Rect2(x, RULER_H + 4.0, maxf(_x(ev.distance + ev.length) - x, 6.0), size.y - RULER_H - 8.0)
		"animal_crossing":
			return Rect2(x - 14.0, RULER_H + lh * 0.5 - 14.0, 28.0, lh * 2.0 + 28.0)
		"sprint_jump":
			return Rect2(x - 30.0, RULER_H + 4.0, 34.0, size.y - RULER_H - 8.0)
	return Rect2(x - 8.0, RULER_H, 16.0, size.y - RULER_H)

## A label with a solid background, hanging off a marker line.
func _flag(font: Font, x: float, y: float, text: String, bg: Color, fg: Color, left: bool = false) -> void:
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 10.0
	var rx := x - w if left else x
	draw_rect(Rect2(rx, y - 13.0, w, 18.0), bg)
	draw_string(font, Vector2(rx + 5.0, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, fg)

## Shaded bands where the song runs faster (warm) or slower (cool). The track
## is drawn in song time, so a fast section is the same width on screen but the
## world passes quicker there.
func _draw_speed_bands() -> void:
	if not speed_bands.is_valid():
		return
	var font := get_theme_default_font()
	for band in speed_bands.call():
		var x0 := maxf(_x(float(band[0])), GUTTER)
		var x1 := minf(_x(float(band[1])), size.x)
		if x1 <= x0:
			continue
		var avg := (float(band[2]) + float(band[3])) * 0.5
		var col := Color(1.0, 0.6, 0.2) if avg >= 1.0 else Color(0.4, 0.6, 1.0)
		draw_rect(Rect2(x0, RULER_H, x1 - x0, size.y - RULER_H), Color(col, clampf(0.05 + absf(avg - 1.0) * 0.14, 0.04, 0.3)))
		if x1 - x0 > 40.0:
			draw_string(font, Vector2(x0 + 4.0, size.y - 8.0), "×%.2f" % float(band[3]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(col, 0.95))

func _event_at(pos: Vector2) -> LevelEvent:
	if level == null or pos.x < GUTTER:
		return null
	# Small objects first so they can be picked inside a wind zone.
	var order := ["obstacle", "fragment", "animal_crossing", "oncoming_vehicle", "sprint_jump", "wind_zone"]
	for type_name in order:
		for i in range(level.events.size() - 1, -1, -1):
			var ev := level.events[i]
			if ev.type == type_name and _rect_of(ev).grow(3.0).has_point(pos):
				return ev
	for i in range(level.events.size() - 1, -1, -1):
		var ev := level.events[i]
		if ev.is_music_event() and _rect_of(ev).grow(3.0).has_point(pos):
			return ev
	return null

func _on_resize_handle(ev: LevelEvent, pos: Vector2) -> bool:
	if ev.type != "wind_zone":
		return false
	var r := _rect_of(ev)
	return absf(pos.x - r.end.x) <= HANDLE_GRAB and pos.y >= r.position.y and pos.y <= r.end.y

# --- input -------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if level == null:
		return
	if event is InputEventMouseButton:
		_on_button(event)
		accept_event()
	elif event is InputEventMouseMotion:
		_on_motion(event)
		accept_event()

func _on_button(e: InputEventMouseButton) -> void:
	match e.button_index:
		MOUSE_BUTTON_LEFT:
			if e.pressed:
				_left_press(e.position)
			else:
				_drag = null
				_drag_started = false
		MOUSE_BUTTON_RIGHT:
			if e.pressed:
				var ev := _event_at(e.position)
				if ev != null:
					delete_requested.emit(ev)
				elif tool != "select":
					set_tool("select")
					place_requested.emit("", 0.0, 0)   # tells the editor to reset the palette
		MOUSE_BUTTON_MIDDLE:
			_panning = e.pressed
			_pan_x = e.position.x
			_pan_start = _start
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			if not e.pressed:
				return
			var up := e.button_index == MOUSE_BUTTON_WHEEL_UP
			if e.shift_pressed:
				# Shift + wheel pans along the track.
				_start = clampf(_start + _visible * (-0.1 if up else 0.1), 0.0, maxf(0.0, _max_start()))
				queue_redraw()
			else:
				# The wheel zooms under the mouse.
				zoom(0.8 if up else 1.25, e.position.x)

func _left_press(pos: Vector2) -> void:
	grab_focus()
	if pos.x < GUTTER:
		return
	if pos.y < RULER_H:
		seek_requested.emit(clampf(_dist(pos.x), 0.0, level.track_length))
		return
	var hit := _event_at(pos)
	if hit != null:
		event_selected.emit(hit)
		_drag = hit
		_drag_started = false
		if _on_resize_handle(hit, pos):
			_drag_mode = "resize"
		else:
			_drag_mode = "move"
			_drag_offset = _distance_of(hit) - _dist(pos.x)
		return
	if tool != "select":
		var d := clampf(_snap(_dist(pos.x)), 0.0, level.track_length)
		place_requested.emit(tool, d, _lane_at(pos.y))
		return
	event_selected.emit(null)

func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		_mouse = Vector2(-1.0, -1.0)
		if tool == "sprint_jump":
			queue_redraw()

func _on_motion(e: InputEventMouseMotion) -> void:
	var pos := e.position
	if _panning:
		var delta := -(pos.x - _pan_x) / _view_w() * _visible
		_start = clampf(_pan_start + delta, 0.0, maxf(0.0, _max_start()))
		queue_redraw()
		return
	if _drag != null:
		if not _drag_started:
			_drag_started = true
			edit_started.emit()
		if _drag_mode == "resize":
			_drag.length = maxf(1.0, _snap(_dist(pos.x)) - _drag.distance)
			_drag.length = minf(_drag.length, level.track_length - _drag.distance)
		elif _drag.is_music_event():
			if beat_of_distance.is_valid():
				_drag.beat = maxf(0.0, float(beat_of_distance.call(clampf(_dist(pos.x) + _drag_offset, 0.0, level.track_length))))
		else:
			_drag.distance = clampf(_snap(_dist(pos.x) + _drag_offset), 0.0, level.track_length - (_drag.length if LevelEventSchema.has_length(_drag.type) else 0.0))
			if LevelEventSchema.is_lane_bound(_drag.type):
				_drag.lane = _lane_at(pos.y)
		edit_changed.emit()
		queue_redraw()
		return
	_mouse = pos
	if tool == "sprint_jump":
		queue_redraw()
	var h := _event_at(pos)
	if h != _hover:
		_hover = h
		queue_redraw()
	if h != null and _on_resize_handle(h, pos):
		mouse_default_cursor_shape = CURSOR_HSIZE
	elif h != null:
		mouse_default_cursor_shape = CURSOR_DRAG
	else:
		mouse_default_cursor_shape = CURSOR_ARROW if tool == "select" else CURSOR_CROSS
	if pos.x >= GUTTER:
		cursor_info.emit("%.0f m   ·   %s lane" % [_snap(_dist(pos.x)), LevelEventSchema.LANE_NAMES[_lane_at(pos.y)]])

# --- drawing -----------------------------------------------------------------

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), C_BG)
	if level == null:
		return
	for lane in 3:
		draw_rect(Rect2(GUTTER, _lane_y(lane), size.x - GUTTER, _lane_h()), C_LANE_A if lane % 2 == 0 else C_LANE_B)
		draw_line(Vector2(GUTTER, _lane_y(lane)), Vector2(size.x, _lane_y(lane)), C_FRAME, 1.0)
	_draw_grid()
	# Track end.
	var end_x := _x(level.track_length)
	if end_x < size.x:
		draw_rect(Rect2(end_x, RULER_H, size.x - end_x, size.y - RULER_H), Color(0, 0, 0, 0.5))
		draw_line(Vector2(end_x, RULER_H), Vector2(end_x, size.y), Color(1, 0.8, 0.3), 2.0)
	_draw_time_lines()
	_draw_speed_bands()
	_draw_note_marks()
	for ev in level.events:
		_draw_event(ev)
	# While placing a Sprint Jump, show where each part would fall.
	if tool == "sprint_jump" and _mouse.x >= GUTTER and _mouse.y >= RULER_H and get_global_rect().has_point(get_global_mouse_position()):
		var ghost := LevelEvent.create("sprint_jump", -1)
		ghost.distance = clampf(_snap(_dist(_mouse.x)), 0.0, level.track_length)
		_draw_event(ghost)
	_draw_playhead()
	_draw_gutter()
	draw_rect(Rect2(Vector2.ZERO, size), C_FRAME, false, 1.0)

## Faint dots at the distance each chart note will be reached, in every lane,
## so obstacles can be placed on the beat. Long notes get a faint bar.
func _draw_note_marks() -> void:
	var left := GUTTER
	for i in note_starts.size():
		var d := note_starts[i]
		var end := note_ends[i] if i < note_ends.size() else d
		if end < _start - 1.0 or d > _start + _visible + 1.0:
			continue
		var x := _x(d)
		for lane in 3:
			var y := _lane_y(lane) + _lane_h() * 0.5
			if end - d > 0.5:
				draw_line(Vector2(maxf(x, left), y), Vector2(maxf(_x(end), left), y), C_NOTE_DOT, 3.0)
			if x >= left:
				draw_circle(Vector2(x, y), 3.0, C_NOTE_DOT)

## Faint vertical lines at whole seconds of the run, labelled along the bottom.
func _draw_time_lines() -> void:
	if time_speed <= 0.0:
		return
	var font := get_theme_default_font()
	var px_per_s := _view_w() / _visible * time_speed
	var step := 1.0
	for cand in [1.0, 2.0, 5.0, 10.0, 15.0, 30.0, 60.0, 120.0]:
		step = cand
		if cand * px_per_s >= 60.0:
			break
	var t := ceilf(_start / time_speed / step) * step
	var guard := 0
	while t * time_speed <= _start + _visible and guard < 2000:
		guard += 1
		var x := _x(t * time_speed)
		if x >= GUTTER:
			draw_line(Vector2(x, RULER_H), Vector2(x, size.y), C_TIME, 1.0)
			var label := "%d:%02d" % [int(t) / 60, int(t) % 60]
			draw_string(font, Vector2(x + 3, size.y - 4), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_TIME_TEXT)
		t += step

func _draw_playhead() -> void:
	if playhead < 0.0 or playhead < _start or playhead > _start + _visible:
		return
	var x := _x(playhead)
	if x < GUTTER:
		return
	draw_line(Vector2(x, RULER_H - 8.0), Vector2(x, size.y), C_PLAYHEAD, 2.0)
	draw_colored_polygon(PackedVector2Array([Vector2(x - 6.0, RULER_H - 14.0), Vector2(x + 6.0, RULER_H - 14.0), Vector2(x, RULER_H - 5.0)]), C_PLAYHEAD)

func _draw_grid() -> void:
	var font := get_theme_default_font()
	var px_per_m := _view_w() / _visible
	var step := 1.0
	for cand in [1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0, 200.0, 500.0]:
		step = cand
		if cand * px_per_m >= 70.0:
			break
	var d := ceilf(_start / step) * step
	var guard := 0
	while d <= _start + _visible and guard < 2000:
		guard += 1
		var x := _x(d)
		var major := fmod(d, step * 5.0) < 0.001
		draw_line(Vector2(x, RULER_H - 7), Vector2(x, size.y), C_GRID_MAJOR if major else C_GRID, 1.0)
		draw_string(font, Vector2(x + 4, RULER_H - 10), "%d m" % int(d), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, C_TEXT)
		d += step

func _draw_gutter() -> void:
	draw_rect(Rect2(0, 0, GUTTER, size.y), C_BG)
	draw_line(Vector2(GUTTER, 0), Vector2(GUTTER, size.y), C_FRAME, 1.0)
	var font := get_theme_default_font()
	for lane in 3:
		draw_string(font, Vector2(8, _lane_y(lane) + _lane_h() * 0.5 + 5), LevelEventSchema.LANE_NAMES[lane], HORIZONTAL_ALIGNMENT_LEFT, GUTTER - 10, 13, C_TEXT)
	draw_string(font, Vector2(8, 20), "Distance", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.74, 0.64, 0.8))

func _draw_event(ev: LevelEvent) -> void:
	var col := LevelEventSchema.get_color(ev.type)
	var r := _rect_of(ev)
	if r.end.x < GUTTER or r.position.x > size.x:
		return
	var lit := ev == selected
	var font := get_theme_default_font()
	if ev.is_music_event():
		var mx := r.get_center().x
		var preset := String(ev.params.get("preset", ""))
		var mcol: Color = col if ev.type == "speed_change" else LevelBeatStrip.PRESET_COLORS.get(preset, col)
		var flag_text := "→ " + preset
		if ev.type == "speed_change":
			flag_text = "×%.2f" % float(ev.params.get("speed", 1.0))
		elif float(ev.params.get("speed", 0.0)) > 0.0:
			flag_text += "  ×%.2f" % float(ev.params.get("speed", 0.0))
		draw_line(Vector2(mx, RULER_H), Vector2(mx, size.y), Color(mcol, 0.9), 3.0 if lit else 2.0)
		draw_colored_polygon(PackedVector2Array([Vector2(mx, RULER_H + 2), Vector2(mx + 120, RULER_H + 2), Vector2(mx + 112, RULER_H + 12), Vector2(mx + 120, RULER_H + 22), Vector2(mx, RULER_H + 22)]), Color(mcol, 0.85))
		draw_string(font, Vector2(mx + 6, RULER_H + 17), flag_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.05, 0.05, 0.1))
		if lit:
			draw_rect(r, Color(1, 0.92, 0.82, 0.8), false, 1.0)
		return
	match ev.type:
		"obstacle":
			var count := int(ev.params.get("count", 1))
			var step_px := _x(ev.distance + float(ev.params.get("spacing", 14.0))) - _x(ev.distance)
			for k in maxi(count, 1):
				var item := Rect2(r.position.x + step_px * k, r.position.y, 26.0, r.size.y)
				draw_rect(item.grow(2.0), Color(0, 0, 0, 0.7))
				draw_rect(item, col)
			var kind_label := String(ev.params.get("kind", ""))
			if count > 1:
				kind_label += " x%d" % count
			draw_string(font, Vector2(r.position.x, r.position.y - 4), kind_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_TEXT)
		"fragment":
			var cyf := r.position.y + r.size.y * 0.5
			var spacing_px := _x(ev.distance + float(ev.params.get("spacing", 6.0))) - _x(ev.distance)
			draw_line(Vector2(r.position.x + 10.0, cyf), Vector2(r.end.x - 10.0, cyf), Color(col, 0.35), 2.0)
			for k in int(ev.params.get("count", 5)):
				var fx := r.position.x + 10.0 + spacing_px * k
				draw_circle(Vector2(fx, cyf), 7.0, Color(0, 0, 0, 0.7))
				draw_circle(Vector2(fx, cyf), 5.0, col)
			draw_string(font, Vector2(r.position.x, r.position.y - 3), "x%d" % int(ev.params.get("count", 5)), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_TEXT)
		"wind_zone":
			draw_rect(r, Color(col, 0.16))
			draw_rect(r, Color(col, 0.7), false, 2.0)
			var dir := 1.0 if String(ev.params.get("direction", "right")) == "right" else -1.0
			var cy := r.position.y + r.size.y * 0.5
			var ax := r.position.x + r.size.x * 0.5
			if r.size.x > 40.0:
				for k in 3:
					var yy := RULER_H + _lane_h() * (k + 0.5)
					draw_line(Vector2(ax - 14, yy), Vector2(ax + 14, yy), Color(col, 0.8), 2.0)
					draw_line(Vector2(ax + 14 * dir, yy), Vector2(ax + 6 * dir, yy - 6), Color(col, 0.8), 2.0)
					draw_line(Vector2(ax + 14 * dir, yy), Vector2(ax + 6 * dir, yy + 6), Color(col, 0.8), 2.0)
			draw_rect(Rect2(r.end.x - 4, r.position.y, 4, r.size.y), Color(col, 0.9))   # resize grip
			draw_string(font, Vector2(r.position.x + 6, r.position.y + 14), "Wind  %.0f m" % ev.length, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, C_TEXT)
		"animal_crossing":
			draw_line(Vector2(r.get_center().x, RULER_H), Vector2(r.get_center().x, size.y), Color(col, 0.35), 2.0)
			var cx := r.get_center().x
			var ltr := String(ev.params.get("direction", "left_to_right")) == "left_to_right"
			var cy2 := RULER_H + _lane_h() * 1.5
			draw_circle(Vector2(cx, cy2), 13.0, Color(0, 0, 0, 0.7))
			draw_circle(Vector2(cx, cy2), 11.0, col)
			draw_string(font, Vector2(cx - 4, cy2 + 5), "A", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.1, 0.07, 0.0))
			var ay := RULER_H + _lane_h() * (0.5 if ltr else 2.5)
			var by := RULER_H + _lane_h() * (2.5 if ltr else 0.5)
			draw_line(Vector2(cx, ay), Vector2(cx, by), Color(col, 0.9), 3.0)
			draw_string(font, Vector2(cx + 14, RULER_H + 16), String(ev.params.get("animal", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_TEXT)
		"oncoming_vehicle":
			var cx := r.get_center().x
			draw_line(Vector2(cx, RULER_H), Vector2(cx, size.y), Color(col, 0.35), 2.0)
			var ltr := String(ev.params.get("direction", "towards_player")) == "towards_player"
			var cy2 := RULER_H + _lane_h() * 1.5
			draw_circle(Vector2(cx, cy2), 13.0, Color(0, 0, 0, 0.7))
			draw_circle(Vector2(cx, cy2), 11.0, col)
			draw_string(font, Vector2(cx - 4, cy2 + 5), "V", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.1, 0.07, 0.0))
			# Arrow showing approach direction
			var ay := RULER_H + _lane_h() * (0.5 if ltr else 2.5)
			var by := RULER_H + _lane_h() * (2.5 if ltr else 0.5)
			draw_line(Vector2(cx, ay), Vector2(cx, by), Color(col, 0.9), 3.0)
			draw_string(font, Vector2(cx + 14, RULER_H + 16), String(ev.params.get("vehicle", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_TEXT)

		"sprint_jump":
			var offset := float(ev.params.get("trigger_offset", 150.0))
			var zone := float(ev.params.get("sprint_zone_length", 70.0))
			var warn_x := _x(ev.distance - offset)
			var start_x := _x(ev.distance - zone - SprintJumpSystem.LEAD_IN)
			var mash_x := _x(ev.distance - zone)
			var kick_x := _x(ev.distance - SprintJumpSystem.KICK_LENGTH)
			var jump_x := _x(ev.distance)
			var top := RULER_H + 2.0
			var h := size.y - RULER_H - 4.0
			# Mash zone: the downhill where every press counts.
			draw_rect(Rect2(mash_x, top, jump_x - mash_x, h), Color(col, 0.2))
			# Take-off kick ramp.
			draw_rect(Rect2(kick_x, top, jump_x - kick_x, h), Color(col, 0.35))
			# Lead-in rise before the downhill.
			draw_rect(Rect2(start_x, top + h * 0.8, mash_x - start_x, h * 0.2), Color(col, 0.3))
			draw_line(Vector2(warn_x, RULER_H), Vector2(warn_x, size.y), Color(col, 0.55), 1.0)
			draw_line(Vector2(start_x, RULER_H), Vector2(start_x, size.y), Color(0.55, 0.9, 1.0, 0.9), 2.0)
			draw_line(Vector2(mash_x, RULER_H), Vector2(mash_x, size.y), Color(1.0, 0.85, 0.3, 1.0), 3.0)
			draw_line(Vector2(jump_x, RULER_H), Vector2(jump_x, size.y), Color(1, 1, 1, 1.0), 4.0)
			# Arrow along the mash zone, pointing at the jump.
			var ay := top + h * 0.5
			draw_line(Vector2(mash_x + 4, ay), Vector2(jump_x - 4, ay), Color(1.0, 0.85, 0.3, 0.8), 2.0)
			draw_colored_polygon(PackedVector2Array([Vector2(jump_x - 4, ay), Vector2(jump_x - 14, ay - 6), Vector2(jump_x - 14, ay + 6)]), Color(1.0, 0.85, 0.3, 0.9))
			_flag(font, warn_x, top + h * 0.12, "WARNING", Color(col, 0.9), Color(0.1, 0.0, 0.05))
			_flag(font, start_x, top + h * 0.88, "RAMP STARTS", Color(0.55, 0.9, 1.0), Color(0.02, 0.05, 0.1))
			_flag(font, mash_x, top + h * 0.28, "START MASHING", Color(1.0, 0.85, 0.3), Color(0.12, 0.08, 0.0))
			_flag(font, jump_x, top + h * 0.7, "JUMP", Color(1, 1, 1), Color(0.1, 0.0, 0.05), true)
	if lit:
		draw_rect(r.grow(4.0), C_SEL, false, 2.0)
	elif ev == _hover:
		draw_rect(r.grow(3.0), Color(1, 0.92, 0.82, 0.45), false, 1.0)
