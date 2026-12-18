class_name BeatCircle
extends Control

# ---------------------------------------------------------------------------
# Signal Rider — Beat Circle (Phase 4)
# ---------------------------------------------------------------------------
# Draws a compact rhythm guide near the centre of the screen:
#   - one clear, compact target ring,
#   - beat dots travelling horizontally in from the left/right edges,
#   - a simple gold long-note head + tail,
#   - a brief target-colour flash for hits; perfect hits add two short
#     expanding rings, and missed dots fade grey.
#
# The view is driven by the RhythmJudge's note events and the MusicConductor's
# audio-clock beat position, so dot motion stays synchronised with the music.
# It is a pure view: it never reads input, moves the bike or scores.
#
# Playtest revision: the chart is small and sits near the centre so upcoming
# beats can be read in peripheral vision. The outer capture tolerance is an
# invisible zone, while un-hit dots visibly travel past the target to a larger
# miss radius. Hit feedback is limited to the colour flash plus the perfect-hit
# ripples; hold pulses and automatic white pulses stay removed.
# ---------------------------------------------------------------------------

const GOLD := Color(1.0, 0.78, 0.34, 1.0)
const WHITE := Color(1.0, 0.96, 0.88, 1.0)
const MISS_GREY := Color(0.62, 0.55, 0.68, 1.0)
const NEON_CYAN := Color(0.38, 0.93, 1.0, 1.0)

@export var conductor_path: NodePath = ^"../../../MusicConductor"
@export var judge_path: NodePath = ^"../../../RhythmJudge"

## Vertical position of the target as a fraction of screen height. 0.5 is the
## exact centre; 0.58 keeps it readable without covering the bike/horizon.
@export_range(0.35, 0.8, 0.01) var target_y_ratio: float = 0.58

## Inset from the screen border where dots spawn.
@export var edge_margin: float = 16.0

@export var dot_radius: float = 7.5
@export var long_radius: float = 11.0
@export var tail_width: float = 6.0
@export var flash_duration: float = 0.22

## Outer capture ring: the notes are hittable while their centre is inside
## this radius. It is derived from the judge's configured hit window and the
## note travel speed. Hidden by default; enable it only while tuning.
@export var show_hit_radius: bool = false
@export var hit_radius_color: Color = Color(1.0, 0.86, 0.52, 0.26)
@export var hit_radius_width: float = 1.5
@export var hit_radius_dash_count: int = 32

## Perfect-hit ripples: two rings expand out from the target ring. They are
## intentionally short and low-contrast so they do not become a second target.
@export var perfect_ripple_duration: float = 0.34
@export var perfect_ripple_expand: float = 22.0
@export var perfect_ripple_stagger: float = 0.075
@export var perfect_ripple_width: float = 2.0

## How long a missed dot stays visible while fading grey.
@export var miss_fade_duration: float = 0.3

## Optional fixed layout size for tests/embedded use. (0, 0) = use the viewport.
@export var layout_size_override: Vector2 = Vector2.ZERO

var conductor: MusicConductor
var judge: RhythmJudge

var _notes: Dictionary = {}
var _ghosts: Array = []
var _ripples: Array = []
var _flash_color: Color = WHITE
var _flash_dot_only: bool = false
var _flash_time: float = 0.0

## Sprint Jump mode: the circle stops showing chart notes and becomes a flashing
## effort gauge. Driven by SprintJumpSystem; the circle still never reads input.
var sprint_active: bool = false
var sprint_effort: float = 0.0     # 0..1 of max effort
var sprint_required: float = 0.5   # 0..1 marker for the success threshold
var sprint_time: float = 0.0

func set_sprint_mode(active: bool) -> void:
	sprint_active = active
	sprint_time = 0.0
	queue_redraw()

