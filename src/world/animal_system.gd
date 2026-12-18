extends Node
class_name AnimalSystem

# ---------------------------------------------------------------------------
# Signal Rider — Animal crossings (Gameplay Events, Phase 5b)
# ---------------------------------------------------------------------------
# An animal crossing has a *crossing line* (the event's distance) and starts
# moving when the bike reaches `trigger_lead` metres before that line. The
# animal walks across the road at `crossing_speed`, entirely in world space:
# it has its own movement and no link to the song. It is a physical body, so
# the bike crashes into it exactly as it would into a rock. A faster bike may
# beat it across the line, a slower one may find it gone - that is the design.
# ---------------------------------------------------------------------------

signal crossing_started(ev: LevelEvent)
signal crossing_finished(ev: LevelEvent)

const ANIMALS := {
	"goat": {"size": Vector3(0.9, 1.5, 2.2), "color": Color(0.85, 0.82, 0.74)},
	"chicken": {"size": Vector3(0.45, 0.5, 0.5), "color": Color(0.9, 0.5, 0.2)},
}
const STAG_MODEL := "res://src/props/Stag by Quaternius - tQdzbZ1Cmw.glb"
const MARGIN: float = 3.0   # how far past the road edge the animal starts/ends

var bike: Bike = null
var _walkers: Array[Dictionary] = []   # {ev, body, dir, speed, travelled, span}
var finished_count: int = 0

func setup(p_bike: Bike) -> void:
	bike = p_bike

func handle(ev: LevelEvent, phase: String) -> void:
	if phase == "start":
		_spawn(ev)

func _road_half() -> float:
	return bike.lane_width * bike.lane_count * 0.5 + MARGIN

func _spawn(ev: LevelEvent) -> void:
	var kind := String(ev.params.get("animal", "goat"))
	var def: Dictionary = ANIMALS.get(kind, ANIMALS["goat"])
	var size: Vector3 = def["size"]
	var ltr := String(ev.params.get("direction", "left_to_right")) == "left_to_right"
	var half := _road_half()
	var body := AnimatableBody3D.new()
	body.name = "Animal_%s_%d" % [kind, ev.id]
	body.sync_to_physics = false
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	add_child(body)   # in the tree before the model is measured
	var visual: Node3D = _make_stag(size) if kind == "goat" else null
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
	var start_x: float = bike.lane_origin_x + (-half if ltr else half)
	body.global_position = Vector3(start_x, 0.5 + size.y * 0.5, -ev.distance)
	# Face the walking direction.
	body.rotation.y = -PI * 0.5 if ltr else PI * 0.5
	_walkers.append({
		"ev": ev, "body": body, "dir": 1.0 if ltr else -1.0,
		"speed": float(ev.params.get("crossing_speed", 3.0)),
		"travelled": 0.0, "span": half * 2.0,
	})
	crossing_started.emit(ev)

## The goat is the stag model, galloping. The model is measured so it fits the
## collision box and is turned to face its own -Z (the way the body walks).
func _make_stag(size: Vector3) -> Node3D:
	var packed := load(STAG_MODEL) as PackedScene
	if packed == null:
		return null
	var holder := Node3D.new()
	holder.name = "Stag"
	var model := packed.instantiate() as Node3D
	holder.add_child(model)
	add_child(holder)    # temporary parent so global transforms are valid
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
	# Stand on the ground: the box is centred, so drop the feet to its bottom.
	var feet := whole.position.y * scale_factor
	holder.position = Vector3(0.0, -size.y * 0.5 - feet, 0.0)
	for ap in model.find_children("*", "AnimationPlayer", true, false):
		var player := ap as AnimationPlayer
		if player.has_animation("Gallop"):
			player.get_animation("Gallop").loop_mode = Animation.LOOP_LINEAR
			player.play("Gallop")
	return holder

func _physics_process(delta: float) -> void:
	step(delta)

func step(delta: float) -> void:
	for i in range(_walkers.size() - 1, -1, -1):
		var w: Dictionary = _walkers[i]
		var body: AnimatableBody3D = w["body"]
		if not is_instance_valid(body):
			_walkers.remove_at(i)
			continue
		var d: float = float(w["speed"]) * delta
		w["travelled"] = float(w["travelled"]) + d
		body.global_position.x += float(w["dir"]) * d
		if float(w["travelled"]) >= float(w["span"]):
			finished_count += 1
			crossing_finished.emit(w["ev"])
			body.queue_free()
			_walkers.remove_at(i)

func active_count() -> int:
	return _walkers.size()
