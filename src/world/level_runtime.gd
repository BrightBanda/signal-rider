extends Node
class_name LevelRuntime

# ---------------------------------------------------------------------------
# Signal Rider — Level runtime (Gameplay Events, Phase 2)
# ---------------------------------------------------------------------------
# Plays a LevelData file in the game. It is the event *framework*; the
# behaviour of each event type is supplied by handlers (obstacles here, the
# rest in later phases).
#
# Two clocks, never mixed (see the Phase 1 audit):
#   * WORLD_DISTANCE events compare against Bike.get_track_position().
#   * MUSIC_BEAT events compare against MusicConductor.get_beat_position().
# Nothing here ever touches the music, and the bike's speed never moves a
# beat-triggered event.
#
# Every event goes PENDING -> ACTIVE (start reached) -> DONE (end passed) and
# fires each transition once. A zone (wind) has a start and end; a point event
# (obstacle, ramp) starts and ends at the same place. A fast bike cannot skip
# an event because the check is "position >= start", not "position == start".
# ---------------------------------------------------------------------------

signal event_started(ev: LevelEvent)
signal event_ended(ev: LevelEvent)
signal track_end_reached

enum State { PENDING, ACTIVE, DONE }

const SPAWN_LOOKAHEAD: float = 400.0   # metres ahead at which physical objects exist
const OBSTACLE_SIZES := {
	"rock": Vector3(1.6, 1.0, 1.6),
	"pothole": Vector3(2.4, 0.2, 2.4),
	"cart": Vector3(2.4, 1.4, 3.2),
}
const OBSTACLE_COLORS := {
	"rock": Color(0.45, 0.4, 0.36),
	"pothole": Color(0.12, 0.09, 0.07),
	"cart": Color(0.6, 0.35, 0.15),
}

@export var debug_print: bool = true

var level: LevelData = null
var speed_map: SpeedMap = SpeedMap.new()    # base metres <-> real metres
var _base_distance: Dictionary = {}         # event id -> authored (base) distance
var _lookahead: float = SPAWN_LOOKAHEAD
var bike: Bike = null
var conductor: MusicConductor = null
var obstacles_root: Node3D = null
var wind: WindSystem = null
var animals: AnimalSystem = null
var sprint: SprintJumpSystem = null
var environment: EnvironmentSystem = null
var scenery: Scenery = null

var _world_events: Array[LevelEvent] = []   # sorted by distance
var _music_events: Array[LevelEvent] = []   # sorted by beat

# Schedule, worked out once in setup() so update() only touches what is due.
var _start_at: PackedFloat64Array = PackedFloat64Array()   # per _world_events entry: start distance
var _end_at: Dictionary = {}                # event id -> end distance
var _spawn_order: Array[LevelEvent] = []    # physical events, nearest first
var _spawn_idx: int = 0
var _start_idx: int = 0
var _music_idx: int = 0
var _active: Array[LevelEvent] = []         # started, not yet ended
var _state: Dictionary = {}                 # event id -> State
var _spawned: Dictionary = {}               # event id -> Node3D
var _end_reached: bool = false
var _handlers: Dictionary = {}              # type -> Callable(ev, phase)
var log: Array[String] = []                 # fired events, for tests

func _ready() -> void:
	add_to_group("level_runtime")
	register_handler("obstacle", _handle_obstacle)
	register_handler("fragment", func(_ev: LevelEvent, _phase: String) -> void: pass)

## Handlers receive (ev, "start" | "end"). Later phases register theirs here.
func register_handler(type_name: String, handler: Callable) -> void:
	_handlers[type_name] = handler

