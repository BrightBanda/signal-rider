class_name RhythmJudge
extends Node

# ---------------------------------------------------------------------------
# Signal Rider — Rhythm Judge / Note System (Phase 4)
# ---------------------------------------------------------------------------
# Owns the Beat Circle chart and turns pedal input into note judgements.
#
#   MusicConductor  -> audio-clock beat position (timing source)
#   BeatChart       -> repeating pattern of short / long / double / rest notes
#   PedalInput      -> press + release signals
#
# It does NOT move the bike. The Phase 5 RhythmRewards bridge consumes
# `note_resolved` and applies speed/orb rewards outside both systems. Phase 4
# only schedules, judges and emits.
#
# All timing is derived from the conductor's audio clock. The public
# `schedule_at()` / `judge_press_at()` / `judge_release_at()` methods take an
# explicit beat position so the logic can be unit-tested headlessly.
#
# A note is hittable inside the conductor's input window. Once that window
# closes it keeps travelling for `miss_grace_ms` before it is resolved as a
# miss, which gives the view time to show it leaving the capture ring.
# ---------------------------------------------------------------------------

const BeatChartScript = preload("res://src/core/beat_chart.gd")

## Node path to the MusicConductor (default: sibling in the Main scene).
@export var conductor_path: NodePath = ^"../MusicConductor"

## Node path to the Bike (default: sibling in the Main scene).
@export var bike_path: NodePath = ^"../Bike"

## Print each spawned/judged note. Useful while tuning; can be disabled.
@export var debug_print: bool = true

## How long (seconds) a dot takes to travel from the edge to the target.
@export var approach_seconds: float = 2.0

## Inner "perfect" window; the outer hit window comes from the conductor's
## `input_buffer_ms` (150 ms shipped; 100 ms original GDD). The perfect band was
## widened from 50 ms to 80 ms after playtesting with obstacles.
@export_range(0.0, 200.0, 1.0) var perfect_window_ms: float = 80.0

## Extra late time after the hit window before an untouched note is marked as
## missed. This is the visual "leaves the capture ring" grace: the dot keeps
## travelling through and past the target instead of disappearing on the exact
## edge of the hit window.
@export_range(0.0, 400.0, 10.0) var miss_grace_ms: float = 140.0

## Grace on a long-note release: releasing this close to the end still
## completes the note. Matches the shipped outer window.
@export_range(0.0, 300.0, 1.0) var long_release_tolerance_ms: float = 150.0

signal note_spawned(note: Dictionary)
signal note_resolved(note: Dictionary, result: String)
signal note_hold_started(note: Dictionary)
signal tap_ignored(now_beat: float)
signal chart_reset()

var conductor: MusicConductor
var pedal_input: PedalInput

var _chart: Array = []
var _pattern_beats: float = 16.0
var _active: Array = []
var _spawned_ids: Dictionary = {}
var _last_bpm: float = -1.0
# Authored charts are one-shot: notes occur at their absolute beat and do not
# repeat. The default practice chart keeps the original looping pattern.
var _linear: bool = false

## True while a gameplay event (Sprint Jump) owns the pedal. Nothing is
## scheduled, shown or judged. The chart itself is never modified: notes whose
## time passed during the suspension are simply skipped on resume
## (`_skip_before_beat`), and later notes keep their authored beats.
var suspended: bool = false
var _skip_before_beat: float = -INF
var skipped_notes: int = 0

func _ready() -> void:
	add_to_group("rhythm_judge")
	conductor = get_node_or_null(conductor_path)
	var bike = get_node_or_null(bike_path)
	if bike != null:
		pedal_input = bike.get_node_or_null("PedalInput")

	if pedal_input != null:
		if not pedal_input.pedal_pressed.is_connected(_on_pedal_pressed):
			pedal_input.pedal_pressed.connect(_on_pedal_pressed)
		if not pedal_input.pedal_released.is_connected(_on_pedal_released):
			pedal_input.pedal_released.connect(_on_pedal_released)
	else:
		push_warning("RhythmJudge: PedalInput not found (pedal input will not be judged).")

	if conductor == null:
		push_warning("RhythmJudge: MusicConductor not found at %s." % conductor_path)
	else:
		_last_bpm = conductor.bpm

	_chart = BeatChartScript.build_default()
	_pattern_beats = BeatChartScript.PATTERN_BEATS

func _process(_delta: float) -> void:
	if conductor == null:
		return
	if not is_equal_approx(conductor.bpm, _last_bpm):
		_last_bpm = conductor.bpm
		reset_notes()
	if suspended:
		return
	schedule_at(conductor.get_beat_position())

func _on_pedal_pressed() -> void:
	if conductor == null or suspended:
		return
	judge_press_at(conductor.get_beat_position())

