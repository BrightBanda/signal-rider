extends Control
class_name LevelBeatStrip

# ---------------------------------------------------------------------------
# Signal Rider — Level editor: beat strip
# ---------------------------------------------------------------------------
# The song timeline for MUSIC_BEAT events (Environment Shift). X is in beats,
# with bar lines from the chart's time signature. Gradual transitions are
# drawn as a band so you can see when the look starts and finishes changing.
# ---------------------------------------------------------------------------

signal place_requested(type_name: String, beat: float)
signal event_selected(ev: LevelEvent)
signal edit_started
signal edit_changed
signal delete_requested(ev: LevelEvent)

const GUTTER: float = 70.0
const RULER_H: float = 26.0
const PRESET_COLORS := {
	"natural": Color(0.45, 0.8, 0.4),
	"sunset": Color(1.0, 0.6, 0.3),
	"neon": Color(0.75, 0.4, 1.0),
	"night": Color(0.3, 0.45, 0.85),
}

var level: LevelData = null
var selected: LevelEvent = null
var tool: String = "select"
var bpm: float = 120.0
var total_beats: float = 128.0
var beats_per_bar: int = 4
var snap_beats: float = 1.0

var _start: float = 0.0
var _visible: float = 64.0
var _drag: LevelEvent = null
var _drag_started: bool = false
var _hover: LevelEvent = null
var _panning: bool = false
var _pan_x: float = 0.0
var _pan_start: float = 0.0

func _ready() -> void:
	clip_contents = true
	mouse_filter = MOUSE_FILTER_STOP
	focus_mode = FOCUS_CLICK

func set_level(l: LevelData) -> void:
	level = l
	queue_redraw()

func set_selected(ev: LevelEvent) -> void:
	selected = ev
	queue_redraw()

func set_tool(t: String) -> void:
	tool = t
	queue_redraw()

func set_song(p_bpm: float, p_total_beats: float, p_beats_per_bar: int) -> void:
	bpm = maxf(p_bpm, 1.0)
	total_beats = maxf(p_total_beats, 16.0)
	beats_per_bar = maxi(p_beats_per_bar, 1)
	_visible = clampf(_visible, 8.0, total_beats)
	queue_redraw()

func _view_w() -> float:
	return maxf(1.0, size.x - GUTTER)

func _x(beat: float) -> float:
	return GUTTER + (beat - _start) / _visible * _view_w()

func _beat(x: float) -> float:
	return _start + (x - GUTTER) / _view_w() * _visible

func _snap(b: float) -> float:
	return roundf(b / snap_beats) * snap_beats if snap_beats > 0.0 else b

func _clamp_start(v: float) -> float:
	return clampf(v, 0.0, maxf(0.0, total_beats - _visible))

func _marker_rect(ev: LevelEvent) -> Rect2:
	return Rect2(_x(ev.beat) - 11.0, RULER_H + 12.0, 22.0, size.y - RULER_H - 24.0)

func _event_at(pos: Vector2) -> LevelEvent:
	if level == null or pos.x < GUTTER:
		return null
	for i in range(level.events.size() - 1, -1, -1):
		var ev := level.events[i]
		if ev.is_music_event() and _marker_rect(ev).grow(4.0).has_point(pos):
			return ev
	return null