func setup(p_level: LevelData, p_bike: Bike, p_conductor: MusicConductor, p_obstacles: Node3D) -> void:
	level = p_level
	bike = p_bike
	conductor = p_conductor
	obstacles_root = p_obstacles
	_apply_speed_map()
	_world_events.clear()
	_music_events.clear()
	_state.clear()
	_spawned.clear()
	_end_reached = false
	for ev in level.events:
		_state[ev.id] = State.PENDING
		if ev.is_music_event():
			_music_events.append(ev)
		else:
			_world_events.append(ev)
	_world_events.sort_custom(func(a: LevelEvent, b: LevelEvent) -> bool: return start_distance(a) < start_distance(b))
	_music_events.sort_custom(func(a: LevelEvent, b: LevelEvent) -> bool: return a.beat < b.beat)
	_build_schedule()
	_prepare_world()
	if bike != null and conductor != null:
		# The conductor's clip start is where the level's distance 0 is.
		bike.enable_rail(conductor, maxf(conductor.clip_start_sec, 0.0), speed_map)
		if not bike.crashed.is_connected(_on_bike_crashed):
			bike.crashed.connect(_on_bike_crashed)
	scenery = Scenery.new()
	scenery.name = "Scenery"
	add_child(scenery)
	scenery.build(level.regions, level.track_length, hash(level.level_id))
	wind = WindSystem.new()
	wind.name = "WindSystem"
	add_child(wind)
	wind.setup(bike, get_tree().current_scene.get_node_or_null("HUD"), obstacles_root)
	register_handler("wind_zone", wind.handle)
	if bike != null:
		var lines := bike.get_node_or_null("WindLines") as WindLines
		if lines == null:
			lines = WindLines.new()
			lines.name = "WindLines"
			bike.add_child(lines)
		lines.setup(bike, wind)
	var scene := get_tree().current_scene
	animals = AnimalSystem.new()
	animals.name = "AnimalSystem"
	add_child(animals)
	animals.setup(bike)
	_init_vehicles()
	register_handler("animal_crossing", animals.handle)
	sprint = SprintJumpSystem.new()
	sprint.name = "SprintJumpSystem"
	add_child(sprint)
	sprint.setup(bike, conductor, scene.get_node_or_null("RhythmJudge") as RhythmJudge, scene.get_node_or_null("HUD"), obstacles_root)
	register_handler("sprint_jump", sprint.handle)
	for ev in _world_events:
		if ev.type == "sprint_jump":
			sprint.add_ramp(ev)
	environment = EnvironmentSystem.new()
	environment.name = "EnvironmentSystem"
	add_child(environment)
	environment.scenery = scenery
	environment.setup(level, conductor, scene)
	register_handler("environment_shift", environment.handle)
	if debug_print:
		print("LevelRuntime: '%s' - %d world events, %d music events, %.0f m track" % [
			level.level_name, _world_events.size(), _music_events.size(), level.track_length])


# --- Oncoming Vehicles ---
var vehicles: VehicleSystem = null

func _init_vehicles() -> void:
	vehicles = VehicleSystem.new()
	vehicles.name = "VehicleSystem"
	add_child(vehicles)
	vehicles.setup(bike)
	vehicles.speed_map = speed_map
	register_handler("oncoming_vehicle", vehicles.handle)

# Call this in _ready after animals setup
# ---------------------------------------------------------------------------
# Per-frame evaluation
# ---------------------------------------------------------------------------

func _physics_process(_delta: float) -> void:
	if level == null or bike == null:
		return
	update(bike.get_track_position(), _current_beat())

func _current_beat() -> float:
	if conductor == null or not conductor.playing:
		return -1.0
	return conductor.get_beat_position()

## Work out when every event is due, once, so each frame only looks at the
## next few events instead of re-checking all of them.
func _build_schedule() -> void:
	_start_at.resize(_world_events.size())
	_end_at.clear()
	_spawn_order.clear()
	for i in _world_events.size():
		var ev := _world_events[i]
		_start_at[i] = start_distance(ev)
		_end_at[ev.id] = _end_distance(ev)
		if ev.type == "obstacle" or ev.type == "fragment":
			_spawn_order.append(ev)
	_spawn_order.sort_custom(func(a: LevelEvent, b: LevelEvent) -> bool: return a.distance < b.distance)
	_spawn_idx = 0
	_start_idx = 0
	_music_idx = 0
	_active.clear()

