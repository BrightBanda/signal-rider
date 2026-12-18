class_name Scenery
extends Node3D

# ---------------------------------------------------------------------------
# Signal Rider — Roadside scenery (visual only)
# ---------------------------------------------------------------------------
# Lays the land beside the road and scatters the models in src/props along it.
# A track is a list of regions: [{"distance": 0, "biome": "savanna"}, ...].
#
# Props are drawn with one MultiMesh per model per CHUNK metres, so only what
# is near the camera costs anything. The scatter is seeded, so a level looks
# the same every run. Nothing here has collision or touches gameplay.
#
# To change a biome, edit BIOMES. Sizes are given as a height in metres, so a
# new model can be dropped in whatever units it was made in.
# ---------------------------------------------------------------------------

const PROPS_DIR := "res://src/props/"
const MODELS := {
	"pine": "Pine by Quaternius - 79gmlLnweB.glb",
	"round_tree": "Tree by Marc Solà - 6Yjt8nIwLsD.glb",
	"autumn_tree": "Autumn Tree by Quaternius - 2lRubrT6Na.glb",
	"dead_tree": "Dead Trees by Quaternius - F5I0Q7TwO5.glb",
	"grass": "grass green by Steve B - 8q6D0D_SuBE.glb",
	"rock": "Rock by Poly by Google - dmRuyy1VXEv.glb",
	"boulder": "Rock Large by Quaternius - 54jZKTAt5p.glb",
	"pebbles": "Rocks by Quaternius - OQvi8PIZ40.glb",
	"soil": "Fertile soil by Frank Lynam - fdQd2Ayb9cU.glb",
	"mountain": "Mountain by jeremy - 0Fl55ZzsVzT.glb",
}
## Models that hold several separate objects, used as variants.
const SPLIT: Array[String] = ["dead_tree"]

## per_100m is per side; x is the distance from the road centre in metres.
const BIOMES := {
	"savanna": {
		"ground": Color(0.76, 0.62, 0.3),
		"props": [
			{"model": "grass", "per_100m": 45.0, "x": [7.0, 26.0], "height": [0.35, 0.8], "range": 90.0, "color": Color(0.87, 0.73, 0.33)},
			{"model": "autumn_tree", "per_100m": 3.0, "x": [11.0, 55.0], "height": [3.5, 6.5]},
			{"model": "dead_tree", "per_100m": 1.2, "x": [10.0, 40.0], "height": [3.0, 5.0]},
			{"model": "rock", "per_100m": 3.0, "x": [8.0, 30.0], "height": [0.4, 1.3], "range": 140.0},
			{"model": "soil", "per_100m": 2.0, "x": [7.5, 14.0], "height": [0.3, 0.6], "range": 90.0},
			{"model": "mountain", "per_100m": 0.5, "x": [170.0, 260.0], "height": [30.0, 55.0]},
		],
	},
	"forest": {
		"ground": Color(0.27, 0.42, 0.17),
		"props": [
			{"model": "grass", "per_100m": 40.0, "x": [7.0, 18.0], "height": [0.4, 0.9], "range": 90.0, "color": Color(0.3, 0.52, 0.2)},
			{"model": "pine", "per_100m": 11.0, "x": [10.0, 45.0], "height": [6.0, 11.0]},
			{"model": "round_tree", "per_100m": 9.0, "x": [8.5, 30.0], "height": [2.5, 4.5]},
			{"model": "pebbles", "per_100m": 4.0, "x": [7.0, 12.0], "height": [0.2, 0.4], "range": 70.0},
			{"model": "mountain", "per_100m": 0.4, "x": [180.0, 260.0], "height": [40.0, 60.0]},
		],
	},
	"mountain": {
		"ground": Color(0.5, 0.42, 0.33),
		"props": [
			{"model": "grass", "per_100m": 14.0, "x": [7.0, 20.0], "height": [0.3, 0.6], "range": 90.0, "color": Color(0.62, 0.58, 0.32)},
			{"model": "boulder", "per_100m": 6.0, "x": [11.0, 40.0], "height": [1.5, 5.0]},
			{"model": "rock", "per_100m": 9.0, "x": [7.5, 25.0], "height": [0.5, 1.8], "range": 140.0},
			{"model": "pine", "per_100m": 2.5, "x": [12.0, 50.0], "height": [5.0, 9.0]},
			{"model": "mountain", "per_100m": 2.2, "x": [60.0, 190.0], "height": [25.0, 65.0]},
		],
	},
}