func _gui_input(event: InputEvent) -> void:
	if level == null:
		return
	if event is InputEventMouseButton:
		var e := event as InputEventMouseButton
		match e.button_index:
			MOUSE_BUTTON_LEFT:
				if e.pressed:
					grab_focus()
					if e.position.x < GUTTER:
						return
					var hit := _event_at(e.position)
					if hit != null:
						event_selected.emit(hit)
						_drag = hit
						_drag_started = false
					elif tool != "select" and LevelEventSchema.get_trigger(tool) == LevelEventSchema.TRIGGER_BEAT:
						place_requested.emit(tool, maxf(0.0, _snap(_beat(e.position.x))))
					else:
						event_selected.emit(null)
				else:
					_drag = null
			MOUSE_BUTTON_RIGHT:
				if e.pressed:
					var ev := _event_at(e.position)
					if ev != null:
						delete_requested.emit(ev)
			MOUSE_BUTTON_MIDDLE:
				_panning = e.pressed
				_pan_x = e.position.x
				_pan_start = _start
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if e.pressed:
					var up := e.button_index == MOUSE_BUTTON_WHEEL_UP
					if e.ctrl_pressed:
						var anchor := _beat(e.position.x)
						var ratio := (anchor - _start) / _visible
						_visible = clampf(_visible * (0.8 if up else 1.25), 8.0, total_beats)
						_start = _clamp_start(anchor - _visible * ratio)
					else:
						_start = _clamp_start(_start + _visible * (-0.1 if up else 0.1))
					queue_redraw()
		accept_event()
	elif event is InputEventMouseMotion:
		var m := event as InputEventMouseMotion
		if _panning:
			_start = _clamp_start(_pan_start - (m.position.x - _pan_x) / _view_w() * _visible)
			queue_redraw()
		elif _drag != null:
			if not _drag_started:
				_drag_started = true
				edit_started.emit()
			_drag.beat = maxf(0.0, _snap(_beat(m.position.x)))
			edit_changed.emit()
			queue_redraw()
		else:
			var h := _event_at(m.position)
			if h != _hover:
				_hover = h
				queue_redraw()
		accept_event()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.043, 0.067, 0.114))
	draw_rect(Rect2(GUTTER, RULER_H, size.x - GUTTER, size.y - RULER_H), Color(0.063, 0.094, 0.157))
	var font := get_theme_default_font()
	# Bars and beats.
	var ppb := _view_w() / _visible
	var b := floorf(_start)
	var guard := 0
	while b <= _start + _visible and guard < 5000:
		guard += 1
		var x := _x(b)
		var is_bar := int(b) % beats_per_bar == 0
		if x >= GUTTER:
			draw_line(Vector2(x, RULER_H - (10 if is_bar else 5)), Vector2(x, size.y), Color(0.6, 0.7, 0.9, 0.32 if is_bar else 0.1), 1.0)
			if is_bar and ppb * beats_per_bar >= 36.0:
				var secs := b * 60.0 / bpm
				draw_string(font, Vector2(x + 4, RULER_H - 10), "%d  (%d:%02d)" % [int(b) / beats_per_bar + 1, int(secs) / 60, int(secs) % 60], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.85, 0.9, 1.0))
		b += 1.0
	# Song end.
	var end_x := _x(total_beats)
	if end_x < size.x:
		draw_rect(Rect2(end_x, RULER_H, size.x - end_x, size.y - RULER_H), Color(0, 0, 0, 0.5))
	# Events.
	for ev in level.events:
		if ev.is_music_event():
			_draw_marker(ev, font)
	# Gutter.
	draw_rect(Rect2(0, 0, GUTTER, size.y), Color(0.043, 0.067, 0.114))
	draw_line(Vector2(GUTTER, 0), Vector2(GUTTER, size.y), Color(0.2, 0.28, 0.42, 0.8), 1.0)
	draw_string(font, Vector2(8, RULER_H + 34), "Song", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.85, 0.9, 1.0))
	draw_string(font, Vector2(8, RULER_H + 52), "beats", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.5, 0.6, 0.8))
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.2, 0.28, 0.42, 0.8), false, 1.0)

func _draw_marker(ev: LevelEvent, font: Font) -> void:
	var col: Color = PRESET_COLORS.get(String(ev.params.get("preset", "neon")), LevelEventSchema.get_color(ev.type))
	var r := _marker_rect(ev)
	if r.end.x < GUTTER or r.position.x > size.x:
		return
	# Transition band.
	var tb := float(ev.params.get("transition_beats", 0.0))
	var mode := String(ev.params.get("mode", "gradual_after"))
	if tb > 0.0 and mode != "immediate":
		var from_b := ev.beat - tb if mode == "gradual_before" else ev.beat
		var to_b := ev.beat if mode == "gradual_before" else ev.beat + tb
		draw_rect(Rect2(_x(from_b), r.position.y + 6, _x(to_b) - _x(from_b), r.size.y - 12), Color(col, 0.22))
	var cx := r.get_center().x
	var cy := r.get_center().y
	var pts := PackedVector2Array([Vector2(cx, r.position.y), Vector2(r.end.x, cy), Vector2(cx, r.end.y), Vector2(r.position.x, cy)])
	draw_colored_polygon(pts, col)
	draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color(0, 0, 0, 0.8), 2.0)
	draw_string(font, Vector2(cx + 14, cy + 5), "%s  @%.2f" % [String(ev.params.get("preset", "")).capitalize(), ev.beat], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.9, 0.95, 1.0))
	if ev == selected:
		draw_rect(r.grow(4.0), Color.WHITE, false, 2.0)
	elif ev == _hover:
		draw_rect(r.grow(3.0), Color(1, 1, 1, 0.45), false, 1.0)
