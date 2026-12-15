extends Node
class_name WindSystem

# ---------------------------------------------------------------------------
# Signal Rider — Wind zones (Gameplay Events, Phase 5a)
# ---------------------------------------------------------------------------
# While the bike is inside a wind zone, wind pressure builds up. When it
# reaches PUSH_THRESHOLD the bike is shoved one lane in the wind's direction
# and the pressure resets. Tucking (hold S / Down) reduces how fast pressure
# builds by the zone's `tuck_reduction` (1.0 = a tucked rider is never moved).
# Pressure drains when no wind is active.
#
# Wind is a world-position effect: it is driven by the LevelRuntime zone
# start/end calls and never touches the music clock.
# ---------------------------------------------------------------------------

signal wind_started(ev: LevelEvent)
signal wind_ended(ev: LevelEvent)
signal pressure_changed(pressure: float)   # 0..1
signal pushed(direction: int)

const PUSH_THRESHOLD: float = 0.6   # strength-seconds of wind needed per push
const DRAIN_RATE: float = 1.0

var bike: Bike = null
var hud: Node = null
var floor_root: Node3D = null
var pressure: float = 0.0
var push_count: int = 0
var _active: Array[LevelEvent] = []
var _markers: Dictionary = {}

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
		var best: LevelEvent = _active[0]
		for ev in _active:
			var strength := float(ev.params.get("strength", 0.5))
			if tucking:
				strength *= 1.0 - clampf(float(ev.params.get("tuck_reduction", 0.6)), 0.0, 1.0)
			rate += strength
			if float(ev.params.get("strength", 0.0)) > float(best.params.get("strength", 0.0)):
				best = ev
		pressure += rate * delta
		if pressure >= PUSH_THRESHOLD:
			pressure = 0.0
			var dir := 1 if String(best.params.get("direction", "right")) == "right" else -1
			if bike.push_lane(dir):
				push_count += 1
				pushed.emit(dir)
	if not is_equal_approx(before, pressure):
		pressure_changed.emit(clampf(pressure / PUSH_THRESHOLD, 0.0, 1.0))

# Faint floor strip so the zone is visible while playtesting.
func _show_marker(ev: LevelEvent, on: bool) -> void:
	if floor_root == null:
		return
	if not on:
		return
	if _markers.has(ev.id):
		return
	var mesh := MeshInstance3D.new()
	var quad := BoxMesh.new()
	quad.size = Vector3(bike.lane_width * bike.lane_count + 1.0, 0.02, ev.length)
	mesh.mesh = quad
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.4, 0.8, 0.9, 0.22)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material_override = mat
	floor_root.add_child(mesh)
	mesh.global_position = Vector3(bike.lane_origin_x, 0.53, -(ev.distance + ev.length * 0.5))
	_markers[ev.id] = mesh
