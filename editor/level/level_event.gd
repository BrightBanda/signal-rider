extends RefCounted
class_name LevelEvent

# ---------------------------------------------------------------------------
# Signal Rider — Level event
# ---------------------------------------------------------------------------
# One authored event. Event *data* only; how it looks or behaves in the game
# is the job of the runtime event systems (later phases).
#   WORLD_DISTANCE events use `distance` (and `length`, `lane`).
#   MUSIC_BEAT events use `beat`.
# ---------------------------------------------------------------------------

var id: int = 0
var type: String = "obstacle"
var trigger: String = LevelEventSchema.TRIGGER_WORLD
var distance: float = 0.0     # metres along the track (world events)
var beat: float = 0.0         # song beat (music events)
var lane: int = 1             # 0 left, 1 centre, 2 right (lane-bound events)
var length: float = 0.0       # metres (zones)
var params: Dictionary = {}

static func create(p_type: String, p_id: int) -> LevelEvent:
	var ev := LevelEvent.new()
	ev.id = p_id
	ev.type = p_type
	ev.trigger = LevelEventSchema.get_trigger(p_type)
	ev.length = LevelEventSchema.default_length(p_type)
	ev.params = LevelEventSchema.default_params(p_type)
	return ev

func is_music_event() -> bool:
	return trigger == LevelEventSchema.TRIGGER_BEAT

func duplicate_event(new_id: int) -> LevelEvent:
	var ev := LevelEvent.from_dict(to_dict())
	ev.id = new_id
	return ev

func to_dict() -> Dictionary:
	var d: Dictionary = {"id": id, "type": type, "trigger": trigger, "params": params.duplicate(true)}
	if is_music_event():
		d["beat"] = beat
	else:
		d["distance"] = distance
		if LevelEventSchema.is_lane_bound(type):
			d["lane"] = lane
		if LevelEventSchema.has_length(type):
			d["length"] = length
	return d

static func from_dict(d: Dictionary) -> LevelEvent:
	var ev := LevelEvent.new()
	ev.id = int(d.get("id", 0))
	ev.type = String(d.get("type", ""))
	ev.trigger = String(d.get("trigger", LevelEventSchema.get_trigger(ev.type)))
	ev.distance = float(d.get("distance", 0.0))
	ev.beat = float(d.get("beat", 0.0))
	ev.lane = int(d.get("lane", 1))
	ev.length = float(d.get("length", 0.0))
	var p = d.get("params", {})
	ev.params = p.duplicate(true) if p is Dictionary else {}
	return ev
