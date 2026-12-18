extends Control

# Signal Rider — main menu foreground silhouettes.
# Drawn in a 1600x900 design space on top of the sunset shader so the
# acacia, cyclist, birds, grass and drifting embers stay crisp at any size.

const DESIGN := Vector2(1600.0, 900.0)
const INK := Color(0.055, 0.018, 0.10)
const INK_SOFT := Color(0.10, 0.032, 0.16)
const RIM_GOLD := Color(1.0, 0.70, 0.30)
const CYAN := Color(0.22, 0.90, 1.0)
const MAGENTA := Color(1.0, 0.22, 0.64)

var _time: float = 0.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)

func _process(delta: float) -> void:
	_time += delta
	queue_redraw()

func _draw() -> void:
	var sx := size.x / DESIGN.x
	var sy := size.y / DESIGN.y
	# Mirror the composition horizontally: the menu sits on the left, so the
	# acacia, sun and cyclist are framed on the right.
	draw_set_transform(Vector2(size.x, 0.0), 0.0, Vector2(-sx, sy))

	_draw_sky_details()
	_draw_far_acacias()
	_draw_dust_back()
	_draw_main_acacia(Vector2(175.0, 815.0), 1.0, 0.0)
	_draw_cyclist(Vector2(560.0, 730.0 - 1.5 * absf(sin(_time * 2.1))), 0.98)
	_draw_grass()
	_draw_dust_front()

# ---------------------------------------------------------------------------

func _draw_sky_details() -> void:
	# Wind streaks drifting across the upper sky.
	for i in 4:
		var speed := 22.0 + float(i) * 7.0
		var y := 150.0 + float(i) * 52.0
		var x := fposmod(_time * speed + float(i) * 340.0, 1250.0) - 140.0
		var col := Color(1.0, 0.85, 0.72, 0.10 - float(i) * 0.015)
		var pts := PackedVector2Array([
			Vector2(x, y),
			Vector2(x + 90.0, y - 5.0),
			Vector2(x + 210.0, y + 2.0),
			Vector2(x + 280.0, y - 3.0),
		])
		draw_polyline(pts, col, 2.5, true)

	# Small flock of birds near the horizon light.
	var birds := [
		Vector2(748.0, 238.0), Vector2(782.0, 218.0), Vector2(812.0, 246.0),
		Vector2(842.0, 226.0), Vector2(702.0, 268.0),
	]
	for i in birds.size():
		var p: Vector2 = birds[i]
		p.x += sin(_time * 0.18 + float(i)) * 10.0
		var flap := sin(_time * 2.4 + float(i) * 1.3) * 3.0
		var span := 13.0 - float(i) * 0.8
		var wing := PackedVector2Array([
			p + Vector2(-span, -2.0 + flap),
			p + Vector2(-span * 0.35, 2.0),
			p + Vector2(0.0, 5.0 + flap * 0.4),
			p + Vector2(span * 0.35, 2.0),
			p + Vector2(span, -2.0 + flap),
		])
		draw_polyline(wing, Color(0.10, 0.03, 0.16, 0.95), 3.0, true)

func _draw_far_acacias() -> void:
	# Tiny acacias along the horizon line.
	_draw_acacia_silhouette(Vector2(818.0, 582.0), 0.46, INK_SOFT)
	_draw_acacia_silhouette(Vector2(902.0, 588.0), 0.34, INK_SOFT)
	_draw_acacia_silhouette(Vector2(688.0, 576.0), 0.28, INK_SOFT)

