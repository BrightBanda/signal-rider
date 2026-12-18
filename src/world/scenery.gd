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

## per_100m is per side; x is the distance from the road centre in metres.
## Models are the hand-built low-poly props in lowpoly_props.gd.
const BIOMES := {
	"savanna": {
		"ground": Color(0.8, 0.64, 0.34),
		"props": [
			{"model": "kerb", "per_100m": 40.0, "x": [6.3, 7.1], "height": [0.25, 0.5], "range": 100.0},
			{"model": "grass_savanna", "per_100m": 40.0, "x": [7.5, 26.0], "height": [0.4, 0.9], "range": 100.0},
			{"model": "acacia", "per_100m": 3.0, "x": [11.0, 55.0], "height": [4.0, 7.0]},
			{"model": "baobab", "per_100m": 0.6, "x": [16.0, 50.0], "height": [7.0, 10.0]},
			{"model": "dead_tree", "per_100m": 0.8, "x": [10.0, 40.0], "height": [3.0, 5.0]},
			{"model": "rock", "per_100m": 3.0, "x": [8.0, 30.0], "height": [0.4, 1.3], "range": 140.0},
			{"model": "mountain", "per_100m": 0.5, "x": [170.0, 260.0], "height": [30.0, 55.0]},
		],
	},
	"forest": {
		"ground": Color(0.3, 0.46, 0.2),
		"props": [
			{"model": "kerb", "per_100m": 40.0, "x": [6.3, 7.1], "height": [0.25, 0.5], "range": 100.0},
			{"model": "grass_forest", "per_100m": 40.0, "x": [7.5, 18.0], "height": [0.45, 1.0], "range": 100.0},
			{"model": "pine", "per_100m": 11.0, "x": [10.0, 45.0], "height": [6.0, 11.0]},
			{"model": "round_tree", "per_100m": 9.0, "x": [8.5, 30.0], "height": [3.0, 5.0]},
			{"model": "pebbles", "per_100m": 4.0, "x": [7.0, 12.0], "height": [0.2, 0.4], "range": 80.0},
			{"model": "mountain", "per_100m": 0.4, "x": [180.0, 260.0], "height": [40.0, 60.0]},
		],
	},
	"mountain": {
		"ground": Color(0.52, 0.45, 0.38),
		"props": [
			{"model": "kerb", "per_100m": 40.0, "x": [6.3, 7.1], "height": [0.25, 0.5], "range": 100.0},
			{"model": "grass_mountain", "per_100m": 14.0, "x": [7.5, 20.0], "height": [0.35, 0.7], "range": 100.0},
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

const ROW: float = 8.0                # terrain row length in metres
## Terrain columns (x, metres from the road centre): fine near the road, wide
## far away where the hills are.
const COLUMNS: Array[float] = [-300.0, -220.0, -160.0, -120.0, -90.0, -68.0, -52.0, -40.0, -30.0, -22.0, -16.0, -11.5, -8.0, -5.0,
		5.0, 8.0, 11.5, 16.0, 22.0, 30.0, 40.0, 52.0, 68.0, 90.0, 120.0, 160.0, 220.0, 300.0]

var _ground_mat: ShaderMaterial = null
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
	LowPolyProps.set_tint(tint)
	if _ground_mat != null:
		_ground_mat.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))

## 0 = natural colours, 1 = neon silhouettes (trees, rocks, hills, ground).
func set_style(neon: float) -> void:
	LowPolyProps.set_style(neon)
	if _ground_mat != null:
		_ground_mat.set_shader_parameter("neon", neon)

## Ground height beside the road: flat near it, rolling hills far away. The
## same function places the props, so nothing floats or sinks.
static func terrain_height(x: float, z: float) -> float:
	var ax := absf(x)
	if ax < 10.0:
		return 0.0
	var near := smoothstep(10.0, 38.0, ax) * 0.7 * _vnoise(x * 0.09, z * 0.09)
	var far := smoothstep(60.0, 200.0, ax) * 11.0 * (0.35 + 0.65 * _vnoise(x * 0.012 + 7.0, z * 0.016))
	return near + far

static func _vnoise(x: float, y: float) -> float:
	var ix := floorf(x)
	var iy := floorf(y)
	var fx := x - ix
	var fy := y - iy
	fx = fx * fx * (3.0 - 2.0 * fx)
	fy = fy * fy * (3.0 - 2.0 * fy)
	var a := _h2(ix, iy)
	var b := _h2(ix + 1.0, iy)
	var c := _h2(ix, iy + 1.0)
	var d := _h2(ix + 1.0, iy + 1.0)
	return lerpf(lerpf(a, b, fx), lerpf(c, d, fx), fy)

static func _h2(x: float, y: float) -> float:
	return float(hash(Vector2i(int(x), int(y))) % 10000) / 10000.0

func _build_ground(regions: Array, track_length: float) -> void:
	_ground_mat = LowPolyProps.new_material()
	_ground_mat.set_shader_parameter("rim_amount", 0.0)
	_ground_mat.set_shader_parameter("sil_color", Vector3(0.14, 0.05, 0.2))
	_ground_mat.set_shader_parameter("sil_amount", 0.9)
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var z_first := -(track_length + AHEAD + 100.0)
	var z_last := BEHIND + 100.0
	var rows := int(ceil((z_last - z_first) / ROW))
	var rows_per_piece := 50
	var row := 0
	while row < rows:
		var count := mini(rows_per_piece, rows - row)
		var v := PackedVector3Array()
		var c := PackedColorArray()
		var n := PackedVector3Array()
		for r in range(row, row + count):
			var z0 := z_first + r * ROW
			var z1 := z0 + ROW
			var col_base := _ground_color(regions, -(z0 + z1) * 0.5)
			for i in COLUMNS.size() - 1:
				var x0 := COLUMNS[i]
				var x1 := COLUMNS[i + 1]
				if x0 < 0.0 and x1 > 0.0:
					continue
				var p00 := Vector3(x0, GROUND_Y + terrain_height(x0, z0), z0)
				var p10 := Vector3(x1, GROUND_Y + terrain_height(x1, z0), z0)
				var p01 := Vector3(x0, GROUND_Y + terrain_height(x0, z1), z1)
				var p11 := Vector3(x1, GROUND_Y + terrain_height(x1, z1), z1)
				# Alternate the split so facets do not all lean one way.
				var flip := (r + i) % 2 == 0
				var tris: Array = [[p00, p01, p11], [p00, p11, p10]] if flip else [[p00, p01, p10], [p10, p01, p11]]
				for t in tris:
					var k := 1.0 + rng.randf_range(-0.09, 0.09)
					var col := Color(col_base.r * k, col_base.g * k, col_base.b * k)
					# Higher ground goes a little paler, like dry hills.
					var h: float = ((t[0] as Vector3).y + (t[1] as Vector3).y + (t[2] as Vector3).y) / 3.0 - GROUND_Y
					col = col.lerp(Color(0.8, 0.72, 0.65), clampf(h / 40.0, 0.0, 0.35))
					var nrm: Vector3 = ((t[1] as Vector3) - (t[0] as Vector3)).cross((t[2] as Vector3) - (t[0] as Vector3)).normalized()
					if nrm.y < 0.0:
						nrm = -nrm
					for p in t:
						v.append(p)
						c.append(col)
						n.append(nrm)
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = v
		arrays[Mesh.ARRAY_NORMAL] = n
		arrays[Mesh.ARRAY_COLOR] = c
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var piece := MeshInstance3D.new()
		piece.name = "Ground%d" % (row / rows_per_piece)
		piece.mesh = mesh
		piece.material_override = _ground_mat
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(piece)
		row += count

## Ground colour at a distance along the track, blending between regions.
func _ground_color(regions: Array, distance: float) -> Color:
	var col: Color = BIOMES[regions[0]["biome"]]["ground"]
	for i in range(1, regions.size()):
		var t := smoothstep(-0.5, 0.5, (distance - float(regions[i]["distance"])) / 60.0)
		col = col.lerp(BIOMES[regions[i]["biome"]]["ground"], t)
	return col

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
		var buckets: Dictionary = {}   # [mesh, range] -> Array[Transform3D]
		# Every biome is scattered over the whole chunk and each prop is kept
		# only where its own biome is, so borders can fall anywhere.
		for biome in BIOMES:
			for spec in BIOMES[biome]["props"]:
				var meshes: Array = LowPolyProps.variants(spec["model"])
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
						var origin := Vector3(x, GROUND_Y + terrain_height(x, -d) - box.position.y * s, -d)
						var key := [mesh, float(spec.get("range", DEFAULT_RANGE))]
						if not buckets.has(key):
							buckets[key] = []
						buckets[key].append(Transform3D(basis, origin))
		for key in buckets:
			_add_multimesh(key[0], key[1], buckets[key], -(chunk + 0.5) * CHUNK)

func _add_multimesh(mesh: ArrayMesh, view_range: float, transforms: Array, centre_z: float) -> void:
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
	# Small clutter casts no shadow; it costs a lot and can barely be seen.
	if view_range < DEFAULT_RANGE or mesh.get_meta("distant", false):
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	instance_count += transforms.size()

# --- models ----------------------------------------------------------------------

func get_prop_meshes(key: String) -> Array:
	return LowPolyProps.variants(key)
