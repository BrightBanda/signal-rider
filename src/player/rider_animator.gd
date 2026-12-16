extends Node
class_name RiderAnimator

# ---------------------------------------------------------------------------
# Signal Rider — Rider animation
# ---------------------------------------------------------------------------
# A pure view: it watches the bike and animates the rider and bike model. It
# never changes speed, steering or collisions.
#   Bike        wheels spin with speed; cranks and pedals follow the feet
#   Pedal       baked clip; slow while rolling, a burst on each pedal press
#   Tuck        baked clip, cross-faded while S is held
#   Lane switch upper body leans and looks into the turn (the bike model
#               already leans and yaws)
#   Hit         jolt forward, wobble and red flash, on a crash or stumble
#   Jump        rider pops up off the saddle, nose up on the way up and down on
#               the way down, then a short squash on landing
# ---------------------------------------------------------------------------

const BLEND := 0.15
const HIT_TIME := 0.8
const LAND_TIME := 0.3
const WHEEL_RADIUS := 0.289
const ANKLE_TO_PEDAL := Vector3(0.0, -0.064, -0.012)
const PEDAL_X := 0.12

@export var rider_path: NodePath = ^"../BikeModel/Rider"
@export var coast_cadence: float = 0.55    # crank turns per second at cruise speed
@export var press_cadence: float = 1.8     # extra turns per second right after a press

var bike: Bike = null
var rider: Node3D = null
var player: AnimationPlayer = null
var pose: RiderPoseModifier = null

var _boost: float = 0.0
var _hit: float = 0.0
var _land: float = 0.0
var _tuck: float = 0.0       # extra crouch so the tuck reads from behind
var _air: float = 0.0        # 0 on the road .. 1 fully in the jump pose
var _flash: StandardMaterial3D = null
var _meshes: Array[MeshInstance3D] = []
var _rest: Vector3 = Vector3.ZERO
var _skeleton: Skeleton3D = null
var _wheels: Array[Node3D] = []
var _cranks: Array[Dictionary] = []   # {bone, side, crank, pedal, rest_angle, length}

func _ready() -> void:
	bike = get_parent() as Bike
	rider = get_node_or_null(rider_path) as Node3D
	if bike == null or rider == null:
		push_warning("RiderAnimator: bike or rider model missing.")
		set_process(false)
		return
	_rest = rider.position
	player = rider.find_child("AnimationPlayer", true, false) as AnimationPlayer
	for clip in ["Pedal", "Tuck"]:
		player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	player.play("Pedal")
	var skeleton := rider.find_child("Skeleton3D", true, false) as Skeleton3D
	pose = RiderPoseModifier.new()
	skeleton.add_child(pose)

	_setup_bike(skeleton)

	_flash = StandardMaterial3D.new()
	_flash.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flash.albedo_color = Color(1.0, 0.1, 0.05, 0.0)
	for node in rider.find_children("*", "MeshInstance3D", true, false):
		_meshes.append(node as MeshInstance3D)

	bike.tuck_changed.connect(_on_tuck_changed)
	bike.crashed.connect(func(_collider): play_hit())
	bike.stunned.connect(func(_seconds): play_hit())
	bike.landed.connect(func(): _land = LAND_TIME)
	var input := bike.get_node_or_null("PedalInput") as PedalInput
	if input != null:
		input.pedal_pressed.connect(_on_pedal)

func _setup_bike(skeleton: Skeleton3D) -> void:
	_skeleton = skeleton
	var mesh := rider.get_parent().get_node_or_null("BikeMesh")
	if mesh == null:
		return
	for wheel_name in ["WheelFront", "WheelRear"]:
		var wheel := mesh.find_child(wheel_name, true, false) as Node3D
		if wheel != null:
			_wheels.append(wheel)
	for pair in [["Foot.L", -1.0, "CrankA", "PedalA"], ["Foot.R", 1.0, "CrankB", "PedalB"]]:
		var crank := mesh.find_child(pair[2], true, false) as Node3D
		var pedal := mesh.find_child(pair[3], true, false) as Node3D
		if crank == null or pedal == null:
			continue
		var arm := pedal.position - crank.position
		_cranks.append({
			"bone": skeleton.find_bone(pair[0]), "side": float(pair[1]),
			"crank": crank, "pedal": pedal,
			"rest_angle": atan2(arm.z, arm.y), "length": Vector2(arm.y, arm.z).length(),
		})
	skeleton.skeleton_updated.connect(_update_cranks)