func _draw_main_acacia(base: Vector2, scale_k: float, sway: float) -> void:
	var dark := INK
	var rim := Color(0.28, 0.075, 0.26)
	# Trunk: tapered curved silhouette.
	var p0 := base + Vector2(-26.0, 0.0) * scale_k
	var p1 := base + Vector2(20.0, 0.0) * scale_k
	var p2 := base + Vector2(52.0, -150.0) * scale_k
	var p3 := base + Vector2(62.0, -332.0) * scale_k
	var p4 := base + Vector2(44.0, -455.0) * scale_k
	var p5 := base + Vector2(28.0, -560.0) * scale_k
	var trunk := PackedVector2Array([
		p0, Vector2(base.x - 2.0, base.y - 160.0), Vector2(base.x + 26.0, base.y - 340.0),
		p4, p5, Vector2(p5.x + 18.0, p5.y + 14.0), Vector2(base.x + 52.0, base.y - 350.0),
		Vector2(base.x + 26.0, base.y - 170.0), p1 + Vector2(14.0, 0.0),
	])
	draw_colored_polygon(trunk, dark)

	# Main branches reaching out to the flat canopy.
	var branches := [
		[Vector2(base.x + 50.0, base.y - 360.0), Vector2(base.x + 6.0, base.y - 458.0), 22.0],
		[Vector2(base.x + 48.0, base.y - 372.0), Vector2(base.x + 148.0, base.y - 470.0), 20.0],
		[Vector2(base.x + 44.0, base.y - 400.0), Vector2(base.x + 230.0, base.y - 462.0), 15.0],
		[Vector2(base.x + 36.0, base.y - 470.0), Vector2(base.x - 62.0, base.y - 530.0), 16.0],
		[Vector2(base.x + 40.0, base.y - 500.0), Vector2(base.x + 136.0, base.y - 548.0), 13.0],
		[Vector2(base.x + 32.0, base.y - 512.0), Vector2(base.x - 10.0, base.y - 574.0), 11.0],
	]
	for br in branches:
		var a: Vector2 = br[0]
		var b: Vector2 = br[1]
		var mid := (a + b) * 0.5 + Vector2(0.0, -18.0)
		draw_polyline(PackedVector2Array([a, mid, b]), dark, float(br[2]) * scale_k, true)
	# A few hanging twigs, kept short so they read as foliage under the crown.
	for i in 5:
		var tx := base.x + 4.0 + float(i) * 48.0
		var ty := base.y - 446.0 + absf(float(i) - 2.0) * 8.0
		draw_line(Vector2(tx, ty), Vector2(tx + 5.0, ty + 30.0 + float(i % 2) * 10.0), dark, 3.0, true)

	# Flat-topped canopy blobs.
	var blobs := [
		[Vector2(base.x + 85.0, base.y - 502.0), 132.0, 40.0],
		[Vector2(base.x - 22.0, base.y - 524.0), 96.0, 35.0],
		[Vector2(base.x + 190.0, base.y - 482.0), 108.0, 32.0],
		[Vector2(base.x + 120.0, base.y - 548.0), 78.0, 27.0],
		[Vector2(base.x + 235.0, base.y - 505.0), 56.0, 21.0],
		[Vector2(base.x + 26.0, base.y - 466.0), 86.0, 27.0],
		[Vector2(base.x + 158.0, base.y - 448.0), 76.0, 24.0],
	]
	# Sun-lit rim: slightly larger, warm plum layer behind the ink canopy.
	for blob in blobs:
		_draw_ellipse(blob[0] + Vector2(4.0, -4.0), (float(blob[1]) + 4.0) * scale_k, (float(blob[2]) + 4.0) * scale_k, rim, 30)
	for blob in blobs:
		_draw_ellipse(blob[0], float(blob[1]) * scale_k, float(blob[2]) * scale_k, dark, 32)

	# A few warm leaf-cluster glints along the canopy top.
	for i in 7:
		var gx := base.x - 40.0 + float(i) * 46.0
		var gy := base.y - 540.0 + absf(float(i) - 3.0) * 12.0
		draw_circle(Vector2(gx, gy), 7.0, Color(0.98, 0.55, 0.30, 0.20))
		draw_circle(Vector2(gx, gy - 4.0), 3.0, Color(1.0, 0.78, 0.38, 0.30))

