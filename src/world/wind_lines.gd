class_name WindLines
extends Node3D

# ---------------------------------------------------------------------------
# Signal Rider — Rider VFX (visual only)
# ---------------------------------------------------------------------------
# A single, self-contained bundle of cosmetic event feedback parented to the
# bike (local coordinates are relative to the rider, so it follows the track):
#
#   Crosswind  while a wind zone is active, white streaks and a few coloured
#              leaves stream sideways in the zone's push direction.
#   Speed      while airborne after a jump, white streaks stream backwards past
#              the rider (opposite to travel) so the jump reads as a burst.
#   Near miss  a short, strong sideways burst of streaks in the dodge direction
#              plus the push burst when wind actually shoves the bike.
#   Dust       small puffs kicked up behind the rear wheel on jump take-off and
#              around both wheels on landing.
#   Debris     a burst of small coloured chunks when the bike crashes/stumbles.
#   Streamline thin, subtle streaks hugging the rider while tucked.
#
# Camera impulses (crash shake, landing dip, wind nudge) live in ChaseCamera;
# this node only triggers them. Nothing here ever touches speed, steering,
# collisions or the separate world-distance / music-beat clocks.
# ---------------------------------------------------------------------------

const CROSS_COUNT: int = 30
const SPEED_COUNT: int = 36
const BURST_COUNT: int = 18
const LEAF_COUNT: int = 14
const DUST_COUNT: int = 22
const DEBRIS_COUNT: int = 16
const STREAM_COUNT: int = 10

const CROSS_X: float = 11.0
const CROSS_Z_MIN: float = -15.0
const CROSS_Z_MAX: float = 3.0
const SPEED_X: float = 4.5
const SPEED_Z_MIN: float = -17.0
const SPEED_Z_MAX: float = 3.5
const BURST_X: float = 8.5
const BURST_Z_MIN: float = -9.0
const BURST_Z_MAX: float = 2.5
const LEAF_X: float = 10.0
const LEAF_Z_MIN: float = -12.0
const LEAF_Z_MAX: float = 2.5
const STREAM_Z_MIN: float = -0.9
const STREAM_Z_MAX: float = 0.9
const THICKNESS: float = 0.035
const FADE_RATE: float = 7.0
const BURST_DURATION: float = 0.32
const LEAF_COLORS := [
	Color(0.92, 0.55, 0.18),
	Color(0.62, 0.4, 0.16),
	Color(0.72, 0.68, 0.22),
	Color(0.9, 0.86, 0.72),
]
const DEBRIS_COLORS := [
	Color(0.62, 0.56, 0.48),
	Color(0.36, 0.3, 0.25),
	Color(0.85, 0.48, 0.2),
	Color(0.95, 0.35, 0.25),
]

var bike: Bike = null
var wind: WindSystem = null

var _mesh: BoxMesh = null
var _puff_mesh: SphereMesh = null
var _rng := RandomNumberGenerator.new()
var _clock: float = 0.0

var _cross_streaks: Array[Dictionary] = []   # {node, mat, speed, length, alpha}
var _speed_streaks: Array[Dictionary] = []   # {node, mat, length, alpha}
var _burst_streaks: Array[Dictionary] = []   # {node, mat, speed, length, alpha}
var _leaves: Array[Dictionary] = []          # {node, mat, speed, phase, spin, base_y}
var _dust: Array[Dictionary] = []            # {node, mat, vel, life, max_life, size}
var _debris: Array[Dictionary] = []          # {node, mat, vel, spin, life, max_life}
var _streams: Array[Dictionary] = []         # {node, mat, side, length, alpha, phase, base_y}

var _cross: float = 0.0
var _cross_target: float = 0.0
var _wind_dir: float = 1.0
var _wind_zones: int = 0
var _speed: float = 0.0
var _speed_target: float = 0.0
var _burst_time: float = 0.0
var _burst_dir: float = 1.0
var _burst_strength: float = 1.0
var _tuck: float = 0.0
var _hit_cooldown: float = 0.0