## Keep each pedal under its foot and point the crank arm at it. Uses the
## rider's resting transform, so the pedals stay on the bike when the rider
## lifts off them in a jump.
func _update_cranks() -> void:
	var to_bike := Transform3D(rider.transform.basis, _rest)
	for c in _cranks:
		var foot := _skeleton.global_transform * _skeleton.get_bone_global_pose(c["bone"]).origin
		var target: Vector3 = to_bike * rider.to_local(foot) + ANKLE_TO_PEDAL
		target.x = PEDAL_X * float(c["side"])
		var crank: Node3D = c["crank"]
		var arm := target - crank.position
		var stretch := Vector2(arm.y, arm.z).length() / float(c["length"])
		crank.basis = Basis(Vector3.RIGHT, atan2(arm.z, arm.y) - float(c["rest_angle"]))
		crank.scale = Vector3(1.0, stretch, stretch)
		(c["pedal"] as Node3D).position = target

func _on_pedal() -> void:
	if not bike.is_stunned() and not bike.is_airborne():
		_boost = 1.0

func _on_tuck_changed(tucking: bool) -> void:
	player.play("Tuck" if tucking else "Pedal", BLEND)

func play_hit() -> void:
	if _hit > HIT_TIME * 0.7:
		return    # already reacting to this same impact
	_hit = HIT_TIME
	for mesh in _meshes:
		mesh.material_overlay = _flash

func _process(delta: float) -> void:
	_boost = move_toward(_boost, 0.0, delta * 2.2)
	_hit = maxf(0.0, _hit - delta)
	_land = maxf(0.0, _land - delta)
	var airborne := bike.is_airborne()
	_air = move_toward(_air, 1.0 if airborne else 0.0, delta * 7.0)
	_tuck = move_toward(_tuck, 1.0 if bike.is_tucking() else 0.0, delta / BLEND)

	# Cadence. Feet hold still in the air and while reeling from a hit.
	var cadence := coast_cadence * bike.speed / maxf(bike.cruise_speed, 1.0) + press_cadence * _boost
	if bike.is_tucking():
		cadence *= 0.4
	if airborne or _hit > HIT_TIME * 0.4:
		cadence = 0.0
	player.speed_scale = cadence
	for wheel in _wheels:
		wheel.rotate_x(-bike.speed / WHEEL_RADIUS * delta)

	# Hit: a fast jolt that rings down.
	var h := _hit / HIT_TIME
	var wobble := sin(_hit * 28.0) * h
	_flash.albedo_color.a = 0.65 * maxf(0.0, h * 2.0 - 1.0)
	if _hit <= 0.0 and not _meshes.is_empty() and _meshes[0].material_overlay != null:
		for mesh in _meshes:
			mesh.material_overlay = null

	# Jump: nose follows the vertical speed; squash on landing.
	var climb := clampf(bike.velocity.y / 7.0, -1.0, 1.0) if airborne else 0.0
	var squash := sin(PI * (1.0 - _land / LAND_TIME)) if _land > 0.0 else 0.0

	var turn := bike.steer_input
	pose.torso_roll = turn * 0.22 + wobble * 0.3
	pose.torso_pitch = 0.38 * _tuck + 0.45 * h * h - 0.22 * _air * climb + 0.25 * squash
	pose.head_yaw = -turn * 0.45
	pose.head_pitch = 0.5 * h - 0.15 * _air - 0.25 * _tuck

	rider.position = _rest + Vector3(wobble * 0.05, 0.13 * _air - 0.06 * squash - 0.05 * _tuck, 0.0)
	var model := bike.bike_model
	if model != null:
		model.rotation.x = 0.28 * climb * _air
		model.scale.y = 1.0 - 0.08 * squash
