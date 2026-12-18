extends Control

# Signal Rider — small decorative status/social-style icon row for footers.

@export var tint: Color = Color(1.0, 0.78, 0.42, 0.86)
@export var spacing: float = 11.0

var _time: float = 0.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(126.0, 24.0)
	set_process(true)

func _process(delta: float) -> void:
	_time += delta
	queue_redraw()

func _draw() -> void:
	var r := minf(size.y * 0.42, 10.0)
	var cy := size.y * 0.5
	var x := r + 2.0

	# Orb / signal icon.
	draw_arc(Vector2(x, cy), r, 0.0, TAU, 24, tint, 1.6, true)
	draw_circle(Vector2(x, cy), r * 0.32, tint)
	x += r * 2.0 + spacing

	# Live waveform icon.
	for i in 4:
		var bh := r * (0.35 + 0.55 * (0.5 + 0.5 * sin(_time * 3.4 + float(i) * 1.3)))
		var bx := x - r * 0.8 + float(i) * (r * 1.6 / 3.0)
		draw_line(Vector2(bx, cy - bh), Vector2(bx, cy + bh), tint, 2.0, true)
	x += r * 2.0 + spacing

	# Broadcast arcs.
	var origin := Vector2(x - r * 0.6, cy)
	draw_circle(origin, 2.0, tint)
	draw_arc(origin, r * 0.72, -0.95, 0.95, 12, tint, 1.6, true)
	draw_arc(origin, r * 1.22, -0.85, 0.85, 16, Color(tint.r, tint.g, tint.b, tint.a * 0.55), 1.6, true)
	x += r * 2.0 + spacing

	# Kente diamond.
	var diamond := PackedVector2Array([
		Vector2(x, cy - r), Vector2(x + r, cy), Vector2(x, cy + r),
		Vector2(x - r, cy), Vector2(x, cy - r),
	])
	draw_polyline(diamond, tint, 1.6, true)
	draw_circle(Vector2(x, cy), maxf(1.5, r * 0.26), Color(0.28, 0.88, 1.0, 0.88))
