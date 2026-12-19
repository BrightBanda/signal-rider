class_name CarModels
extends RefCounted

# ---------------------------------------------------------------------------
# Signal Rider — car models
# ---------------------------------------------------------------------------
# The car props in src/props come in very different units, so each is fitted
# here: scaled to a chosen length, centred on its middle and rested on the
# ground. Every model faces +Z (its front is at +Z). build() returns the model
# in a holder whose origin is the bottom centre of the car.
# ---------------------------------------------------------------------------

const MODELS := {
	"nissan": {"path": "res://src/props/1994 Nissan 180MX by Grzybek - c7vlPQ8dlt.glb", "length": 4.4},
	"range_rover": {"path": "res://src/props/Range Rover by IvOfficial - 8zk4o6nALW.glb", "length": 4.7},
	"broken_car": {"path": "res://src/props/Broken Car by Quaternius - Y67erogmR9.glb", "length": 4.4},
	"wrecked_car": {"path": "res://src/props/Wrecked Car by Google Data Arts Team - tOUw0DE3V2.glb", "length": 4.8},
	"caravan": {"path": "res://src/props/Caravan by Poly by Google - 77t77GQMubf.glb", "length": 6.2},
	# No path: the first .glb in src/props whose name contains the keyword is used
	# once you add one. Until then these kinds keep their plain built-in look.
	"truck": {"keyword": "truck", "length": 8.5},
	"dead_tree": {"path": "res://src/props/Dead tree by Poly by Google - aPFov1IaCWu.glb", "height": 7.2},   # long enough to span two lanes once it lies down
	"cart": {"keyword": "cart", "length": 3.2},
}

static var _bounds: Dictionary = {}

static func has_model(key: String) -> bool:
	return MODELS.has(key) and model_path(key) != ""

static var _found: Dictionary = {}

## The model file for a key: its fixed path, or the first file in src/props
## matching its keyword.
static func model_path(key: String) -> String:
	if not MODELS.has(key):
		return ""
	var def: Dictionary = MODELS[key]
	if def.has("path"):
		return String(def["path"])
	if _found.has(key):
		return String(_found[key])
	var hit := ""
	var dir := DirAccess.open("res://src/props")
	if dir != null:
		for f in dir.get_files():
			if f.to_lower().ends_with(".glb") and f.to_lower().contains(String(def["keyword"])):
				hit = "res://src/props/" + f
				break
	_found[key] = hit
	return hit

## {"node": Node3D, "size": Vector3} or {} when the model is missing.
static func build(key: String) -> Dictionary:
	if not MODELS.has(key):
		return {}
	var packed := load(model_path(key)) as PackedScene
	if packed == null:
		return {}
	var model := packed.instantiate() as Node3D
	var box := _model_bounds(key, model)
	var def: Dictionary = MODELS[key]
	var s := float(def["height"]) / maxf(box.size.y, 0.001) if def.has("height") else float(def["length"]) / maxf(box.size.z, 0.001)
	var holder := Node3D.new()
	holder.name = "Car_" + key
	holder.add_child(model)
	if key == "wrecked_car":
		# The model's own material is almost black; a rusty finish reads at night.
		var rust := StandardMaterial3D.new()
		rust.albedo_color = Color(0.42, 0.24, 0.16)
		rust.roughness = 0.9
		rust.metallic = 0.15
		for m in model.find_children("*", "MeshInstance3D", true, false):
			(m as MeshInstance3D).material_override = rust
	model.scale = Vector3.ONE * s
	var centre := box.get_center()
	model.position = Vector3(-centre.x * s, -box.position.y * s, -centre.z * s)
	return {"node": holder, "size": box.size * s}

## Bounds in the model's own space. The meshes carry large node scales, so the
## node transforms are composed by hand instead of using global transforms.
static func _model_bounds(key: String, model: Node3D) -> AABB:
	if _bounds.has(key):
		return _bounds[key]
	var whole := AABB()
	var first := true
	for m in model.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		var xf := mi.transform
		var p := mi.get_parent()
		while p != null and p != model:
			if p is Node3D:
				xf = (p as Node3D).transform * xf
			p = p.get_parent()
		var box := xf * mi.get_aabb()
		whole = box if first else whole.merge(box)
		first = false
	_bounds[key] = whole
	return whole

## Two headlamps and a beam on the front (+Z) of a car of this size. The caller
## turns them on and off with set_headlights().
static func add_headlights(parent: Node3D, size: Vector3, front_sign: float) -> Node3D:
	var rig := Node3D.new()
	rig.name = "Headlights"
	rig.add_to_group("car_headlights")
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.95, 0.75) * 2.5
	for side in [-1.0, 1.0]:
		var lamp := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.13
		sm.height = 0.26
		sm.radial_segments = 8
		sm.rings = 4
		lamp.mesh = sm
		lamp.material_override = mat
		lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lamp.position = Vector3(side * size.x * 0.3, size.y * 0.3, front_sign * (size.z * 0.5 - 0.05))
		rig.add_child(lamp)
	var spot := SpotLight3D.new()
	spot.name = "Beam"
	spot.position = Vector3(0.0, size.y * 0.32, front_sign * (size.z * 0.5))
	spot.rotation_degrees = Vector3(-5.0, 0.0 if front_sign < 0.0 else 180.0, 0.0)
	spot.spot_range = 32.0
	spot.spot_angle = 30.0
	spot.spot_attenuation = 0.6
	spot.light_energy = 14.0
	spot.light_color = Color(1.0, 0.93, 0.72)
	rig.add_child(spot)
	rig.visible = false
	parent.add_child(rig)
	return rig