func set_sprint_effort(effort_fraction: float, required_fraction: float) -> void:
	sprint_effort = clampf(effort_fraction, 0.0, 1.0)
	sprint_required = clampf(required_fraction, 0.0, 1.0)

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
	if sprint_active:
		sprint_time += delta
	if _flash_time > 0.0:
		_flash_time = maxf(0.0, _flash_time - delta)

	for i in range(_ripples.size() - 1, -1, -1):
		var ripple: Dictionary = _ripples[i]
		ripple["age"] = float(ripple["age"]) + delta
		if float(ripple["age"]) >= float(ripple["duration"]):
			_ripples.remove_at(i)

	for i in range(_ghosts.size() - 1, -1, -1):
		var ghost: Dictionary = _ghosts[i]
		var gpos: Vector2 = ghost["pos"]
		var gdir: Vector2 = ghost["dir"]
		ghost["t"] = float(ghost["t"]) + delta
		ghost["pos"] = gpos + gdir * float(ghost["speed"]) * delta
		if float(ghost["t"]) >= float(ghost["duration"]):
			_ghosts.remove_at(i)

	if conductor != null:
		var now_beat: float = conductor.get_beat_position()
		for id in _notes.keys():
			var note: Dictionary = _notes[id]
			var end_beat := float(note.get("target_beat", 0.0)) + float(note.get("duration_beats", 0.0))
			if now_beat > end_beat + 1.0:
				_notes.erase(id)

	queue_redraw()

# ---------------------------------------------------------------------------
# Note events from the judge
# ---------------------------------------------------------------------------

func _on_note_spawned(note: Dictionary) -> void:
	var id := int(note.get("id", 0))
	_notes[id] = note.duplicate(true)

func _on_note_resolved(note: Dictionary, result: String) -> void:
	var id := int(note.get("id", 0))
	_notes.erase(id)

	# Misses must not flash the target like a tap does. The dot itself is
	# turned grey and allowed to drift past the circle while fading.
	if result == "miss":
		_spawn_miss_ghost(note)
		return

	# Every hit (perfect, early or late) flashes the outline light blue. Only perfect hits also send out ripples.
	_flash_dot_only = false
	_set_flash(_result_color(result))
	if result == "perfect":
		_spawn_perfect_ripples()

func _spawn_perfect_ripples() -> void:
	# Two short rings start on the target ring and expand outward. The first
	# starts immediately; the second follows after a small stagger.
	var start_radius := get_target_radius()
	for i in range(2):
		_ripples.append({
			"age": -perfect_ripple_stagger * float(i),
			"duration": perfect_ripple_duration,
			"start_radius": start_radius,
			"expand": perfect_ripple_expand,
			"width": perfect_ripple_width,
		})

func _spawn_miss_ghost(note: Dictionary) -> void:
	var now_beat := float(note.get("target_beat", 0.0))
	if conductor != null:
		now_beat = conductor.get_beat_position()

	var pos := get_note_position(note, now_beat)
	var side := _side_for_index(int(note.get("pattern_index", 0)))
	var edge := get_edge_point(side)
	var target := get_target_center()
	var bpm := float(conductor.bpm) if conductor != null else 80.0
	var approach_sec := float(note.get("approach_beats", 1.0)) * 60.0 / maxf(bpm, 0.001)
	var speed := edge.distance_to(target) / maxf(approach_sec, 0.001)

	var radius := dot_radius
	if String(note.get("type", "short")) == "long":
		radius = long_radius

	_ghosts.append({
		"pos": pos,
		"dir": Vector2(-side, 0.0),
		"speed": speed,
		"t": 0.0,
		"duration": miss_fade_duration,
		"radius": radius,
	})

func _on_note_hold_started(note: Dictionary) -> void:
	_flash_dot_only = false
	var id := int(note.get("id", 0))
	if _notes.has(id):
		_notes[id]["state"] = "holding"
	_set_flash(GOLD)

func _on_chart_reset() -> void:
	_notes.clear()
	_ghosts.clear()
	_ripples.clear()

# ---------------------------------------------------------------------------
# Drawing
# ---------------------------------------------------------------------------

