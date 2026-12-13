extends Node

# ---------------------------------------------------------------------------
# Signal Rider — Track Test Selector
# ---------------------------------------------------------------------------
# Debug selector for comparing the flat gameplay track with the two visible
# grade-test lanes:
#   1 = flat, 2 = downhill, 3 = uphill.
#
# Selecting a lane teleports the bike to its start and lets the lane apply its
# grade and slope. The HUD line shows the active track, grade and speed.
# ---------------------------------------------------------------------------

@export var label_path: NodePath

var bike
var downhill
var uphill
var label
var current_track_name: String = "Flat"

func _ready() -> void:
	bike = get_tree().get_first_node_in_group("bike")
	downhill = get_node_or_null("../DownhillTrack")
	uphill = get_node_or_null("../UphillTrack")
	label = get_node_or_null(label_path)
	if label == null:
		label = get_node_or_null("../HUD/TrackTestLabel")
	# Let every sibling finish _ready (especially the test lanes' visuals).
	call_deferred("_select_flat")

func _select_flat() -> void:
	select_track(0)

func _process(_delta: float) -> void:
	_update_label()

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key: Key = event.physical_keycode if event.physical_keycode != 0 else event.keycode
	var changed := true
	match key:
		KEY_1, KEY_KP_1:
			select_track(0)
		KEY_2, KEY_KP_2:
			select_track(1)
		KEY_3, KEY_KP_3:
			select_track(2)
		_:
			changed = false
	if changed:
		get_viewport().set_input_as_handled()

## Select 0 = flat, 1 = downhill, 2 = uphill. Returns false if unavailable.
func select_track(index: int) -> bool:
	if bike == null:
		return false

	_deactivate_all()

	if index == 0:
		_reset_bike(Vector3(0.0, 0.52, 0.0), 0.0, 0.0)
		bike.set_grade(0.0)
		current_track_name = "Flat"
		_update_label()
		print("TRACK: Flat (grade +0.00)")
		return true

	var track = downhill if index == 1 else uphill
	if track == null or not track.has_method("get_track_info"):
		return false
	if not track.has_method("surface_y") or not track.has_method("set_active"):
		return false

	var info: Dictionary = track.get_track_info()
	var z: float = float(info.get("start_z", 20.0)) - 10.0
	var y: float = float(track.surface_y(z)) + 0.52
	track.set_active(true)
	_reset_bike(Vector3(float(info.get("lane_x", 0.0)), y, z),
		float(info.get("grade", 0.0)), float(info.get("slope_degrees", 0.0)))
	current_track_name = String(info.get("name", "Grade"))
	_update_label()
	print("TRACK: %s (grade %+.2f, slope %+.1f deg)" % [
		current_track_name, float(info.get("grade", 0.0)),
		float(info.get("slope_degrees", 0.0))])
	return true

func _deactivate_all() -> void:
	if downhill != null and downhill.has_method("set_active"):
		downhill.set_active(false)
	if uphill != null and uphill.has_method("set_active"):
		uphill.set_active(false)

func _reset_bike(pos: Vector3, grade: float, slope_degrees: float) -> void:
	bike.global_position = pos
	bike.rotation = Vector3.ZERO
	bike.velocity = Vector3.ZERO
	bike.steer_input = 0.0
	bike.current_lean = 0.0
	# Keep the three-lane layout aligned with the debug lane. The grade lanes
	# sit far to the side, so their middle lane becomes the track's lane_x.
	bike.set_lane_origin_x(pos.x, true)
	bike.set_lane(1, true)
	bike.set_grade(grade)
	bike.set_speed(float(bike.cruise_speed))
	if bike.bike_model != null:
		bike.bike_model.rotation = Vector3(deg_to_rad(slope_degrees), 0.0, 0.0)

func _update_label() -> void:
	if label == null or bike == null:
		return
	label.text = "[1] Flat   [2] Downhill   [3] Uphill\nTrack: %s   grade %+.2f   speed %.1f" % [
		current_track_name, float(bike.get_grade()), float(bike.get_speed())]

func get_current_track_name() -> String:
	return current_track_name
