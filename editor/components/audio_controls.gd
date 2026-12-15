extends HBoxContainer
class_name AudioControls

# ---------------------------------------------------------------------------
# Signal Rider — Audio Controls
# ---------------------------------------------------------------------------
# Playback transport controls: play/pause, stop, seek, speed.
# ---------------------------------------------------------------------------

signal play_pause_requested
signal stop_requested
signal seek_requested(position: float)
signal speed_changed(speed: float)
signal zoom_in_requested
signal zoom_out_requested

@onready var btn_play: Button = $Play
@onready var btn_stop: Button = $Stop
@onready var btn_zoom_in: Button = $ZoomIn
@onready var btn_zoom_out: Button = $ZoomOut
@onready var seek_slider: HSlider = $SeekSlider
@onready var lbl_time: Label = $TimeLabel
@onready var speed_spin: SpinBox = $SpeedSpin

var _duration: float = 0.0
var _updating_slider: bool = false

func _ready() -> void:
	btn_play.pressed.connect(play_pause_requested.emit)
	btn_stop.pressed.connect(stop_requested.emit)
	btn_zoom_in.pressed.connect(zoom_in_requested.emit)
	btn_zoom_out.pressed.connect(zoom_out_requested.emit)
	seek_slider.value_changed.connect(_on_seek_changed)
	speed_spin.value_changed.connect(speed_changed.emit)
	
	speed_spin.min_value = 0.25
	speed_spin.max_value = 2.0
	speed_spin.step = 0.05
	speed_spin.value = 1.0
	speed_spin.editable = true
	
	seek_slider.min_value = 0.0
	seek_slider.max_value = 1.0

func set_playing(playing: bool) -> void:
	btn_play.text = "⏸" if playing else "▶"
	btn_play.tooltip_text = "Pause (Space)" if playing else "Play (Space)"

func set_playback_position(position_sec: float, duration_sec: float) -> void:
	_updating_slider = true
	duration_sec = maxf(duration_sec, 0.0)
	position_sec = maxf(position_sec, 0.0)
	_duration = duration_sec
	
	if duration_sec > 0.0:
		seek_slider.max_value = duration_sec
		seek_slider.value = position_sec
		lbl_time.text = "%s / %s" % [_format_time(position_sec), _format_time(duration_sec)]
	else:
		seek_slider.value = 0.0
		lbl_time.text = "--:-- / --:--"
	
	_updating_slider = false

func set_duration(duration_sec: float) -> void:
	duration_sec = maxf(duration_sec, 0.0)
	_duration = duration_sec
	seek_slider.max_value = duration_sec
	lbl_time.text = "%s / %s" % [_format_time(seek_slider.value), _format_time(duration_sec)]

func _on_seek_changed(value: float) -> void:
	if _updating_slider:
		return
	seek_requested.emit(value)
	lbl_time.text = "%s / %s" % [_format_time(value), _format_time(_duration)]

func _format_time(sec: float) -> String:
	if sec < 0:
		return "--:--"
	var minutes = int(sec / 60)
	var seconds = int(sec) % 60
	var millis = int((sec - int(sec)) * 100)
	return "%02d:%02d.%02d" % [minutes, seconds, millis]