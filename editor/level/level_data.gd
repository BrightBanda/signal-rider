extends RefCounted
class_name LevelData

# ---------------------------------------------------------------------------
# Signal Rider — Level data
# ---------------------------------------------------------------------------
# A whole level as data: which song/chart it uses, how long the track is and
# the list of events. Saved as JSON in res://levels/. World events use track
# distance, music events use beats (never seconds).
# ---------------------------------------------------------------------------

const FORMAT_VERSION: int = 1
const LEVELS_DIR := "res://levels"
const MAX_TRACK_LENGTH: float = 20000.0

var version: int = FORMAT_VERSION
var level_id: String = "new_level"
var level_name: String = "Untitled Level"
var song_path: String = ""
var chart_path: String = ""
var environment: String = "natural"   # starting environment preset
var track_length: float = 1000.0      # metres
## Scenery along the track: [{"distance": m, "biome": name}, ...].
var regions: Array = []
var events: Array[LevelEvent] = []

var _next_id: int = 1

func new_event(type: String) -> LevelEvent:
	var ev := LevelEvent.create(type, _next_id)
	_next_id += 1
	events.append(ev)
	return ev

func add_existing(ev: LevelEvent) -> void:
	_next_id = maxi(_next_id, ev.id + 1)
	events.append(ev)

func take_id() -> int:
	var id := _next_id
	_next_id += 1
	return id

func remove_event(ev: LevelEvent) -> void:
	events.erase(ev)

func find_event(id: int) -> LevelEvent:
	for ev in events:
		if ev.id == id:
			return ev
	return null

## Events sorted for saving: world events by distance, then music by beat.
func sort_events() -> void:
	events.sort_custom(func(a: LevelEvent, b: LevelEvent) -> bool:
		if a.is_music_event() != b.is_music_event():
			return not a.is_music_event()
		if a.is_music_event():
			return a.beat < b.beat
		return a.distance < b.distance)

func to_dict() -> Dictionary:
	sort_events()
	var list: Array = []
	for ev in events:
		list.append(ev.to_dict())
	var out := {
		"version": version,
		"id": level_id,
		"name": level_name,
		"song_path": song_path,
		"chart_path": chart_path,
		"environment": environment,
		"track_length": track_length,
		"events": list,
	}
	if not regions.is_empty():
		out["regions"] = regions.duplicate(true)
	return out

static func from_dict(d: Dictionary) -> LevelData:
	var level := LevelData.new()
	level.version = int(d.get("version", FORMAT_VERSION))
	level.level_id = String(d.get("id", "level"))
	level.level_name = String(d.get("name", "Untitled Level"))
	level.song_path = String(d.get("song_path", ""))
	level.chart_path = String(d.get("chart_path", ""))
	level.environment = String(d.get("environment", "natural"))
	level.track_length = float(d.get("track_length", 1000.0))
	var raw_regions = d.get("regions", [])
	if raw_regions is Array:
		level.regions = (raw_regions as Array).duplicate(true)
	var raw = d.get("events", [])
	if raw is Array:
		for entry in raw:
			if entry is Dictionary:
				level.add_existing(LevelEvent.from_dict(entry))
	return level

# ---------------------------------------------------------------------------
# Validation
# ---------------------------------------------------------------------------

