class_name LowPolyProps
extends RefCounted

# ---------------------------------------------------------------------------
# Signal Rider — hand-built low-poly scenery models
# ---------------------------------------------------------------------------
# Every prop is a few dozen flat-coloured triangles built here in code, so the
# whole world shares one style and one material (lowpoly_prop.gdshader) that
# the environment can restyle - in neon looks they turn into dark silhouettes
# with a glowing rim. Models stand on y = 0 and are centred on x/z.
#
# To change a model, edit its function below. To add one, write a function that
# returns a Builder's mesh and add it to MODELS.
# ---------------------------------------------------------------------------

const MODELS: Array[String] = [
	"acacia", "baobab", "round_tree", "pine", "dead_tree",
	"grass_savanna", "grass_forest", "grass_mountain",
	"rock", "boulder", "pebbles", "kerb", "mountain",
]
const VARIANTS: int = 3

static var _material: ShaderMaterial = null
static var _cache: Dictionary = {}

static func material() -> ShaderMaterial:
	if _material == null:
		_material = new_material()
	return _material

static func new_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://src/world/lowpoly_prop.gdshader")
	return m

## 0 = natural colours, 1 = neon silhouettes.
static func set_style(neon: float) -> void:
	material().set_shader_parameter("neon", neon)

static func set_tint(tint: Color) -> void:
	material().set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))

static func has_model(key: String) -> bool:
	return MODELS.has(key)

## A few variants of a model (cached).
static func variants(key: String) -> Array:
	if _cache.has(key):
		return _cache[key]
	var out: Array = []
	if MODELS.has(key):
		for i in VARIANTS:
			var rng := RandomNumberGenerator.new()
			rng.seed = hash([key, i])
			var mesh: ArrayMesh = _make(key, rng)
			mesh.surface_set_material(0, material())
			if key == "mountain":
				mesh.set_meta("distant", true)
			out.append(mesh)
	_cache[key] = out
	return out

static func _make(key: String, rng: RandomNumberGenerator) -> ArrayMesh:
	match key:
		"acacia": return _make_acacia(rng)
		"baobab": return _make_baobab(rng)
		"round_tree": return _make_round_tree(rng)
		"pine": return _make_pine(rng)
		"dead_tree": return _make_dead_tree(rng)
		"grass_savanna": return _make_grass_savanna(rng)
		"grass_forest": return _make_grass_forest(rng)
		"grass_mountain": return _make_grass_mountain(rng)
		"rock": return _make_rock(rng)
		"boulder": return _make_boulder(rng)
		"pebbles": return _make_pebbles(rng)
		"kerb": return _make_kerb(rng)
		_: return _make_mountain(rng)

# ---------------------------------------------------------------------------
# Mesh builder
# ---------------------------------------------------------------------------

