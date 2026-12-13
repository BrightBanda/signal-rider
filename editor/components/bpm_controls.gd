extends HBoxContainer
class_name BPMControls

# ---------------------------------------------------------------------------
# Signal Rider — BPM Controls
# ---------------------------------------------------------------------------
# BPM input, tap tempo, offset, and auto-detect.
# ---------------------------------------------------------------------------

signal bpm_changed(bpm: float)
signal tap_tempo
signal offset_changed(offset: float)
signal detect_bpm_requested

@onready var bpm_spin: SpinBox = $BPMSpin
@onready var btn_tap: Button = $TapTempo
@onready var offset_spin: SpinBox = $OffsetSpin
@onready var btn_detect: Button = $DetectBPM

func _ready() -> void:
	bpm_spin.min_value = 30.0
	bpm_spin.max_value = 300.0
	bpm_spin.step = 0.5
	bpm_spin.value = 120.0
	bpm_spin.value_changed.connect(bpm_changed.emit)
	
	btn_tap.pressed.connect(tap_tempo.emit)
	btn_tap.tooltip_text = "Tap Tempo (click repeatedly)"
	
	offset_spin.min_value = -5.0
	offset_spin.max_value = 5.0
	offset_spin.step = 0.001
	offset_spin.value = 0.0
	offset_spin.value_changed.connect(offset_changed.emit)
	
	btn_detect.pressed.connect(detect_bpm_requested.emit)

func set_bpm(bpm: float) -> void:
	bpm_spin.value = clamp(bpm, bpm_spin.min_value, bpm_spin.max_value)

func set_offset(offset: float) -> void:
	offset_spin.value = clamp(offset, offset_spin.min_value, offset_spin.max_value)

func get_bpm() -> float:
	return bpm_spin.value

func get_offset() -> float:
	return offset_spin.value