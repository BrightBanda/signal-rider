class_name PedalInput
extends Node

# ---------------------------------------------------------------------------
# Signal Rider — Pedal Input (Phase 2)
# ---------------------------------------------------------------------------
# Reports ONLY the pedal input state: whether a press happened, whether the
# pedal is currently held, and timestamps of the last press/release.
#
# This node performs no movement maths and no rhythm evaluation. The bicycle
# controller listens to pedal_pressed and converts each press into one discrete
# stroke impulse; held state is exposed for long-note judging and feedback, not
# continuous acceleration. The rhythm system (Phase 3+) subscribes to the
# signals and time-stamps to judge timing. This keeps the architecture rule
# intact:
#   "The pedal input and bicycle speed calculation must remain separate."
#
# Tap and hold are still two input shapes: a tap fires pedal_pressed then
# pedal_released; holding keeps is_held() true until released. Holding does not
# generate repeated strokes.
# ---------------------------------------------------------------------------

## Fired the moment the pedal is pressed (start of a tap or hold).
signal pedal_pressed

## Fired the moment the pedal is released (end of a tap or hold).
signal pedal_released

## Fired whenever the held state changes. `held` is the new state.
signal pedal_hold_changed(held: bool)

## A press shorter than this (seconds) is considered a tap, for later
## feedback/rhythm use. Does not affect movement.
@export var tap_max_duration: float = 0.25

# Current held state. Public so other systems can read it directly; prefer
# is_held() for clarity.
var held: bool = false

var _press_time_msec: int = 0
var _release_time_msec: int = 0
var _last_hold_duration: float = 0.0
var _last_was_tap: bool = false

func _ready() -> void:
	# Let other systems locate the pedal input without a direct node path.
	add_to_group("pedal_input")

func _input(event: InputEvent) -> void:
	if GameLoader.holding:
		return
	# Immediate edge detection. This catches taps shorter than one physics
	# frame and gives feedback the same frame as the key press.
	if event.is_action_pressed("pedal"):
		_on_press()
	elif event.is_action_released("pedal"):
		_on_release()

func _physics_process(_delta: float) -> void:
	# Poll the action state as well, so programmatic Input.action_press()
	# (used by tests and AI) is detected even without real input events.
	var pressed := Input.is_action_pressed("pedal") and not GameLoader.holding
	if pressed != held:
		if pressed:
			_on_press()
		else:
			_on_release()

# ---------------------------------------------------------------------------
# State changes
# ---------------------------------------------------------------------------

func _on_press() -> void:
	if held:
		return
	held = true
	_press_time_msec = Time.get_ticks_msec()
	pedal_pressed.emit()
	pedal_hold_changed.emit(true)

func _on_release() -> void:
	if not held:
		return
	held = false
	_release_time_msec = Time.get_ticks_msec()
	_last_hold_duration = (_release_time_msec - _press_time_msec) / 1000.0
	_last_was_tap = _last_hold_duration <= tap_max_duration
	pedal_released.emit()
	pedal_hold_changed.emit(false)

# ---------------------------------------------------------------------------
# Public API for other gameplay systems (movement, rhythm, HUD)
# ---------------------------------------------------------------------------

## True while the pedal is held down.
func is_held() -> bool:
	return held

## Millisecond timestamp of the last press (engine uptime clock).
func get_last_press_time_msec() -> int:
	return _press_time_msec

## Millisecond timestamp of the last release (engine uptime clock).
func get_last_release_time_msec() -> int:
	return _release_time_msec

## Duration (seconds) of the most recent press.
func get_last_hold_duration() -> float:
	return _last_hold_duration

## True if the most recent press was shorter than tap_max_duration.
func was_last_tap() -> bool:
	return _last_was_tap
