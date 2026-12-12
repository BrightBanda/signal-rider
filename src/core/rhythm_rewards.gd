extends Node

# ---------------------------------------------------------------------------
# Signal Rider — Rhythm Reward Bridge (Phase 5)
# ---------------------------------------------------------------------------
# Connects the rhythm judge's note results to the bicycle's generic speed API.
# This is the only place that knows both systems, which keeps the architecture
# rule intact:
#
#   RhythmJudge  --note_resolved-->  RhythmRewards  -->  Bike.apply_speed_percent()
#
# The bike never references the judge or the Beat Circle, and the judge never
# touches movement. Pedal input still drives acceleration through PedalInput
# and Bike regardless of whether any note is being judged.
#
# Phase 5 applies the speed portion of the documented rewards. The orb portion
# is emitted as `orb_reward_requested` for Phase 6 to consume; no orb state or
# UI exists yet.
#
# Reward table (from the implementation plan):
#   Perfect short note      +8% speed, +2% orb
#   Early/late short note   +2% speed,  0% orb
#   Missed note              0% speed,  0% orb
#   Completed long note    +20% speed, +8% orb
#   Broken long note        -5% speed, -3% orb
#
# Speed percentages are applied to the bike's `cruise_speed` (the speed a
# masher settles at), not to a momentarily low current speed. That keeps +8%
# meaningful after the bike has coasted and makes the GDD comparison direct:
# a perfect short is +8% of the mashing baseline. If the bike has no
# `cruise_speed`, the bridge falls back to a percentage of current speed.
#
# Balancing note (GDD +15% vs Phase 5 +8%):
#   The GDD's "+15% speed boost per perfect tap compared with uncontrolled
#   mashing" is the target for the NET advantage of rhythmic play, not an
#   additional stackable bonus on top of the +8% perfect reward. The direct
#   per-note values above are the Phase 5 spec; the bridge exposes
#   `mashing_advantage_target_pct` so the loop can be tuned against that target.
# ---------------------------------------------------------------------------

## Emitted after a note result has been converted into a speed percentage.
signal speed_reward_applied(percent: float, result: String, note_type: String)

## Emitted for every note result. Phase 6's Signal Orb should connect here.
## Percentages are deltas, not absolute orb values.
signal orb_reward_requested(percent: float, result: String, note_type: String)

@export_group("References")

## Path to the RhythmJudge node (default: sibling in the Main scene).
@export var judge_path: NodePath = ^"../RhythmJudge"

## Path to the Bike node (default: sibling in the Main scene).
@export var bike_path: NodePath = ^"../Bike"

@export_group("Speed Rewards (%)")

## Perfect timing on a short note.
@export_range(-50.0, 50.0, 0.5) var perfect_short_speed_pct: float = 8.0

## Early or late (outside the perfect window) short note.
@export_range(-50.0, 50.0, 0.5) var early_late_short_speed_pct: float = 2.0

## Missed short or long note. The plan says "no gain", not a penalty.
@export_range(-50.0, 50.0, 0.5) var missed_note_speed_pct: float = 0.0

## Held a long note to its end.
@export_range(-50.0, 50.0, 0.5) var long_complete_speed_pct: float = 20.0

## Released a long note early ("broken long note").
@export_range(-50.0, 50.0, 0.5) var long_broken_speed_pct: float = -5.0

@export_group("Orb Rewards (%) — Phase 6 hooks")

## Perfect timing on a short note.
@export_range(-20.0, 20.0, 0.5) var perfect_short_orb_pct: float = 2.0

## Early or late short note (speed only, no orb).
@export_range(-20.0, 20.0, 0.5) var early_late_short_orb_pct: float = 0.0

## Missed note (no orb gain).
@export_range(-20.0, 20.0, 0.5) var missed_note_orb_pct: float = 0.0

## Held a long note to its end.
@export_range(-20.0, 20.0, 0.5) var long_complete_orb_pct: float = 8.0

## Released a long note early ("broken long note").
@export_range(-20.0, 20.0, 0.5) var long_broken_orb_pct: float = -3.0

@export_group("Balancing")

## Design target from the GDD: rhythm-accurate play should be about 15% faster
## than uncontrolled mashing. This is NOT applied as an extra speed bonus; the
## direct rewards above and the bike's `above_cruise_decay` are tuned so the
## net advantage approaches this target.
@export_range(0.0, 50.0, 0.5) var mashing_advantage_target_pct: float = 15.0