func _draw() -> void:
	var target := get_target_center()
	var radius := get_target_radius()

	# One dark plum backing disc keeps the notes readable over sky, ground and
	# hazards. A faint golden halo seats it in the sunset palette.
	draw_circle(target, radius + 10.0, Color(0.055, 0.022, 0.095, 0.6))
	draw_arc(target, radius + 5.0, 0.0, TAU, 48, Color(1.0, 0.72, 0.30, 0.24), 2.0, true)

	if sprint_active:
		_draw_sprint(target, radius)
		return

	var ring := Color(1.0, 0.89, 0.68, 0.96)
	var dot_color := Color(1.0, 0.95, 0.84, 0.95)
	if _flash_time > 0.0:
		var f := _flash_time / maxf(flash_duration, 0.001)
		if _flash_dot_only:
			dot_color = Color(_flash_color.r, _flash_color.g, _flash_color.b, 1.0)
		else:
			ring = Color(_flash_color.r, _flash_color.g, _flash_color.b, 0.55 + 0.45 * f)

	draw_arc(target, radius, 0.0, TAU, 64, ring, 2.5, true)
	draw_arc(target, radius + 2.5, 0.0, TAU, 64, Color(ring.r, ring.g, ring.b, 0.22), 1.5, true)
	draw_circle(target, maxf(2.5, radius * 0.14), dot_color)

	# The capture ring is deliberately dashed and low-contrast: it shows how
	# forgiving the input window is without becoming a second target.
	if show_hit_radius:
		_draw_dashed_ring(target, get_hit_radius(), hit_radius_color,
			hit_radius_width, hit_radius_dash_count)

	# Perfect-hit ripples start at the target ring and expand outward. Drawing
	# them before the notes keeps the approaching dots readable.
	for ripple in _ripples:
		var age := float(ripple["age"])
		if age < 0.0:
			continue
		var p := clampf(age / maxf(float(ripple["duration"]), 0.001), 0.0, 1.0)
		var ease := 1.0 - pow(1.0 - p, 2.0)
		var r := float(ripple["start_radius"]) + float(ripple["expand"]) * ease
		var alpha := (1.0 - p) * 0.85
		draw_arc(target, r, 0.0, TAU, 64, Color(NEON_CYAN.r, NEON_CYAN.g, NEON_CYAN.b, alpha), float(ripple["width"]), true)

	if conductor == null:
		return

	var now_beat: float = conductor.get_beat_position()
	for note in _notes.values():
		_draw_note(note, now_beat)

	for ghost in _ghosts:
		var gt: float = float(ghost["t"]) / maxf(float(ghost["duration"]), 0.001)
		var ga: float = (1.0 - gt) * 0.9
		var gpos: Vector2 = ghost["pos"]
		var gr: float = float(ghost["radius"])
		draw_circle(gpos, gr + 3.0, Color(0.04, 0.015, 0.075, ga * 0.7))
		var gc := MISS_GREY
		gc.a = ga
		draw_circle(gpos, gr, gc)

func _draw_sprint(target: Vector2, radius: float) -> void:
	var flash := 0.5 + 0.5 * sin(sprint_time * TAU * 4.0)   # 4 flashes a second
	var hot := Color(1.0, 0.3, 0.7).lerp(Color(1.0, 0.95, 0.4), flash)
	draw_circle(target, radius * (1.0 + 0.25 * flash), Color(hot.r, hot.g, hot.b, 0.22))
	draw_arc(target, radius, 0.0, TAU, 64, hot, 3.5, true)
	# Effort gauge around the ring, starting at the top.
	var start := -PI * 0.5
	var outer := radius + 10.0
	draw_arc(target, outer, 0.0, TAU, 64, Color(1, 1, 1, 0.18), 6.0, true)
	if sprint_effort > 0.0:
		var done := sprint_effort >= sprint_required
		draw_arc(target, outer, start, start + TAU * sprint_effort, 64,
			NEON_CYAN if done else GOLD, 6.0, true)
	var tick := start + TAU * sprint_required
	draw_line(target + Vector2(cos(tick), sin(tick)) * (outer - 8.0),
		target + Vector2(cos(tick), sin(tick)) * (outer + 8.0), Color.WHITE, 3.0)

func _draw_note(note: Dictionary, now_beat: float) -> void:
	var pos := get_note_position(note, now_beat)

	if String(note.get("type", "short")) == "long":
		var tail := get_tail_position(note, now_beat)
		draw_line(pos, tail, Color(1.0, 0.32, 0.62, 0.28), tail_width + 4.0, true)
		draw_line(pos, tail, Color(1.0, 0.80, 0.36, 0.95), tail_width, true)
		draw_circle(pos, long_radius + 3.0, Color(0.063, 0.025, 0.11, 0.78))
		draw_circle(pos, long_radius, GOLD)
	else:
		draw_circle(pos, dot_radius + 3.0, Color(0.063, 0.025, 0.11, 0.80))
		draw_circle(pos, dot_radius, WHITE)

# ---------------------------------------------------------------------------
# Geometry (public for tests)
# ---------------------------------------------------------------------------

func get_target_center() -> Vector2:
	var s := _screen_size()
	var y := s.y * clampf(target_y_ratio, 0.35, 0.8)
	return Vector2(s.x * 0.5, y)

