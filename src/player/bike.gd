class_name Bike
extends CharacterBody3D

## Fired when the bike hits a wall/obstacle. Phase 6 consumes this for signal
## damage, stun and drain grace; Phase 7's NearMissSystem uses it to cancel a
## pending lane-change near miss.
signal crashed(collider: Node)
## Fired when the rider starts or stops tucking.
signal tuck_changed(tucking: bool)
## Fired when a jump starts and when the bike lands again.
signal jumped(strength: float)
signal landed
## Fired when controls lock after a crash or a failed jump.
signal stunned(seconds: float)
signal lane_shift_started(from_lane: int, to_lane: int)

# ---------------------------------------------------------------------------
# Signal Rider — Bicycle Controller (Phases 1–5)
# ---------------------------------------------------------------------------
# The bicycle moves forward automatically along the trail. Steering (A/D)
# shifts between three lane centres rather than continuously yawing the bike;
# the move is animated so it does not feel like a teleport. Speed is exposed
# as a property so the pedal input (Phase 2) and rhythm (Phase 5) systems can
# modify it without replacing this controller.
#
# Pedal model (playtest revision):
#   One press = one short acceleration impulse. Holding the pedal adds no
#   continuous power; it only keeps the input held for long-note judgement
#   and visual feedback. Releasing lets the bike coast down gradually.
#   Repeated presses build momentum. Rhythm accuracy adds a stronger bonus
#   through Phase 5's RhythmRewards bridge.
#
# Architecture rule (from implementation plan):
#   The pedal input and bicycle speed calculation remain separate, and the
#   bicycle never references the Beat Circle or rhythm UI. Phase 5's reward
#   bridge calls the generic apply_speed_percent()/apply_speed_impulse() API
#   from outside this controller.
# ---------------------------------------------------------------------------

@export_group("Movement")

## Current forward speed of the bicycle (units per second).
## Modified by pedalling (Phase 2) and rhythm rewards (Phase 5).
@export var speed: float = 8.0

## Maximum forward speed enforced by the movement system.
@export var max_speed: float = 18.0

## Minimum forward speed below which the bike is considered stopped.
@export var min_speed: float = 1.0

@export_group("Lane Steering")

## Three-lane arcade steering: A/D (or the triggers) shifts one lane instead
## of continuously yawing the bike.
@export_range(1, 5, 1) var lane_count: int = 3

## Horizontal distance between lane centres.
@export var lane_width: float = 3.4

## Seconds for the bike to slide from one lane centre to the next. The body
## stays pointed down the track; the model yaws and leans during the change.
@export_range(0.05, 1.0, 0.01) var lane_switch_time: float = 0.18

## Peak visual yaw (degrees) of the bike model during a lane change.
@export_range(0.0, 40.0, 1.0) var lane_turn_angle: float = 13.0

## Horizontal offset of the middle lane. The grade-test lanes move this so
## their bike still starts in the centre of the debug lane.
@export var lane_origin_x: float = 0.0

## Maximum lean angle (degrees) applied to the bike model while changing lanes.
@export var max_lean: float = 18.0

## How quickly the lean returns to center when a lane change ends.
@export var lean_return_speed: float = 6.0

@export_group("Pedal & Momentum")

## Speed used as the rhythm-reward reference and as the starting/selector
## speed. The bike no longer settles here while the pedal is held; presses add
## impulses and coasting drains toward the floor.
@export var cruise_speed: float = 12.0

## Speed added by one pedal press before any rhythm-accuracy bonus. Keep this
## small enough that repeated strokes build momentum rather than teleporting
## to max speed in one hit.
@export var stroke_impulse: float = 4.0

## Seconds to coast down from cruise speed to the coast floor. A longer,
## gentler glide makes repeated strokes feel like they build momentum.
@export var spin_down_time: float = 10.0

## Extra deceleration (units/s²) at full uphill grade.
@export var uphill_drain: float = 4.0

## Extra acceleration (units/s²) at full downhill grade (free speed).
@export var downhill_boost: float = 10.0

## Minimum time between obstacle crash events so a bike resting against a wall
## cannot drain the Signal Orb every physics frame.
@export var crash_cooldown_seconds: float = 1.0

