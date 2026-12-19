class_name SpeedMap
extends RefCounted

# ---------------------------------------------------------------------------
# Signal Rider — speed over the song
# ---------------------------------------------------------------------------
# In a level the bike's position comes from the song clock (see Bike's rail
# mode). This map makes the rail faster or slower at chosen moments without
# breaking that sync: the speed is a function of song TIME, and the distance
# of any moment is the total of speed up to it.
#
# Two units are used:
#   base metres  = song seconds x RAIL_SPEED. This is the space the level
#                  editor and the level files use. Equal base distance is equal
#                  song time, whatever the speed.
#   real metres  = what the world actually measures. Faster sections stretch.
#
# Speed changes come from "speed_change" events and from the optional speed of
# an "environment_shift" event. They ease in with the same rules as the look.
# ---------------------------------------------------------------------------

const STEP: float = 0.05            # table resolution in seconds
const MIN_MULT: float = 0.25

var _keys: Array = []               # {start, end, mult} in song seconds from the origin, sorted
var _acc: PackedFloat64Array = PackedFloat64Array()   # integral of the multiplier, per STEP
var _last_mult: float = 1.0
var _first_mult: float = 1.0

## sec_of_beat turns a beat into song seconds; origin_sec is where distance 0 is.
static func from_events(events: Array, sec_of_beat: Callable, origin_sec: float, horizon_sec: float) -> SpeedMap:
	var map := SpeedMap.new()
	for ev in events:
		var e := ev as LevelEvent
		if e == null:
			continue
		var mult := 0.0
		var dur := 0.0
		var out_beats := 0.0
		var tb := 0.0
		var mode := "gradual_after"
		if e.type == "speed_change":
			mult = float(e.params.get("speed", 1.0))
			tb = float(e.params.get("transition_beats", 4.0))
			dur = float(e.params.get("duration_beats", 0.0))
			out_beats = float(e.params.get("ease_out_beats", 4.0))
		elif e.type == "environment_shift":
			mult = float(e.params.get("speed", 0.0))
			tb = float(e.params.get("transition_beats", 0.0))
			mode = String(e.params.get("mode", "immediate"))
		if mult <= 0.0:
			continue
		var start_beat := e.beat
		var end_beat := e.beat
		if tb > 0.0 and mode == "gradual_after":
			end_beat = e.beat + tb
		elif tb > 0.0 and mode == "gradual_before":
			start_beat = e.beat - tb
		map._keys.append({
			"start": float(sec_of_beat.call(start_beat)) - origin_sec,
			"end": float(sec_of_beat.call(end_beat)) - origin_sec,
			"mult": maxf(mult, MIN_MULT),
			"trigger": e.beat,
			"duration": dur,
			"ease_out": out_beats,
			"sec_of_beat": sec_of_beat,
			"origin": origin_sec,
		})
	map._keys.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["trigger"] < b["trigger"])
	map._add_endings()
	map._build(maxf(horizon_sec, 1.0))
	return map

## A speed change with a duration ends by easing back to the speed that was in
## effect before it started. If another change begins before the end, that one
## takes over and no ending is added.
func _add_endings() -> void:
	var starts := _keys.duplicate()
	var endings: Array = []
	var before := 1.0
	for i in starts.size():
		var k: Dictionary = starts[i]
		var dur := float(k["duration"])
		if dur > 0.0:
			var end_beat := float(k["trigger"]) + dur
			var next_trigger := float(starts[i + 1]["trigger"]) if i + 1 < starts.size() else INF
			if next_trigger >= end_beat:
				var sob: Callable = k["sec_of_beat"]
				var origin := float(k["origin"])
				var out := maxf(float(k["ease_out"]), 0.0)
				endings.append({
					"start": float(sob.call(end_beat)) - origin,
					"end": float(sob.call(end_beat + out)) - origin,
					"mult": before,
					"trigger": end_beat,
					"duration": 0.0,
				})
		else:
			before = float(k["mult"])
	_keys.append_array(endings)
	_keys.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["trigger"] < b["trigger"])

func has_changes() -> bool:
	return not _keys.is_empty()

## Speed multiplier at a song time (seconds from the origin).
func multiplier_at(t: float) -> float:
	var cur := 1.0
	for k in _keys:
		if t >= float(k["end"]):
			cur = float(k["mult"])
		elif t > float(k["start"]):
			var u := (t - float(k["start"])) / maxf(float(k["end"]) - float(k["start"]), 0.0001)
			u = u * u * (3.0 - 2.0 * u)
			return lerpf(cur, float(k["mult"]), u)
		else:
			break
	return cur

func max_multiplier() -> float:
	var m := 1.0
	for k in _keys:
		m = maxf(m, float(k["mult"]))
	return m

func _build(horizon: float) -> void:
	var n := int(ceil(horizon / STEP)) + 2
	_acc.resize(n)
	_first_mult = multiplier_at(0.0)
	_acc[0] = 0.0
	var prev := multiplier_at(0.0)
	for i in range(1, n):
		var cur := multiplier_at(i * STEP)
		_acc[i] = _acc[i - 1] + 0.5 * (prev + cur) * STEP
		prev = cur
	_last_mult = prev

## Integral of the multiplier up to t (seconds of "scaled time").
func _scaled(t: float) -> float:
	if t <= 0.0:
		return t * _first_mult
	var f := t / STEP
	var i := int(f)
	var n := _acc.size()
	if i >= n - 1:
		return _acc[n - 1] + (t - (n - 1) * STEP) * _last_mult
	return lerpf(_acc[i], _acc[i + 1], f - i)

## Real metres at a song time.
func real_at_time(t: float) -> float:
	return Bike.RAIL_SPEED * _scaled(t)

## Base metres (song seconds x RAIL_SPEED) -> real metres.
func base_to_real(base: float) -> float:
	return real_at_time(base / Bike.RAIL_SPEED)

## Real metres -> base metres.
func real_to_base(real: float) -> float:
	var target := real / Bike.RAIL_SPEED
	if target <= 0.0:
		return target / _first_mult * Bike.RAIL_SPEED
	var n := _acc.size()
	if target >= _acc[n - 1]:
		return ((n - 1) * STEP + (target - _acc[n - 1]) / _last_mult) * Bike.RAIL_SPEED
	var lo := 0
	var hi := n - 1
	while hi - lo > 1:
		var mid := (lo + hi) / 2
		if _acc[mid] <= target:
			lo = mid
		else:
			hi = mid
	var span := _acc[hi] - _acc[lo]
	var u := (target - _acc[lo]) / span if span > 0.0 else 0.0
	return (lo + u) * STEP * Bike.RAIL_SPEED

## Stretches of the song that are not at normal speed, for drawing:
## [{t0, t1, m0, m1}] in song seconds from the origin.
func segments(horizon: float) -> Array:
	var out: Array = []
	var cur := 1.0
	for i in _keys.size():
		var k: Dictionary = _keys[i]
		var m := float(k["mult"])
		if float(k["end"]) > float(k["start"]):
			out.append({"t0": k["start"], "t1": k["end"], "m0": cur, "m1": m})
		var next_start := horizon if i + 1 >= _keys.size() else float(_keys[i + 1]["start"])
		if next_start > float(k["end"]) and absf(m - 1.0) > 0.001:
			out.append({"t0": k["end"], "t1": next_start, "m0": m, "m1": m})
		cur = m
	return out
