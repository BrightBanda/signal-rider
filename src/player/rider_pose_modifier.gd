extends SkeletonModifier3D
class_name RiderPoseModifier

# ---------------------------------------------------------------------------
# Signal Rider — Rider pose overlay
# ---------------------------------------------------------------------------
# Runs after the AnimationPlayer each frame and bends the upper body on top of
# whatever clip is playing, so lane switches, hits and jumps work during both
# Pedal and Tuck. Angles are radians in skeleton space (the model faces +Z):
#   pitch > 0 leans forward, roll > 0 leans to the rider's right,
#   yaw < 0 turns to the rider's right.
# ---------------------------------------------------------------------------

var torso_pitch: float = 0.0
var torso_roll: float = 0.0
var head_pitch: float = 0.0
var head_yaw: float = 0.0

func _process_modification() -> void:
	var skeleton := get_skeleton()
	if skeleton == null:
		return
	_bend(skeleton, "Torso", torso_pitch, 0.0, torso_roll)
	_bend(skeleton, "Head", head_pitch, head_yaw, 0.0)

func _bend(skeleton: Skeleton3D, bone_name: String, pitch: float, yaw: float, roll: float) -> void:
	var bone := skeleton.find_bone(bone_name)
	if bone < 0 or (is_zero_approx(pitch) and is_zero_approx(yaw) and is_zero_approx(roll)):
		return
	var pose := skeleton.get_bone_global_pose(bone)
	var turn := Basis(Vector3.BACK, roll) * Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	pose.basis = turn * pose.basis
	skeleton.set_bone_global_pose(bone, pose)