## Temporary mechanical feedback: how far the model bobs up on a pedal press.
@export var pedal_bob_height: float = 0.05

## How quickly the pedal bob settles back to rest (higher = snappier).
@export var pedal_bob_return: float = 14.0

@export_group("References")

@onready var bike_model: Node3D = get_node("BikeModel")
@onready var pedal_input: PedalInput = get_node_or_null("PedalInput")

# Internal state
var steer_input: float = 0.0   # -1..1 animation signal while changing lanes
var current_lean: float = 0.0  # degrees, applied to bike_model.rotation.z (roll)
var _tucking: bool = false
var _speed_held: bool = false   # a long note is being held: no coasting
var _airborne: bool = false
var _air_vy: float = 0.0
var _ground_y: float = 0.0
const JUMP_GRAVITY: float = 22.0
var current_lane: int = 1      # 0 = left, 1 = centre, 2 = right (for 3 lanes)
var grade: float = 0.0         # -1 downhill .. +1 uphill (0 = flat)
var _lane_from_x: float = 0.0
var _lane_target_x: float = 0.0
var _lane_elapsed: float = 0.0
var _lane_transitioning: bool = false
var _pedal_bob: float = 0.0    # current visual bob offset (units)
var _stun_remaining: float = 0.0
var _crash_cooldown: float = 0.0
var _distance_traveled: float = 0.0

# --- Rail mode (levels) -------------------------------------------------------
# In a level the bike's position along the track is a function of the SONG, not
# of pedalling: distance = (song time - start) * RAIL_SPEED. Every authored
# event therefore lands on the same beat on every run. `speed` stays as the
# rider's displayed speed (animation, HUD, effects) and never moves the bike.
# The editor uses the same RAIL_SPEED, so its timeline is exact.
const RAIL_SPEED: float = 20.0
var _rail_on: bool = false
var _rail_conductor: MusicConductor = null
var _rail_origin_sec: float = 0.0
var _rail_pos: float = 0.0
var _rail_t: float = 0.0
var _rail_map: SpeedMap = null

## Lock the bike to the song. `origin_sec` is the song time at distance 0.
func enable_rail(conductor: MusicConductor, origin_sec: float, speed_map: SpeedMap = null) -> void:
	_rail_on = true
	_rail_conductor = conductor
	_rail_origin_sec = origin_sec
	_rail_map = speed_map
	_rail_t = 0.0
	if conductor != null and conductor.playing:
		_rail_t = conductor.get_absolute_song_position() - origin_sec
	_rail_pos = _real_at(_rail_t)

func _real_at(t: float) -> float:
	return _rail_map.real_at_time(t) if _rail_map != null else t * RAIL_SPEED

## How much faster than normal the song-locked speed is right now.
func get_speed_multiplier() -> float:
	return _rail_map.multiplier_at(_rail_t) if _rail_map != null else 1.0

func is_on_rail() -> bool:
	return _rail_on

## How fast the world really passes the rider (m/s). On the rail this is the
## fixed rail speed; otherwise it is the pedalled speed.
func get_travel_speed() -> float:
	return RAIL_SPEED * get_speed_multiplier() if _rail_on else speed

func _ready() -> void:
	# Ensure the required input actions exist with keyboard and controller
	# bindings (fallback so controls work even if the project's Input Map is
	# empty or an action has no event bound yet). Matches the control scheme
	# in the implementation plan: A/D or LT/RT change lane, P or X pedal,
	# Space or A jump, L or B brake, R or Start restart.
	_bind_key("steer_left", KEY_A)
	_bind_axis("steer_left", JOY_AXIS_TRIGGER_LEFT)
	_bind_key("steer_right", KEY_D)
	_bind_axis("steer_right", JOY_AXIS_TRIGGER_RIGHT)
	_bind_key("pedal", KEY_P)
	_bind_button("pedal", JOY_BUTTON_X)
	_bind_key("jump", KEY_SPACE)
	_bind_button("jump", JOY_BUTTON_A)
	_bind_key("brake", KEY_L)
	_bind_button("brake", JOY_BUTTON_B)
	_bind_key("restart", KEY_R)
	_bind_button("restart", JOY_BUTTON_START)

	# Keep tuning values coherent.
	cruise_speed = clamp(cruise_speed, min_speed, max_speed)
	lane_count = maxi(lane_count, 1)
	current_lane = clampi(current_lane, 0, lane_count - 1)
	_lane_target_x = get_lane_center_x(current_lane)
	global_position.x = _lane_target_x

	# Temporary mechanical feedback: a small bob whenever a pedal press starts.
	if pedal_input and pedal_input.pedal_pressed.is_connected(_on_pedal_pressed) == false:
		pedal_input.pedal_pressed.connect(_on_pedal_pressed)