func validate() -> Array[String]:
	var errors: Array[String] = []
	if version > FORMAT_VERSION:
		errors.append("Level format version %d is newer than this editor (%d)" % [version, FORMAT_VERSION])
	if level_id.strip_edges().is_empty():
		errors.append("Missing level id")
	if track_length < 50.0 or track_length > MAX_TRACK_LENGTH:
		errors.append("Track length must be between 50 and %d m" % int(MAX_TRACK_LENGTH))
	if not LevelEventSchema.has_type("environment_shift") or not ["natural", "sunset", "neon", "night"].has(environment):
		errors.append("Unknown starting environment: %s" % environment)

	for r in regions:
		if not (r is Dictionary) or not Scenery.is_biome(String(r.get("biome", ""))):
			errors.append("Unknown scenery region: %s" % str(r))

	var seen: Dictionary = {}
	for ev in events:
		var tag := "%s #%d" % [ev.type, ev.id]
		if seen.has(ev.id):
			errors.append("Duplicate event id %d" % ev.id)
		seen[ev.id] = true
		if not LevelEventSchema.has_type(ev.type):
			errors.append("Unknown event type '%s' (id %d)" % [ev.type, ev.id])
			continue
		if ev.trigger != LevelEventSchema.get_trigger(ev.type):
			errors.append("%s: trigger must be %s" % [tag, LevelEventSchema.get_trigger(ev.type)])
		if ev.is_music_event():
			if ev.beat < 0.0:
				errors.append("%s: beat must be >= 0" % tag)
		else:
			if ev.distance < 0.0 or ev.distance > track_length:
				errors.append("%s: distance %.1f is outside the track (0-%.0f m)" % [tag, ev.distance, track_length])
			if LevelEventSchema.is_lane_bound(ev.type) and (ev.lane < 0 or ev.lane > 2):
				errors.append("%s: lane must be 0-2" % tag)
			if LevelEventSchema.has_length(ev.type):
				if ev.length < 1.0:
					errors.append("%s: length must be at least 1 m" % tag)
				elif ev.distance + ev.length > track_length:
					errors.append("%s: zone runs past the end of the track" % tag)
		_validate_params(ev, tag, errors)
	return errors

func _validate_params(ev: LevelEvent, tag: String, errors: Array[String]) -> void:
	var specs: Array = LevelEventSchema.param_specs(ev.type)
	var known: Dictionary = {}
	for spec in specs:
		var key := String(spec["key"])
		known[key] = true
		if not ev.params.has(key):
			if bool(spec.get("optional", false)):
				continue    # added after older levels were saved
			errors.append("%s: missing parameter '%s'" % [tag, key])
			continue
		var value = ev.params[key]
		match String(spec["kind"]):
			"enum":
				if not (spec["options"] as Array).has(String(value)):
					errors.append("%s: '%s' must be one of %s" % [tag, key, spec["options"]])
			_:
				if not (value is float or value is int):
					errors.append("%s: '%s' must be a number" % [tag, key])
				elif float(value) < float(spec["min"]) or float(value) > float(spec["max"]):
					errors.append("%s: '%s' = %s is outside %s..%s" % [tag, key, value, spec["min"], spec["max"]])
	for key in ev.params.keys():
		if not known.has(key):
			errors.append("%s: unknown parameter '%s'" % [tag, key])
	if ev.type == "animal_crossing" and ev.params.has("trigger_lead"):
		if ev.distance - float(ev.params["trigger_lead"]) < 0.0:
			errors.append("%s: it starts moving before the beginning of the track" % tag)
	if ev.type == "sprint_jump" and ev.params.has("sprint_zone_length") and ev.params.has("trigger_offset"):
		if float(ev.params["sprint_zone_length"]) > float(ev.params["trigger_offset"]):
			errors.append("%s: the sprint zone cannot be longer than the warning distance" % tag)
		if float(ev.params.get("required_effort", 0)) > float(ev.params.get("max_effort", 0)):
			errors.append("%s: required effort cannot exceed max effort" % tag)
		if float(ev.params.get("min_launch", 0)) > float(ev.params.get("max_launch", 0)):
			errors.append("%s: min launch cannot exceed max launch" % tag)
		if float(ev.params["trigger_offset"]) < float(ev.params["sprint_zone_length"]) + 40.0:
			errors.append("%s: the warning must cover the rise to the crest (zone + 40 m)" % tag)
		if ev.distance - float(ev.params["trigger_offset"]) < 0.0:
			errors.append("%s: the warning starts before the beginning of the track" % tag)

# ---------------------------------------------------------------------------
# Save / load
# ---------------------------------------------------------------------------

func save_to(path: String) -> Error:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(to_dict(), "\t"))
	file.close()
	return OK

## Returns null (and pushes an error) when the file cannot be read.
static func load_from(path: String) -> LevelData:
	if not FileAccess.file_exists(path):
		push_error("Level not found: %s" % path)
		return null
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		push_error("Level file is not valid JSON: %s" % path)
		return null
	return from_dict(parsed)

static func list_levels() -> Array[String]:
	var out: Array[String] = []
	var dir := DirAccess.open(LEVELS_DIR)
	if dir == null:
		return out
	for f in dir.get_files():
		if f.ends_with(".json") and not f.begins_with("_"):   # "_playlist.json" is not a level
			out.append(LEVELS_DIR.path_join(f))
	out.sort()
	return out
