extends Window
class_name GameOver

# ---------------------------------------------------------------------------
# Signal Rider — Game Over / Run End Screen
# ---------------------------------------------------------------------------
# Shows run statistics, grade, and offers Retry or Main Menu.
# ---------------------------------------------------------------------------

signal retry_requested
signal main_menu_requested

@onready var stat_score: Label = $VBoxContainer/StatsContainer/StatScore
@onready var stat_combo: Label = $VBoxContainer/StatsContainer/StatCombo
@onready var stat_accuracy: Label = $VBoxContainer/StatsContainer/StatAccuracy
@onready var stat_signal: Label = $VBoxContainer/StatsContainer/StatSignal
@onready var stat_distance: Label = $VBoxContainer/StatsContainer/StatDistance
@onready var stat_time: Label = $VBoxContainer/StatsContainer/StatTime
@onready var grade_value: Label = $VBoxContainer/GradeContainer/GradeValue
@onready var btn_retry: Button = $VBoxContainer/BtnRetry
@onready var btn_main_menu: Button = $VBoxContainer/BtnMainMenu

func _ready() -> void:
	btn_retry.pressed.connect(_on_retry_pressed)
	btn_main_menu.pressed.connect(_on_main_menu_pressed)
	
	# Pause the game
	get_tree().paused = true
	btn_retry.grab_focus()

func set_stats(stats: Dictionary) -> void:
	var score = stats.get("score", 0)
	var max_combo = stats.get("max_combo", 0)
	var accuracy = stats.get("accuracy", 0.0)
	var signal_collected = stats.get("signal_collected", 0)
	var signal_total = stats.get("signal_total", 0)
	var distance = stats.get("distance", 0.0)
	var time_sec = stats.get("time", 0.0)
	
	stat_score.text = "Score: %s" % _format_number(score)
	stat_combo.text = "Max Combo: %d" % max_combo
	stat_accuracy.text = "Accuracy: %.1f%%" % (accuracy * 100.0)
	stat_signal.text = "Signal Collected: %d / %d" % [signal_collected, signal_total]
	stat_distance.text = "Distance: %.0fm" % distance
	stat_time.text = "Time: %s" % _format_time(time_sec)
	
	# Calculate and show grade
	var grade = _calculate_grade(accuracy, signal_collected, signal_total, score)
	grade_value.text = grade
	grade_value.add_theme_color_override("font_color", _grade_color(grade))

func _calculate_grade(accuracy: float, collected: int, total: int, score: int) -> String:
	var signal_ratio = float(collected) / float(total) if total > 0 else 1.0
	
	# Grade thresholds
	if accuracy >= 0.98 and signal_ratio >= 0.95:
		return "S"
	elif accuracy >= 0.95 and signal_ratio >= 0.90:
		return "A"
	elif accuracy >= 0.90 and signal_ratio >= 0.80:
		return "B"
	elif accuracy >= 0.80 and signal_ratio >= 0.70:
		return "C"
	elif accuracy >= 0.70 and signal_ratio >= 0.50:
		return "D"
	else:
		return "F"

func _grade_color(grade: String) -> Color:
	match grade:
		"S": return Color(1.0, 0.8, 0.2, 1)    # Gold
		"A": return Color(0.3, 0.8, 1.0, 1)     # Cyan
		"B": return Color(0.3, 1.0, 0.4, 1)     # Green
		"C": return Color(1.0, 0.7, 0.2, 1)     # Orange
		"D": return Color(1.0, 0.4, 0.3, 1)     # Red
		"F": return Color(0.7, 0.7, 0.7, 1)     # Grey
		_: return Color(1.0, 1.0, 1.0, 1)

func _format_number(num: int) -> String:
	var str = str(num)
	var result = ""
	for i in range(str.length()):
		if i > 0 and (str.length() - i) % 3 == 0:
			result += ","
		result += str[i]
	return result

func _format_time(sec: float) -> String:
	var minutes = int(sec / 60)
	var seconds = int(sec) % 60
	var millis = int((sec - int(sec)) * 100)
	return "%02d:%02d.%02d" % [minutes, seconds, millis]

func _on_retry_pressed() -> void:
	get_tree().paused = false
	retry_requested.emit()
	queue_free()

func _on_main_menu_pressed() -> void:
	get_tree().paused = false
	main_menu_requested.emit()
	queue_free()

func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_R:
			_on_retry_pressed()
		elif event.keycode == KEY_ESCAPE:
			_on_main_menu_pressed()