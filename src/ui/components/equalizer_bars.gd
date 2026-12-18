extends Control

# Signal Rider — animated neon equalizer strip.
# Pure decoration used under the main logo; bounces gently on a 120 BPM pulse.

@export var bar_count: int = 34
@export var bar_width: float = 4.0
@export var show_tips: bool = true

var _time: float = 0.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)

func _process(delta: float) -> void:
	_time += delta
	queue_redraw()

func _draw() -> void:
	if size.x < 12.0 or size.y < 6.0:
		return
	var count := maxi(4, bar_count)
	var bw := clampf(bar_width, 1.0, maxf(1.0, size.x / float(count) * 0.62))
	var gap := (size.x - float(count) * bw) / float(count - 1)
	if gap < 1.0:
		bw = maxf(1.0, (size.x - float(count - 1)) / float(count))
		gap = 1.0

	var beat := fposmod(_time * 2.0, 1.0)
	var pulse := exp(-beat * 4.5)
	for i in count:
		var t := float(i) / float(count - 1)
		var col: Color
		if t < 0.5:
			col = Color(0.22, 0.88, 1.0).lerp(Color(1.0, 0.74, 0.32), t * 2.0)
		else:
			col = Color(1.0, 0.74, 0.32).lerp(Color(1.0, 0.25, 0.62), (t - 0.5) * 2.0)
		var osc := 0.5 + 0.5 * sin(_time * 4.6 + float(i) * 1.17 + sin(_time * 1.4 + float(i) * 0.43) * 1.3)
		var bounce := 0.5 + 0.5 * sin(float(i) * 2.35 + _time * 2.1)
		var val := 0.24 + 0.38 * osc + 0.46 * pulse * bounce
		val *= 0.72 + 0.28 * sin(t * PI)
		var h := clampf(val * size.y, 3.0, size.y)
		var x := float(i) * (bw + gap) + bw * 0.5
		var top := size.y - h
		draw_line(Vector2(x, size.y), Vector2(x, top), Color(col.r, col.g, col.b, 0.94), bw, true)
		if show_tips:
			draw_circle(Vector2(x, top), maxf(1.0, bw * 0.35), Color(1.0, 0.96, 0.88, 0.75))