func _ensure_action(action_name: String) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name, 0.2)

func _bind_key(action_name: String, keycode: Key) -> void:
	_ensure_action(action_name)
	for ev in InputMap.action_get_events(action_name):
		if ev is InputEventKey and (ev.keycode == keycode or ev.physical_keycode == keycode):
			return
	var key_ev := InputEventKey.new()
	key_ev.keycode = keycode
	key_ev.physical_keycode = keycode
	InputMap.action_add_event(action_name, key_ev)

func _bind_axis(action_name: String, axis: JoyAxis) -> void:
	_ensure_action(action_name)
	for ev in InputMap.action_get_events(action_name):
		if ev is InputEventJoypadMotion and ev.axis == axis:
			return
	var axis_ev := InputEventJoypadMotion.new()
	axis_ev.axis = axis
	axis_ev.axis_value = 1.0
	InputMap.action_add_event(action_name, axis_ev)

func _bind_button(action_name: String, button: JoyButton) -> void:
	_ensure_action(action_name)
	for ev in InputMap.action_get_events(action_name):
		if ev is InputEventJoypadButton and ev.button_index == button:
			return
	var button_ev := InputEventJoypadButton.new()
	button_ev.button_index = button
	InputMap.action_add_event(action_name, button_ev)

# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	# Restart is handled here so it works even when the game is focused.
	if event.is_action_pressed("restart") and not GameLoader.holding:
		GameLoader.reload_current()

# ---------------------------------------------------------------------------
# Physics
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_crash_cooldown = maxf(0.0, _crash_cooldown - delta)

	# A stun (Phase 6 crash feedback) locks steering and pedalling while the
	# bike keeps its physics body moving/coasting. It deliberately does not
	# bypass move_and_slide(), so collision state stays valid for tests and for
	# the obstacle system.
	if _stun_remaining > 0.0:
		_stun_remaining = maxf(0.0, _stun_remaining - delta)
		_update_lane_motion(delta)
		if not _lane_transitioning:
			steer_input = move_toward(steer_input, 0.0, delta * 8.0)
		_apply_lean(delta)
		_update_speed(delta)
		_apply_movement(delta)
		_move_and_measure(delta)
		_check_crash()
		return

	_update_lane_input()
	_update_lane_motion(delta)
	_apply_lean(delta)
	_update_speed(delta)
	_apply_movement(delta)

	_move_and_measure(delta)
	_check_crash()

func _check_crash() -> void:
	if _crash_cooldown > 0.0 or _stun_remaining > 0.0:
		return
	if _rail_on or speed < 1.0 or not is_on_wall():
		return
	var collision := get_last_slide_collision()
	var collider: Node = null
	if collision != null:
		collider = collision.get_collider() as Node
	_crash_cooldown = maxf(crash_cooldown_seconds, 0.05)
	crashed.emit(collider)

func _process(delta: float) -> void:
	# Temporary pedal feedback: settle the model bob back to rest.
	if _pedal_bob != 0.0 and bike_model:
		_pedal_bob = lerp(_pedal_bob, 0.0, 1.0 - exp(-pedal_bob_return * delta))
		if absf(_pedal_bob) < 0.0005:
			_pedal_bob = 0.0
		bike_model.position.y = _pedal_bob

# ---------------------------------------------------------------------------
# Three-lane steering
# ---------------------------------------------------------------------------

## A/D (or LT/RT) is a lane-change command, not a continuous steering axis.
## Input is edge-triggered so holding a direction does not skip lanes, but a
## new press may immediately retarget an in-progress lane change.
func _update_lane_input() -> void:
	if GameLoader.holding:
		return   # the loading screen is still up
	_update_tuck()
	if _stun_remaining > 0.0:
		return
	if Input.is_action_just_pressed("steer_left"):
		request_lane_shift(-1)
	elif Input.is_action_just_pressed("steer_right"):
		request_lane_shift(1)

