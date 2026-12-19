extends Control

# ---------------------------------------------------------------------------
# Signal Rider — Loading Spinner
# ---------------------------------------------------------------------------
# Draws a rotating arc/circle that acts as a loading spinner.
# ---------------------------------------------------------------------------

@export var color: Color = Color(1.0, 0.76, 0.36, 0.95)  # gold
@export var thickness: float = 4.0
@export var arc_ratio: float = 0.35  # fraction of circle drawn

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _draw() -> void:
	var cx := size.x * 0.5
	var cy := size.y * 0.5
	var r: float = min(cx, cy) - thickness
	if r <= 0.0:
		return
	
	var start := -PI * 0.5
	var end := start + TAU * arc_ratio
	
	var points: Array[Vector2] = []
	var steps := 16
	for i in range(steps + 1):
		var t := float(i) / steps
		var ang := start + (end - start) * t
		points.append(Vector2(cx + cos(ang) * r, cy + sin(ang) * r))
	
	for i in range(points.size() - 1):
		draw_line(points[i], points[i + 1], color, thickness, true)
	
	# Draw a bright head at the end
	var head_ang := end
	var head_pos := Vector2(cx + cos(head_ang) * r, cy + sin(head_ang) * r)
	draw_circle(head_pos, thickness * 0.8, Color(color.r, color.g, color.b, 1.0))
