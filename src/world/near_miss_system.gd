class_name NearMissSystem
extends Node

# ---------------------------------------------------------------------------
# Signal Rider — Lane-change near-miss detector (Phase 7)
# ---------------------------------------------------------------------------
# A near miss is earned by changing lanes just before hitting a hazard in the
# lane being left. The detector is deliberately event-driven:
#
#   1. Bike emits lane_shift_started(from, to).
#   2. If a collidable hazard is ahead in the old lane within a short
#      speed-scaled window, and the target lane is clear at that hazard, the
#      hazard becomes the dodge candidate.
#   3. When the lane change finishes without a crash, the SignalSystem gets
#      its +15% near-miss refill.
#
# The bike stays unaware of hazards. This node only reads its lane signal and
# scans the authored obstacle root.
# ---------------------------------------------------------------------------

signal near_miss(obstacle: Node)

@export var bike_path: NodePath = ^".."
@export var obstacles_root_path: NodePath = ^"../../Obstacles"

## How close (in seconds of travel) the hazard must be when the lane change
## starts. Too early is a normal dodge; this window is for "just in time".
@export_range(0.05, 1.0, 0.01) var window_seconds: float = 0.24

## Clamp the speed-scaled window so slow stops cannot create huge rewards and
## top speed still has enough room for the lane tween.
@export var min_window_distance: float = 1.5
@export var max_window_distance: float = 8.0

## Extra horizontal clearance around the bike when checking lane occupancy.
@export var edge_margin: float = 0.25

@export var debug_print: bool = false

var bike: Node
var obstacles_root: Node

var _candidate: Node3D
var _candidate_from_lane: int = -1
var _candidate_to_lane: int = -1

## Direction of the most recent dodge (+1 right, -1 left), for visual effects.
var last_dodge_dir: int = 0

func _ready() -> void:
	bike = get_node_or_null(bike_path)
	_resolve_obstacles_root()

	if bike != null:
		if bike.has_signal("lane_shift_started"):
			bike.lane_shift_started.connect(_on_lane_shift_started)
		if bike.has_signal("crashed"):
			bike.crashed.connect(_on_bike_crashed)

func _physics_process(_delta: float) -> void:
	if _candidate == null:
		return
	if not is_instance_valid(_candidate):
		_clear_candidate()
		return
	if bike == null:
		return

	# Award once the lane tween has settled and no collision interrupted it.
	if not bike.is_lane_switching():
		_award_candidate()

func _on_lane_shift_started(from_lane: int, to_lane: int) -> void:
	# A quick double-tap can start a second lane change before the first
	# finishes. Keep the original dodge candidate if the new target lane is
	# still clear, otherwise the player would dodge and get no near miss.
	if _candidate != null and is_instance_valid(_candidate) \
			and _candidate_to_lane != to_lane \
			and _candidate_still_valid(_candidate, _candidate_from_lane, to_lane):
		_candidate_to_lane = to_lane
		if debug_print:
			print("NEAR MISS kept obstacle=%s lane=%d->%d" % [
				_candidate.name, _candidate_from_lane, to_lane])
		return

	_candidate = _find_dodge_candidate(from_lane, to_lane)
	_candidate_from_lane = from_lane if _candidate != null else -1
	_candidate_to_lane = to_lane if _candidate != null else -1
	if debug_print and _candidate != null:
		print("NEAR MISS armed obstacle=%s gap=%.1f lane=%d->%d" % [
			_candidate.name,
			float(bike.global_position.z) - (_candidate.global_position.z + _hazard_size(_candidate).z * 0.5),
			from_lane, to_lane])

func _on_bike_crashed(_collider: Node) -> void:
	# A collision means the switch was too late or the target was blocked.
	_clear_candidate()

## Re-check an armed candidate after a chained lane request.
func _candidate_still_valid(candidate: Node3D, from_lane: int, to_lane: int) -> bool:
	if from_lane < 0 or to_lane < 0 or not _is_collidable_hazard(candidate):
		return false
	var size := _hazard_size(candidate)
	if size.x <= 0.0 or size.z <= 0.0:
		return false
	var center: Vector3 = candidate.global_position
	var half := size * 0.5
	var gap := float(bike.global_position.z) - (center.z + half.z)
	var speed := maxf(float(bike.get_travel_speed()), 0.0)
	if gap < 0.0 or gap > _window_for(candidate, speed):
		return false
	var corridor_half := 0.25 + edge_margin
	if not _overlaps_corridor(center.x, half.x,
			float(bike.get_lane_center_x(from_lane)), corridor_half):
		return false
	return _lane_clear_at(float(bike.get_lane_center_x(to_lane)),
		center.z, half.z, corridor_half, candidate)

## Resolve lazily so a track builder can add its obstacle root after the bike
## has already entered the scene.
func _resolve_obstacles_root() -> Node:
	if obstacles_root != null and is_instance_valid(obstacles_root):
		return obstacles_root
	obstacles_root = null
	var from_path := get_node_or_null(obstacles_root_path)
	if from_path != null:
		obstacles_root = from_path
		return obstacles_root
	var scene := get_tree().current_scene
	if scene != null:
		obstacles_root = scene.get_node_or_null("Obstacles")
	return obstacles_root