func _ready() -> void:
	# A fixed seed keeps the layout stable between runs and screenshots.
	_rng.seed = 20261216
	_mesh = BoxMesh.new()
	_mesh.size = Vector3.ONE
	_puff_mesh = SphereMesh.new()
	_puff_mesh.radius = 0.5
	_puff_mesh.height = 1.0
	_puff_mesh.radial_segments = 6
	_puff_mesh.rings = 3
	_build_pools()
	visible = false
	# When placed on the bike scene the node binds to it immediately; a level
	# load later calls setup() again with the WindSystem.
	var parent_bike := get_parent() as Bike
	if parent_bike != null:
		setup(parent_bike, null)

## Connect to the systems that own the events. Called by LevelRuntime (with
## the level's WindSystem) and on scene ready (bike-only effects).
func setup(p_bike: Bike, p_wind: WindSystem) -> void:
	bike = p_bike
	wind = p_wind
	_wind_zones = 0
	_cross_target = 0.0
	_speed_target = 0.0
	_burst_time = 0.0
	_wind_dir = 1.0
	if wind != null:
		if not wind.wind_started.is_connected(_on_wind_started):
			wind.wind_started.connect(_on_wind_started)
		if not wind.wind_ended.is_connected(_on_wind_ended):
			wind.wind_ended.connect(_on_wind_ended)
		if not wind.pushed.is_connected(_on_wind_pushed):
			wind.pushed.connect(_on_wind_pushed)
	if bike != null:
		if not bike.jumped.is_connected(_on_jumped):
			bike.jumped.connect(_on_jumped)
		if not bike.landed.is_connected(_on_landed):
			bike.landed.connect(_on_landed)
		if not bike.crashed.is_connected(_on_bike_crashed):
			bike.crashed.connect(_on_bike_crashed)
		if not bike.stunned.is_connected(_on_bike_stunned):
			bike.stunned.connect(_on_bike_stunned)
		var near := bike.get_node_or_null("NearMissSystem") as NearMissSystem
		if near != null and not near.near_miss.is_connected(_on_near_miss):
			near.near_miss.connect(_on_near_miss)

# --- signals ----------------------------------------------------------------

func _on_wind_started(ev: LevelEvent) -> void:
	_wind_zones += 1
	_wind_dir = 1.0 if String(ev.params.get("direction", "right")) == "right" else -1.0
	_cross_target = 1.0

func _on_wind_ended(_ev: LevelEvent) -> void:
	_wind_zones = maxi(_wind_zones - 1, 0)
	if _wind_zones == 0:
		_cross_target = 0.0

func _on_wind_pushed(direction: int) -> void:
	_start_burst(float(direction), 1.25)
	var cam := _camera()
	if cam != null:
		cam.nudge(direction)

func _on_jumped(_strength: float) -> void:
	_speed_target = 1.0
	# Small puff kicked up from behind the rear wheel at take-off.
	_spawn_dust(Vector3(0.0, 0.08, 0.62), 8, 0.55, 0.45)

func _on_landed() -> void:
	_speed_target = 0.0
	# Puffs around both wheels, plus a small camera dip from the impact.
	_spawn_dust(Vector3(0.0, 0.08, 0.55), 8, 0.85, 0.55)
	_spawn_dust(Vector3(0.0, 0.08, -0.55), 6, 0.85, 0.55)
	var cam := _camera()
	if cam != null:
		cam.dip(0.22, 0.28)

func _on_near_miss(_obstacle: Node) -> void:
	var dir := 1
	if bike != null:
		var near := bike.get_node_or_null("NearMissSystem") as NearMissSystem
		if near != null:
			dir = near.get_last_dodge_direction()
	_start_burst(float(dir if dir != 0 else 1), 1.0)

func _on_bike_crashed(_collider: Node) -> void:
	_trigger_hit()

func _on_bike_stunned(_seconds: float) -> void:
	_trigger_hit()

