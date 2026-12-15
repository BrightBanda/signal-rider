extends HBoxContainer
class_name ClipControls

# ---------------------------------------------------------------------------
# Signal Rider — Clip Controls
# ---------------------------------------------------------------------------
# Sets which part of the song is played: a start and an end time. Shown in
# the bar under the song info; the timeline has matching draggable handles.
# ---------------------------------------------------------------------------

signal start_changed(sec: float)
signal end_changed(sec: float)      # 0 = until the song ends
signal set_start_here_requested
signal set_end_here_requested
signal reset_requested
signal play_clip_requested

@onready var spin_start: SpinBox = $StartSpin
@onready var btn_start_here: Button = $StartHere
@onready var spin_end: SpinBox = $EndSpin
@onready var btn_end_here: Button = $EndHere
@onready var lbl_length: Label = $LengthLabel
@onready var btn_reset: Button = $ResetBtn
@onready var btn_play_clip: Button = $PlayClip

var _duration: float = 0.0

func _ready() -> void:
	for spin in [spin_start, spin_end]:
		spin.min_value = 0.0
		spin.step = 0.01
		spin.suffix = "s"
		spin.max_value = 3600.0
	spin_start.value_changed.connect(func(v: float): start_changed.emit(v))
	spin_end.value_changed.connect(_on_end_spin_changed)
	btn_start_here.pressed.connect(set_start_here_requested.emit)
	btn_end_here.pressed.connect(set_end_here_requested.emit)
	btn_reset.pressed.connect(reset_requested.emit)
	btn_play_clip.pressed.connect(play_clip_requested.emit)

func _on_end_spin_changed(v: float) -> void:
	# Anything at (or past) the song end means "no end clip".
	end_changed.emit(0.0 if v >= _duration - 0.001 else v)

## Show the chart's clip without emitting change signals.
func set_clip(start_sec: float, end_sec: float, duration_sec: float) -> void:
	_duration = maxf(duration_sec, 0.0)
	spin_start.max_value = maxf(_duration, 0.01)
	spin_end.max_value = maxf(_duration, 0.01)
	var effective_end := end_sec if end_sec > start_sec else _duration
	spin_start.set_value_no_signal(start_sec)
	spin_end.set_value_no_signal(effective_end)
	lbl_length.text = "Length: %s" % _format(effective_end - start_sec)
	var clipped := start_sec > 0.001 or effective_end < _duration - 0.001
	btn_reset.disabled = not clipped

func _format(sec: float) -> String:
	var ms := int(roundf(maxf(sec, 0.0) * 10.0))
	return "%d:%04.1f" % [ms / 600, float(ms % 600) / 10.0]
