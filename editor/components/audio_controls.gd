extends HBoxContainer
class_name AudioControls

# ---------------------------------------------------------------------------
# Signal Rider — Audio Controls (bottom transport bar)
# ---------------------------------------------------------------------------
# Prev / Play / Pause / Stop / Next, playback speed, time read-out, zoom.
# ---------------------------------------------------------------------------

signal play_requested
signal pause_requested
signal play_pause_requested
signal stop_requested
signal seek_requested(position: float)
signal speed_changed(speed: float)
signal zoom_in_requested
signal zoom_out_requested
signal zoom_slider_changed(value: float)   # 0 = fully zoomed out, 1 = zoomed in
signal zoom_fit_requested

const SPEEDS: Array[float] = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0]

@onready var btn_prev: Button = $Prev
@onready var btn_play: Button = $Play
@onready var btn_pause: Button = $Pause
@onready var btn_stop: Button = $Stop
@onready var btn_next: Button = $Next
@onready var speed_option: OptionButton = $SpeedOption
@onready var lbl_time: Label = $TimeLabel
@onready var btn_zoom_out: Button = $ZoomBox/ZoomOut
@onready var zoom_slider: HSlider = $ZoomBox/ZoomSlider
@onready var btn_zoom_in: Button = $ZoomBox/ZoomIn
@onready var btn_fit: Button = $ZoomFit

var _duration: float = 0.0
var _position: float = 0.0
var _updating_zoom: bool = false

func _ready() -> void:
	btn_prev.pressed.connect(func(): seek_requested.emit(0.0))
	btn_next.pressed.connect(func(): seek_requested.emit(_duration))
	btn_play.pressed.connect(play_requested.emit)
	btn_pause.pressed.connect(pause_requested.emit)
	btn_stop.pressed.connect(stop_requested.emit)
	btn_zoom_in.pressed.connect(zoom_in_requested.emit)
	btn_zoom_out.pressed.connect(zoom_out_requested.emit)
	btn_fit.pressed.connect(zoom_fit_requested.emit)

	speed_option.clear()
	for s in SPEEDS:
		speed_option.add_item("%sx" % String.num(s, 2).rstrip("0").rstrip("."))
	speed_option.select(SPEEDS.find(1.0))
	speed_option.item_selected.connect(func(i: int): speed_changed.emit(SPEEDS[i]))

	zoom_slider.min_value = 0.0
	zoom_slider.max_value = 1.0
	zoom_slider.step = 0.001
	zoom_slider.value_changed.connect(func(v: float):
		if not _updating_zoom:
			zoom_slider_changed.emit(v))
	_refresh_time()

func set_playing(playing: bool) -> void:
	# Play stays enabled: it plays, resumes, or restarts from the playhead.
	btn_play.disabled = false
	btn_pause.disabled = not playing

func set_playback_position(position_sec: float, duration_sec: float) -> void:
	_position = maxf(position_sec, 0.0)
	_duration = maxf(duration_sec, 0.0)
	_refresh_time()

func set_duration(duration_sec: float) -> void:
	_duration = maxf(duration_sec, 0.0)
	_refresh_time()

func set_zoom_value(value: float) -> void:
	_updating_zoom = true
	zoom_slider.value = clampf(value, 0.0, 1.0)
	_updating_zoom = false

func _refresh_time() -> void:
	lbl_time.text = "%s / %s" % [_format_time(_position), _format_time(_duration)]

func _format_time(sec: float) -> String:
	var total_ms := int(roundf(maxf(sec, 0.0) * 1000.0))
	return "%d:%02d.%03d" % [total_ms / 60000, (total_ms / 1000) % 60, total_ms % 1000]