class Builder:
	var v := PackedVector3Array()
	var c := PackedColorArray()
	var n := PackedVector3Array()
	var rng: RandomNumberGenerator

	func _init(p_rng: RandomNumberGenerator) -> void:
		rng = p_rng

	## One flat triangle, wound so it faces away from `inside`.
	func tri(a: Vector3, b: Vector3, d: Vector3, col: Color, inside: Vector3) -> void:
		var nrm := (b - a).cross(d - a)
		if nrm.dot((a + b + d) / 3.0 - inside) > 0.0:
			var t := b
			b = d
			d = t
			nrm = -nrm
		var out_n := (-nrm).normalized()
		for p in [a, b, d]:
			v.append(p)
			c.append(col)
			n.append(out_n)

	func shade(col: Color, amount: float = 0.07) -> Color:
		var k := 1.0 + rng.randf_range(-amount, amount)
		return Color(col.r * k, col.g * k, col.b * k)

	## A tapered tube from `base` along `axis`. Closed at the top if r1 > 0.
	func frustum(base: Vector3, axis: Vector3, r0: float, r1: float, sides: int, col0: Color, col1: Color) -> Vector3:
		var up := axis.normalized()
		var u := up.cross(Vector3.RIGHT if absf(up.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD).normalized()
		var w := up.cross(u)
		var top := base + axis
		var inside := base + axis * 0.5
		var spin := rng.randf() * TAU
		for i in sides:
			var a0 := spin + TAU * float(i) / sides
			var a1 := spin + TAU * float(i + 1) / sides
			var d0 := u * cos(a0) + w * sin(a0)
			var d1 := u * cos(a1) + w * sin(a1)
			var b0 := base + d0 * r0
			var b1 := base + d1 * r0
			var t0 := top + d0 * r1
			var t1 := top + d1 * r1
			var col := shade(col0.lerp(col1, 0.5))
			tri(b0, b1, t1, col, inside)
			if r1 > 0.001:
				tri(b0, t1, t0, col, inside)
				tri(top, t0, t1, shade(col1), inside)
		return top

	## A lumpy low-poly ball (icosphere) squashed by `radii`.
	func blob(centre: Vector3, radii: Vector3, subdiv: int, lumps: float, col_low: Color, col_high: Color, flat_bottom: bool = false) -> void:
		var tris := LowPolyProps._ico(subdiv)
		var jitter := {}
		for t in tris:
			var pts: Array = []
			for p in t:
				var key := Vector3i(roundi(p.x * 500.0), roundi(p.y * 500.0), roundi(p.z * 500.0))
				if not jitter.has(key):
					jitter[key] = 1.0 + rng.randf_range(-lumps, lumps)
				var q: Vector3 = p * float(jitter[key])
				q = Vector3(q.x * radii.x, q.y * radii.y, q.z * radii.z)
				if flat_bottom:
					q.y = maxf(q.y, -radii.y * 0.55)
				pts.append(centre + q)
			var mid: Vector3 = (pts[0] + pts[1] + pts[2]) / 3.0
			var k := clampf((mid.y - centre.y) / maxf(radii.y, 0.001) * 0.5 + 0.5, 0.0, 1.0)
			tri(pts[0], pts[1], pts[2], shade(col_low.lerp(col_high, k)), centre)

	## A jagged peak: rings of jittered points narrowing to an apex.
	func peak(centre: Vector3, r: float, h: float, sides: int, col_low: Color, col_high: Color) -> void:
		var rings := [[1.0, 0.0], [0.62, 0.5], [0.3, 0.82]]
		var spin := rng.randf() * TAU
		var layers: Array = []
		for ring in rings:
			var pts: Array = []
			for i in sides:
				var a := spin + TAU * float(i) / sides
				var rr: float = r * float(ring[0]) * (1.0 + rng.randf_range(-0.22, 0.22))
				pts.append(centre + Vector3(cos(a) * rr, h * float(ring[1]) * (1.0 + rng.randf_range(-0.08, 0.08)), sin(a) * rr))
			layers.append(pts)
		var apex := centre + Vector3(rng.randf_range(-0.1, 0.1) * r, h, rng.randf_range(-0.1, 0.1) * r)
		var inside := centre + Vector3(0, h * 0.4, 0)
		for l in layers.size():
			var k := float(l) / float(layers.size())
			var col := col_low.lerp(col_high, k)
			var cur: Array = layers[l]
			for i in sides:
				var j := (i + 1) % sides
				if l + 1 < layers.size():
					var nxt: Array = layers[l + 1]
					tri(cur[i], cur[j], nxt[j], shade(col), inside)
					tri(cur[i], nxt[j], nxt[i], shade(col), inside)
				else:
					tri(cur[i], cur[j], apex, shade(col_high), inside)

	func blade(base: Vector3, lean: Vector3, height: float, width: float, col: Color) -> void:
		var tip := base + lean + Vector3(0, height, 0)
		var side := Vector3(lean.z, 0, -lean.x).normalized() * width if lean.length() > 0.001 else Vector3(width, 0, 0)
		var a := base - side
		var b := base + side
		v.append_array(PackedVector3Array([a, b, tip]))
		var nrm := (b - a).cross(tip - a).normalized()
		for i in 3:
			n.append(nrm)
		c.append_array(PackedColorArray([col.darkened(0.25), col.darkened(0.25), col.lightened(0.15)]))

	func build() -> ArrayMesh:
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = v
		arrays[Mesh.ARRAY_NORMAL] = n
		arrays[Mesh.ARRAY_COLOR] = c
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return mesh

static func _ico(subdiv: int) -> Array:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var p: Array = [
		Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1),
	]
	for i in p.size():
		p[i] = (p[i] as Vector3).normalized()
	var faces: Array = [
		[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11],
		[1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8],
		[3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9],
		[4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1],
	]
	var tris: Array = []
	for f in faces:
		tris.append([p[f[0]], p[f[1]], p[f[2]]])
	for s in subdiv:
		var next: Array = []
		for tr in tris:
			var a: Vector3 = tr[0]
			var b: Vector3 = tr[1]
			var c: Vector3 = tr[2]
			var ab := ((a + b) * 0.5).normalized()
			var bc := ((b + c) * 0.5).normalized()
			var ca := ((c + a) * 0.5).normalized()
			next.append([a, ab, ca])
			next.append([b, bc, ab])
			next.append([c, ca, bc])
			next.append([ab, bc, ca])
		tris = next
	return tris

