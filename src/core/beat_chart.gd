class_name BeatChart
extends RefCounted

# ---------------------------------------------------------------------------
# Signal Rider — Beat Chart (Phase 4)
# ---------------------------------------------------------------------------
# Static note data for the Beat Circle. Times are measured in beats inside a
# repeating pattern of PATTERN_BEATS. "rest" entries are explicit so the chart
# documents where the player must NOT tap.
#
# Note types:
#   short  — one dot, tap when it reaches the target.
#   long   — gold dot + tail, hold for `duration` beats.
#   double — two short notes `spacing` beats apart, tap twice.
#   rest   — no dot; do nothing.
#
# The default chart starts with a four-beat lead-in so the first dot has the
# full two-second approach time after the scene loads at 80 BPM.
# ---------------------------------------------------------------------------

const PATTERN_BEATS: float = 16.0

static func build_default() -> Array:
	return [
		{"beat": 0.0, "type": "rest"},
		{"beat": 1.0, "type": "rest"},
		{"beat": 2.0, "type": "rest"},
		{"beat": 3.0, "type": "rest"},
		{"beat": 4.0, "type": "short", "index": 0},
		{"beat": 5.0, "type": "short", "index": 1},
		{"beat": 6.0, "type": "long", "duration": 2.0, "index": 2},
		{"beat": 8.0, "type": "rest"},
		{"beat": 9.0, "type": "short", "index": 3},
		{"beat": 10.0, "type": "double", "spacing": 0.5, "index": 4},
		{"beat": 11.0, "type": "rest"},
		{"beat": 12.0, "type": "short", "index": 5},
		{"beat": 13.0, "type": "long", "duration": 1.0, "index": 6},
		{"beat": 14.5, "type": "short", "index": 7},
		{"beat": 15.0, "type": "rest"},
	]