func _trigger_hit() -> void:
	# A crash emits both bike.crashed and bike.stunned in the same frame;
	# the cooldown makes them count as one impact.
	if _hit_cooldown > 0.0:
		return
	_hit_cooldown = 0.25
	_spawn_debris()
	_spawn_dust(Vector3(0.0, 0.75, -0.55), 7, 1.1, 0.5)
	var cam := _camera()
	if cam != null:
		cam.shake(0.24, 0.4)

# --- per-frame animation -----------------------------------------------------

func _process(delta: float) -> void:
	_clock += delta
	_hit_cooldown = maxf(0.0, _hit_cooldown - delta)
	_cross = move_toward(_cross, _cross_target, delta * FADE_RATE)
	_speed = move_toward(_speed, _speed_target, delta * (FADE_RATE + 2.0))
	var tuck_target := 1.0 if (bike != null and bike.is_tucking() and not bike.is_airborne()) else 0.0
	_tuck = move_toward(_tuck, tuck_target, delta * 5.0)

	var cross_on := _cross > 0.01
	var speed_on := _speed > 0.01
	var burst_on := _burst_time > 0.0
	var stream_on := _tuck > 0.01
	_burst_time = maxf(0.0, _burst_time - delta)

	# Inactive pools are hidden outright (per-node visible) rather than left
	# to alpha fades, so the pools can never bleed into each other.
	_set_pool_visible(_cross_streaks, cross_on)
	_set_pool_visible(_leaves, cross_on)
	_set_pool_visible(_speed_streaks, speed_on)
	_set_pool_visible(_burst_streaks, burst_on)
	_set_pool_visible(_streams, stream_on)

	if cross_on:
		_update_cross(delta)
		_update_leaves(delta)
	if speed_on:
		_update_speed(delta)
	if burst_on:
		_update_burst(delta)
	if stream_on:
		_update_streams(delta)
	var dust_on := _update_dust(delta)
	var debris_on := _update_debris(delta)

	visible = cross_on or speed_on or burst_on or stream_on or dust_on or debris_on

func _update_cross(delta: float) -> void:
	for streak in _cross_streaks:
		var node: MeshInstance3D = streak["node"]
		node.position.x += _wind_dir * float(streak["speed"]) * delta
		if node.position.x > CROSS_X:
			_place_cross(streak, -CROSS_X)
		elif node.position.x < -CROSS_X:
			_place_cross(streak, CROSS_X)
		_set_streak_alpha(streak, _cross)

func _update_leaves(delta: float) -> void:
	for leaf in _leaves:
		var node: MeshInstance3D = leaf["node"]
		node.position.x += _wind_dir * float(leaf["speed"]) * delta
		if node.position.x > LEAF_X:
			_place_leaf(leaf, -LEAF_X)
		elif node.position.x < -LEAF_X:
			_place_leaf(leaf, LEAF_X)
		node.position.y = float(leaf["base_y"]) \
			+ sin(_clock * 2.6 + float(leaf["phase"])) * 0.16
		node.rotation.x = _clock * float(leaf["spin"]) + float(leaf["phase"])
		node.rotation.z = _clock * float(leaf["spin"]) * 0.7
		var mat: StandardMaterial3D = leaf["mat"]
		mat.albedo_color.a = 0.85 * _cross

func _update_speed(delta: float) -> void:
	# Faster bikes make faster streaks, so the effect always reads as speed.
	var travel := (float(bike.speed) if bike != null else 20.0) * 2.0 + 8.0
	for streak in _speed_streaks:
		var node: MeshInstance3D = streak["node"]
		node.position.z += travel * delta
		if node.position.z > SPEED_Z_MAX:
			_place_speed(streak, SPEED_Z_MIN)
		_set_streak_alpha(streak, _speed)