# ---------------------------------------------------------------------------
# Models
# ---------------------------------------------------------------------------

const BARK := Color(0.42, 0.31, 0.22)
const BARK_DARK := Color(0.3, 0.22, 0.16)
const ROCK_LOW := Color(0.46, 0.38, 0.34)
const ROCK_HIGH := Color(0.66, 0.57, 0.5)

static func _make_acacia(rng: RandomNumberGenerator) -> ArrayMesh:
	var b := Builder.new(rng)
	var lean := Vector3(rng.randf_range(-0.35, 0.35), 0, rng.randf_range(-0.35, 0.35))
	var top := b.frustum(Vector3.ZERO, Vector3(0, 3.0, 0) + lean, 0.26, 0.15, 5, BARK_DARK, BARK)
	# Two arms reach out to a flat, wide crown - the classic savanna silhouette.
	for side in [-1.0, 1.0]:
		var arm := Vector3(side * rng.randf_range(0.9, 1.4), rng.randf_range(0.7, 1.0), rng.randf_range(-0.4, 0.4))
		b.frustum(top - Vector3(0, 0.5, 0), arm, 0.13, 0.07, 4, BARK, BARK)
	var crown := top + Vector3(0, 0.55, 0)
	b.blob(crown, Vector3(2.7, 0.5, 2.3), 1, 0.1, Color(0.3, 0.38, 0.13), Color(0.5, 0.55, 0.2))
	b.blob(crown + Vector3(rng.randf_range(-1.3, -0.8), -0.15, 0.4), Vector3(1.4, 0.4, 1.3), 0, 0.12, Color(0.28, 0.36, 0.12), Color(0.46, 0.52, 0.18))
	b.blob(crown + Vector3(rng.randf_range(0.8, 1.3), -0.1, -0.3), Vector3(1.5, 0.42, 1.4), 0, 0.12, Color(0.28, 0.36, 0.12), Color(0.48, 0.53, 0.19))
	return b.build()

static func _make_baobab(rng: RandomNumberGenerator) -> ArrayMesh:
	var b := Builder.new(rng)
	var mid := b.frustum(Vector3.ZERO, Vector3(0, 1.8, 0), 1.15, 0.85, 7, Color(0.45, 0.38, 0.32), Color(0.52, 0.44, 0.37))
	var top := b.frustum(mid, Vector3(0, 2.0, 0), 0.85, 0.65, 7, Color(0.52, 0.44, 0.37), Color(0.5, 0.42, 0.35))
	for i in 5:
		var a := TAU * float(i) / 5.0 + rng.randf() * 0.5
		var arm := Vector3(cos(a) * 1.2, rng.randf_range(0.9, 1.4), sin(a) * 1.2)
		var tip := b.frustum(top - Vector3(0, 0.2, 0), arm, 0.22, 0.1, 4, BARK, BARK)
		b.blob(tip + Vector3(0, 0.15, 0), Vector3(0.95, 0.5, 0.95), 0, 0.15, Color(0.3, 0.4, 0.14), Color(0.48, 0.56, 0.2))
	return b.build()

static func _make_round_tree(rng: RandomNumberGenerator) -> ArrayMesh:
	var b := Builder.new(rng)
	var top := b.frustum(Vector3.ZERO, Vector3(0, 1.6, 0), 0.28, 0.2, 5, BARK_DARK, BARK)
	b.blob(top + Vector3(0, 1.1, 0), Vector3(1.55, 1.35, 1.55), 1, 0.12, Color(0.18, 0.36, 0.14), Color(0.38, 0.58, 0.24))
	return b.build()

