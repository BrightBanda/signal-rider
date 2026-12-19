class_name SfxBank
extends RefCounted

# ---------------------------------------------------------------------------
# Signal Rider — sound effect bank
# ---------------------------------------------------------------------------
# The effects from the implementation plan's SFX list, synthesised in code so
# the game needs no audio files. Each is a short mono AudioStreamWAV, built once
# (GameLoader calls warm() behind the loading screen) and cached.
#
#   pedal_click   drum_hit      muffled_click  ching          glass_break
#   pickup_chime  hold_drone    cymbal         record_scratch heartbeat
#   death_shatter checkpoint    wind_gust      brake_squeal   jump_spring
# ---------------------------------------------------------------------------

const RATE := 22050
const NAMES: Array[String] = [
	"pedal_click", "drum_hit", "muffled_click", "ching", "glass_break",
	"pickup_chime", "hold_drone", "cymbal", "record_scratch", "heartbeat",
	"death_shatter", "checkpoint", "wind_gust", "brake_squeal", "jump_spring",
]

## Recorded effects that replace the synthesised ones (and add new names).
const FILES := {
	"note_hit": "res://src/audio/sfx/litupsubway-key-collect-sfx-522219.mp3",
	"ching": "res://src/audio/sfx/near_miss_sound.mp3",
	"pickup_chime": "res://src/audio/sfx/orb pickup.mp3",
	"jump_spring": "res://src/audio/sfx/jump woosh sound.mp3",
	"wind_gust": "res://src/audio/sfx/wind_zone_sound.mp3",
	"car_pass": "res://src/audio/sfx/car_passing_by_sound.mp3",
}

static var _cache: Dictionary = {}

static func warm() -> void:
	for n in NAMES:
		get_stream(n)
	for n in FILES:
		get_stream(n)

static func get_stream(sfx_name: String) -> AudioStream:
	if _cache.has(sfx_name):
		return _cache[sfx_name]
	if FILES.has(sfx_name) and ResourceLoader.exists(FILES[sfx_name]):
		var rec := load(FILES[sfx_name]) as AudioStream
		if rec != null:
			_cache[sfx_name] = rec
			return rec
	var data := _synth(sfx_name)
	if data.is_empty():
		return null
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = _to_pcm16(data)
	if sfx_name == "hold_drone":
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = data.size()
	_cache[sfx_name] = wav
	return wav

# --- recipes -------------------------------------------------------------------

