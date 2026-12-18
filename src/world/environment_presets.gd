extends RefCounted
class_name EnvironmentPresets

# ---------------------------------------------------------------------------
# Signal Rider — Environment presets
# ---------------------------------------------------------------------------
# A preset is a small dictionary of look properties. Every property is
# optional: a preset that leaves one out keeps the "natural" value, so a new
# preset needs only a few lines. Blending works on any two presets.
# ---------------------------------------------------------------------------

const KEYS: Array[String] = [
	"sky_top", "sky_horizon", "ground_horizon", "ground_bottom",
	"sun_color", "sun_energy", "fog_color", "fog_density",
	"ground_tint", "lane_color", "lane_glow", "glow", "pattern", "hazard_glow",
]

const NATURAL := {
	"sky_top": Color(0.298, 0.478, 0.78), "sky_horizon": Color(0.776, 0.827, 0.902),
	"ground_horizon": Color(0.6, 0.557, 0.478), "ground_bottom": Color(0.176, 0.157, 0.137),
	"sun_color": Color(0.984, 0.941, 0.851), "sun_energy": 0.75,
	"fog_color": Color(0.776, 0.827, 0.902), "fog_density": 0.0,
	"ground_tint": Color(1.0, 1.0, 1.0), "lane_color": Color(0.91, 0.8, 0.48),
	"lane_glow": 0.0, "glow": 0.0, "pattern": 0.0, "hazard_glow": 0.0,
}

const PRESETS := {
	"natural": {},
	"sunset": {
		"sky_top": Color(0.28, 0.2, 0.45), "sky_horizon": Color(1.0, 0.55, 0.3),
		"ground_horizon": Color(0.8, 0.4, 0.25), "ground_bottom": Color(0.2, 0.1, 0.1),
		"sun_color": Color(1.0, 0.68, 0.45), "sun_energy": 0.6,
		"fog_color": Color(1.0, 0.55, 0.35), "fog_density": 0.003,
		"ground_tint": Color(0.95, 0.88, 0.84),
	},
	"neon": {
		"sky_top": Color(0.04, 0.0, 0.14), "sky_horizon": Color(0.85, 0.1, 0.75),
		"ground_horizon": Color(0.4, 0.05, 0.5), "ground_bottom": Color(0.02, 0.0, 0.08),
		"sun_color": Color(0.8, 0.35, 1.0), "sun_energy": 0.5,
		"fog_color": Color(0.5, 0.05, 0.6), "fog_density": 0.002,
		"ground_tint": Color(0.14, 0.08, 0.28), "lane_color": Color(0.1, 0.95, 1.0),
		"lane_glow": 3.0, "glow": 1.1, "pattern": 1.0, "hazard_glow": 1.0,
	},
	"night": {
		"sky_top": Color(0.01, 0.015, 0.06), "sky_horizon": Color(0.08, 0.12, 0.3),
		"ground_horizon": Color(0.05, 0.07, 0.15), "ground_bottom": Color(0.0, 0.0, 0.02),
		"sun_color": Color(0.45, 0.55, 1.0), "sun_energy": 0.25,
		"fog_color": Color(0.05, 0.08, 0.2), "fog_density": 0.004,
		"ground_tint": Color(0.34, 0.4, 0.6), "lane_color": Color(0.8, 0.85, 1.0),
		"lane_glow": 0.6, "hazard_glow": 0.25,
	},
}

static func get_preset(name: String) -> Dictionary:
	var out: Dictionary = NATURAL.duplicate()
	var over: Dictionary = PRESETS.get(name, {})
	for k in over:
		out[k] = over[k]
	return out

static func blend(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	var out: Dictionary = {}
	for k in KEYS:
		var va = a[k]
		var vb = b[k]
		out[k] = (va as Color).lerp(vb as Color, t) if va is Color else lerpf(float(va), float(vb), t)
	return out
