class_name RhythmRewards
extends Node

# ---------------------------------------------------------------------------
# Signal Rider — Rhythm Reward Bridge (Phase 5)
# ---------------------------------------------------------------------------
# Connects the rhythm judge's note results to the bicycle's generic speed API.
# This is the only place that knows both systems, which keeps the architecture
# rule intact:
#
#   RhythmJudge  --note_resolved / tap_ignored-->  RhythmRewards
#       --> Bike.apply_speed_percent() and SignalSystem orb deltas
#
# The bike never references the judge or the Beat Circle, and the judge never
# touches movement. Pedal input still produces base stroke impulses through
# PedalInput and Bike regardless of whether any note is being judged.
#
# Pedal model (playtest revision):
#   Bike converts every pedal press into one base stroke impulse. This bridge
#   then adds the timing-dependent part on top: a perfect press is a stronger
#   stroke than an early/late press, and completing a long note lands a larger
#   impulse at the tail. Holding the pedal itself adds no continuous power.
#
# This bridge applies the speed portion of the documented rewards. The orb
# portion is emitted as `orb_reward_requested` for SignalSystem to consume; this
# node owns neither orb state nor UI.
#
# Reward table (playtest revision):
#   Perfect short note      +8% speed, +2% orb
#   Early/late short note   +2% speed, -3% orb
#   Missed note              0% speed, -10% orb
#   Completed long note    +20% speed, +8% orb
#   Broken long note        -5% speed, -6% orb
#   Unmatched/spam press     0% speed, -5% orb
#
# The orb penalties are deliberate: a health bar that only drains over time
# cannot teach rhythm, so careless taps and missed notes cost signal. The
# speed portion still rewards the base stroke, while the orb teaches the
# player to wait for the circle instead of mashing.
#
# Speed percentages are applied to the bike's `cruise_speed`, not to a
# momentarily low current speed. That keeps the accuracy bonus meaningful after
# the bike has coasted. If the bike has no `cruise_speed`, the bridge falls back
# to a percentage of current speed.
# ---------------------------------------------------------------------------

## Emitted after a note result has been converted into a speed percentage.
signal speed_reward_applied(percent: float, result: String, note_type: String)

## Emitted for every note result and for unmatched/spam presses. Phase 6's
## Signal Orb should connect here. Percentages are deltas, not absolute values.
signal orb_reward_requested(percent: float, result: String, note_type: String)

## Emitted when the score changes.
signal score_changed(score: int)

## Emitted when the combo changes (0 when broken).
signal combo_changed(combo: int)

## Emitted on a perfect hit for visual feedback.
signal perfect_hit()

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

## Early or late short note: outside the perfect band, so it costs signal even
## though the base stroke still gets a small speed bonus.
@export_range(-20.0, 20.0, 0.5) var early_late_short_orb_pct: float = -3.0

## Missed note: the note passed without an input and the orb pays for it.
@export_range(-20.0, 20.0, 0.5) var missed_note_orb_pct: float = -10.0

## An unmatched pedal press: no note was within the outer timing window. This
## is the anti-spam cost; its speed effect is zero because Bike already applied
## the press's base stroke.
@export_range(-20.0, 20.0, 0.5) var tap_spam_orb_pct: float = -5.0

## Held a long note to its end.
@export_range(-20.0, 20.0, 0.5) var long_complete_orb_pct: float = 8.0

## Released a long note early ("broken long note").
@export_range(-20.0, 20.0, 0.5) var long_broken_orb_pct: float = -6.0

@export_group("Score Settings")

## Base score for a perfect short note.
@export var perfect_short_score: int = 300

## Base score for early/late short note.
@export var early_late_short_score: int = 100

## Base score for completing a long note.
@export var long_complete_score: int = 500

## Score penalty for missed note.
@export var missed_note_penalty: int = 150

## Score penalty for early release of long note.
@export var long_broken_penalty: int = 200

## Score penalty for spam tap.
@export var tap_spam_penalty: int = 75

@export_group("Debug")

## Print each applied reward. Handy while tuning Phase 5.
@export var debug_print: bool = false

var judge: RhythmJudge = null
var bike: Bike = null

var _last_reward: Dictionary = {}

# Score tracking
var _score: int = 0
var _combo: int = 0
var _max_combo: int = 0
var _total_notes: int = 0
var _perfect_hits: int = 0
var _good_hits: int = 0