## Advance the schedule against the two clocks. Public so tests can drive it.
func update(track_pos: float, beat_pos: float) -> void:
	# Physical things appear when they come within the lookahead.
	while _spawn_idx < _spawn_order.size():
		var ev := _spawn_order[_spawn_idx]
		if ev.distance - track_pos > _lookahead:
			break
		_spawn_idx += 1
		if _state[ev.id] != State.DONE and not _spawned.has(ev.id):
			if ev.type == "fragment":
				_spawn_fragments(ev)
			else:
				_spawn_obstacle(ev)
	# Events start at their start distance...
	while _start_idx < _world_events.size() and track_pos >= _start_at[_start_idx]:
		var ev := _world_events[_start_idx]
		_start_idx += 1
		if _state[ev.id] == State.PENDING:
			_start(ev)
			_active.append(ev)
	# ...and zones end at their end distance.
	for i in range(_active.size() - 1, -1, -1):
		var ev := _active[i]
		if _state[ev.id] != State.ACTIVE:
			_active.remove_at(i)
		elif track_pos >= float(_end_at[ev.id]):
			_end(ev)
			_active.remove_at(i)
	if beat_pos >= 0.0:
		while _music_idx < _music_events.size() and beat_pos >= _music_events[_music_idx].beat:
			var ev := _music_events[_music_idx]
			_music_idx += 1
			if _state[ev.id] == State.PENDING:
				_start(ev)
				_end(ev)   # music events are instantaneous triggers
	if not _end_reached and track_pos >= level.track_length:
		_end_reached = true
		if debug_print:
			print("LevelRuntime: reached end of track (%.0f m)" % level.track_length)
		track_end_reached.emit()

## Where an event becomes active. Most start at their own position; Sprint
## Jump starts at its warning point and animals start moving ahead of their
## crossing line.
func start_distance(ev: LevelEvent) -> float:
	match ev.type:
		"sprint_jump":
			return maxf(0.0, ev.distance - float(ev.params.get("trigger_offset", 0.0)))
		"animal_crossing":
			return maxf(0.0, ev.distance - float(ev.params.get("trigger_lead", 40.0)))
		"oncoming_vehicle":
			return maxf(0.0, ev.distance - float(ev.params.get("trigger_lead", 60.0)))
	return ev.distance

func _end_distance(ev: LevelEvent) -> float:
	return ev.distance + (ev.length if LevelEventSchema.has_length(ev.type) else 0.0)

func _start(ev: LevelEvent) -> void:
	_state[ev.id] = State.ACTIVE
	_log_event(ev, "start")
	if _handlers.has(ev.type):
		(_handlers[ev.type] as Callable).call(ev, "start")
	event_started.emit(ev)

func _end(ev: LevelEvent) -> void:
	if _state[ev.id] == State.DONE:
		return
	_state[ev.id] = State.DONE
	_log_event(ev, "end")
	if _handlers.has(ev.type):
		(_handlers[ev.type] as Callable).call(ev, "end")
	event_ended.emit(ev)

func _log_event(ev: LevelEvent, phase: String) -> void:
	var where := "beat %.2f" % ev.beat if ev.is_music_event() else "%.1f m" % (_end_distance(ev) if phase == "end" else start_distance(ev))
	var line := "%s #%d %s @ %s%s" % [ev.type, ev.id, phase, where, "" if _handlers.has(ev.type) else "  (no handler yet)"]
	log.append(line)
	if debug_print:
		print("LevelRuntime: " + line)

func get_state(ev: LevelEvent) -> int:
	return int(_state.get(ev.id, State.PENDING))

# ---------------------------------------------------------------------------
# World: ground extent and spawning
# ---------------------------------------------------------------------------

