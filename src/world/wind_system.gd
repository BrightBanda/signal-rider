extends Node
class_name WindSystem

# ---------------------------------------------------------------------------
# Signal Rider — Wind zones (Gameplay Events, Phase 5a)
# ---------------------------------------------------------------------------
# While the bike is inside a wind zone, wind pressure builds up. When it
# reaches PUSH_THRESHOLD the bike is shoved one lane in the wind's direction
# and the pressure resets. Tucking (hold S / Down) reduces how fast pressure
# builds by the zone's `tuck_reduction` and sheds TUCK_DRAIN per second, so a
# tucked rider holds their lane. Pressure builds slowly enough to leave about
# three seconds to tuck.
# Pressure drains when no wind is active.
#
# Wind is a world-position effect: it is driven by the LevelRuntime zone
# start/end calls and never touches the music clock.
# ---------------------------------------------------------------------------

signal wind_started(ev: LevelEvent)
signal wind_ended(ev: LevelEvent)
signal pressure_changed(pressure: float)   # 0..1
signal pushed(direction: int)

const PUSH_THRESHOLD: float = 1.6   # strength-seconds of wind needed per push (a ~3 s window to tuck)
const TUCK_DRAIN: float = 0.5       # pressure a tucked rider sheds per second
const DRAIN_RATE: float = 1.0
const MARKER_CHEVRON_ALPHA: float = 0.22
const CHEVRON_SPACING_Z: float = 7.0
const CHEVRON_SCROLL_SPEED: float = 2.6
const CHEVRON_ROW_A := [-3.2, 0.0, 3.2]
const CHEVRON_ROW_B := [-1.6, 1.6]

var bike: Bike = null
var hud: Node = null
var floor_root: Node3D = null
var pressure: float = 0.0
var push_count: int = 0
var _active: Array[LevelEvent] = []
var _markers: Dictionary = {}
var _marker_meta: Dictionary = {}
var _pulse: float = 0.0

func setup(p_bike: Bike, p_hud: Node, p_floor_root: Node3D) -> void:
	bike = p_bike
	hud = p_hud
	floor_root = p_floor_root

func is_windy() -> bool:
	return not _active.is_empty()

func handle(ev: LevelEvent, phase: String) -> void:
	if phase == "start":
		if not _active.has(ev):
			_active.append(ev)
		_show_marker(ev, true)
		if hud != null and hud.has_method("show_message"):
			hud.show_message("Crosswind!  Hold S to tuck", 2.0)
		wind_started.emit(ev)
	else:
		_active.erase(ev)
		_show_marker(ev, false)
		wind_ended.emit(ev)

func _physics_process(delta: float) -> void:
	step(delta)

## One simulation step. Public so tests can drive it deterministically.
func step(delta: float) -> void:
	if bike == null:
		return
	var before := pressure
	if _active.is_empty():
		pressure = maxf(0.0, pressure - DRAIN_RATE * delta)
	else:
		var tucking := bike.is_tucking()
		# Strongest wind decides the direction; strengths from overlapping
		# zones add up.
		var rate := 0.0
		var full_rate := 0.0   # what the wind would add to an untucked rider
		var best: LevelEvent = _active[0]
		for ev in _active:
			var strength := float(ev.params.get("strength", 0.5))
			full_rate += strength
			if tucking:
				strength *= 1.0 - clampf(float(ev.params.get("tuck_reduction", 0.6)), 0.0, 1.0)
			rate += strength
			if float(ev.params.get("strength", 0.0)) > float(best.params.get("strength", 0.0)):
				best = ev
		if tucking:
			# A tucked rider holds their line: pressure only builds if the wind
			# is stronger than the tuck can shed.
			pressure = maxf(0.0, pressure + (rate - TUCK_DRAIN) * delta)
		else:
			pressure += rate * delta
		if pressure >= _threshold_for(best, full_rate):
			pressure = 0.0
			var dir := 1 if String(best.params.get("direction", "right")) == "right" else -1
			if bike.push_lane(dir):
				push_count += 1
				pushed.emit(dir)
	if not is_equal_approx(before, pressure):
		pressure_changed.emit(clampf(pressure / (_threshold_for(_active[0], 1.0) if not _active.is_empty() else PUSH_THRESHOLD), 0.0, 1.0))

## Pressure needed for a push. The bike now rides at a steady song-locked speed
## (about 20 m/s), so a short zone lasts only a second or two. The threshold is
## capped so an untucked rider is always shoved at least once, well before the
## zone ends; a tucked rider still holds the lane because the tuck sheds
## pressure faster than the wind adds it.
func _threshold_for(ev: LevelEvent, full_rate: float) -> float:
	var speed := maxf(bike.get_travel_speed(), 1.0)
	var zone_seconds := maxf(ev.length, 1.0) / speed
	return clampf(0.45 * zone_seconds * maxf(full_rate, 0.05), 0.25, PUSH_THRESHOLD)

