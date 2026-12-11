extends Control

# ---------------------------------------------------------------------------
# Signal Rider — Beat Circle (Phase 4)
# ---------------------------------------------------------------------------
# Draws the rhythm guide at the bottom-centre of the screen:
#   - target circle,
#   - beat dots travelling inward from the screen edges,
#   - gold long-note head + tail,
#   - hit / early / late / miss / hold feedback flashes.
#
# The view is driven by the RhythmJudge's note events and the MusicConductor's
# audio-clock beat position, so dot motion stays synchronised with the music.
# It is a pure view: it never reads input, moves the bike or scores.
# ---------------------------------------------------------------------------

const GOLD := Color(1.0, 0.8, 0.2, 1.0)
const WHITE := Color(1.0, 1.0, 1.0, 1.0)

# Fan of approach directions across the top/sides (radians; -PI/2 is up).
const ANGLES := [-2.75, -2.35, -1.95, -1.57, -1.19, -0.79, -0.39]

@export var conductor_path: NodePath = ^"../../MusicConductor"
@export var judge_path: NodePath = ^"../../RhythmJudge"

## Distance from the bottom of the screen to the target centre.
@export var bottom_margin: float = 80.0

## Inset from the screen border where dots spawn.
@export var edge_margin: float = 12.0

@export var dot_radius: float = 9.0
@export var long_radius: float = 14.0
@export var tail_width: float = 8.0
@export var flash_duration: float = 0.25

## Optional fixed layout size for tests/embedded use. (0, 0) = use the viewport.
@export var layout_size_override: Vector2 = Vector2.ZERO

var conductor
var judge

var _notes: Dictionary = {}
var _entered: Dictionary = {}
var _bursts: Array = []
var _flash_color: Color = WHITE
var _flash_time: float = 0.0

func _ready() -> void:
	add_to_group("beat_circle")
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	conductor = get_node_or_null(conductor_path)
	judge = get_node_or_null(judge_path)

	if conductor == null:
		push_warning("BeatCircle: MusicConductor not found at %s." % conductor_path)
	if judge == null:
		push_warning("BeatCircle: RhythmJudge not found at %s." % judge_path)
	else:
		judge.note_spawned.connect(_on_note_spawned)
		judge.note_resolved.connect(_on_note_resolved)
		judge.note_hold_started.connect(_on_note_hold_started)
		judge.chart_reset.connect(_on_chart_reset)

	set_process(true)

func _process(delta: float) -> void:
	if _flash_time > 0.0:
		_flash_time = maxf(0.0, _flash_time - delta)

	for i in range(_bursts.size() - 1, -1, -1):
		_bursts[i]["t"] = float(_bursts[i]["t"]) + delta
		if float(_bursts[i]["t"]) >= float(_bursts[i]["duration"]):
			_bursts.remove_at(i)

	if conductor != null:
		var now_beat: float = conductor.get_beat_position()
		for id in _notes.keys():
			var note: Dictionary = _notes[id]
			if not _entered.has(id) and now_beat >= float(note.get("target_beat", 0.0)):
				_entered[id] = true
				# Short notes flash white as they reach the target. Long notes
				# flash gold when the hold actually starts.
				if String(note.get("type", "short")) == "short":
					_set_flash(WHITE)
			var end_beat := float(note.get("target_beat", 0.0)) + float(note.get("duration_beats", 0.0))
			if now_beat > end_beat + 1.0:
				_notes.erase(id)
				_entered.erase(id)

	queue_redraw()

# ---------------------------------------------------------------------------
# Note events from the judge
# ---------------------------------------------------------------------------

func _on_note_spawned(note: Dictionary) -> void:
	var id := int(note.get("id", 0))
	_notes[id] = note.duplicate(true)
	_entered.erase(id)

func _on_note_resolved(note: Dictionary, result: String) -> void:
	var id := int(note.get("id", 0))
	_notes.erase(id)
	_entered.erase(id)

	var now_beat := float(note.get("target_beat", 0.0))
	if conductor != null:
		now_beat = conductor.get_beat_position()
	var pos := get_note_position(note, now_beat)
	if String(note.get("type", "short")) == "long":
		pos = get_target_center()

	var color := _result_color(result)
	_bursts.append({"pos": pos, "color": color, "t": 0.0, "duration": flash_duration})
	_set_flash(color)

func _on_note_hold_started(note: Dictionary) -> void:
	var id := int(note.get("id", 0))
	if _notes.has(id):
		_notes[id]["state"] = "holding"
	_set_flash(GOLD)

func _on_chart_reset() -> void:
	_notes.clear()
	_entered.clear()
	_bursts.clear()

# ---------------------------------------------------------------------------
# Drawing
# ---------------------------------------------------------------------------