## Stretch the starting ground to cover the whole level and remove the
## hand-placed test obstacles so only the level's own obstacles exist.
func _prepare_world() -> void:
	if obstacles_root != null:
		for child in obstacles_root.get_children():
			child.queue_free()
	var scene := get_tree().current_scene if get_tree() != null else null
	if scene == null:
		return
	# The scene's hand-placed test pickups go too: levels place their own.
	var pickups := scene.get_node_or_null("Pickups")
	if pickups != null:
		for child in pickups.get_children():
			child.queue_free()
	var span := level.track_length + 240.0          # 40 m behind the start, 200 m past the end
	var centre_z := -(level.track_length + 200.0 - 40.0) * 0.5
	var mesh := scene.get_node_or_null("Track/TrackMesh") as MeshInstance3D
	if mesh != null:
		mesh.scale.z = span / 100.0
		mesh.position.z = centre_z
	var col := scene.get_node_or_null("Track/TrackCollision") as CollisionShape3D
	if col != null and col.shape is BoxShape3D:
		(col.shape as BoxShape3D).size.z = span
		col.position.z = centre_z
	for lane_line in ["LeftLaneLine", "RightLaneLine"]:
		var m := scene.get_node_or_null("Track/LaneGuides/" + lane_line) as MeshInstance3D
		if m != null:
			m.scale.z = span / 680.0
			m.position.z = centre_z

func _lane_x(lane: int) -> float:
	return bike.get_lane_center_x(lane) if bike != null else (lane - 1) * 3.4

## Level files are authored in "base" metres: song seconds x the rail speed, so
## the same distance is the same song time at any speed. Where the song runs
## faster the world is longer, so every world distance is converted once here
## and the rest of the game works in real metres. Lengths that matter in time
## (a sprint's downhill, a warning, an animal's lead) keep their duration.
func _apply_speed_map() -> void:
	_base_distance.clear()
	if conductor != null:
		var bpm := maxf(conductor.bpm, 1.0)
		var offset := conductor.chart_offset_sec
		var origin := maxf(conductor.clip_start_sec, 0.0)
		var horizon := level.track_length / Bike.RAIL_SPEED + 60.0
		speed_map = SpeedMap.from_events(level.events, func(beat: float) -> float: return beat * 60.0 / bpm + offset, origin, horizon)
	else:
		speed_map = SpeedMap.new()
	_lookahead = SPAWN_LOOKAHEAD * maxf(speed_map.max_multiplier(), 1.0)
	if not speed_map.has_changes():
		for ev in level.events:
			if not ev.is_music_event():
				_base_distance[ev.id] = ev.distance
		return
	for ev in level.events:
		if ev.is_music_event():
			continue
		var base := ev.distance
		_base_distance[ev.id] = base
		ev.distance = speed_map.base_to_real(base)
		if LevelEventSchema.has_length(ev.type):
			ev.length = speed_map.base_to_real(base + ev.length) - ev.distance
		match ev.type:
			"sprint_jump":
				for key in ["trigger_offset", "sprint_zone_length"]:
					var span := float(ev.params.get(key, 0.0))
					ev.params[key] = ev.distance - speed_map.base_to_real(maxf(base - span, 0.0))
			"animal_crossing", "oncoming_vehicle":
				var lead := float(ev.params.get("trigger_lead", 40.0 if ev.type == "animal_crossing" else 60.0))
				ev.params["trigger_lead"] = ev.distance - speed_map.base_to_real(maxf(base - lead, 0.0))
	for r in level.regions:
		if r is Dictionary:
			r["distance"] = speed_map.base_to_real(float(r.get("distance", 0.0)))
	level.track_length = speed_map.base_to_real(level.track_length)

## The bike does not stop when it hits something: the obstacle just disappears
## for a second while the damage effects play.
func _on_bike_crashed(collider: Node) -> void:
	var thing := collider as Node3D
	if thing == null or thing == bike:
		return
	thing.visible = false
	await get_tree().create_timer(1.0).timeout
	if is_instance_valid(thing):
		thing.visible = true

