extends Node
class_name SprintJumpSystem

# ---------------------------------------------------------------------------
# Signal Rider — Sprint Jump (Gameplay Events, Phase 3)
# ---------------------------------------------------------------------------
# All positions are world distances along the track:
#
#   |--- warning ---|---- sprint zone ----|RAMP
#   ^ start_distance ^ ramp - zone_length   ^ event distance
#
#   WARNING  rhythm play continues; a message announces the ramp.
#   SPRINT   the RhythmJudge is suspended (no notes shown or judged), the beat
#            circle becomes a flashing effort gauge, every valid pedal press
#            adds one point of effort. The song keeps playing.
#   TAKE-OFF at the ramp the effort is compared with `required_effort`.
#            Enough -> launch (stronger with more effort, up to max_launch).
#            Not enough -> `fail_outcome` (a small hop or a stumble) plus a
#            speed penalty. Judgement then resumes from the *current* song
#            position; notes that fell inside the sprint are skipped, never
#            moved (RhythmJudge.set_suspended).
#
# The check uses effort, never a timer, so it is deterministic and does not
# depend on bike speed.
# ---------------------------------------------------------------------------

signal sprint_started(ev: LevelEvent)
signal sprint_effort_changed(effort: int, required: int)
signal takeoff(ev: LevelEvent, success: bool, effort: int, launch_strength: float)

enum Phase { IDLE, WARNING, SPRINT, DONE }

const MIN_PRESS_GAP: float = 0.07   # presses closer than this are not "valid" (key bounce / held repeat)
const RAMP_LENGTH: float = 6.0
const RAMP_HEIGHT: float = 0.7

var bike: Bike = null
var conductor: MusicConductor = null
var judge: RhythmJudge = null
var hud: Node = null
var ramp_root: Node3D = null

var phase: int = Phase.IDLE
var event: LevelEvent = null
var effort: int = 0
var last_result: Dictionary = {}
var _last_press_msec: int = -1000
var _rest_y: float = 0.0
var _ramps: Array[LevelEvent] = []

func setup(p_bike: Bike, p_conductor: MusicConductor, p_judge: RhythmJudge, p_hud: Node, p_root: Node3D) -> void:
	bike = p_bike
	conductor = p_conductor
	judge = p_judge
	hud = p_hud
	ramp_root = p_root
	_rest_y = bike.global_position.y
	if bike.pedal_input != null and not bike.pedal_input.pedal_pressed.is_connected(_on_pedal):
		bike.pedal_input.pedal_pressed.connect(_on_pedal)

# --- events from the runtime -------------------------------------------------

func handle(ev: LevelEvent, phase_name: String) -> void:
	if phase_name == "start":
		if phase == Phase.SPRINT:
			return    # one at a time
		event = ev
		effort = 0
		phase = Phase.WARNING
		_message("Sprint jump ahead!", 2.0)
	else:
		# The ramp was reached: if the check has not run yet, run it now.
		if event == ev and phase in [Phase.WARNING, Phase.SPRINT]:
			if phase == Phase.WARNING:
				_begin_sprint()
			_takeoff()

func _physics_process(_delta: float) -> void:
	if bike != null:
		step(bike.get_track_position())

## Advance the state machine. Public so tests can drive it.
func step(track_pos: float) -> void:
	if event == null:
		return
	var ramp := event.distance
	var zone := float(event.params.get("sprint_zone_length", 30.0))
	if phase == Phase.WARNING and track_pos >= ramp - zone:
		_begin_sprint()
	if phase == Phase.SPRINT and track_pos >= ramp:
		_takeoff()
	_lift_on_ramp(track_pos)

func _begin_sprint() -> void:
	if phase == Phase.SPRINT:
		return
	phase = Phase.SPRINT
	effort = 0
	if judge != null:
		judge.set_suspended(true, _beat())
	var circle := _circle()
	if circle != null:
		circle.set_sprint_mode(true)
		circle.set_sprint_effort(0.0, _required_fraction())
	_camera_boost(6.0)
	_message("SPRINT!  Mash P", 1.5)
	sprint_started.emit(event)

func _on_pedal() -> void:
	if phase != Phase.SPRINT or bike == null or bike.is_stunned():
		return
	var now := Time.get_ticks_msec()
	if now - _last_press_msec < int(MIN_PRESS_GAP * 1000.0):
		return
	_last_press_msec = now
	add_effort(1)