func _update_burst(delta: float) -> void:
	var k := clampf(_burst_time / BURST_DURATION, 0.0, 1.0)
	var fade := clampf(k * 1.4, 0.0, 1.0) * minf(_burst_strength, 1.4)
	for streak in _burst_streaks:
		var node: MeshInstance3D = streak["node"]
		node.position.x += _burst_dir * float(streak["speed"]) * delta
		if node.position.x > BURST_X:
			_place_burst(streak, -BURST_X)
		elif node.position.x < -BURST_X:
			_place_burst(streak, BURST_X)
		var mat: StandardMaterial3D = streak["mat"]
		mat.albedo_color.a = clampf(float(streak["alpha"]) * fade, 0.0, 0.95)

func _update_streams(delta: float) -> void:
	var travel := (float(bike.speed) if bike != null else 20.0) * 1.5 + 5.0
	for stream in _streams:
		var node: MeshInstance3D = stream["node"]
		node.position.z += travel * delta
		if node.position.z > STREAM_Z_MAX:
			_place_stream(stream, STREAM_Z_MIN)
		node.position.y = float(stream["base_y"]) \
			+ sin(_clock * 3.0 + float(stream["phase"])) * 0.02
		var mat: StandardMaterial3D = stream["mat"]
		mat.albedo_color.a = float(stream["alpha"]) * _tuck

func _update_dust(delta: float) -> bool:
	var any_active := false
	for entry in _dust:
		var life := float(entry["life"])
		if life <= 0.0:
			continue
		life -= delta
		entry["life"] = life
		var node: MeshInstance3D = entry["node"]
		if life <= 0.0:
			node.visible = false
			continue
		any_active = true
		var vel: Vector3 = entry["vel"]
		vel.y -= 1.2 * delta
		vel *= maxf(0.0, 1.0 - 1.6 * delta)
		entry["vel"] = vel
		node.position += vel * delta
		var f := clampf(life / float(entry["max_life"]), 0.0, 1.0)
		var size := float(entry["size"])
		node.scale = Vector3.ONE * size * (1.0 + (1.0 - f) * 1.6)
		var mat: StandardMaterial3D = entry["mat"]
		mat.albedo_color.a = 0.5 * f
	return any_active

func _update_debris(delta: float) -> bool:
	var any_active := false
	for entry in _debris:
		var life := float(entry["life"])
		if life <= 0.0:
			continue
		life -= delta
		entry["life"] = life
		var node: MeshInstance3D = entry["node"]
		if life <= 0.0:
			node.visible = false
			continue
		any_active = true
		var vel: Vector3 = entry["vel"]
		vel.y -= 9.0 * delta
		entry["vel"] = vel
		node.position += vel * delta
		if node.position.y < 0.04:
			node.position.y = 0.04
			vel.y = absf(vel.y) * 0.28
			vel.x *= 0.55
			vel.z *= 0.55
			entry["vel"] = vel
		node.rotation += (entry["spin"] as Vector3) * delta
		var f := clampf(life / float(entry["max_life"]), 0.0, 1.0)
		var mat: StandardMaterial3D = entry["mat"]
		mat.albedo_color.a = 0.95 * clampf(f * 3.0, 0.0, 1.0)
	return any_active

# --- spawners ---------------------------------------------------------------

func _start_burst(direction: float, strength: float) -> void:
	_burst_dir = 1.0 if direction >= 0.0 else -1.0
	_burst_strength = strength
	_burst_time = BURST_DURATION
	for streak in _burst_streaks:
		_place_burst(streak, _rng.randf_range(-BURST_X, BURST_X))
		(streak["node"] as MeshInstance3D).visible = true