func _on_pedal_released() -> void:
	if conductor == null or suspended:
		return
	judge_release_at(conductor.get_beat_position())

# ---------------------------------------------------------------------------
# Scheduling (called every frame from the audio clock)
# ---------------------------------------------------------------------------

## Spawn notes that have entered the approach window and resolve notes whose
## timing window has passed. Takes an explicit absolute beat for testability.
func schedule_at(now_beat: float) -> void:
	var bpm := _bpm()
	var approach_beats := approach_seconds * bpm / 60.0
	var miss_window_beats := _miss_window_ms() / 1000.0 * bpm / 60.0
	var min_beat := now_beat - miss_window_beats

	for entry in _chart:
		if String(entry.get("type", "rest")) == "rest":
			continue
		for sub in _expand(entry):
			var occ := _next_occurrence(float(sub.get("beat", 0.0)), min_beat)
			if occ < _skip_before_beat:
				continue
			var lead := occ - now_beat
			if lead <= approach_beats and lead >= -miss_window_beats:
				var id := int(round(occ * 1000.0))
				if not _spawned_ids.has(id):
					_spawned_ids[id] = true
					var note := {
						"id": id,
						"pattern_index": int(sub.get("index", 0)),
						"type": String(sub.get("type", "short")),
						"target_beat": occ,
						"duration_beats": float(sub.get("duration", 0.0)),
						"spawn_beat": occ - approach_beats,
						"approach_beats": approach_beats,
						"state": "pending",
					}
					_active.append(note)
					note_spawned.emit(note)

	for note in _active.duplicate():
		var state := String(note.get("state", ""))
		if state == "pending":
			if now_beat > float(note.get("target_beat", 0.0)) + miss_window_beats:
				_debug("MISS", note, 0.0)
				_resolve(note, "miss")
		elif state == "holding":
			var end_beat := float(note.get("target_beat", 0.0)) + float(note.get("duration_beats", 0.0))
			if now_beat >= end_beat:
				_debug("COMPLETE", note, 0.0)
				_resolve(note, "complete")

	_prune_spawned(now_beat)

# ---------------------------------------------------------------------------
# Input judgement
# ---------------------------------------------------------------------------

## Judge a pedal press at `now_beat` against the closest pending note.
## Returns {"matched": bool, "note": Dictionary, "judgement": String,
##          "offset_ms": float, "holding": bool}.
func judge_press_at(now_beat: float) -> Dictionary:
	var bpm := _bpm()
	var window_ms := _window_ms()
	var adjusted := now_beat + _calibration_beats(bpm)

	var best = null
	var best_abs := INF
	var best_offset := 0.0
	for note in _active:
		if String(note.get("state", "")) != "pending":
			continue
		var offset_ms := (adjusted - float(note.get("target_beat", 0.0))) * 60000.0 / bpm
		var abs_ms := absf(offset_ms)
		if abs_ms <= window_ms and abs_ms < best_abs:
			best = note
			best_abs = abs_ms
			best_offset = offset_ms

	if best == null:
		tap_ignored.emit(now_beat)
		if debug_print:
			print("TAP ignored (no note within %.0fms)" % window_ms)
		return {"matched": false}

	var judgement := _classify(best_offset)
	if String(best.get("type", "short")) == "long":
		best["state"] = "holding"
		_debug("HOLD START", best, best_offset)
		note_hold_started.emit(best)
		return {
			"matched": true,
			"note": best,
			"judgement": judgement,
			"offset_ms": best_offset,
			"holding": true,
		}

	_debug("HIT", best, best_offset)
	_resolve(best, judgement)
	return {
		"matched": true,
		"note": best,
		"judgement": judgement,
		"offset_ms": best_offset,
	}

## Judge a pedal release: completes a long note if the tail has passed,
## otherwise reports an early release.
func judge_release_at(now_beat: float) -> void:
	var bpm := _bpm()
	var adjusted := now_beat + _calibration_beats(bpm)
	var tol_beats := long_release_tolerance_ms / 1000.0 * bpm / 60.0

	for note in _active.duplicate():
		if String(note.get("state", "")) != "holding":
			continue
		var end_beat := float(note.get("target_beat", 0.0)) + float(note.get("duration_beats", 0.0))
		if adjusted >= end_beat - tol_beats:
			_debug("COMPLETE", note, 0.0)
			_resolve(note, "complete")
		else:
			var offset_ms := (adjusted - end_beat) * 60000.0 / bpm
			_debug("RELEASE EARLY", note, offset_ms)
			_resolve(note, "early_release")

# ---------------------------------------------------------------------------
# Public helpers (also used by tests and the Beat Circle)
# ---------------------------------------------------------------------------