## Tucking: hold S / Down to crouch low. It does nothing by itself; hazards
## such as wind zones read `is_tucking()` to lessen their effect.
func _update_tuck() -> void:
	var want := Input.is_action_pressed("tuck") and _stun_remaining <= 0.0
	if want == _tucking:
		return
	_tucking = want
	tuck_changed.emit(_tucking)

func is_tucking() -> bool:
	return _tucking

## Launches the bike upward at `strength` m/s. Forward speed is untouched, so
## the same jump covers more ground when the bike is faster.
func launch(strength: float, ground_y: float = NAN) -> void:
	if _airborne or strength <= 0.0:
		return
	_ground_y = global_position.y if is_nan(ground_y) else ground_y
	_airborne = true
	_air_vy = strength
	velocity.y = strength
	jumped.emit(strength)

func is_airborne() -> bool:
	return _airborne

## Shoves the bike one lane sideways (wind). Returns false at the track edge
## or while stunned.
func push_lane(direction: int) -> bool:
	return request_lane_shift(direction)

## Requests a one-lane move. A request made during a move retargets from the
## bike's current x so quick double-taps stay responsive instead of waiting.
## Returns false when stunned or at the edge of the track.
func request_lane_shift(direction: int) -> bool:
	if direction == 0 or _stun_remaining > 0.0:
		return false
	var step := 1 if direction > 0 else -1
	var next_lane := current_lane + step
	if next_lane < 0 or next_lane >= lane_count:
		return false

	var from_lane := current_lane
	current_lane = next_lane
	_lane_from_x = global_position.x
	_lane_target_x = get_lane_center_x(current_lane)
	_lane_elapsed = 0.0
	_lane_transitioning = true
	lane_shift_started.emit(from_lane, current_lane)
	return true

## Places the bike directly in a lane. Used by tests and track resets; normal
## play uses request_lane_shift() so the move is animated.
func set_lane(lane_index: int, instant: bool = true) -> void:
	current_lane = clampi(lane_index, 0, lane_count - 1)
	_lane_target_x = get_lane_center_x(current_lane)
	_lane_elapsed = 0.0
	_lane_transitioning = not instant
	_lane_from_x = global_position.x
	if instant:
		global_position.x = _lane_target_x
		steer_input = 0.0
		if bike_model:
			bike_model.rotation.y = 0.0

## Moves the lane layout with a track/debug lane. The middle lane sits at
## `value`; the left and right lanes stay lane_width away on either side.
func set_lane_origin_x(value: float, instant: bool = true) -> void:
	lane_origin_x = value
	_lane_target_x = get_lane_center_x(current_lane)
	_lane_elapsed = 0.0
	_lane_transitioning = not instant
	_lane_from_x = global_position.x
	if instant:
		global_position.x = _lane_target_x
		steer_input = 0.0
		if bike_model:
			bike_model.rotation.y = 0.0

## World X of a lane centre. Pass -1 for the current lane.
func get_lane_center_x(lane_index: int = -1) -> float:
	var lane := current_lane if lane_index < 0 else clampi(lane_index, 0, lane_count - 1)
	return lane_origin_x + (float(lane) - float(lane_count - 1) * 0.5) * lane_width

func is_lane_switching() -> bool:
	return _lane_transitioning

## Smoothstep travel between lane centres. The body keeps pointing down the
## track; the model yaws into the direction of travel and leans, then settles.
func _update_lane_motion(delta: float) -> void:
	if not _lane_transitioning:
		global_position.x = _lane_target_x
		steer_input = 0.0
		return

	var duration := maxf(lane_switch_time, 0.01)
	_lane_elapsed = minf(_lane_elapsed + delta, duration)
	var t := _lane_elapsed / duration
	var eased := t * t * (3.0 - 2.0 * t)
	global_position.x = lerpf(_lane_from_x, _lane_target_x, eased)

	var direction := signf(_lane_target_x - _lane_from_x)
	var turn_amount := sin(PI * t)
	steer_input = direction * turn_amount
	if bike_model:
		bike_model.rotation.y = -direction * deg_to_rad(lane_turn_angle) * turn_amount

	if t >= 1.0:
		global_position.x = _lane_target_x
		_lane_transitioning = false
		steer_input = 0.0
		if bike_model:
			bike_model.rotation.y = 0.0

