class_name WindLines
extends Node3D

# ---------------------------------------------------------------------------
# Signal Rider — Wind line effect (visual only)
# ---------------------------------------------------------------------------
# Two white streak effects, both purely cosmetic:
#
#   Crosswind  while a wind zone is active, lines stream sideways across the
#              track in the zone's push direction ("left" or "right"). This
#              makes the wind readable before it shoves the bike.
#   Speed      while the bike is airborne after a jump, lines stream backwards
#              past the rider - opposite to the direction of travel - so the
#              jump reads as a burst of speed.
#
# The node is parented to the bike, so its local coordinates are relative to
# the rider and it follows the track automatically. It never touches speed,
# steering or collisions: the wind and jump systems drive it only through
# their signals.
# ---------------------------------------------------------------------------

const CROSS_COUNT: int = 30
const SPEED_COUNT: int = 36
const CROSS_X: float = 11.0          # sideways half-width of the wind field
const CROSS_Z_MIN: float = -15.0     # field depth around the rider
const CROSS_Z_MAX: float = 3.0
const SPEED_X: float = 4.5           # sideways spread of the jump streaks
const SPEED_Z_MIN: float = -17.0
const SPEED_Z_MAX: float = 3.5
const THICKNESS: float = 0.035
const FADE_RATE: float = 7.0

var bike: Bike = null
var wind: WindSystem = null

var _material: StandardMaterial3D = null
var _mesh: BoxMesh = null
var _rng := RandomNumberGenerator.new()

var _cross_streaks: Array[Dictionary] = []   # {node, speed, length, alpha}
var _speed_streaks: Array[Dictionary] = []   # {node, length, alpha}
var _cross: float = 0.0
var _cross_target: float = 0.0
var _wind_dir: float = 1.0
var _wind_zones: int = 0
var _speed: float = 0.0
var _speed_target: float = 0.0

func _ready() -> void:
	# A fixed seed keeps the streak layout stable between runs and screenshots.
	_rng.seed = 20261216
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.albedo_color = Color(1.0, 1.0, 1.0, 0.5)
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mesh = BoxMesh.new()
	_mesh.size = Vector3.ONE

	for i in range(CROSS_COUNT):
		var node := _make_streak("Cross%d" % i)
		var streak := {
			"node": node,
			"speed": _rng.randf_range(7.0, 16.0),
			"length": _rng.randf_range(1.0, 3.0),
			"alpha": _rng.randf_range(0.4, 0.8),
		}
		_cross_streaks.append(streak)
		_place_cross(streak, _rng.randf_range(-CROSS_X, CROSS_X))

	for i in range(SPEED_COUNT):
		var node := _make_streak("Speed%d" % i)
		var streak := {
			"node": node,
			"length": _rng.randf_range(1.2, 3.6),
			"alpha": _rng.randf_range(0.45, 0.9),
		}
		_speed_streaks.append(streak)
		_place_speed(streak, _rng.randf_range(SPEED_Z_MIN, SPEED_Z_MAX))

	visible = false

## Connect to the systems that own the events. Called once by LevelRuntime.
func setup(p_bike: Bike, p_wind: WindSystem) -> void:
	bike = p_bike
	wind = p_wind
	_wind_zones = 0
	_cross_target = 0.0
	_speed_target = 0.0
	_wind_dir = 1.0
	if wind != null:
		if not wind.wind_started.is_connected(_on_wind_started):
			wind.wind_started.connect(_on_wind_started)
		if not wind.wind_ended.is_connected(_on_wind_ended):
			wind.wind_ended.connect(_on_wind_ended)
	if bike != null:
		if not bike.jumped.is_connected(_on_jumped):
			bike.jumped.connect(_on_jumped)
		if not bike.landed.is_connected(_on_landed):
			bike.landed.connect(_on_landed)

# --- signals ----------------------------------------------------------------

func _on_wind_started(ev: LevelEvent) -> void:
	_wind_zones += 1
	_wind_dir = 1.0 if String(ev.params.get("direction", "right")) == "right" else -1.0
	_cross_target = 1.0

func _on_wind_ended(_ev: LevelEvent) -> void:
	_wind_zones = maxi(_wind_zones - 1, 0)
	if _wind_zones == 0:
		_cross_target = 0.0

func _on_jumped(_strength: float) -> void:
	_speed_target = 1.0

func _on_landed() -> void:
	_speed_target = 0.0

# --- per-frame animation -----------------------------------------------------

func _process(delta: float) -> void:
	_cross = move_toward(_cross, _cross_target, delta * FADE_RATE)
	_speed = move_toward(_speed, _speed_target, delta * (FADE_RATE + 2.0))
	var cross_on := _cross > 0.01
	var speed_on := _speed > 0.01
	visible = cross_on or speed_on
	if not visible:
		_set_pool_visible(_cross_streaks, false)
		_set_pool_visible(_speed_streaks, false)
		return
	# Only the active pool is shown: wind streaks are strictly sideways, jump
	# streaks are strictly backwards, never both at once.
	_set_pool_visible(_cross_streaks, cross_on)
	_set_pool_visible(_speed_streaks, speed_on)
	if cross_on:
		_update_cross(delta)
	if speed_on:
		_update_speed(delta)

func _update_cross(delta: float) -> void:
	for streak in _cross_streaks:
		var node: MeshInstance3D = streak["node"]
		node.position.x += _wind_dir * float(streak["speed"]) * delta
		if node.position.x > CROSS_X:
			_place_cross(streak, -CROSS_X)
		elif node.position.x < -CROSS_X:
			_place_cross(streak, CROSS_X)
		node.transparency = clampf(1.0 - _cross * float(streak["alpha"]), 0.0, 1.0)

func _update_speed(delta: float) -> void:
	# Faster bikes make faster streaks, so the effect always reads as speed.
	var travel := (float(bike.speed) if bike != null else 20.0) * 2.0 + 8.0
	for streak in _speed_streaks:
		var node: MeshInstance3D = streak["node"]
		node.position.z += travel * delta
		if node.position.z > SPEED_Z_MAX:
			_place_speed(streak, SPEED_Z_MIN)
		node.transparency = clampf(1.0 - _speed * float(streak["alpha"]), 0.0, 1.0)

# --- streak helpers ---------------------------------------------------------

func _set_pool_visible(streaks: Array[Dictionary], on: bool) -> void:
	for streak in streaks:
		(streak["node"] as MeshInstance3D).visible = on

func _make_streak(node_name: String) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = node_name
	node.mesh = _mesh
	node.material_override = _material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.transparency = 1.0
	node.visible = false
	add_child(node)
	return node

func _place_cross(streak: Dictionary, x: float) -> void:
	var node: MeshInstance3D = streak["node"]
	var length := float(streak["length"])
	node.position = Vector3(
		x,
		_rng.randf_range(0.45, 2.35),
		_rng.randf_range(CROSS_Z_MIN, CROSS_Z_MAX))
	node.scale = Vector3(length, THICKNESS, THICKNESS)

func _place_speed(streak: Dictionary, z: float) -> void:
	var node: MeshInstance3D = streak["node"]
	var length := float(streak["length"])
	node.position = Vector3(
		_rng.randf_range(-SPEED_X, SPEED_X),
		_rng.randf_range(0.25, 2.6),
		z)
	node.scale = Vector3(THICKNESS, THICKNESS, length)