func _draw() -> void:
	var target := get_target_center()
	var radius := get_target_radius()

	# Dark backing keeps dots readable over sky, ground and obstacles.
	draw_circle(target, radius + 16.0, Color(0.0, 0.0, 0.0, 0.38))
	draw_circle(target, radius - 2.0, Color(0.04, 0.07, 0.09, 0.55))

	# Pulse while a long note is held.
	var holding := false
	for note in _notes.values():
		if String(note.get("state", "")) == "holding":
			holding = true
			break
	if holding:
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * TAU * 2.0)
		draw_arc(target, radius + 9.0 + pulse * 5.0, 0.0, TAU, 48,
			Color(1.0, 0.8, 0.2, 0.25 + 0.35 * pulse), 3.0, true)

	# Target ring + feedback flash.
	var ring := Color(1.0, 1.0, 1.0, 0.9)
	if _flash_time > 0.0:
		var f := _flash_time / maxf(flash_duration, 0.001)
		ring = Color(_flash_color.r, _flash_color.g, _flash_color.b, 1.0 - 0.3 * (1.0 - f))
		var c := _flash_color
		c.a = f * 0.9
		draw_arc(target, radius + 5.0 + (1.0 - f) * 24.0, 0.0, TAU, 48, c, 3.0, true)

	draw_arc(target, radius, 0.0, TAU, 64, ring, 3.0, true)
	draw_arc(target, radius - 7.0, 0.0, TAU, 48, Color(1.0, 1.0, 1.0, 0.18), 1.0, true)
	draw_circle(target, radius * 0.16, Color(1.0, 1.0, 1.0, 0.9))

	if conductor == null:
		return

	var now_beat: float = conductor.get_beat_position()
	for note in _notes.values():
		_draw_note(note, now_beat)

	for burst in _bursts:
		var t: float = float(burst["t"]) / maxf(float(burst["duration"]), 0.001)
		var c: Color = burst["color"]
		c.a = (1.0 - t) * 0.85
		draw_arc(burst["pos"], radius + 10.0 + t * 46.0, 0.0, TAU, 40, c, 3.0, true)

func _draw_note(note: Dictionary, now_beat: float) -> void:
	var pos := get_note_position(note, now_beat)

	if String(note.get("type", "short")) == "long":
		var tail := get_tail_position(note, now_beat)
		draw_line(pos, tail, Color(1.0, 0.72, 0.1, 0.30), tail_width + 7.0, true)
		draw_line(pos, tail, Color(1.0, 0.82, 0.22, 0.95), tail_width, true)
		draw_circle(pos, long_radius + 4.0, Color(0.0, 0.0, 0.0, 0.75))
		draw_circle(pos, long_radius, GOLD)
		draw_arc(pos, long_radius + 7.0, 0.0, TAU, 24, Color(1.0, 0.88, 0.4, 0.9), 2.0, true)
	else:
		draw_circle(pos, dot_radius + 4.0, Color(0.0, 0.0, 0.0, 0.78))
		draw_circle(pos, dot_radius, WHITE)
		draw_arc(pos, dot_radius + 7.0, 0.0, TAU, 20, Color(1.0, 1.0, 1.0, 0.9), 1.5, true)

# ---------------------------------------------------------------------------
# Geometry (public for tests)
# ---------------------------------------------------------------------------

func get_target_center() -> Vector2:
	var s := _screen_size()
	var margin := maxf(bottom_margin, s.y * 0.14)
	return Vector2(s.x * 0.5, s.y - margin)

func get_target_radius() -> float:
	var s := _screen_size()
	return maxf(26.0, minf(s.x, s.y) * 0.055)

## Position of a note's head at a given absolute beat (edge -> target).
func get_note_position(note: Dictionary, now_beat: float) -> Vector2:
	var edge := get_edge_point(_angle_for_index(int(note.get("pattern_index", 0))))
	var approach := maxf(float(note.get("approach_beats", 1.0)), 0.001)
	var p := clampf((now_beat - float(note.get("spawn_beat", 0.0))) / approach, 0.0, 1.0)
	return edge.lerp(get_target_center(), p)

## Position of a long note's tail end at a given absolute beat.
func get_tail_position(note: Dictionary, now_beat: float) -> Vector2:
	var edge := get_edge_point(_angle_for_index(int(note.get("pattern_index", 0))))
	var approach := maxf(float(note.get("approach_beats", 1.0)), 0.001)
	var end_beat := float(note.get("target_beat", 0.0)) + float(note.get("duration_beats", 0.0))
	var t := clampf((now_beat - (end_beat - approach)) / approach, 0.0, 1.0)
	return edge.lerp(get_target_center(), t)

## Where a ray from the target at `angle` meets the screen edge.
func get_edge_point(angle: float) -> Vector2:
	var target := get_target_center()
	var s := _screen_size()
	var dir := Vector2(cos(angle), sin(angle))
	var t := INF

	if absf(dir.x) > 0.0001:
		var tx: float
		if dir.x > 0.0:
			tx = ((s.x - edge_margin) - target.x) / dir.x
		else:
			tx = (edge_margin - target.x) / dir.x
		t = minf(t, tx)

	if absf(dir.y) > 0.0001:
		var ty: float
		if dir.y > 0.0:
			ty = ((s.y - edge_margin) - target.y) / dir.y
		else:
			ty = (edge_margin - target.y) / dir.y
		t = minf(t, ty)

	if is_inf(t) or t < 0.0:
		t = 0.0
	return target + dir * t

func _screen_size() -> Vector2:
	if layout_size_override.x > 1.0 and layout_size_override.y > 1.0:
		return layout_size_override
	var s := get_viewport_rect().size
	if s.x <= 1.0 or s.y <= 1.0:
		s = size
	return s

func _angle_for_index(index: int) -> float:
	return ANGLES[index % ANGLES.size()]

func _set_flash(color: Color) -> void:
	_flash_color = color
	_flash_time = flash_duration

func _result_color(result: String) -> Color:
	match result:
		"perfect", "complete":
			return Color(0.2, 1.0, 0.4)
		"early", "late", "early_release":
			return Color(1.0, 0.25, 0.2)
		"miss":
			return Color(0.7, 0.7, 0.7)
		_:
			return WHITE