func _draw_acacia_silhouette(base: Vector2, scale_k: float, color: Color) -> void:
	# Compact silhouette for distant trees.
	var h := 300.0 * scale_k
	draw_line(base, base + Vector2(-4.0 * scale_k, -h * 0.62), color, 9.0 * scale_k, true)
	draw_line(base + Vector2(-2.0 * scale_k, -h * 0.42), base + Vector2(-58.0 * scale_k, -h * 0.72), color, 6.0 * scale_k, true)
	draw_line(base + Vector2(-2.0 * scale_k, -h * 0.48), base + Vector2(52.0 * scale_k, -h * 0.76), color, 6.0 * scale_k, true)
	draw_line(base + Vector2(-2.0 * scale_k, -h * 0.58), base + Vector2(10.0 * scale_k, -h * 0.92), color, 5.0 * scale_k, true)
	_draw_ellipse(base + Vector2(-16.0 * scale_k, -h * 0.84), 108.0 * scale_k, 27.0 * scale_k, color, 22)
	_draw_ellipse(base + Vector2(34.0 * scale_k, -h * 0.90), 72.0 * scale_k, 21.0 * scale_k, color, 20)
	_draw_ellipse(base + Vector2(-64.0 * scale_k, -h * 0.78), 50.0 * scale_k, 17.0 * scale_k, color, 18)

func _draw_cyclist(base: Vector2, s: float) -> void:
	# Stylised cyclist silhouette riding toward the sunset, with a neon rim.
	var dark := Color(0.045, 0.015, 0.085)
	var tire := Color(0.035, 0.012, 0.07)
	var rear_hub := base + Vector2(-42.0, -28.0) * s
	var front_hub := base + Vector2(38.0, -28.0) * s
	var wheel_r := 28.0 * s

	# Neon motion streaks trailing behind the rear wheel.
	for i in 4:
		var y_off := -18.0 - float(i) * 16.0
		var length := 52.0 + float(i) * 18.0
		var phase := 0.55 + 0.45 * sin(_time * 3.0 + float(i) * 1.2)
		var col := CYAN if i % 2 == 0 else MAGENTA
		col.a = 0.24 * phase
		draw_line(base + Vector2(-64.0 - length, y_off), base + Vector2(-62.0, y_off), col, 3.0, true)

	# Wheels: dark rim with a warm sun-rim sliver.
	for hub in [rear_hub, front_hub]:
		draw_arc(hub, wheel_r, 0.0, TAU, 34, tire, 6.0 * s, true)
		draw_arc(hub, wheel_r - 2.0, -2.5, -0.9, 14, Color(1.0, 0.70, 0.30, 0.65), 2.2 * s, true)
		for sp in 6:
			var a := _time * 0.4 + float(sp) * TAU / 6.0
			draw_line(hub, hub + Vector2(cos(a), sin(a)) * (wheel_r - 4.0), Color(0.5, 0.42, 0.58, 0.45), 1.2, true)
		draw_circle(hub, 4.0 * s, dark)

	# Frame geometry.
	var seat_hub := base + Vector2(-16.0, -76.0) * s
	var crank := base + Vector2(-2.0, -30.0) * s
	var head_top := base + Vector2(27.0, -66.0) * s
	var bar := base + Vector2(42.0, -77.0) * s
	for seg in [
		[rear_hub, crank], [rear_hub, seat_hub], [seat_hub, crank],
		[crank, head_top], [seat_hub, head_top], [head_top, front_hub],
		[head_top, bar],
	]:
		draw_line(seg[0], seg[1], dark, 5.2 * s, true)

	# Rider: leaning into the ride.
	var hip := base + Vector2(-15.0, -82.0) * s
	var shoulder := base + Vector2(14.0, -116.0) * s
	var elbow := base + Vector2(31.0, -100.0) * s
	var hand := base + Vector2(42.0, -79.0) * s
	var knee := base + Vector2(2.0, -66.0) * s
	var foot := base + Vector2(-5.0, -40.0) * s
	# Rear leg first, slightly lighter.
	draw_polyline(PackedVector2Array([hip, hip + Vector2(10.0, 22.0) * s, foot + Vector2(8.0, -2.0) * s]), Color(0.08, 0.028, 0.13), 8.0 * s, true)
	# Torso and neck.
	draw_line(hip, shoulder, dark, 16.0 * s, true)
	draw_circle(shoulder, 9.0 * s, dark)
	# Front leg.
	draw_polyline(PackedVector2Array([hip, knee, foot]), dark, 8.5 * s, true)
	# Arm.
	draw_polyline(PackedVector2Array([shoulder, elbow, hand]), dark, 7.0 * s, true)
	# Head / helmet.
	var head := base + Vector2(27.0, -132.0) * s
	_draw_ellipse(head, 11.5 * s, 13.0 * s, dark, 16)
	draw_colored_polygon(PackedVector2Array([
		head + Vector2(-15.0, -3.0) * s,
		head + Vector2(10.0, -11.0) * s,
		head + Vector2(18.0, -2.0) * s,
		head + Vector2(-8.0, 2.0) * s,
	]), dark)

	# Neon rim light on the sun-facing edge.
	draw_polyline(PackedVector2Array([hip + Vector2(1.0, -8.0) * s, shoulder + Vector2(2.0, -7.0) * s]), Color(1.0, 0.55, 0.25, 0.65), 2.2 * s, true)
	draw_arc(head, 12.0 * s, -2.6, -0.4, 10, Color(1.0, 0.72, 0.34, 0.75), 2.0 * s, true)
	# Tail light: a small cyan beacon with a soft halo.
	var tail := base + Vector2(-42.0, -74.0) * s
	var pulse := 0.75 + 0.25 * sin(_time * 4.0)
	draw_circle(tail, 13.0 * s, Color(CYAN.r, CYAN.g, CYAN.b, 0.14 * pulse))
	draw_circle(tail, 4.0 * s, Color(0.55, 0.96, 1.0, 0.95))