const CHUNK: float = 100.0
const GROUND_Y: float = 0.47          # just under the road surface (0.5)
const BEHIND: float = 100.0           # scenery behind the start line
const AHEAD: float = 300.0            # and beyond the end of the track
const DEFAULT_RANGE: float = 450.0    # how far away large props are drawn

var _ground_mat: ShaderMaterial = null
var _meshes: Dictionary = {}          # model key -> Array[ArrayMesh]
var _flat_materials: Dictionary = {}
var instance_count: int = 0

static func is_biome(biome: String) -> bool:
	return BIOMES.has(biome)

func build(regions: Array, track_length: float, seed_value: int = 1) -> void:
	for child in get_children():
		child.queue_free()
	instance_count = 0
	var list: Array = []
	for r in regions:
		if r is Dictionary and BIOMES.has(String(r.get("biome", ""))):
			list.append({"distance": float(r.get("distance", 0.0)), "biome": String(r["biome"])})
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["distance"] < b["distance"])
	if list.is_empty():
		list.append({"distance": 0.0, "biome": "savanna"})
	_build_ground(list, track_length)
	_scatter(list, track_length, seed_value)

func set_tint(tint: Color) -> void:
	if _ground_mat != null:
		_ground_mat.set_shader_parameter("tint", tint)

func _build_ground(regions: Array, track_length: float) -> void:
	_ground_mat = ShaderMaterial.new()
	_ground_mat.shader = load("res://src/world/verge_ground.gdshader")
	var starts := PackedFloat32Array()
	var colors := PackedColorArray()
	for i in 8:
		var r: Dictionary = regions[mini(i, regions.size() - 1)]
		starts.append(r["distance"])
		colors.append(BIOMES[r["biome"]]["ground"])
	_ground_mat.set_shader_parameter("region_count", mini(regions.size(), 8))
	_ground_mat.set_shader_parameter("region_start", starts)
	_ground_mat.set_shader_parameter("region_color", colors)

	var span := track_length + BEHIND + AHEAD + 200.0
	var plane := PlaneMesh.new()
	plane.size = Vector2(600.0, span)
	var ground := MeshInstance3D.new()
	ground.name = "Ground"
	ground.mesh = plane
	ground.material_override = _ground_mat
	ground.position = Vector3(0.0, GROUND_Y, BEHIND + 100.0 - span * 0.5)
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ground)

func _biome_at(regions: Array, distance: float) -> String:
	var biome := String(regions[0]["biome"])
	for r in regions:
		if distance >= r["distance"]:
			biome = r["biome"]
	return biome

