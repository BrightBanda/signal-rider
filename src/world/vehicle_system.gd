extends Node
class_name VehicleSystem

# ---------------------------------------------------------------------------
# Signal Rider — Oncoming Vehicles (Gameplay Events, Phase 5b)
# ---------------------------------------------------------------------------
# An oncoming vehicle approaches the player along the Z axis from ahead.
# The event's distance is the crossing point. The vehicle starts moving when
# the bike reaches `trigger_lead` metres before that line, moving at
# `approach_speed` toward the player (negative Z direction).
# It is a physical body, so the bike crashes into it like a rock.
# ---------------------------------------------------------------------------

signal vehicle_started(ev: LevelEvent)
signal vehicle_passed(ev: LevelEvent)

const VEHICLES := {
	"nissan": {"size": Vector3(1.9, 1.3, 4.4), "color": Color(0.5, 0.1, 0.1)},
	"range_rover": {"size": Vector3(1.9, 1.8, 4.7), "color": Color(0.6, 0.45, 0.3)},
	"deer": {"size": Vector3(1.8, 2.0, 2.5), "color": Color(0.55, 0.45, 0.35)},
	"truck": {"size": Vector3(2.6, 3.2, 8.0), "color": Color(0.3, 0.25, 0.2)},
	"car": {"size": Vector3(1.8, 1.4, 4.2), "color": Color(0.8, 0.2, 0.15)},
}
const STAG_MODEL := "res://src/props/Stag by Quaternius - tQdzbZ1Cmw.glb"

var bike: Bike = null
var speed_map: SpeedMap = null   # set by LevelRuntime; lets cars meet the bike on the beat
var headlights: float = 0.0      # 0 day .. 1 night, set from the environment look
var _drivers: Array[Dictionary] = []   # {ev, body, speed, start_z, end_z}
var passed_count: int = 0

func setup(p_bike: Bike) -> void:
	bike = p_bike

func handle(ev: LevelEvent, phase: String) -> void:
	if phase == "start":
		_spawn(ev)

func _road_half() -> float:
	return bike.lane_width * bike.lane_count * 0.5 + 1.0

func _spawn(ev: LevelEvent) -> void:
	var kind := String(ev.params.get("vehicle", "deer"))
	if kind == "car":   # older levels: pick one of the car models
		kind = "nissan" if ev.id % 2 == 0 else "range_rover"
	var def: Dictionary = VEHICLES.get(kind, VEHICLES["deer"])
	var size: Vector3 = def["size"]
	var car := CarModels.build(kind) if CarModels.has_model(kind) else {}
	if not car.is_empty():
		size = car["size"]
	var lane := ev.lane
	var towards := String(ev.params.get("direction", "towards_player")) == "towards_player"
	
	var body := AnimatableBody3D.new()
	body.name = "Vehicle_%s_%d" % [kind, ev.id]
	body.sync_to_physics = false
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	add_child(body)
	# Near-miss detection needs to know how fast this hazard comes at the bike.
	var closing := float(ev.params.get("approach_speed", 15.0))
	body.set_meta("closing_speed", closing if towards else -closing)
	
	var visual: Node3D = null
	if not car.is_empty():
		visual = car["node"]
		visual.rotation.y = PI   # the model's front is +Z; the body's front is -Z
		visual.position.y = -size.y * 0.5   # the model's origin is its bottom
	elif kind == "deer":
		visual = _make_stag(size)
	elif kind == "truck":
		visual = _make_truck(size)
	else:
		visual = _make_car(size)
	
	if visual != null:
		body.add_child(visual)
	else:
		var mesh := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mesh.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = def["color"]
		mesh.material_override = mat
		body.add_child(mesh)
	
	NeonRim.apply_to(body)
	if not car.is_empty():
		CarModels.add_headlights(body, size, -1.0).position.y = -size.y * 0.5
	
	# Spawn ahead of the player at trigger_lead distance before the crossing
	var trigger_lead := float(ev.params.get("trigger_lead", 60.0))
	var start_z := -ev.distance - trigger_lead
	
	# The vehicle moves along the lane center
	var lane_x := bike.get_lane_center_x(lane) if bike else (lane - 1) * 3.4
	
	# Face towards the player (positive Z direction since player is at Z=0 and vehicle comes from negative Z)
	body.rotation.y = PI if towards else 0.0
	body.global_position = Vector3(lane_x, 0.5 + size.y * 0.5, start_z)
	
	_drivers.append({
		"ev": ev,
		"body": body,
		"speed": float(ev.params.get("approach_speed", 15.0)),
		"towards": towards,
		"crossing_z": -ev.distance,
		"size": size,
	})
	vehicle_started.emit(ev)

func _make_stag(size: Vector3) -> Node3D:
	var packed := load(STAG_MODEL) as PackedScene
	if packed == null:
		return null
	var holder := Node3D.new()
	holder.name = "Stag"
	var model := packed.instantiate() as Node3D
	holder.add_child(model)
	add_child(holder)
	var whole := AABB()
	var horns := AABB()
	var first := true
	for m in model.find_children("*", "MeshInstance3D", true, false):
		var box: AABB = (m as MeshInstance3D).global_transform * (m as MeshInstance3D).get_aabb()
		whole = box if first else whole.merge(box)
		first = false
		if String(m.name).contains("Horn"):
			horns = box
	var to_head := horns.get_center() - whole.get_center()
	var yaw := atan2(to_head.x, -to_head.z)
	var scale_factor := size.z / maxf(maxf(whole.size.x, whole.size.z), 0.001)
	remove_child(holder)
	holder.rotation.y = yaw
	holder.scale = Vector3.ONE * scale_factor
	var feet := whole.position.y * scale_factor
	holder.position = Vector3(0.0, -size.y * 0.5 - feet, 0.0)
	for ap in model.find_children("*", "AnimationPlayer", true, false):
		var player := ap as AnimationPlayer
		if player.has_animation("Gallop"):
			player.get_animation("Gallop").loop_mode = Animation.LOOP_LINEAR
			player.play("Gallop")
	return holder