func get_active_notes() -> Array:
	return _active.duplicate(true)

func get_chart_entries() -> Array:
	return _chart.duplicate(true)

func get_pattern_beats() -> float:
	return _pattern_beats

## Replace the looping practice pattern with an authored chart. Entries use
## the editor's dictionary shape: beat, type, duration (long) and spacing
## (double). The chart is one-shot, so notes do not wrap around at the end.
func load_linear_chart(entries: Array) -> void:
	_chart = entries.duplicate(true)
	_linear = true
	_pattern_beats = 16.0
	for entry in _chart:
		var end_beat := float(entry.get("beat", 0.0))
		if String(entry.get("type", "short")) == "long":
			end_beat += float(entry.get("duration", 0.0))
		elif String(entry.get("type", "short")) == "double":
			end_beat += float(entry.get("spacing", 0.5))
		_pattern_beats = maxf(_pattern_beats, end_beat)
	reset_notes()
	_last_bpm = _bpm()

## Current hit window in milliseconds (the outer capture window).
func get_hit_window_ms() -> float:
	return _window_ms()

## Current miss window in milliseconds (hit window + late miss grace). A note
## stays visible and active for this long after its target beat.
func get_miss_window_ms() -> float:
	return _window_ms() + maxf(miss_grace_ms, 0.0)

## Stop (or resume) ordinary note judgement. Suspending removes the notes on
## screen without scoring them. Resuming skips every note that is already due
## at `now_beat`, so nothing replays and nothing is moved.
func set_suspended(value: bool, now_beat: float = 0.0) -> void:
	if value == suspended:
		return
	suspended = value
	if value:
		_suspend_beat = now_beat
		reset_notes()
	else:
		_skip_before_beat = now_beat + _calibration_beats(_bpm())
		for entry in _chart:
			if String(entry.get("type", "rest")) == "rest":
				continue
			for sub in _expand(entry):
				var b := float(sub.get("beat", 0.0))
				if b < _skip_before_beat and b >= _suspend_beat:
					skipped_notes += 1

var _suspend_beat: float = 0.0

## Clear all scheduled notes (also used when the tempo changes).
func reset_notes() -> void:
	_active.clear()
	_spawned_ids.clear()
	chart_reset.emit()

# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------

func _expand(entry: Dictionary) -> Array:
	if String(entry.get("type", "short")) == "double":
		var base := float(entry.get("beat", 0.0))
		var spacing := float(entry.get("spacing", 0.5))
		var idx := int(entry.get("index", 0))
		return [
			{"beat": base, "type": "short", "index": idx},
			{"beat": base + spacing, "type": "short", "index": idx},
		]
	return [entry]

func _next_occurrence(note_beat: float, min_beat: float) -> float:
	if _linear:
		return note_beat
	var occ := note_beat
	if occ < min_beat:
		var loops := ceilf((min_beat - occ) / _pattern_beats)
		occ += loops * _pattern_beats
	return occ

func _resolve(note: Dictionary, result: String) -> void:
	note["state"] = "resolved"
	_remove_active(note)
	note_resolved.emit(note, result)

func _remove_active(note: Dictionary) -> void:
	var id := int(note.get("id", -1))
	for i in range(_active.size()):
		if int(_active[i].get("id", -2)) == id:
			_active.remove_at(i)
			return

func _prune_spawned(now_beat: float) -> void:
	var cutoff := int(round((now_beat - _pattern_beats * 2.0) * 1000.0))
	for key in _spawned_ids.keys():
		if int(key) < cutoff:
			_spawned_ids.erase(key)

func _classify(offset_ms: float) -> String:
	if absf(offset_ms) <= perfect_window_ms:
		return "perfect"
	if offset_ms < 0.0:
		return "early"
	return "late"

func _debug(label: String, note: Dictionary, offset_ms: float) -> void:
	if not debug_print:
		return
	var suffix := ""
	if label != "MISS" and label != "COMPLETE":
		suffix = " offset=%+.1fms" % offset_ms
	print("NOTE %s %s beat=%.2f%s" % [
		String(note.get("type", "short")),
		label,
		float(note.get("target_beat", 0.0)),
		suffix,
	])

func _bpm() -> float:
	return float(conductor.bpm) if conductor != null else 80.0

func _window_ms() -> float:
	return float(conductor.input_buffer_ms) if conductor != null else 150.0

func _miss_window_ms() -> float:
	return _window_ms() + maxf(miss_grace_ms, 0.0)

func _calibration_beats(bpm: float) -> float:
	if conductor == null:
		return 0.0
	return float(conductor.calibration_offset_ms) / 1000.0 * bpm / 60.0