static func _make_pine(rng: RandomNumberGenerator) -> ArrayMesh:
	var b := Builder.new(rng)
	var top := b.frustum(Vector3.ZERO, Vector3(0, 1.0, 0), 0.22, 0.18, 5, BARK_DARK, BARK)
	var y := 0.7
	for layer in 3:
		var r := 1.6 - 0.38 * layer
		var base := Vector3(0, y, 0)
		b.frustum(base, Vector3(0, 1.9 - 0.2 * layer, 0), r, 0.0, 6, Color(0.1, 0.27, 0.16), Color(0.2, 0.42, 0.24))
		y += 1.2
	return b.build()

static func _make_dead_tree(rng: RandomNumberGenerator) -> ArrayMesh:
	var b := Builder.new(rng)
	var top := b.frustum(Vector3.ZERO, Vector3(rng.randf_range(-0.2, 0.2), 3.0, 0), 0.22, 0.08, 5, Color(0.36, 0.3, 0.27), Color(0.5, 0.44, 0.4))
	for i in 3:
		var a := rng.randf() * TAU
		var from := Vector3(0, rng.randf_range(1.2, 2.4), 0)
		b.frustum(from, Vector3(cos(a) * 1.0, rng.randf_range(0.6, 1.1), sin(a) * 1.0), 0.1, 0.03, 4, Color(0.4, 0.34, 0.3), Color(0.5, 0.44, 0.4))
	return b.build()

static func _grass(rng: RandomNumberGenerator, col: Color) -> ArrayMesh:
	var b := Builder.new(rng)
	for i in 7:
		var a := rng.randf() * TAU
		var r := rng.randf_range(0.0, 0.25)
		var lean := Vector3(cos(a), 0, sin(a)) * rng.randf_range(0.12, 0.35)
		b.blade(Vector3(cos(a) * r, 0, sin(a) * r), lean, rng.randf_range(0.7, 1.2), 0.07, b.shade(col, 0.12))
	return b.build()

static func _make_grass_savanna(rng: RandomNumberGenerator) -> ArrayMesh:
	return _grass(rng, Color(0.82, 0.68, 0.3))

static func _make_grass_forest(rng: RandomNumberGenerator) -> ArrayMesh:
	return _grass(rng, Color(0.3, 0.52, 0.2))

static func _make_grass_mountain(rng: RandomNumberGenerator) -> ArrayMesh:
	return _grass(rng, Color(0.6, 0.56, 0.32))

static func _rock(rng: RandomNumberGenerator, radii: Vector3, subdiv: int) -> ArrayMesh:
	var b := Builder.new(rng)
	b.blob(Vector3(0, radii.y * 0.55, 0), radii, subdiv, 0.2, ROCK_LOW, ROCK_HIGH, true)
	var mesh := b.build()
	return mesh

static func _make_rock(rng: RandomNumberGenerator) -> ArrayMesh:
	return _rock(rng, Vector3(0.75, 0.55, 0.65) * rng.randf_range(0.9, 1.15), 1)

static func _make_boulder(rng: RandomNumberGenerator) -> ArrayMesh:
	return _rock(rng, Vector3(1.0, 0.8, 0.9) * rng.randf_range(0.9, 1.1), 1)

static func _make_kerb(rng: RandomNumberGenerator) -> ArrayMesh:
	return _rock(rng, Vector3(0.6, 0.38, 0.5) * rng.randf_range(0.85, 1.2), 0)

static func _make_pebbles(rng: RandomNumberGenerator) -> ArrayMesh:
	var b := Builder.new(rng)
	for i in 3:
		var at := Vector3(rng.randf_range(-0.6, 0.6), 0, rng.randf_range(-0.6, 0.6))
		var r := rng.randf_range(0.18, 0.34)
		b.blob(at + Vector3(0, r * 0.3, 0), Vector3(r, r * 0.6, r * 0.9), 0, 0.18, ROCK_LOW, ROCK_HIGH, true)
	return b.build()

static func _make_mountain(rng: RandomNumberGenerator) -> ArrayMesh:
	var b := Builder.new(rng)
	var low := Color(0.4, 0.32, 0.38)
	var high := Color(0.62, 0.52, 0.5)
	b.peak(Vector3.ZERO, 1.0, 0.7, 7, low, high)
	b.peak(Vector3(rng.randf_range(0.7, 1.0), 0, rng.randf_range(-0.3, 0.3)), 0.7, 0.45, 6, low, high)
	b.peak(Vector3(rng.randf_range(-1.0, -0.7), 0, rng.randf_range(-0.3, 0.3)), 0.65, 0.4, 6, low, high)
	return b.build()