func _ready() -> void:
	add_to_group("rhythm_rewards")

	judge = get_node_or_null(judge_path)
	if judge == null:
		push_warning("RhythmRewards: RhythmJudge not found at %s." % judge_path)
	elif judge.has_signal("note_resolved"):
		if not judge.note_resolved.is_connected(_on_note_resolved):
			judge.note_resolved.connect(_on_note_resolved)
		if judge.has_signal("note_hold_started") and not judge.note_hold_started.is_connected(_on_hold_started):
			judge.note_hold_started.connect(_on_hold_started)
		if judge.has_signal("tap_ignored") and not judge.tap_ignored.is_connected(_on_tap_ignored):
			judge.tap_ignored.connect(_on_tap_ignored)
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

## A long note is being held: the bike keeps its speed until it ends.
func _on_hold_started(_note: Dictionary) -> void:
	if bike != null and bike.has_method("set_speed_hold"):
		bike.set_speed_hold(true)

func _on_note_resolved(note: Dictionary, result: String) -> void:
	if bike != null and bike.has_method("set_speed_hold") and String(note.get("type", "short")) == "long":
		bike.set_speed_hold(false)
	var note_type := String(note.get("type", "short"))
	var reward := _reward_for(result)
	var speed_pct := float(reward.get("speed_pct", 0.0))
	var orb_pct := float(reward.get("orb_pct", 0.0))
	
	# Score tracking
	var score_delta := 0
	_total_notes += 1
	
	match result:
		"perfect":
			_score += perfect_short_score
			score_delta = perfect_short_score
			_combo += 1
			_perfect_hits += 1
			perfect_hit.emit()
		"complete":
			_score += long_complete_score
			score_delta = long_complete_score
			_combo += 1
			_perfect_hits += 1
			perfect_hit.emit()
		"early", "late":
			_score += early_late_short_score
			score_delta = early_late_short_score
			_combo += 1
			_good_hits += 1
		"miss":
			_score = max(0, _score - missed_note_penalty)
			score_delta = -missed_note_penalty
			_combo = 0
		"early_release":
			_score = max(0, _score - long_broken_penalty)
			score_delta = -long_broken_penalty
			_combo = 0
	
	if _combo > _max_combo:
		_max_combo = _combo
	
	score_changed.emit(_score)
	combo_changed.emit(_combo)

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
		"score_delta": score_delta,
		"reference_speed": reference_speed,
		"speed_before": speed_before,
		"speed_after": speed_after,
	}

	speed_reward_applied.emit(speed_pct, result, note_type)
	orb_reward_requested.emit(orb_pct, result, note_type)

	if debug_print:
		var basis := "current speed" if reference_speed < 0.0 else "cruise %.2f" % reference_speed
		print("RHYTHM %s %s: speed %+.1f%% of %s (%.2f -> %.2f) orb %+.1f%% score %+d" % [
			note_type,
			result,
			speed_pct,
			basis,
			speed_before,
			speed_after,
			orb_pct,
			score_delta,
		])

## An unmatched press is not a note result, so it has no speed reward. It still
## costs signal: this is what makes mashing through rests or between notes fail.
func _on_tap_ignored(now_beat: float) -> void:
	var speed := 0.0
	var reference_speed := -1.0
	if bike != null:
		speed = float(bike.get_speed())
		var cruise_value = bike.get("cruise_speed")
		if cruise_value != null and float(cruise_value) > 0.0:
			reference_speed = float(cruise_value)

	_score = max(0, _score - tap_spam_penalty)
	_combo = 0
	score_changed.emit(_score)
	combo_changed.emit(_combo)

	_last_reward = {
		"result": "spam",
		"note_type": "tap",
		"target_beat": now_beat,
		"duration_beats": 0.0,
		"speed_pct": 0.0,
		"orb_pct": tap_spam_orb_pct,
		"score_delta": -tap_spam_penalty,
		"reference_speed": reference_speed,
		"speed_before": speed,
		"speed_after": speed,
	}

	orb_reward_requested.emit(tap_spam_orb_pct, "spam", "tap")
	if debug_print:
		print("RHYTHM tap spam: speed +0.0% (base stroke only) orb %+.1f%% score %d" % [tap_spam_orb_pct, -tap_spam_penalty])

func _reward_for(result: String) -> Dictionary:
	var table := get_reward_table()
	if table.has(result):
		return table[result]
	return {"speed_pct": 0.0, "orb_pct": 0.0}

# ---------------------------------------------------------------------------
# Public getters for HUD/GameManager
# ---------------------------------------------------------------------------

func get_score() -> int:
	return _score

func get_max_combo() -> int:
	return _max_combo

func get_accuracy() -> float:
	if _total_notes == 0:
		return 1.0
	# Accuracy = (perfect + good) / total
	return float(_perfect_hits + _good_hits) / float(_total_notes)
