class_name ChaseCamera
extends Camera3D

# ---------------------------------------------------------------------------
# Signal Rider — Chase Camera (Phase 1)
# ---------------------------------------------------------------------------
# Third-person chase camera positioned behind the rider, centred on the bike's
# X axis. It sits above the bike and tilts down toward the trail so the player
# can see obstacles ahead. Because it is a child of the bike it follows the
# bike's heading automatically. There is no manual camera control.
#
# Every value below is exported, so it can be tweaked live in the Inspector.
# ---------------------------------------------------------------------------

@export_group("Position")

## Distance behind the bike. The bike travels toward local -Z, so +Z is behind.
@export_range(1.0, 30.0, 0.1) var distance: float = 5.0

## Height above the bike origin. Raise it for a more top-down view.
@export_range(0.5, 20.0, 0.1) var height: float = 3.5

## Sideways offset. 0 keeps the camera centred on the bike's X axis.
@export_range(-10.0, 10.0, 0.1) var side_offset: float = 0.0

## How quickly the camera settles into its offset (higher = snappier).
@export_range(0.5, 30.0, 0.1) var follow_speed: float = 6.0

@export_group("Aim")

## Aim at a point ahead of the bike (true) or use a fixed downward pitch (false).
@export var look_at_bike: bool = true

## How far ahead of the bike (local -Z) the camera aims when look_at_bike is true.
@export_range(1.0, 60.0, 0.5) var look_ahead: float = 10.0

## Height of the aim point ahead. Lower values tilt the camera further down.
@export_range(-5.0, 10.0, 0.1) var look_height: float = 0.3

## Fixed downward tilt in degrees, used only when look_at_bike is false.
@export_range(-60.0, 30.0, 1.0) var pitch_degrees: float = -15.0

# The ideal local offset from the bike.
var target_offset: Vector3 = Vector3.ZERO
var _follow_pos: Vector3 = Vector3.ZERO
var _base_fov: float = 0.0
var _kick: float = 0.0
var _kick_target: float = 0.0
var _kick_hold: float = 0.0

# Temporary, purely visual impulses layered on top of the follow position.
var _shake_time: float = 0.0
var _shake_duration: float = 0.0
var _shake_strength: float = 0.0
var _dip_time: float = 0.0
var _dip_duration: float = 0.0
var _dip_amount: float = 0.0
var _nudge_x: float = 0.0

## Widen the field of view for a moment (take-off, sprint). Purely visual.
func kick_fov(extra_degrees: float, hold_seconds: float = 0.6) -> void:
	_kick_target = extra_degrees
	_kick_hold = hold_seconds

## Hold a standing FOV boost until cleared with set_fov_boost(0).
func set_fov_boost(extra_degrees: float) -> void:
	_kick_target = extra_degrees
	_kick_hold = INF if extra_degrees > 0.0 else 0.0

## Quick camera shake on impact (crash / stumble). Purely visual.
func shake(amount: float = 0.24, duration: float = 0.4) -> void:
	_shake_strength = maxf(_shake_strength, amount)
	_shake_duration = maxf(duration, 0.01)
	_shake_time = _shake_duration

## Brief downward dip after landing.
func dip(amount: float = 0.22, duration: float = 0.28) -> void:
	_dip_amount = maxf(_dip_amount, amount)
	_dip_duration = maxf(duration, 0.01)
	_dip_time = _dip_duration

## Sideways camera bump when wind shoves the bike (+1 right, -1 left).
func nudge(direction: int) -> void:
	_nudge_x += float(direction) * 0.35

func _ready() -> void:
	_base_fov = fov
	target_offset = Vector3(side_offset, height, distance)
	# Start at the target offset so there's no initial pop.
	_follow_pos = target_offset
	position = target_offset
	if not look_at_bike:
		rotation_degrees = Vector3(pitch_degrees, 0.0, 0.0)

func _process(delta: float) -> void:
	var bike := get_parent() as Node3D
	if bike == null:
		return

	if _kick_hold != INF:
		_kick_hold = maxf(0.0, _kick_hold - delta)
		if _kick_hold <= 0.0:
			_kick_target = 0.0
	_kick = lerpf(_kick, _kick_target, 1.0 - exp(-8.0 * delta))
	fov = _base_fov + _kick

	# Smoothly follow the ideal offset. Frame-rate independent smoothing.
	target_offset = Vector3(side_offset, height, distance)
	var weight := 1.0 - exp(-follow_speed * delta)
	_follow_pos = _follow_pos.lerp(target_offset, weight)
	position = _follow_pos

	if look_at_bike:
		# Aim at a point ahead of and slightly above the bike (centred on X).
		# The height difference between the camera and this point produces the
		# downward tilt that reveals the trail and obstacles ahead.
		var aim_point: Vector3 = bike.to_global(Vector3(0.0, look_height, -look_ahead))
		look_at(aim_point, Vector3.UP)
	else:
		rotation_degrees = Vector3(pitch_degrees, 0.0, 0.0)

	# Impulses are applied on top of the follow position without feeding back
	# into the smoothing, so the camera always settles cleanly.
	var offset := Vector3.ZERO
	var roll := 0.0
	if _shake_time > 0.0:
		_shake_time = maxf(0.0, _shake_time - delta)
		var k := _shake_time / _shake_duration
		var amp := _shake_strength * k * k
		offset += Vector3(sin(_shake_time * 73.0) * amp, cos(_shake_time * 59.0) * amp, 0.0)
		roll = sin(_shake_time * 91.0) * amp * 0.3
		if _shake_time <= 0.0:
			_shake_strength = 0.0
	if _dip_time > 0.0:
		_dip_time = maxf(0.0, _dip_time - delta)
		var progress := 1.0 - _dip_time / _dip_duration
		offset.y -= _dip_amount * sin(progress * PI)
		if _dip_time <= 0.0:
			_dip_amount = 0.0
	if absf(_nudge_x) > 0.0001:
		offset.x += _nudge_x
		_nudge_x = move_toward(_nudge_x, 0.0, delta * 1.2)
	position += offset
	if absf(roll) > 0.0001:
		rotate_object_local(Vector3.FORWARD, roll)