# ---------------------------------------------------------------------------
# Bike model lean (visual only)
# ---------------------------------------------------------------------------

func _apply_lean(delta: float) -> void:
	# Lean is a roll around the bike's forward (Z) axis, not a pitch. The bike
	# banks into the turn: steering right (+1) leans right, left (-1) leans left.
	var target_lean = -steer_input * max_lean
	current_lean = lerp(current_lean, target_lean, delta * lean_return_speed)
	if bike_model:
		bike_model.rotation.z = deg_to_rad(current_lean)

# ---------------------------------------------------------------------------
# Speed / momentum (Phase 2)
# ---------------------------------------------------------------------------

## Coast every frame, then apply grade effects. A press is a separate impulse
## handled by _on_pedal_pressed(); hold state deliberately does not add power.
## Speed stays clamped to [min_speed, max_speed].
func _update_speed(delta: float) -> void:
	# While a long note is held the rider keeps their speed (and sits at max
	# speed if they reached it) until the note ends. The pedal must still be
	# held, so letting go always lets momentum bleed away again.
	if _speed_held and pedal_input != null and pedal_input.is_held():
		if grade < 0.0:
			speed = move_toward(speed, max_speed, downhill_boost * (-grade) * delta)
		speed = clamp(speed, min_speed, max_speed)
		return
	_speed_held = false

	# Releasing (or simply not pressing) lets momentum bleed away gradually.
	speed = move_toward(speed, min_speed, _coast_decel() * delta)

	# Uphill adds extra drain. Downhill adds free speed instead.
	if grade > 0.0:
		speed = move_toward(speed, min_speed, uphill_drain * grade * delta)
	elif grade < 0.0:
		speed = move_toward(speed, max_speed, downhill_boost * (-grade) * delta)

	speed = clamp(speed, min_speed, max_speed)

## Set by the rhythm bridge while a long note is being held.
func set_speed_hold(held: bool) -> void:
	_speed_held = held and _stun_remaining <= 0.0

func is_speed_held() -> bool:
	return _speed_held

func _coast_decel() -> float:
	var span := maxf(cruise_speed - min_speed, 0.001)
	return span / maxf(spin_down_time, 0.001)

## Sets the current slope. +1 = full uphill, 0 = flat, -1 = full downhill.
## The track/terrain system can call this without touching movement code.
func set_grade(value: float) -> void:
	grade = clamp(value, -1.0, 1.0)

## Returns the current slope (-1 downhill .. +1 uphill).
func get_grade() -> float:
	return grade

func _on_pedal_pressed() -> void:
	# Crash stun briefly locks the controls, including pedal strokes.
	if _stun_remaining > 0.0:
		return

	# One press = one pedal stroke. The rhythm bridge may add an accuracy bonus
	# when this press resolves a note; the base stroke always lands first.
	apply_speed_impulse(stroke_impulse)

	# Temporary mechanical feedback until audio/SFX arrive in a later phase.
	_pedal_bob = pedal_bob_height

# ---------------------------------------------------------------------------
# Forward movement
# ---------------------------------------------------------------------------

func _apply_movement(delta: float) -> void:
	# Speed is owned by _update_speed; lane motion owns the X position, so the
	# bike always travels straight down the track. Preserve vertical velocity
	# for jumps.
	var prev_y := velocity.y
	velocity = -global_transform.basis.z * speed
	velocity.y = prev_y
	if _airborne:
		_air_vy -= JUMP_GRAVITY * delta
		velocity.y = _air_vy

	# NOTE: distance is no longer integrated from `speed` here. It is measured
	# from the body's real displacement in _move_and_measure(), so a bike that
	# is blocked by an obstacle does not "travel" through it.

## Runs the physics move and adds the real forward displacement (never
## backwards) to the travelled distance. Distance is a *world* quantity; it
## has no relationship to the music clock.
func _move_and_measure(delta: float = 0.0) -> void:
	if _rail_on:
		_move_on_rail(delta)
		return
	var before := global_position
	var forward := -global_transform.basis.z
	move_and_slide()
	if _airborne and _air_vy < 0.0 and global_position.y <= _ground_y:
		global_position.y = _ground_y
		_airborne = false
		_air_vy = 0.0
		velocity.y = 0.0
		landed.emit()
	var moved := (global_position - before).dot(forward)
	if moved > 0.0:
		_distance_traveled += moved

