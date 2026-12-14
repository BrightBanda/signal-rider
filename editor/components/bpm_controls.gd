extends HBoxContainer
class_name BPMControls

# ---------------------------------------------------------------------------
# Signal Rider — BPM Controls
# ---------------------------------------------------------------------------
# BPM input, tap tempo visualization, offset, and auto-detect.
# ---------------------------------------------------------------------------

signal bpm_changed(bpm: float)
signal tap_tempo
signal tap_reset
signal offset_changed(offset: float)
signal detect_bpm_requested

@onready var bpm_spin: SpinBox = $BPMSpin
@onready var btn_tap: Button = $TapTempo
@onready var lbl_tap_status: Label = $TapStatus
@onready var offset_spin: SpinBox = $OffsetSpin
@onready var btn_detect: Button = $DetectBPM

var _tap_count: int = 0
var _tap_bpm: float = 0.0

func _ready() -> void:
	bpm_spin.min_value = 30.0
	bpm_spin.max_value = 300.0
	bpm_spin.step = 0.5
	bpm_spin.value = 120.0
	bpm_spin.value_changed.connect(bpm_changed.emit)
	
	btn_tap.pressed.connect(tap_tempo.emit)
	btn_tap.tooltip_text = "Tap Tempo (click repeatedly to estimate BPM)"
	
	lbl_tap_status.text = ""
	lbl_tap_status.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7, 1))
	
	offset_spin.min_value = -5.0
	offset_spin.max_value = 5.0
	offset_spin.step = 0.001
	offset_spin.value = 0.0
	offset_spin.value_changed.connect(offset_changed.emit)
	
	btn_detect.pressed.connect(detect_bpm_requested.emit)

func set_bpm(bpm: float) -> void:
	bpm_spin.value = clamp(bpm, bpm_spin.min_value, bpm_spin.max_value)

func set_audio_offset(offset: float) -> void:
	offset_spin.value = clamp(offset, offset_spin.min_value, offset_spin.max_value)

func get_bpm() -> float:
	return bpm_spin.value

func get_audio_offset() -> float:
	return offset_spin.value

## Update tap tempo display (called externally when tap signal is received)
func set_tap_info(count: int, bpm: float) -> void:
	_tap_count = count
	_tap_bpm = bpm
	
	if count < 2:
		lbl_tap_status.text = "Tap %d (need 2+)" % count
		lbl_tap_status.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7, 1))
	elif count >= 2:
		lbl_tap_status.text = "Tap %d → ≈%.0f BPM" % [count, bpm]
		lbl_tap_status.add_theme_color_override("font_color", Color(0.4, 1, 0.4, 1))

func reset_tap_display() -> void:
	_tap_count = 0
	_tap_bpm = 0.0
	lbl_tap_status.text = ""
	lbl_tap_status.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7, 1))