## One valid unit of sprint effort. Public so tests can drive it.
func add_effort(amount: int = 1) -> void:
	if phase != Phase.SPRINT:
		return
	var max_e := int(event.params.get("max_effort", 20))
	effort = mini(effort + amount, max_e)
	var circle := _circle()
	if circle != null:
		circle.set_sprint_effort(float(effort) / float(maxi(max_e, 1)), _required_fraction())
	sprint_effort_changed.emit(effort, int(event.params.get("required_effort", 12)))

func _takeoff() -> void:
	var ev := event
	var required := int(ev.params.get("required_effort", 12))
	var max_e := maxi(int(ev.params.get("max_effort", 20)), required)
	var success := effort >= required
	var strength := 0.0
	if success:
		var t := 0.0 if max_e == required else clampf(float(effort - required) / float(max_e - required), 0.0, 1.0)
		strength = lerpf(float(ev.params.get("min_launch", 4.0)), float(ev.params.get("max_launch", 9.0)), t)
		bike.launch(strength, _rest_y)
		_camera_kick(14.0)
		_message("JUMP!", 1.2)
	else:
		var penalty := float(ev.params.get("fail_speed_penalty", 15.0))
		bike.set_speed(bike.speed * (1.0 - penalty / 100.0))
		if String(ev.params.get("fail_outcome", "hop")) == "stumble":
			bike.stun(0.8)
			_message("Stumble! Too slow", 1.5)
		else:
			strength = float(ev.params.get("min_launch", 4.0)) * 0.45
			bike.launch(strength, _rest_y)
			_message("Too slow - weak hop", 1.5)
	last_result = {"success": success, "effort": effort, "launch": strength}
	phase = Phase.DONE
	if judge != null:
		judge.set_suspended(false, _beat())
	var circle := _circle()
	if circle != null:
		circle.set_sprint_mode(false)
	_camera_boost(0.0)
	takeoff.emit(ev, success, effort, strength)
	event = null
	phase = Phase.IDLE

# --- ramp visual and lift ----------------------------------------------------

func add_ramp(ev: LevelEvent) -> void:
	if ramp_root == null:
		return
	_ramps.append(ev)
	var prism := PrismMesh.new()
	prism.left_to_right = 1.0
	var width: float = bike.lane_width * bike.lane_count + 1.0
	prism.size = Vector3(RAMP_LENGTH, RAMP_HEIGHT, width)
	var m := MeshInstance3D.new()
	m.name = "Ramp_%d" % ev.id
	m.mesh = prism
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.35, 0.75)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.2, 0.6)
	mat.emission_energy_multiplier = 0.6
	m.material_override = mat
	add_child(m)
	m.rotation.y = PI * 0.5   # slope rises toward -Z, the direction of travel
	m.global_position = Vector3(bike.lane_origin_x, 0.5 + RAMP_HEIGHT * 0.5, -(ev.distance - RAMP_LENGTH * 0.5))

## The ramp is not solid. The bike is lifted along it so it does not sink into
## the wedge, and put back on the road afterwards if it is not airborne.
func _lift_on_ramp(track_pos: float) -> void:
	if _ramps.is_empty() or bike.is_airborne():
		return
	var lift := 0.0
	for ev in _ramps:
		var t := (track_pos - (ev.distance - RAMP_LENGTH)) / RAMP_LENGTH
		if t > 0.0 and t <= 1.0:
			lift = maxf(lift, RAMP_HEIGHT * t)
	bike.global_position.y = _rest_y + lift

# --- helpers -------------------------------------------------------------------

func _required_fraction() -> float:
	var max_e := maxf(float(event.params.get("max_effort", 20)), 1.0)
	return float(event.params.get("required_effort", 12)) / max_e

func _beat() -> float:
	return conductor.get_beat_position() if conductor != null else 0.0

func _circle() -> BeatCircle:
	return get_tree().get_first_node_in_group("beat_circle") as BeatCircle

func _camera() -> ChaseCamera:
	return bike.get_node_or_null("Camera3D") as ChaseCamera if bike != null else null

func _camera_kick(amount: float) -> void:
	var cam := _camera()
	if cam != null:
		cam.kick_fov(amount, 0.8)

func _camera_boost(amount: float) -> void:
	var cam := _camera()
	if cam != null:
		cam.set_fov_boost(amount)

func _message(text: String, seconds: float) -> void:
	if hud != null and hud.has_method("show_message"):
		hud.show_message(text, seconds)
