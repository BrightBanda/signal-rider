@tool
extends Node3D

# ---------------------------------------------------------------------------
# Signal Rider — Grade Test Track
# ---------------------------------------------------------------------------
# A visual test lane for uphill/downhill speed checks. The lane is a thin
# sloped box (no collision; the bike is held on the surface by this node) and
# reports a normalized grade to the bike while active.
#
# The flat main track remains the gameplay track. These lanes exist only to
# exercise Bike.set_grade() with a visible slope.
# ---------------------------------------------------------------------------

@export var track_name: String = "Downhill"
@export var lane_x: float = 16.0
## Normalized condition passed to Bike.set_grade(): -1 downhill, +1 uphill.
@export_range(-1.0, 1.0, 0.05) var grade: float = -1.0
## Visual/rail slope in degrees. Positive climbs as the bike travels toward -Z.
@export_range(-15.0, 15.0, 0.5) var slope_degrees: float = -3.0
@export var start_z: float = 20.0
@export var length: float = 150.0
@export var width: float = 8.0
@export var start_y: float = 9.0
@export var track_color: Color = Color(0.18, 0.42, 0.55, 1.0)

const RIDER_HEIGHT := 0.52

var _active: bool = false
var _bike
var _visual: MeshInstance3D

func _ready() -> void:
	if Engine.is_editor_hint():
		# Show the lane in the editor for authoring; the selector still hides
		# inactive lanes at runtime.
		_build_visual()
		if _visual != null:
			_visual.visible = true
		return

	# Run after the bike's movement so the rail owns the final Y position.
	process_physics_priority = 100
	_bike = get_tree().get_first_node_in_group("bike") as CharacterBody3D
	_build_visual()
	if _visual != null:
		_visual.visible = false

func _build_visual() -> void:
	var thickness := 0.3
	_visual = get_node_or_null("Visual") as MeshInstance3D
	if _visual == null:
		_visual = MeshInstance3D.new()
		_visual.name = "Visual"
		add_child(_visual)

	var box: BoxMesh = _visual.mesh as BoxMesh
	if box == null:
		box = BoxMesh.new()
		_visual.mesh = box
	box.size = Vector3(width, thickness, length)

	var material: StandardMaterial3D = box.material as StandardMaterial3D
	if material == null:
		material = StandardMaterial3D.new()
		box.material = material
	material.albedo_color = track_color
	material.roughness = 0.9

	var basis := Basis(Vector3.RIGHT, deg_to_rad(slope_degrees))
	var mid_z := start_z - length * 0.5
	var mid_surface := surface_y(mid_z)
	var center := Vector3(lane_x, mid_surface, mid_z) - basis.y * (thickness * 0.5)
	_visual.transform = Transform3D(basis, center)

## Height of the lane's top surface at world Z.
func surface_y(z: float) -> float:
	return start_y + (start_z - z) * tan(deg_to_rad(slope_degrees))

func set_active(value: bool) -> void:
	_active = value
	if _visual != null:
		_visual.visible = value
	if not value and _bike and is_instance_valid(_bike.bike_model):
		_bike.bike_model.rotation.x = 0.0

func is_active() -> bool:
	return _active

func get_track_info() -> Dictionary:
	return {
		"name": track_name,
		"lane_x": lane_x,
		"grade": grade,
		"slope_degrees": slope_degrees,
		"start_z": start_z,
		"length": length,
		"width": width,
		"start_y": start_y,
	}

func _physics_process(_delta: float) -> void:
	if not _active or _bike == null or not is_instance_valid(_bike):
		return

	# The bike stays in its lane; this is a speed test, not a full terrain sim.
	_bike.set_grade(grade)
	_bike.global_position.y = surface_y(_bike.global_position.z) + RIDER_HEIGHT

	var model: Node3D = _bike.bike_model
	if model != null:
		model.rotation.x = deg_to_rad(slope_degrees)