func _make_truck(size: Vector3) -> Node3D:
	# Simple box truck shape
	var holder := Node3D.new()
	holder.name = "Truck"
	# Cab
	var cab := MeshInstance3D.new()
	var cab_mesh := BoxMesh.new()
	cab_mesh.size = Vector3(size.x * 0.9, size.y * 0.8, size.z * 0.35)
	cab.mesh = cab_mesh
	cab.position = Vector3(0, size.y * 0.1, size.z * 0.3)
	holder.add_child(cab)
	# Trailer
	var trailer := MeshInstance3D.new()
	var trailer_mesh := BoxMesh.new()
	trailer_mesh.size = Vector3(size.x * 0.95, size.y * 0.9, size.z * 0.65)
	trailer.mesh = trailer_mesh
	trailer.position = Vector3(0, size.y * 0.05, -size.z * 0.15)
	holder.add_child(trailer)
	# Wheels (simple cylinders)
	for i in 4:
		var wheel := MeshInstance3D.new()
		var wm := CylinderMesh.new()
		wm.top_radius = 0.45
		wm.bottom_radius = 0.45
		wm.height = 0.3
		wheel.mesh = wm
		wheel.rotation.x = PI * 0.5
		var wx = -size.x * 0.4 if i < 2 else size.x * 0.4
		var wz = size.z * 0.25 if i % 2 == 0 else -size.z * 0.25
		wheel.position = Vector3(wx, size.y * -0.4, wz)
		holder.add_child(wheel)
	return holder

func _make_car(size: Vector3) -> Node3D:
	# Simple sedan shape
	var holder := Node3D.new()
	holder.name = "Car"
	var body_mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(size.x * 0.9, size.y * 0.7, size.z * 0.85)
	body_mesh.mesh = bm
	body_mesh.position = Vector3(0, size.y * 0.15, 0)
	holder.add_child(body_mesh)
	# Roof
	var roof := MeshInstance3D.new()
	var rm := BoxMesh.new()
	rm.size = Vector3(size.x * 0.7, size.y * 0.35, size.z * 0.45)
	roof.mesh = rm
	roof.position = Vector3(0, size.y * 0.5, -size.z * 0.05)
	holder.add_child(roof)
	# Wheels
	for i in 4:
		var wheel := MeshInstance3D.new()
		var wm := CylinderMesh.new()
		wm.top_radius = 0.3
		wm.bottom_radius = 0.3
		wm.height = 0.2
		wheel.mesh = wm
		wheel.rotation.x = PI * 0.5
		var wx = -size.x * 0.35 if i < 2 else size.x * 0.35
		var wz = size.z * 0.3 if i % 2 == 0 else -size.z * 0.3
		wheel.position = Vector3(wx, size.y * -0.3, wz)
		holder.add_child(wheel)
	return holder

func _physics_process(delta: float) -> void:
	step(delta)

func step(delta: float) -> void:
	for i in range(_drivers.size() - 1, -1, -1):
		var d: Dictionary = _drivers[i]
		var body: AnimatableBody3D = d["body"]
		if not is_instance_valid(body):
			_drivers.remove_at(i)
			continue
		var towards: bool = bool(d["towards"])
		var crossing_z: float = float(d["crossing_z"])
		var speed: float = float(d["speed"])
		if speed_map != null and bike != null:
			# Song-locked: the car reaches the marker at the same song moment as
			# the bike, so it meets the rider on the beat whatever the speed.
			var rail := Bike.RAIL_SPEED
			var t_marker := speed_map.real_to_base(-crossing_z) / rail
			var t_now := speed_map.real_to_base(-bike.global_position.z) / rail
			var dt := t_marker - t_now        # seconds until the bike reaches the marker
			body.global_position.z = crossing_z - speed * dt if towards else crossing_z + speed * dt
			var gone := body.global_position.z > bike.global_position.z + 30.0 if towards \
					else body.global_position.z > bike.global_position.z + 30.0 or dt < -6.0
			if gone:
				passed_count += 1
				vehicle_passed.emit(d["ev"])
				body.queue_free()
				_drivers.remove_at(i)
			continue
		var step_m := speed * delta
		var size_z: float = float(d["size"].z)
		if towards:
			body.global_position.z += step_m
			if body.global_position.z > crossing_z + size_z * 0.5:
				passed_count += 1
				vehicle_passed.emit(d["ev"])
				body.queue_free()
				_drivers.remove_at(i)
		else:
			body.global_position.z -= step_m
			if body.global_position.z < crossing_z - 100.0:
				passed_count += 1
				vehicle_passed.emit(d["ev"])
				body.queue_free()
				_drivers.remove_at(i)

## Night headlights: on when the environment look asks for them.
func _process(_delta: float) -> void:
	var lr := get_parent()
	if lr != null and "environment" in lr and lr.environment != null:
		headlights = float(lr.environment.current_look.get("headlight", 0.0))
	var on := headlights > 0.05
	for n in get_tree().get_nodes_in_group("car_headlights"):
		(n as Node3D).visible = on
		var beam := n.get_node_or_null("Beam") as SpotLight3D
		if beam != null:
			beam.light_energy = 14.0 * headlights

func active_count() -> int:
	return _drivers.size()