func get_target_radius() -> float:
	var s := _screen_size()
	return clampf(minf(s.x, s.y) * 0.038, 16.0, 22.0)

## Screen-space radius in which a press captures a note. This is the hit
## window converted to pixels at the current note travel speed.
func get_hit_radius() -> float:
	return _timing_radius(get_hit_window_ms())

## Screen-space radius at which an untouched note becomes a miss. It is larger
## than the capture ring so the dot visibly leaves the target first.
func get_miss_radius() -> float:
	return _timing_radius(get_miss_window_ms())

## Number of expanding perfect-hit rings currently alive. Public for tests.
func get_ripple_count() -> int:
	return _ripples.size()

## Notes alternate sides: even pattern indices come from the left, odd from
## the right, all on the target's horizontal line.
func _side_for_index(index: int) -> int:
	return -1 if index % 2 == 0 else 1

## Spawn point for a note: the left/right screen edge, level with the target.
func get_edge_point(side: int) -> Vector2:
	var s := _screen_size()
	var target := get_target_center()
	var x := edge_margin if side < 0 else s.x - edge_margin
	return Vector2(x, target.y)

## Position of a note's head at a given absolute beat (edge -> target).
## Pending notes keep travelling past the target after their beat so the player
## sees them leave the capture ring before the miss is registered. A long note
## that is being held keeps its head parked on the target.
func get_note_position(note: Dictionary, now_beat: float) -> Vector2:
	var edge := get_edge_point(_side_for_index(int(note.get("pattern_index", 0))))
	var approach := maxf(float(note.get("approach_beats", 1.0)), 0.001)
	var p := (now_beat - float(note.get("spawn_beat", 0.0))) / approach
	p = maxf(p, 0.0)
	if String(note.get("state", "")) == "holding":
		p = minf(p, 1.0)
	return edge.lerp(get_target_center(), p)

## Position of a long note's tail end at a given absolute beat.
func get_tail_position(note: Dictionary, now_beat: float) -> Vector2:
	var edge := get_edge_point(_side_for_index(int(note.get("pattern_index", 0))))
	var approach := maxf(float(note.get("approach_beats", 1.0)), 0.001)
	var end_beat := float(note.get("target_beat", 0.0)) + float(note.get("duration_beats", 0.0))
	var t := maxf((now_beat - (end_beat - approach)) / approach, 0.0)
	return edge.lerp(get_target_center(), t)

func _timing_radius(window_ms: float) -> float:
	var target := get_target_center()
	var travel_px := get_edge_point(-1).distance_to(target)
	var approach_sec := 2.0
	if judge != null:
		approach_sec = maxf(float(judge.get("approach_seconds")), 0.001)
	return maxf(get_target_radius(), travel_px / approach_sec * maxf(window_ms, 0.0) / 1000.0)

func get_hit_window_ms() -> float:
	if judge != null and judge.has_method("get_hit_window_ms"):
		return float(judge.get_hit_window_ms())
	if conductor != null:
		return float(conductor.input_buffer_ms)
	return 150.0

func get_miss_window_ms() -> float:
	if judge != null and judge.has_method("get_miss_window_ms"):
		return float(judge.get_miss_window_ms())
	return get_hit_window_ms() + 140.0

func _draw_dashed_ring(center: Vector2, radius: float, color: Color, width: float, dashes: int) -> void:
	if radius <= 0.0 or dashes <= 0:
		return
	var step := TAU / float(dashes)
	for i in range(dashes):
		if i % 2 == 0:
			draw_arc(center, radius, float(i) * step, float(i + 1) * step, 4, color, width, true)

func _screen_size() -> Vector2:
	if layout_size_override.x > 1.0 and layout_size_override.y > 1.0:
		return layout_size_override
	var s := get_viewport_rect().size
	if s.x <= 1.0 or s.y <= 1.0:
		s = size
	return s

func _set_flash(color: Color) -> void:
	_flash_color = color
	_flash_time = flash_duration

func _result_color(result: String) -> Color:
	match result:
		"perfect", "complete":
			return NEON_CYAN
		"early", "late":
			return NEON_CYAN
		"early_release":
			return Color(1.0, 0.30, 0.38)
		"miss":
			return Color(0.62, 0.55, 0.68)
		_:
			return WHITE