func _find_dodge_candidate(from_lane: int, to_lane: int) -> Node3D:
	var root := _resolve_obstacles_root()
	if bike == null or root == null:
		return null

	var speed := maxf(float(bike.get_travel_speed()), 0.0)
	var bike_z := float(bike.global_position.z)
	var from_x := float(bike.get_lane_center_x(from_lane))
	var to_x := float(bike.get_lane_center_x(to_lane))
	var corridor_half := 0.25 + edge_margin

	var best: Node3D = null
	var best_gap := INF
	for hazard in _collect_hazards(root):
		var child := hazard as Node3D
		if child == null:
			continue
		var size := _hazard_size(child)
		if size.x <= 0.0 or size.z <= 0.0:
			continue
		var center: Vector3 = child.global_position
		var half := size * 0.5
		var front_z := center.z + half.z
		var gap := bike_z - front_z
		if gap < 0.0 or gap > _window_for(child, speed):
			continue

		# The old lane must be the dangerous one.
		if not _overlaps_corridor(center.x, half.x, from_x, corridor_half):
			continue
		# Switching into another hazard is not a dodge.
		if not _lane_clear_at(to_x, center.z, half.z, corridor_half, child):
			continue

		if gap < best_gap:
			best_gap = gap
			best = child
	return best

## True when no collidable hazard overlaps this lane corridor across the
## candidate's Z span. Ignores the candidate itself.
func _lane_clear_at(lane_x: float, center_z: float, half_z: float,
		corridor_half: float, ignored: Node3D) -> bool:
	var root := _resolve_obstacles_root()
	if root == null:
		return true
	for hazard in _collect_hazards(root):
		if hazard == ignored:
			continue
		var child := hazard as Node3D
		if child == null:
			continue
		var size := _hazard_size(child)
		if size.x <= 0.0 or size.z <= 0.0:
			continue
		var center: Vector3 = child.global_position
		var half := size * 0.5
		if absf(center.z - center_z) > half.z + half_z:
			continue
		if _overlaps_corridor(center.x, half.x, lane_x, corridor_half):
			return false
	return true

func _overlaps_corridor(center_x: float, half_x: float,
		lane_x: float, corridor_half: float) -> bool:
	return center_x + half_x > lane_x - corridor_half \
		and center_x - half_x < lane_x + corridor_half

## The just-in-time window in metres. A hazard that drives towards the bike
## closes the gap faster, so its window grows with its speed (and shrinks for
## one driving away).
func _window_for(hazard: Node, bike_speed: float) -> float:
	var closing := _closing_speed(hazard)
	var relative := maxf(bike_speed + closing, 0.0)
	return clampf(relative * window_seconds, min_window_distance,
			max_window_distance + maxf(closing, 0.0) * window_seconds)

## Moving hazards (oncoming cars, deer) carry their speed as metadata on their body.
func _closing_speed(node: Node) -> float:
	var n := node
	while n != null:
		if n.has_meta("closing_speed"):
			return float(n.get_meta("closing_speed"))
		n = n.get_parent()
	return 0.0

## The oncoming vehicles live under the level runtime, not the obstacle root.
func _vehicle_root() -> Node:
	var lr := get_tree().get_first_node_in_group("level_runtime")
	if lr != null and "vehicles" in lr and lr.vehicles != null:
		return lr.vehicles
	return null

## Collect real collision boxes, including shapes nested inside obstacle scenes.
func _collect_hazards(root: Node) -> Array[Node]:
	var hazards: Array[Node] = []
	_append_hazards(root, hazards)
	var vehicles := _vehicle_root()
	if vehicles != null:
		_append_hazards(vehicles, hazards)
	return hazards

func _append_hazards(parent: Node, hazards: Array[Node]) -> void:
	for child in parent.get_children():
		if _is_collidable_hazard(child):
			hazards.append(child)
		if child.get_child_count() > 0:
			_append_hazards(child, hazards)

func _is_collidable_hazard(node: Node) -> bool:
	if node is CSGBox3D:
		return node.use_collision
	if node is CollisionShape3D:
		return node.shape is BoxShape3D
	return false

func _hazard_size(node: Node) -> Vector3:
	var size := Vector3.ZERO
	if node is CSGBox3D:
		size = node.size
	elif node is CollisionShape3D and node.shape is BoxShape3D:
		size = (node.shape as BoxShape3D).size
	elif node is MeshInstance3D and node.mesh != null:
		size = node.mesh.get_aabb().size
	if size == Vector3.ZERO:
		return size
	var spatial := node as Node3D
	if spatial == null:
		return Vector3.ZERO
	var scale := spatial.global_transform.basis.get_scale().abs()
	return Vector3(size.x * scale.x, size.y * scale.y, size.z * scale.z)

func _award_candidate() -> void:
	var obstacle := _candidate
	last_dodge_dir = 0
	if _candidate_from_lane >= 0 and _candidate_to_lane >= 0:
		last_dodge_dir = signi(_candidate_to_lane - _candidate_from_lane)
	_clear_candidate()
	if obstacle == null or not is_instance_valid(obstacle):
		return

	var signal_system := get_tree().get_first_node_in_group("signal_system")
	if signal_system != null and signal_system.has_method("register_near_miss"):
		signal_system.register_near_miss()
	near_miss.emit(obstacle)
	if debug_print:
		print("NEAR MISS obstacle=%s" % obstacle.name)

func _clear_candidate() -> void:
	_candidate = null
	_candidate_from_lane = -1
	_candidate_to_lane = -1

## Test/UI query.
func has_candidate() -> bool:
	return _candidate != null and is_instance_valid(_candidate)

func get_candidate() -> Node3D:
	return _candidate

func get_last_dodge_direction() -> int:
	return last_dodge_dir