func _spawn_dust(origin: Vector3, count: int, spread: float, up_speed: float) -> void:
	var spawned := 0
	for entry in _dust:
		if spawned >= count:
			break
		if float(entry["life"]) > 0.0:
			continue
		var node: MeshInstance3D = entry["node"]
		var size := _rng.randf_range(0.18, 0.34)
		entry["size"] = size
		entry["max_life"] = _rng.randf_range(0.35, 0.55)
		entry["life"] = entry["max_life"]
		entry["vel"] = Vector3(
			_rng.randf_range(-1.0, 1.0) * spread * 1.8,
			_rng.randf_range(0.4, 1.2) * up_speed * 2.0 + 0.3,
			_rng.randf_range(-0.5, 0.9))
		node.position = origin \
			+ Vector3(_rng.randf_range(-0.18, 0.18), 0.0, _rng.randf_range(-0.15, 0.15))
		node.scale = Vector3.ONE * size
		node.visible = true
		spawned += 1

func _spawn_debris() -> void:
	var origin := Vector3(0.0, 0.9, -0.4)
	var free_left := DEBRIS_COUNT
	for entry in _debris:
		if free_left <= 0:
			break
		free_left -= 1
		var node: MeshInstance3D = entry["node"]
		var mat: StandardMaterial3D = entry["mat"]
		var color: Color = DEBRIS_COLORS[_rng.randi_range(0, DEBRIS_COLORS.size() - 1)]
		mat.albedo_color = Color(color.r, color.g, color.b, 0.95)
		var size := _rng.randf_range(0.1, 0.2)
		node.position = origin \
			+ Vector3(_rng.randf_range(-0.45, 0.45), _rng.randf_range(-0.05, 0.35), _rng.randf_range(-0.15, 0.35))
		node.rotation = Vector3(_rng.randf() * TAU, _rng.randf() * TAU, _rng.randf() * TAU)
		node.scale = Vector3(size, size * _rng.randf_range(0.5, 1.0), size * _rng.randf_range(0.6, 1.1))
		entry["vel"] = Vector3(
			_rng.randf_range(-1.0, 1.0) * _rng.randf_range(2.0, 5.5),
			_rng.randf_range(2.0, 5.0),
			_rng.randf_range(-2.6, 2.0))
		entry["spin"] = Vector3(
			_rng.randf_range(-9.0, 9.0),
			_rng.randf_range(-9.0, 9.0),
			_rng.randf_range(-9.0, 9.0))
		entry["max_life"] = _rng.randf_range(0.65, 0.95)
		entry["life"] = entry["max_life"]
		node.visible = true

# --- pool construction ------------------------------------------------------