static func _synth(n: String) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(n)
	match n:
		"pedal_click":     # a short dry tick
			return _gen(0.05, func(t: float, i: int) -> float:
				return (rng.randf_range(-1.0, 1.0) * 0.5 + sin(TAU * 1800.0 * t) * 0.6) * exp(-t * 140.0) * 0.8)
		"drum_hit":        # kick: a sine dropping in pitch plus a beater click
			return _gen(0.3, func(t: float, i: int) -> float:
				var f := 45.0 + 110.0 * exp(-t * 28.0)
				return (sin(TAU * f * t) * exp(-t * 11.0) + rng.randf_range(-1.0, 1.0) * exp(-t * 90.0) * 0.35) * 0.95)
		"muffled_click":   # the off-beat answer: dull and quiet
			var lp := 0.0
			return _gen(0.07, func(t: float, i: int) -> float:
				lp += 0.18 * (rng.randf_range(-1.0, 1.0) - lp)
				return (lp * 1.6 + sin(TAU * 260.0 * t) * 0.4) * exp(-t * 60.0) * 0.55)
		"ching":           # near miss: a bright bell
			return _gen(0.55, func(t: float, i: int) -> float:
				return (sin(TAU * 2093.0 * t) + sin(TAU * 3136.0 * t) * 0.6 + sin(TAU * 5750.0 * t) * 0.3) * exp(-t * 7.0) * 0.4)
		"glass_break":
			return _gen(0.6, func(t: float, i: int) -> float:
				var hiss := rng.randf_range(-1.0, 1.0) * exp(-t * 9.0)
				var ping := sin(TAU * (3500.0 + 2500.0 * floorf(t * 40.0) * 0.07 + float(i % 7) * 15.0) * t) * exp(-t * 14.0) * 0.3
				return (hiss * 0.55 + ping) * 0.8)
		"pickup_chime":    # three rising notes
			return _gen(0.36, func(t: float, i: int) -> float:
				var out := 0.0
				var notes := [659.3, 784.0, 1046.5]
				for k in 3:
					var tt := t - 0.08 * k
					if tt > 0.0:
						out += sin(TAU * notes[k] * tt) * exp(-tt * 12.0)
				return out * 0.4)
		"hold_drone":      # loops: every partial is a whole number of cycles in 0.5 s
			return _gen(0.5, func(t: float, i: int) -> float:
				var trem := 0.8 + 0.2 * sin(TAU * 4.0 * t)
				return (sin(TAU * 110.0 * t) * 0.5 + sin(TAU * 220.0 * t) * 0.3 + sin(TAU * 330.0 * t) * 0.15) * trem * 0.35)
		"cymbal":
			var prev := 0.0
			return _gen(1.1, func(t: float, i: int) -> float:
				var w := rng.randf_range(-1.0, 1.0)
				var hp := w - prev          # crude high-pass
				prev = w
				return hp * exp(-t * 3.6) * 0.45)
		"record_scratch":
			var ph := 0.0
			return _gen(0.4, func(t: float, i: int) -> float:
				var f := 900.0 * exp(-t * 6.0) + 60.0
				ph += TAU * f / RATE
				return ((fmod(ph, TAU) / PI - 1.0) * 0.5 + rng.randf_range(-1.0, 1.0) * 0.25) * (1.0 - t / 0.4) * 0.6)
		"heartbeat":       # lub-dub
			return _gen(0.5, func(t: float, i: int) -> float:
				var a := sin(TAU * 58.0 * t) * exp(-t * 26.0)
				var tt := t - 0.2
				var b := sin(TAU * 50.0 * tt) * exp(-tt * 24.0) * 0.8 if tt > 0.0 else 0.0
				return (a + b) * 0.95)
		"death_shatter":
			var ph2 := 0.0
			return _gen(1.2, func(t: float, i: int) -> float:
				ph2 += TAU * (300.0 * exp(-t * 3.0) + 35.0) / RATE
				var glass := rng.randf_range(-1.0, 1.0) * exp(-t * 6.0) * 0.5
				return (sin(ph2) * exp(-t * 2.2) * 0.7 + glass) * 0.9)
		"checkpoint":
			return _gen(0.7, func(t: float, i: int) -> float:
				return (sin(TAU * 1046.5 * t) + sin(TAU * 1568.0 * t) * 0.7) * exp(-t * 5.0) * 0.35)
		"wind_gust":       # noise that swells and fades, with a sweeping low-pass
			var lp2 := 0.0
			return _gen(1.3, func(t: float, i: int) -> float:
				var swell := sin(PI * clampf(t / 1.3, 0.0, 1.0))
				lp2 += (0.04 + 0.18 * swell) * (rng.randf_range(-1.0, 1.0) - lp2)
				return lp2 * swell * 2.2 * 0.7)
		"brake_squeal":
			var ph3 := 0.0
			return _gen(0.4, func(t: float, i: int) -> float:
				ph3 += TAU * (2300.0 + 90.0 * sin(TAU * 18.0 * t)) / RATE
				return ((fmod(ph3, TAU) / PI - 1.0) * 0.3 + rng.randf_range(-1.0, 1.0) * 0.1) * (1.0 - t / 0.4) * 0.9)
		"jump_spring":     # a rising boing with wobble
			var ph4 := 0.0
			return _gen(0.45, func(t: float, i: int) -> float:
				ph4 += TAU * (220.0 + 700.0 * minf(t / 0.18, 1.0) + 40.0 * sin(TAU * 24.0 * t)) / RATE
				return sin(ph4) * exp(-t * 4.0) * 1.2)
	return PackedFloat32Array()

static func _gen(seconds: float, fn: Callable) -> PackedFloat32Array:
	var count := int(seconds * RATE)
	var out := PackedFloat32Array()
	out.resize(count)
	for i in count:
		out[i] = fn.call(float(i) / RATE, i)
	return out

static func _to_pcm16(samples: PackedFloat32Array) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	return bytes