## A row of Signal Fragment pickups along one lane, `spacing` metres apart.
func _spawn_fragments(ev: LevelEvent) -> void:
	var root := Node3D.new()
	root.name = "Level_fragments_%d" % ev.id
	var count := clampi(int(ev.params.get("count", 5)), 1, 40)
	var spacing := float(ev.params.get("spacing", 6.0))
	var base := float(_base_distance.get(ev.id, ev.distance))
	for i in count:
		var fragment := SignalFragment.new()
		fragment.name = "Fragment_%d" % i
		var at := speed_map.base_to_real(base + spacing * i)
		fragment.position = Vector3(_lane_x(ev.lane), 1.0, -at)
		root.add_child(fragment)
	add_child(root)
	_spawned[ev.id] = root

## Preview from here: treat everything before `distance` / `beat` as already
## played. Finished world events are dropped without running, and of the music
## events before the start only the latest runs so the look matches.
func skip_to(distance: float, beat: float) -> void:
	for ev in _world_events:
		if _end_distance(ev) < distance and start_distance(ev) < distance:
			_state[ev.id] = State.DONE
	var last_before: LevelEvent = null
	for ev in _music_events:
		if ev.beat < beat:
			if last_before != null:
				_state[last_before.id] = State.DONE
			last_before = ev

## An obstacle event places `count` copies `spacing` metres apart (default 1),
## the same way fragments do. Spacing is in base metres, like all authored
## distances, so a row keeps its beat spacing in fast sections.
func _spawn_obstacle(ev: LevelEvent) -> void:
	if obstacles_root == null:
		return
	var count := clampi(int(ev.params.get("count", 1)), 1, 40)
	if count == 1:
		_spawn_one_obstacle(ev)
		return
	var spacing := float(ev.params.get("spacing", 14.0))
	var base := float(_base_distance.get(ev.id, ev.distance))
	_spawned[ev.id] = null
	for i in count:
		var item := ev.duplicate_event(ev.id + 1000 * i)
		item.distance = speed_map.base_to_real(base + spacing * i)
		_spawn_one_obstacle(item)
		if i == 0 and _spawned.has(item.id):
			_spawned[ev.id] = _spawned[item.id]

func _spawn_one_obstacle(ev: LevelEvent) -> void:
	var kind := String(ev.params.get("kind", "rock"))
	var size: Vector3 = OBSTACLE_SIZES.get(kind, OBSTACLE_SIZES["rock"])
	if kind == "rock" and scenery != null:
		_spawn_rock(ev, size)
		return
	if kind == "caravan" or kind == "dead_tree":
		_spawn_caravan(ev, kind)
		return
	if CarModels.has_model(kind):
		_spawn_car_wreck(ev, kind)
		return
	var box := CSGBox3D.new()
	box.name = "Level_%s_%d" % [kind, ev.id]
	box.size = size
	box.use_collision = true
	var mat := StandardMaterial3D.new()
	mat.albedo_color = OBSTACLE_COLORS.get(kind, Color.GRAY)
	mat.roughness = 0.85
	box.material = mat
	# Sits on the ground (ground top is y = 0.5 in main.tscn).
	obstacles_root.add_child(box)
	box.global_position = Vector3(_lane_x(ev.lane), 0.5 + size.y * 0.5, -ev.distance)
	# Neon outline (visible only in neon looks).
	var glow := MeshInstance3D.new()
	var glow_mesh := BoxMesh.new()
	glow_mesh.size = size * 1.02
	glow.mesh = glow_mesh
	glow.material_override = NeonRim.get_material()
	box.add_child(glow)
	_spawned[ev.id] = box