func _scatter(regions: Array, track_length: float, seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	var first := int(floor(-BEHIND / CHUNK))
	var last := int(ceil((track_length + AHEAD) / CHUNK))
	for chunk in range(first, last):
		rng.seed = hash([seed_value, chunk])
		var buckets: Dictionary = {}   # [mesh, range, color] -> Array[Transform3D]
		# Every biome is scattered over the whole chunk and each prop is kept
		# only where its own biome is, so borders can fall anywhere.
		for biome in BIOMES:
			for spec in BIOMES[biome]["props"]:
				var meshes: Array = _get_meshes(spec["model"])
				if meshes.is_empty():
					continue
				for side in [-1.0, 1.0]:
					var wanted: float = spec["per_100m"] * CHUNK / 100.0
					var count := int(wanted) + (1 if rng.randf() < wanted - int(wanted) else 0)
					for i in count:
						var d := (chunk + rng.randf()) * CHUNK
						var x: float = side * rng.randf_range(spec["x"][0], spec["x"][1])
						var h: float = rng.randf_range(spec["height"][0], spec["height"][1])
						var yaw := rng.randf() * TAU
						var mesh: ArrayMesh = meshes[rng.randi() % meshes.size()]
						# A little jitter mixes the two biomes at a border.
						if _biome_at(regions, d + rng.randf_range(-20.0, 20.0)) != biome:
							continue
						var box := mesh.get_aabb()
						var s := h / maxf(box.size.y, 0.001)
						var basis := Basis(Vector3.UP, yaw).scaled(Vector3(s, s, s))
						var origin := Vector3(x, GROUND_Y - box.position.y * s, -d)
						var key := [mesh, float(spec.get("range", DEFAULT_RANGE)), spec.get("color")]
						if not buckets.has(key):
							buckets[key] = []
						buckets[key].append(Transform3D(basis, origin))
		for key in buckets:
			_add_multimesh(key[0], key[1], key[2], buckets[key], -(chunk + 0.5) * CHUNK)

func _add_multimesh(mesh: ArrayMesh, view_range: float, color: Variant, transforms: Array, centre_z: float) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		var t: Transform3D = transforms[i]
		t.origin.z -= centre_z
		mm.set_instance_transform(i, t)
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.position.z = centre_z
	node.visibility_range_end = view_range
	if color != null:
		node.material_override = _flat_material(color)
	# Small clutter casts no shadow; it costs a lot and can barely be seen.
	if view_range < DEFAULT_RANGE or mesh.get_meta("distant", false):
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	instance_count += transforms.size()

func _flat_material(color: Color) -> StandardMaterial3D:
	if not _flat_materials.has(color):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.roughness = 1.0
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_flat_materials[color] = mat
	return _flat_materials[color]

# --- models ----------------------------------------------------------------------

func get_prop_meshes(key: String) -> Array:
	return _get_meshes(key)

func _get_meshes(key: String) -> Array:
	if _meshes.has(key):
		return _meshes[key]
	var out: Array = []
	var packed := load(PROPS_DIR + String(MODELS[key])) as PackedScene
	if packed != null:
		var root := packed.instantiate()
		var parts: Array = []      # [MeshInstance3D, Transform3D]
		_collect(root, Transform3D.IDENTITY, parts)
		if SPLIT.has(key):
			for part in parts:
				out.append(_merge([part]))
		elif not parts.is_empty():
			out.append(_merge(parts))
		root.free()
		if key == "mountain":
			for mesh in out:
				(mesh as ArrayMesh).set_meta("distant", true)
	else:
		push_warning("Scenery: cannot load model '%s'" % key)
	_meshes[key] = out
	return out

func _collect(node: Node, parent: Transform3D, out: Array) -> void:
	var xform := parent
	if node is Node3D:
		xform = parent * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		out.append([node, xform])
	for child in node.get_children():
		_collect(child, xform, out)

## Bake a model's parts into one mesh (one surface per material), centred on
## its own footprint so it rotates about its middle.
func _merge(parts: Array) -> ArrayMesh:
	var bounds := AABB()
	var first := true
	for part in parts:
		var box: AABB = part[1] * (part[0] as MeshInstance3D).mesh.get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
	var centre := bounds.get_center()
	var recentre := Transform3D(Basis.IDENTITY, Vector3(-centre.x, -bounds.position.y, -centre.z))
	var tools: Dictionary = {}   # material -> SurfaceTool
	for part in parts:
		var mi := part[0] as MeshInstance3D
		for s in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(s)
			if not tools.has(mat):
				tools[mat] = SurfaceTool.new()
			(tools[mat] as SurfaceTool).append_from(mi.mesh, s, recentre * (part[1] as Transform3D))
	var importer := ImporterMesh.new()
	for mat in tools:
		var st: SurfaceTool = tools[mat]
		importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays(), [], {}, mat)
	importer.generate_lods(60.0, 25.0, [])
	return importer.get_mesh()