func _build_pools() -> void:
	for i in range(CROSS_COUNT):
		var node := _make_visual("Cross%d" % i, _mesh, Color.WHITE, 0.5)
		var streak := {
			"node": node,
			"mat": node.material_override,
			"speed": _rng.randf_range(7.0, 16.0),
			"length": _rng.randf_range(1.0, 3.0),
			"alpha": _rng.randf_range(0.4, 0.8),
		}
		_cross_streaks.append(streak)
		_place_cross(streak, _rng.randf_range(-CROSS_X, CROSS_X))

	for i in range(SPEED_COUNT):
		var node := _make_visual("Speed%d" % i, _mesh, Color.WHITE, 0.5)
		var streak := {
			"node": node,
			"mat": node.material_override,
			"length": _rng.randf_range(1.2, 3.6),
			"alpha": _rng.randf_range(0.45, 0.9),
		}
		_speed_streaks.append(streak)
		_place_speed(streak, _rng.randf_range(SPEED_Z_MIN, SPEED_Z_MAX))

	for i in range(BURST_COUNT):
		var node := _make_visual("Burst%d" % i, _mesh, Color.WHITE, 0.5)
		var streak := {
			"node": node,
			"mat": node.material_override,
			"speed": _rng.randf_range(16.0, 30.0),
			"length": _rng.randf_range(1.4, 3.2),
			"alpha": _rng.randf_range(0.65, 0.95),
		}
		_burst_streaks.append(streak)
		_place_burst(streak, _rng.randf_range(-BURST_X, BURST_X))

	for i in range(LEAF_COUNT):
		var color: Color = LEAF_COLORS[i % LEAF_COLORS.size()]
		var node := _make_visual("Leaf%d" % i, _mesh, color, 0.85)
		var leaf := {
			"node": node,
			"mat": node.material_override,
			"speed": _rng.randf_range(4.0, 8.5),
			"phase": _rng.randf() * TAU,
			"spin": _rng.randf_range(3.0, 7.5) * (1.0 if i % 2 == 0 else -1.0),
			"base_y": 0.0,
		}
		var leaf_size := _rng.randf_range(0.2, 0.3)
		node.scale = Vector3(leaf_size, 0.03, leaf_size * 0.68)
		_leaves.append(leaf)
		_place_leaf(leaf, _rng.randf_range(-LEAF_X, LEAF_X))

	for i in range(DUST_COUNT):
		var node := _make_visual("Dust%d" % i, _puff_mesh, Color(0.88, 0.86, 0.8), 0.0)
		_dust.append({
			"node": node,
			"mat": node.material_override,
			"vel": Vector3.ZERO,
			"life": 0.0,
			"max_life": 1.0,
			"size": 0.2,
		})

	for i in range(DEBRIS_COUNT):
		var color: Color = DEBRIS_COLORS[i % DEBRIS_COLORS.size()]
		var node := _make_visual("Debris%d" % i, _mesh, color, 0.95)
		_debris.append({
			"node": node,
			"mat": node.material_override,
			"vel": Vector3.ZERO,
			"spin": Vector3.ZERO,
			"life": 0.0,
			"max_life": 1.0,
		})

	for i in range(STREAM_COUNT):
		var node := _make_visual("Stream%d" % i, _mesh, Color(0.85, 0.95, 1.0), 0.4)
		var stream := {
			"node": node,
			"mat": node.material_override,
			"side": -1.0 if i % 2 == 0 else 1.0,
			"length": _rng.randf_range(0.4, 0.85),
			"alpha": _rng.randf_range(0.35, 0.6),
			"phase": _rng.randf() * TAU,
			"base_y": 0.0,
		}
		_streams.append(stream)
		_place_stream(stream, _rng.randf_range(STREAM_Z_MIN, STREAM_Z_MAX))

func _make_visual(node_name: String, mesh: Mesh, color: Color, alpha: float) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = node_name
	node.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(color.r, color.g, color.b, alpha)
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visible = false
	add_child(node)
	return node

# --- pool helpers -----------------------------------------------------------

func _set_pool_visible(pool: Array[Dictionary], on: bool) -> void:
	for entry in pool:
		(entry["node"] as MeshInstance3D).visible = on

func _set_streak_alpha(streak: Dictionary, fade: float) -> void:
	var mat: StandardMaterial3D = streak["mat"]
	mat.albedo_color.a = float(streak["alpha"]) * fade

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

func _place_burst(streak: Dictionary, x: float) -> void:
	var node: MeshInstance3D = streak["node"]
	var length := float(streak["length"])
	node.position = Vector3(
		x,
		_rng.randf_range(0.35, 2.4),
		_rng.randf_range(BURST_Z_MIN, BURST_Z_MAX))
	node.scale = Vector3(length, THICKNESS * 1.2, THICKNESS * 1.2)

func _place_leaf(leaf: Dictionary, x: float) -> void:
	var node: MeshInstance3D = leaf["node"]
	var base_y := _rng.randf_range(0.35, 2.3)
	leaf["base_y"] = base_y
	node.position = Vector3(x, base_y, _rng.randf_range(LEAF_Z_MIN, LEAF_Z_MAX))

func _place_stream(stream: Dictionary, z: float) -> void:
	var node: MeshInstance3D = stream["node"]
	var base_y := _rng.randf_range(0.5, 1.35)
	stream["base_y"] = base_y
	node.position = Vector3(
		float(stream["side"]) * _rng.randf_range(0.2, 0.44),
		base_y,
		z)
	node.scale = Vector3(0.018, 0.018, float(stream["length"]))

func _camera() -> ChaseCamera:
	if bike == null:
		return null
	return bike.get_node_or_null("Camera3D") as ChaseCamera