## A broken-down car: the car model on a box collider that matches it.
func _spawn_car_wreck(ev: LevelEvent, kind: String) -> void:
	var car := CarModels.build(kind)
	if car.is_empty():
		return
	var size: Vector3 = car["size"]
	var body := StaticBody3D.new()
	body.name = "Level_%s_%d" % [kind, ev.id]
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(size.x * 0.95, size.y, size.z * 0.95)
	shape.shape = bs
	body.add_child(shape)
	var visual := car["node"] as Node3D
	visual.position.y = -size.y * 0.5
	visual.rotation.y = deg_to_rad(10.0) * (1.0 if ev.id % 2 == 0 else -1.0) + (PI if ev.id % 3 == 0 else 0.0)
	body.add_child(visual)
	NeonRim.apply_to(body)
	obstacles_root.add_child(body)
	body.global_position = Vector3(_lane_x(ev.lane), 0.5 + size.y * 0.5, -ev.distance)
	_spawned[ev.id] = body

## A caravan parked across the road: it blocks two neighbouring lanes (the lane
## it is placed in and the one to its right; in the right lane, the two on the
## right). The model's length runs across the road.
func _spawn_caravan(ev: LevelEvent, key: String = "caravan") -> void:
	var car := CarModels.build(key)
	if car.is_empty():
		return
	var size: Vector3 = car["size"]
	var left := mini(ev.lane, 1)
	var centre_x := (_lane_x(left) + _lane_x(left + 1)) * 0.5
	var body := StaticBody3D.new()
	body.name = "Level_%s_%d" % [key, ev.id]
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	if key == "caravan":
		bs.size = Vector3(size.z * 0.98, size.y, size.x * 0.95)   # long side across the road
	else:
		bs.size = Vector3(size.y, size.x, maxf(size.z, 1.5))   # a fallen tree: its height lies across the road
	shape.shape = bs
	body.add_child(shape)
	var visual := car["node"] as Node3D
	var rest := size.y * 0.5          # half the height of the box, for sitting on the road
	visual.position.y = -size.y * 0.5
	if key == "caravan":
		visual.rotation.y = PI * 0.5
	elif key == "dead_tree":
		# Laid on its side: the trunk runs across both lanes, the crown to the left.
		visual.rotation.z = PI * 0.5
		visual.position = Vector3(size.y * 0.5, 0.0, 0.0)
		rest = size.x * 0.5
	body.add_child(visual)
	NeonRim.apply_to(body)
	obstacles_root.add_child(body)
	body.global_position = Vector3(centre_x, 0.5 + rest, -ev.distance)
	_spawned[ev.id] = body

## A rock is a real rock model on a box collider that matches its size.
func _spawn_rock(ev: LevelEvent, size: Vector3) -> void:
	var meshes := scenery.get_prop_meshes("boulder" if ev.id % 2 == 0 else "rock")
	if meshes.is_empty():
		return
	var mesh := meshes[0] as ArrayMesh
	var box := mesh.get_aabb()
	var height := size.y * (1.0 + 0.15 * float(ev.id % 3))
	var s := minf(height / maxf(box.size.y, 0.001), 2.3 / maxf(maxf(box.size.x, box.size.z), 0.001))
	var dims := box.size * s
	var body := StaticBody3D.new()
	body.name = "Level_rock_%d" % ev.id
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(maxf(dims.x, 1.0), dims.y, maxf(dims.z, 1.0))
	shape.shape = bs
	body.add_child(shape)
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.scale = Vector3.ONE * s
	visual.rotation.y = PI * float(ev.id % 2)
	visual.position.y = -dims.y * 0.5 - 0.04
	visual.material_overlay = NeonRim.get_material()
	body.add_child(visual)
	obstacles_root.add_child(body)
	body.global_position = Vector3(_lane_x(ev.lane), 0.5 + dims.y * 0.5, -ev.distance)
	_spawned[ev.id] = body

# Obstacles are physical and always present; the start/end hooks just mark
# when the bike passes them (useful for debug and scoring later).
func _handle_obstacle(ev: LevelEvent, phase: String) -> void:
	if phase == "start" and not _spawned.has(ev.id):
		_spawn_obstacle(ev)
