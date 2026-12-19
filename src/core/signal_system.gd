class_name SignalSystem
extends Node

# ---------------------------------------------------------------------------
# Signal Rider — Signal System (Phase 6)
# ---------------------------------------------------------------------------
# Owns the Signal Orb's health value, drain, refills and death state. It is the
# only health system in the game; there is deliberately no traditional HP bar.
#
# Inputs:
#   Bike speed          -> slow riders drain faster; fast riders drain slower
#   RhythmRewards       -> perfect/long-note orb rewards are added here
#   Near-miss / pickup  -> Phase 6 refill APIs (near-miss detection is Phase 7)
#   Crash               -> -25%, stun, and a 1.5 s no-drain grace window
#
# The orb view (`SignalOrbView`) only reads this node; it never changes state.
# ---------------------------------------------------------------------------

signal signal_changed(value: float, state: String)
signal state_changed(state: String)
signal crashed
signal near_miss
signal picked_up
signal died

# Fragment collection tracking
signal fragment_collected
signal fragment_spawned
signal fragments_reset
# Backward-compatible names used by the HUD.
signal signal_collected
signal signal_spawned

@export_group("Signal")
@export_range(0.0, 100.0, 1.0) var max_signal: float = 100.0
@export_range(0.0, 100.0, 1.0) var starting_signal: float = 100.0

## Signal lost per second at the bike's cruise speed. Slower speeds multiply
## this; faster speeds reduce it.
@export var base_drain_per_second: float = 1.5

## Drain multiplier at max speed (fast movement slows the drain).
@export var fast_drain_multiplier: float = 0.55

## Drain multiplier at the coast floor (slow movement drains faster).
@export var slow_drain_multiplier: float = 2.5

## Extra multiplier when the bike is actually stopped.
@export var stopped_drain_multiplier: float = 5.0

@export_group("Crash")
@export_range(0.0, 100.0, 1.0) var crash_damage: float = 25.0
@export var crash_stun_seconds: float = 0.5
@export var crash_grace_seconds: float = 1.5

@export_group("Refills")
@export_range(0.0, 100.0, 1.0) var near_miss_refill: float = 15.0
@export_range(0.0, 100.0, 1.0) var pickup_refill: float = 2.0

@export_group("References")
@export var bike_path: NodePath = ^"../Bike"
@export var rhythm_rewards_path: NodePath = ^"../RhythmRewards"

@export_group("Debug")
@export var debug_print: bool = false

var signal_strength: float = 100.0
var grace_remaining: float = 0.0
var alive: bool = true

# Fragment tracking
var _fragments_collected: int = 0
var _fragments_total: int = 0

var bike: Bike
var rhythm_rewards: RhythmRewards

var _last_state: String = ""
var _drain_enabled: bool = true

func _ready() -> void:
	add_to_group("signal_system")
	signal_strength = clampf(starting_signal, 0.0, max_signal)

	bike = get_node_or_null(bike_path)
	rhythm_rewards = get_node_or_null(rhythm_rewards_path)
	if rhythm_rewards != null and rhythm_rewards.has_signal("orb_reward_requested"):
		rhythm_rewards.orb_reward_requested.connect(_on_orb_reward_requested)
	if bike != null and bike.has_signal("crashed"):
		bike.crashed.connect(_on_bike_crashed)

	_update_state(true)
	if debug_print:
		print("SIGNAL start=%.1f state=%s" % [signal_strength, get_state()])

func _process(delta: float) -> void:
	if not alive or not _drain_enabled or GameLoader.holding:
		return

	if grace_remaining > 0.0:
		grace_remaining = maxf(0.0, grace_remaining - delta)
		return

	var speed := _bike_speed()
	var drain := get_drain_per_second()
	if drain > 0.0:
		_set_signal(signal_strength - drain * delta, "drain")

# ---------------------------------------------------------------------------
# Inputs
# ---------------------------------------------------------------------------

## Public refill used by signal-fragment pickups (+2% by default).
func collect_fragment() -> void:
	if not alive:
		return
	_fragments_collected += 1
	fragment_collected.emit()
	signal_collected.emit()
	picked_up.emit()
	add_signal(pickup_refill, "pickup")