# Visual-only animation of the floor chevrons: they slide in the wind's push
# direction and gently pulse. Never called from step(), so it cannot affect
# gameplay or the event clocks.
func _process(delta: float) -> void:
	if _marker_meta.is_empty():
		return
	_pulse += delta
	for id in _marker_meta.keys():
		var meta: Dictionary = _marker_meta[id]
		var dir: float = float(meta["dir"])
		var limit: float = float(meta["limit"])
		var wrap: float = limit * 2.0 + 2.4
		for entry in meta["chevrons"]:
			var pivot: Node3D = entry["node"]
			var mat: StandardMaterial3D = entry["mat"]
			var x: float = pivot.position.x + dir * CHEVRON_SCROLL_SPEED * delta
			if x > limit + 1.2:
				x -= wrap
			elif x < -limit - 1.2:
				x += wrap
			pivot.position.x = x
			mat.albedo_color.a = MARKER_CHEVRON_ALPHA \
				+ 0.04 * sin(_pulse * 3.2 + float(entry["phase"]))

# Floor telegraph for a wind zone: a faint strip plus chevron arrows that point
# and slide in the zone's actual push direction, so the direction is readable
# before the wind shoves the bike.
func _show_marker(ev: LevelEvent, on: bool) -> void:
	if floor_root == null or bike == null:
		return
	if not on:
		if _marker_meta.has(ev.id):
			var old: Node3D = _marker_meta[ev.id]["node"]
			if is_instance_valid(old):
				old.visible = false
			_marker_meta.erase(ev.id)
		_markers.erase(ev.id)
		return
	if _markers.has(ev.id):
		var existing: Node3D = _markers[ev.id]
		if is_instance_valid(existing):
			existing.visible = true
		return
	var marker := _build_marker(ev)
	floor_root.add_child(marker)
	_markers[ev.id] = marker

func _build_marker(ev: LevelEvent) -> Node3D:
	var dir := 1.0 if String(ev.params.get("direction", "right")) == "right" else -1.0
	var width: float = bike.lane_width * bike.lane_count + 1.0
	var length: float = maxf(ev.length, 4.0)
	var root := Node3D.new()
	root.name = "WindMarker_%d" % ev.id

	# Faint floor strip so the zone extent stays readable.
	var strip := MeshInstance3D.new()
	var strip_mesh := BoxMesh.new()
	strip_mesh.size = Vector3(width, 0.02, length)
	strip.mesh = strip_mesh
	strip.material_override = _make_marker_material(Color(0.4, 0.8, 0.9, 0.04))
	strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(strip)

	# Chevron arrows pointing in the push direction.
	var bar_mesh := BoxMesh.new()
	bar_mesh.size = Vector3.ONE
	var rows := maxi(1, int(round(length / CHEVRON_SPACING_Z)))
	var half_w := width * 0.5 - 1.4
	var chevrons: Array = []
	for row in range(rows):
		var z := -length * 0.5 + (float(row) + 0.5) * length / float(rows)
		var columns: Array = CHEVRON_ROW_A if row % 2 == 0 else CHEVRON_ROW_B
		for col in columns:
			var cx: float = float(col)
			if absf(cx) > half_w:
				continue
			var mat := _make_marker_material(Color(0.65, 0.95, 1.0, MARKER_CHEVRON_ALPHA))
			var pivot := _make_chevron(bar_mesh, mat, dir, 1.7, 0.8)
			pivot.position = Vector3(cx, 0.02, z)
			root.add_child(pivot)
			chevrons.append({
				"node": pivot,
				"mat": mat,
				"phase": float(row) * 0.7 + cx * 0.35,
			})
	_marker_meta[ev.id] = {
		"node": root,
		"dir": dir,
		"limit": half_w,
		"chevrons": chevrons,
	}
	root.position = Vector3(bike.lane_origin_x, 0.535, -(ev.distance + ev.length * 0.5))
	return root

## Two bars forming a ">" (dir = +1) or "<" (dir = -1) lying flat on the floor.
func _make_chevron(bar_mesh: BoxMesh, mat: StandardMaterial3D, dir: float, span: float, half_z: float) -> Node3D:
	var pivot := Node3D.new()
	var tail_x := -dir * span * 0.55
	var tip_x := dir * span * 0.45
	for side in [-1.0, 1.0]:
		var from := Vector3(tail_x, 0.0, side * half_z)
		var to := Vector3(tip_x, 0.0, 0.0)
		var delta := to - from
		var bar := MeshInstance3D.new()
		bar.mesh = bar_mesh
		bar.material_override = mat
		bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bar.scale = Vector3(delta.length(), 0.03, 0.16)
		bar.position = (from + to) * 0.5
		bar.rotation.y = atan2(-delta.z, delta.x)
		pivot.add_child(bar)
	return pivot

func _make_marker_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat
