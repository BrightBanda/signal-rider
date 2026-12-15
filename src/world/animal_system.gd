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
	"goat": {"size": Vector3(0.7, 0.9, 1.3), "color": Color(0.85, 0.82, 0.74)},
	"chicken": {"size": Vector3(0.45, 0.5, 0.5), "color": Color(0.9, 0.5, 0.2)},
}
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
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mesh.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = def["color"]
	mesh.material_override = mat
	body.add_child(mesh)
	add_child(body)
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