## Public refill used by Phase 7's near-miss detector (+15% by default).
func register_near_miss() -> void:
	if not alive:
		return
	near_miss.emit()
	add_signal(near_miss_refill, "near_miss")

## Call when a signal fragment is spawned in the world (e.g., by track generator).
func register_fragment_spawned() -> void:
	_fragments_total += 1
	fragment_spawned.emit()
	signal_spawned.emit()

## Crash event API for Phase 7 obstacle code and tests.
func apply_crash() -> void:
	if not alive:
		return
	grace_remaining = crash_grace_seconds
	if bike != null and bike.has_method("stun"):
		bike.stun(crash_stun_seconds)
	crashed.emit()
	add_signal(-crash_damage, "crash")
	if debug_print:
		print("SIGNAL crash damage=%.1f grace=%.1fs" % [crash_damage, grace_remaining])

## Add a percentage-point delta to the orb. RhythmRewards sends +2/+8/-3.
func add_signal(amount: float, source: String = "") -> void:
	if not alive:
		return
	_set_signal(signal_strength + amount, source)

func _on_orb_reward_requested(percent: float, _result: String = "", _note_type: String = "") -> void:
	add_signal(percent, "rhythm")

func _on_bike_crashed(_collider: Node) -> void:
	apply_crash()

# ---------------------------------------------------------------------------
# State / queries
# ---------------------------------------------------------------------------

func get_signal() -> float:
	return signal_strength

func get_signal_percent() -> float:
	return signal_strength / maxf(max_signal, 0.001) * 100.0

func get_state() -> String:
	if not alive or signal_strength <= 0.0:
		return "dead"
	if signal_strength <= 10.0:
		return "critical"
	if signal_strength < 40.0:
		return "low"
	if signal_strength < 70.0:
		return "stable"
	return "healthy"

func is_alive() -> bool:
	return alive

func get_grace_remaining() -> float:
	return grace_remaining

func get_drain_per_second() -> float:
	if not alive or not _drain_enabled or grace_remaining > 0.0:
		return 0.0
	var speed := _bike_speed()
	var cruise := _bike_cruise()
	var factor: float
	if speed <= 0.05:
		factor = stopped_drain_multiplier
	else:
		factor = clampf(cruise / maxf(speed, 0.1), fast_drain_multiplier, slow_drain_multiplier)
	return base_drain_per_second * factor

func set_drain_enabled(enabled: bool) -> void:
	_drain_enabled = enabled

func reset_signal(value: float = -1.0) -> void:
	alive = true
	signal_strength = clampf(starting_signal if value < 0.0 else value, 0.0, max_signal)
	grace_remaining = 0.0
	_update_state(true)

func _bike_speed() -> float:
	if bike != null and bike.has_method("get_speed"):
		return float(bike.get_speed())
	return 0.0

func _bike_cruise() -> float:
	if bike != null and "cruise_speed" in bike:
		return maxf(float(bike.cruise_speed), 1.0)
	return 20.0

func _set_signal(value: float, source: String) -> void:
	var next := clampf(value, 0.0, max_signal)
	if is_equal_approx(next, signal_strength):
		return
	signal_strength = next
	_update_state()
	if debug_print:
		print("SIGNAL %s -> %.1f (%s)" % [source, signal_strength, get_state()])
	if signal_strength <= 0.0:
		_die()

func _update_state(force: bool = false) -> void:
	var state := get_state()
	if force or state != _last_state:
		_last_state = state
		state_changed.emit(state)
	signal_changed.emit(signal_strength, state)

func _die() -> void:
	if not alive:
		return
	alive = false
	signal_strength = 0.0
	_update_state(true)
	died.emit()
	if debug_print:
		print("SIGNAL died")

# ---------------------------------------------------------------------------
# Fragment tracking getters
# ---------------------------------------------------------------------------

func get_collected_count() -> int:
	return _fragments_collected

func get_total_count() -> int:
	return _fragments_total

func reset_fragment_counters() -> void:
	_fragments_collected = 0
	_fragments_total = 0
	fragments_reset.emit()
