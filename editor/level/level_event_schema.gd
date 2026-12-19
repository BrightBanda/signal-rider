extends RefCounted
class_name LevelEventSchema

# ---------------------------------------------------------------------------
# Signal Rider — Level event schema
# ---------------------------------------------------------------------------
# One place that describes every level event type: how it is triggered, what
# it is called, its colour, and its configurable parameters (with ranges).
# The level editor builds its inspector from this table and LevelData uses it
# to validate files, so adding an event type means adding one entry here.
#
# Trigger types (see the Gameplay Events plan, section 9):
#   WORLD_DISTANCE - metres along the track; physical objects and zones.
#   MUSIC_BEAT     - a beat of the song; music-synchronised changes.
# ---------------------------------------------------------------------------

const TRIGGER_WORLD := "WORLD_DISTANCE"
const TRIGGER_BEAT := "MUSIC_BEAT"
const LANE_NAMES: Array[String] = ["Left", "Centre", "Right"]

# param kinds: "float", "int", "enum"
const TYPES: Dictionary = {
	"obstacle": {
		"label": "Obstacle",
		"color": Color(0.95, 0.55, 0.2),
		"trigger": TRIGGER_WORLD,
		"lane": true,        # sits in one lane
		"length": false,
		"params": [
			{"key": "kind", "label": "Kind", "kind": "enum", "options": ["rock", "pothole", "cart", "broken_car", "wrecked_car", "caravan", "dead_tree"], "default": "rock"},
			{"key": "count", "label": "Obstacles in the row (caravan, dead tree block 2 lanes)", "kind": "int", "min": 1, "max": 20, "step": 1, "default": 1, "optional": true},
			{"key": "spacing", "label": "Spacing (m)", "kind": "float", "min": 2.0, "max": 100.0, "step": 0.5, "default": 14.0, "optional": true},
		],
	},
	"fragment": {
		"label": "Signal Fragments",
		"color": Color(0.7, 0.35, 1.0),
		"trigger": TRIGGER_WORLD,
		"lane": true,        # a row of pickups in one lane
		"length": false,
		"params": [
			{"key": "count", "label": "Fragments in the row", "kind": "int", "min": 1, "max": 20, "step": 1, "default": 5},
			{"key": "spacing", "label": "Spacing (m)", "kind": "float", "min": 2.0, "max": 30.0, "step": 0.5, "default": 6.0},
		],
	},
	"wind_zone": {
		"label": "Wind Zone",
		"color": Color(0.4, 0.8, 0.9),
		"trigger": TRIGGER_WORLD,
		"lane": false,
		"length": true,      # spans a stretch of track
		"default_length": 40.0,
		"params": [
			{"key": "direction", "label": "Pushes", "kind": "enum", "options": ["left", "right"], "default": "right"},
			{"key": "strength", "label": "Strength", "kind": "float", "min": 0.0, "max": 1.0, "step": 0.05, "default": 0.5},
			{"key": "tuck_reduction", "label": "Tuck reduces by", "kind": "float", "min": 0.0, "max": 1.0, "step": 0.05, "default": 0.6},
		],
	},
	"animal_crossing": {
		"label": "Animal Crossing",
		"color": Color(0.85, 0.7, 0.35),
		"trigger": TRIGGER_WORLD,   # distance = the line the animal crosses
		"lane": false,
		"length": false,
		"params": [
			{"key": "animal", "label": "Animal", "kind": "enum", "options": ["goat", "chicken"], "default": "goat"},
			{"key": "direction", "label": "Crosses", "kind": "enum", "options": ["left_to_right", "right_to_left"], "default": "left_to_right"},
			{"key": "trigger_lead", "label": "Starts moving before line (m)", "kind": "float", "min": 5.0, "max": 150.0, "step": 1.0, "default": 40.0, "optional": true},
			{"key": "crossing_speed", "label": "Crossing speed (m/s)", "kind": "float", "min": 0.5, "max": 12.0, "step": 0.1, "default": 6.0},
		],
	},
	"oncoming_vehicle": {
		"label": "Oncoming Vehicle",
		"color": Color(1.0, 0.3, 0.3),
		"trigger": TRIGGER_WORLD,
		"lane": true,
		"length": false,
		"params": [
			{"key": "vehicle", "label": "Vehicle", "kind": "enum", "options": ["deer", "truck", "nissan", "range_rover"], "default": "nissan"},
			{"key": "direction", "label": "Approach", "kind": "enum", "options": ["towards_player", "away_from_player"], "default": "towards_player"},
			{"key": "trigger_lead", "label": "Starts moving before line (m)", "kind": "float", "min": 5.0, "max": 200.0, "step": 1.0, "default": 60.0, "optional": true},
			{"key": "approach_speed", "label": "Approach speed (m/s)", "kind": "float", "min": 5.0, "max": 40.0, "step": 0.5, "default": 15.0},
		],
	},
	"sprint_jump": {
		"label": "Sprint Jump",
		"color": Color(1.0, 0.35, 0.75),
		"trigger": TRIGGER_WORLD,   # distance = the ramp
		"lane": false,
		"length": false,
		"params": [
			{"key": "trigger_offset", "label": "Warning before ramp (m)", "kind": "float", "min": 30.0, "max": 300.0, "step": 1.0, "default": 150.0},
			{"key": "sprint_zone_length", "label": "Downhill length (m)", "kind": "float", "min": 20.0, "max": 200.0, "step": 1.0, "default": 70.0},
			{"key": "required_effort", "label": "Required effort (taps)", "kind": "int", "min": 1, "max": 80, "step": 1, "default": 8},
			{"key": "max_effort", "label": "Max effort (taps)", "kind": "int", "min": 1, "max": 120, "step": 1, "default": 14},
			{"key": "min_launch", "label": "Min launch strength", "kind": "float", "min": 0.5, "max": 20.0, "step": 0.5, "default": 4.0},
			{"key": "max_launch", "label": "Max launch strength", "kind": "float", "min": 0.5, "max": 30.0, "step": 0.5, "default": 9.0},
			{"key": "fail_outcome", "label": "If too slow", "kind": "enum", "options": ["hop", "stumble"], "default": "hop"},
			{"key": "fail_speed_penalty", "label": "Failure speed penalty (%)", "kind": "float", "min": 0.0, "max": 60.0, "step": 1.0, "default": 15.0},
		],
	},
	"speed_change": {
		"label": "Speed Change",
		"color": Color(1.0, 0.6, 0.2),
		"trigger": TRIGGER_BEAT,    # beat = when the speed starts changing
		"lane": false,
		"length": false,
		"params": [
			{"key": "speed", "label": "Speed (x normal)", "kind": "float", "min": 0.25, "max": 3.0, "step": 0.05, "default": 1.5},
			{"key": "transition_beats", "label": "Ease in over (beats)", "kind": "float", "min": 0.0, "max": 32.0, "step": 0.5, "default": 4.0},
			{"key": "duration_beats", "label": "Lasts (beats, 0 = until next change)", "kind": "float", "min": 0.0, "max": 512.0, "step": 1.0, "default": 0.0, "optional": true},
			{"key": "ease_out_beats", "label": "Ease back over (beats)", "kind": "float", "min": 0.0, "max": 32.0, "step": 0.5, "default": 4.0, "optional": true},
		],
	},
	"environment_shift": {
		"label": "Environment Shift",
		"color": Color(0.65, 0.45, 1.0),
		"trigger": TRIGGER_BEAT,    # beat = when the shift happens
		"lane": false,
		"length": false,
		"params": [
			{"key": "preset", "label": "Environment", "kind": "enum", "options": ["natural", "sunset", "neon", "night"], "default": "neon"},
			{"key": "mode", "label": "Transition", "kind": "enum", "options": ["immediate", "gradual_before", "gradual_after"], "default": "gradual_after"},
			{"key": "transition_beats", "label": "Transition length (beats)", "kind": "float", "min": 0.0, "max": 64.0, "step": 0.5, "default": 4.0},
			{"key": "speed", "label": "Also set speed (x, 0 = leave)", "kind": "float", "min": 0.0, "max": 3.0, "step": 0.05, "default": 0.0, "optional": true},
		],
	},
}

static func has_type(type_name: String) -> bool:
	return TYPES.has(type_name)

static func type_names() -> Array:
	return TYPES.keys()

static func get_label(type_name: String) -> String:
	return String(TYPES.get(type_name, {}).get("label", type_name))

static func get_color(type_name: String) -> Color:
	return TYPES.get(type_name, {}).get("color", Color.WHITE)

static func get_trigger(type_name: String) -> String:
	return String(TYPES.get(type_name, {}).get("trigger", TRIGGER_WORLD))

static func is_lane_bound(type_name: String) -> bool:
	return bool(TYPES.get(type_name, {}).get("lane", false))

static func has_length(type_name: String) -> bool:
	return bool(TYPES.get(type_name, {}).get("length", false))

static func default_length(type_name: String) -> float:
	return float(TYPES.get(type_name, {}).get("default_length", 0.0))

static func param_specs(type_name: String) -> Array:
	return TYPES.get(type_name, {}).get("params", [])

static func default_params(type_name: String) -> Dictionary:
	var out: Dictionary = {}
	for spec in param_specs(type_name):
		out[spec["key"]] = spec["default"]
	return out
