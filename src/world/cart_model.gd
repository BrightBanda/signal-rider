class_name CartModel
extends RefCounted

# ---------------------------------------------------------------------------
# Signal Rider — hand cart obstacle model
# ---------------------------------------------------------------------------
# A two-wheeled wooden cart with sacks on the bed, built from boxes so it needs
# no asset. The origin is the bottom centre. SIZE matches the obstacle's box.
# ---------------------------------------------------------------------------

const SIZE := Vector3(2.4, 1.4, 3.2)

static func build() -> Node3D:
	var root := Node3D.new()
	root.name = "Cart"
	var wood := _mat(Color(0.5, 0.31, 0.15))
	var dark := _mat(Color(0.3, 0.18, 0.09))
	var sack := _mat(Color(0.74, 0.64, 0.42))
	var hub := _mat(Color(0.18, 0.12, 0.07))
	var z0 := -0.4    # centre the 3.2 m of cart + shafts on the origin
	# Bed and boards
	_box(root, Vector3(2.0, 0.12, 2.4), Vector3(0.0, 0.78, z0), dark)
	for side in [-1.0, 1.0]:
		_box(root, Vector3(0.08, 0.42, 2.4), Vector3(side * 1.0, 1.02, z0), wood)
		_box(root, Vector3(0.1, 0.1, 1.9), Vector3(side * 0.55, 0.82, z0 + 2.05), wood)   # shafts
	_box(root, Vector3(2.0, 0.42, 0.08), Vector3(0.0, 1.02, z0 - 1.2), wood)
	_box(root, Vector3(2.0, 0.3, 0.08), Vector3(0.0, 0.96, z0 + 1.2), wood)
	# Wheels
	for side in [-1.0, 1.0]:
		var wheel := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.62
		cm.bottom_radius = 0.62
		cm.height = 0.14
		cm.radial_segments = 12
		wheel.mesh = cm
		wheel.material_override = dark
		wheel.rotation_degrees = Vector3(0.0, 0.0, 90.0)
		wheel.position = Vector3(side * 1.15, 0.62, z0)
		root.add_child(wheel)
		var cap := MeshInstance3D.new()
		var hm := CylinderMesh.new()
		hm.top_radius = 0.16
		hm.bottom_radius = 0.16
		hm.height = 0.22
		hm.radial_segments = 8
		cap.mesh = hm
		cap.material_override = hub
		cap.rotation_degrees = Vector3(0.0, 0.0, 90.0)
		cap.position = Vector3(side * 1.15, 0.62, z0)
		root.add_child(cap)
	# Load
	_box(root, Vector3(0.8, 0.5, 0.7), Vector3(-0.45, 1.1, z0 - 0.5), sack)
	_box(root, Vector3(0.8, 0.45, 0.7), Vector3(0.5, 1.08, z0 - 0.45), sack)
	_box(root, Vector3(0.7, 0.4, 0.7), Vector3(0.0, 1.07, z0 + 0.5), sack)
	_box(root, Vector3(0.6, 0.35, 0.6), Vector3(0.05, 1.5, z0 - 0.45), sack)
	return root

static func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> void:
	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	m.mesh = bm
	m.material_override = mat
	m.position = pos
	parent.add_child(m)

static func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	return m
