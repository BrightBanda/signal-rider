extends Control
class_name LoadingScreen

# ---------------------------------------------------------------------------
# Signal Rider — Loading screen view
# ---------------------------------------------------------------------------
# Only a view: a spinner, a status line and a progress bar. GameLoader (the
# autoload) decides when it shows and when it goes.
# ---------------------------------------------------------------------------

@onready var spinner: Control = $CenterContainer/VBox/Spinner
@onready var status_label: Label = $CenterContainer/VBox/ProgressLabel

var _angle: float = 0.0
var _shown: float = 0.0
var _target: float = 0.0
var _bar: ColorRect = null
var _track: ColorRect = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP   # swallow clicks while loading
	spinner.pivot_offset = spinner.custom_minimum_size * 0.5
	_track = ColorRect.new()
	_track.color = Color(1, 1, 1, 0.1)
	_track.custom_minimum_size = Vector2(360, 4)
	_track.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$CenterContainer/VBox.add_child(_track)
	_bar = ColorRect.new()
	_bar.color = Color(1.0, 0.76, 0.36, 0.95)
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_track.add_child(_bar)
	_bar.size = Vector2(0, 4)

func _process(delta: float) -> void:
	_angle += 4.0 * delta
	spinner.rotation = _angle
	_shown = move_toward(_shown, _target, delta * 1.5)
	_bar.size = Vector2(_track.size.x * _shown, 4.0)

func set_status(text: String) -> void:
	status_label.text = text

## 0..1; the bar eases towards it and never moves backwards.
func set_fraction(value: float) -> void:
	_target = maxf(_target, clampf(value, 0.0, 1.0))