@export_group("Debug")

## Print each applied reward. Handy while tuning Phase 5.
@export var debug_print: bool = false

var judge: Node = null
var bike: Node = null

var _last_reward: Dictionary = {}

func _ready() -> void:
	add_to_group("rhythm_rewards")

	judge = get_node_or_null(judge_path)
	if judge == null:
		push_warning("RhythmRewards: RhythmJudge not found at %s." % judge_path)
	elif judge.has_signal("note_resolved"):
		if not judge.note_resolved.is_connected(_on_note_resolved):
			judge.note_resolved.connect(_on_note_resolved)
	else:
		push_warning("RhythmRewards: node at %s has no note_resolved signal." % judge_path)

	bike = get_node_or_null(bike_path)
	if bike == null:
		push_warning("RhythmRewards: Bike not found at %s." % bike_path)
	elif not bike.has_method("apply_speed_percent"):
		push_warning("RhythmRewards: Bike at %s has no apply_speed_percent()." % bike_path)

# ---------------------------------------------------------------------------
# Public helpers
# ---------------------------------------------------------------------------

## Returns the current reward table keyed by judgement result.
## Useful for tests, documentation and tuning tools.
func get_reward_table() -> Dictionary:
	return {
		"perfect": {
			"speed_pct": perfect_short_speed_pct,
			"orb_pct": perfect_short_orb_pct,
		},
		"early": {
			"speed_pct": early_late_short_speed_pct,
			"orb_pct": early_late_short_orb_pct,
		},
		"late": {
			"speed_pct": early_late_short_speed_pct,
			"orb_pct": early_late_short_orb_pct,
		},
		"miss": {
			"speed_pct": missed_note_speed_pct,
			"orb_pct": missed_note_orb_pct,
		},
		"complete": {
			"speed_pct": long_complete_speed_pct,
			"orb_pct": long_complete_orb_pct,
		},
		"early_release": {
			"speed_pct": long_broken_speed_pct,
			"orb_pct": long_broken_orb_pct,
		},
	}

## Returns a copy of the most recent reward application (result, note type,
## percentages and the speed before/after). Empty until the first note.
func get_last_reward() -> Dictionary:
	return _last_reward.duplicate(true)

# ---------------------------------------------------------------------------
# Judgement -> reward
# ---------------------------------------------------------------------------

func _on_note_resolved(note: Dictionary, result: String) -> void:
	var note_type := String(note.get("type", "short"))
	var reward := _reward_for(result)
	var speed_pct := float(reward.get("speed_pct", 0.0))
	var orb_pct := float(reward.get("orb_pct", 0.0))

	var speed_before := 0.0
	var speed_after := 0.0
	var reference_speed := -1.0
	if bike != null:
		speed_before = float(bike.get_speed())
		var cruise_value = bike.get("cruise_speed")
		if cruise_value != null and float(cruise_value) > 0.0:
			reference_speed = float(cruise_value)
		if not is_zero_approx(speed_pct):
			bike.apply_speed_percent(speed_pct, reference_speed)
		speed_after = float(bike.get_speed())

	_last_reward = {
		"result": result,
		"note_type": note_type,
		"target_beat": float(note.get("target_beat", 0.0)),
		"duration_beats": float(note.get("duration_beats", 0.0)),
		"speed_pct": speed_pct,
		"orb_pct": orb_pct,
		"reference_speed": reference_speed,
		"speed_before": speed_before,
		"speed_after": speed_after,
	}

	speed_reward_applied.emit(speed_pct, result, note_type)
	orb_reward_requested.emit(orb_pct, result, note_type)

	if debug_print:
		var basis := "current speed" if reference_speed < 0.0 else "cruise %.2f" % reference_speed
		print("RHYTHM %s %s: speed %+.1f%% of %s (%.2f -> %.2f) orb %+.1f%%" % [
			note_type,
			result,
			speed_pct,
			basis,
			speed_before,
			speed_after,
			orb_pct,
		])

func _reward_for(result: String) -> Dictionary:
	var table := get_reward_table()
	if table.has(result):
		return table[result]
	return {"speed_pct": 0.0, "orb_pct": 0.0}