func _draw_grass() -> void:
	# Deterministic blades in the foreground corners, leaving the road clear.
	var rng := RandomNumberGenerator.new()
	rng.seed = 90417
	for i in 46:
		var x := rng.randf_range(-20.0, 430.0)
		if i >= 34:
			x = rng.randf_range(700.0, 1120.0)
		var y := rng.randf_range(774.0, 916.0)
		var h := rng.randf_range(34.0, 94.0)
		var sway := sin(_time * 1.15 + x * 0.021) * (8.0 + h * 0.08)
		var mid := Vector2(x + sway * 0.4, y - h * 0.55)
		var tip := Vector2(x + sway, y - h)
		var col := Color(0.075, 0.025, 0.12) if i % 3 != 0 else Color(0.24, 0.085, 0.18)
		draw_polyline(PackedVector2Array([Vector2(x, y), mid, tip]), col, 4.2, true)
		if i % 6 == 0:
			draw_circle(tip, 3.2, Color(1.0, 0.68, 0.28, 0.55))
		elif i % 9 == 0:
			draw_circle(tip, 2.6, Color(0.33, 0.88, 1.0, 0.45))

func _draw_dust_back() -> void:
	for i in 26:
		var seed := float(i) * 17.37
		var bx := fposmod(seed * 53.3, 1080.0)
		var speed := 9.0 + fposmod(seed * 3.7, 14.0)
		var py := 740.0 - fposmod(_time * speed + seed * 31.0, 520.0)
		var px := bx + sin(_time * 0.45 + seed) * 26.0
		var a := 0.18 + 0.26 * (0.5 + 0.5 * sin(_time * 1.4 + seed * 2.0))
		var col := Color(1.0, 0.72, 0.36, a) if i % 4 != 0 else Color(0.32, 0.88, 1.0, a * 0.8)
		draw_circle(Vector2(px, py), 1.6 + fposmod(seed, 2.2), col)

func _draw_dust_front() -> void:
	for i in 12:
		var seed := 400.0 + float(i) * 23.91
		var bx := fposmod(seed * 37.7, 1020.0)
		var speed := 16.0 + fposmod(seed * 2.3, 16.0)
		var py := 800.0 - fposmod(_time * speed + seed * 27.0, 430.0)
		var px := bx + sin(_time * 0.6 + seed) * 34.0
		var a := 0.22 + 0.4 * (0.5 + 0.5 * sin(_time * 2.0 + seed))
		draw_circle(Vector2(px, py), 2.6 + fposmod(seed, 2.0), Color(1.0, 0.78, 0.42, a))

func _draw_ellipse(center: Vector2, rx: float, ry: float, color: Color, points: int = 24) -> void:
	var pts := PackedVector2Array()
	for i in points:
		var a := TAU * float(i) / float(points)
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	draw_colored_polygon(pts, color)