## Rail movement: follow the song clock (smoothed), pass straight through
## whatever is in the way, and report a crash instead of stopping.
func _move_on_rail(delta: float) -> void:
	_rail_t += delta
	if _rail_conductor != null and _rail_conductor.playing:
		var err := (_rail_conductor.get_absolute_song_position() - _rail_origin_sec) - _rail_t
		if absf(err) > 0.1:
			_rail_t += err              # a seek, restart or long pause
		else:
			_rail_t += err * minf(delta * 6.0, 1.0)
	_rail_pos = _real_at(_rail_t)
	# Faster sections show up as a faster-looking rider (speedometer, wheels, wind).
	var mult := get_speed_multiplier()
	if mult > 1.0:
		speed = maxf(speed, minf(max_speed, cruise_speed * mult))
	var target_z := -_rail_pos
	var step := Vector3(0.0, 0.0, target_z - global_position.z)
	if _crash_cooldown <= 0.0 and _stun_remaining <= 0.0 and step.z < 0.0:
		var hit := KinematicCollision3D.new()
		if test_move(global_transform, step, hit):
			_crash_cooldown = maxf(crash_cooldown_seconds, 0.05)
			crashed.emit(hit.get_collider() as Node)
	global_position.z = target_z
	# Jumps: plain vertical motion (the track is not simulated under the bike).
	if _airborne:
		global_position.y += _air_vy * delta
		if _air_vy < 0.0 and global_position.y <= _ground_y:
			global_position.y = _ground_y
			_airborne = false
			_air_vy = 0.0
			velocity.y = 0.0
			landed.emit()
	_distance_traveled = _rail_pos

# ---------------------------------------------------------------------------
# Public API (for Phase 2 pedalling and Phase 5 rhythm systems)
# ---------------------------------------------------------------------------

## Returns the current forward speed.
func get_speed() -> float:
	return speed

## Returns the total distance traveled in meters (measured from actual
## movement, so it stalls while the bike is blocked).
func get_distance() -> float:
	return _distance_traveled

## Forward track coordinate of the bike in world units. The track runs along
## -Z, so this grows as the bike advances. World-position events (obstacles,
## ramps, zones) should compare against this value, never against song time.
func get_track_position() -> float:
	return -global_position.z

## Sets the current forward speed (clamped to limits).
## Used by pedalling and rhythm reward systems.
func set_speed(new_speed: float) -> void:
	speed = clamp(new_speed, min_speed, max_speed)

## Adds a delta to the current speed (positive or negative).
## Used by acceleration (Phase 2) and rhythm rewards (Phase 5).
func add_speed(delta_speed: float) -> void:
	set_speed(speed + delta_speed)

## Applies a discrete pedal-stroke impulse. The bike never decides whether the
## press was rhythmic; RhythmRewards adds its accuracy bonus separately.
func apply_speed_impulse(impulse: float) -> void:
	add_speed(impulse)

## Applies a percentage change to the current speed, e.g. +8.0 for +8%.
## By default the percentage is of the current speed. Pass a stable reference
## (the rhythm bridge uses `cruise_speed`) to make rewards independent of a
## momentarily low speed. The bike remains unaware of notes or judgement.
func apply_speed_percent(percent: float, reference_speed: float = -1.0) -> void:
	var reference := speed if reference_speed < 0.0 else reference_speed
	set_speed(speed + reference * percent / 100.0)

## Returns true if the bicycle is moving above the minimum speed.
func is_moving() -> bool:
	return speed > min_speed

## Phase 6 crash feedback: lock controls for a short time. Speed and collision
## remain simulated, so the bike coasts through the stun instead of clipping.
func stun(seconds: float) -> void:
	_stun_remaining = maxf(_stun_remaining, maxf(seconds, 0.0))
	if seconds > 0.0:
		stunned.emit(seconds)

func is_stunned() -> bool:
	return _stun_remaining > 0.0

func get_stun_remaining() -> float:
	return _stun_remaining
