extends Control
class_name GameOver

# ---------------------------------------------------------------------------
# Signal Rider — Game Over / Run End Screen
# ---------------------------------------------------------------------------
# Shows run statistics, grade, and offers Retry or Main Menu.
# ---------------------------------------------------------------------------

signal retry_requested
signal main_menu_requested
signal level_select_requested

@onready var stat_score: Label = $Center/Panel/Margin/Content/StatsContainer/StatScore
@onready var stat_combo: Label = $Center/Panel/Margin/Content/StatsContainer/StatCombo
@onready var stat_accuracy: Label = $Center/Panel/Margin/Content/StatsContainer/StatAccuracy
@onready var stat_signal: Label = $Center/Panel/Margin/Content/StatsContainer/StatSignal
@onready var stat_distance: Label = $Center/Panel/Margin/Content/StatsContainer/StatDistance
@onready var stat_time: Label = $Center/Panel/Margin/Content/StatsContainer/StatTime
@onready var grade_value: Label = $Center/Panel/Margin/Content/GradeContainer/GradeValue
@onready var btn_retry: Button = $Center/Panel/Margin/Content/BtnRetry
@onready var btn_main_menu: Button = $Center/Panel/Margin/Content/BtnMainMenu

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

	btn_retry.pressed.connect(_on_retry_pressed)
	btn_main_menu.pressed.connect(_on_main_menu_pressed)
	var btn_levels := Button.new()
	btn_levels.text = "Level Select"
	btn_levels.custom_minimum_size = btn_main_menu.custom_minimum_size
	btn_main_menu.get_parent().add_child(btn_levels)
	btn_main_menu.get_parent().move_child(btn_levels, btn_main_menu.get_index())
	btn_levels.pressed.connect(_on_level_select_pressed)

	get_tree().paused = true
	btn_retry.grab_focus()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_R:
			get_viewport().set_input_as_handled()
			_on_retry_pressed()
		elif event.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			_on_main_menu_pressed()

func set_stats(stats: Dictionary) -> void:
	var score := int(stats.get("score", 0))
	var max_combo := int(stats.get("max_combo", 0))
	var accuracy := float(stats.get("accuracy", 0.0))
	var signal_collected := int(stats.get("signal_collected", 0))
	var signal_total := int(stats.get("signal_total", 0))
	var distance := float(stats.get("distance", 0.0))
	var time_sec := float(stats.get("time", 0.0))
	if bool(stats.get("completed", false)):
		$Center/Panel/Margin/Content/Title.text = "SIGNAL DELIVERED"
		$Center/Panel/Margin/Content/Subtitle.text = "Song Complete"

	stat_score.text = "Score: %s" % _format_number(score)
	stat_combo.text = "Max Combo: %d" % max_combo
	stat_accuracy.text = "Accuracy: %.1f%%" % (accuracy * 100.0)
	stat_signal.visible = signal_total > 0   # no fragments in this level: nothing to report
	stat_signal.text = "Fragments: %d / %d" % [signal_collected, signal_total]
	stat_distance.text = "Distance: %.0f m" % distance
	stat_time.text = "Time: %s" % _format_time(time_sec)

	var grade := _calculate_grade(accuracy, signal_collected, signal_total)
	# S is earned by finishing the song; a run that ran out of signal tops out at A.
	if grade == "S" and not bool(stats.get("completed", false)):
		grade = "A"
	grade_value.text = grade
	grade_value.add_theme_color_override("font_color", _grade_color(grade))
	if grade == "S":
		# A gold, glowing S so the top rank stands out from the others.
		grade_value.add_theme_font_size_override("font_size", 64)
		grade_value.add_theme_color_override("font_outline_color", Color(1.0, 0.55, 0.1, 1.0))
		grade_value.add_theme_constant_override("outline_size", 8)
		$Center/Panel/Margin/Content/Subtitle.text = "Perfect Delivery"

func _calculate_grade(accuracy: float, collected: int, total: int) -> String:
	var signal_ratio := float(collected) / float(total) if total > 0 else 1.0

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
	return "F"

func _grade_color(grade: String) -> Color:
	match grade:
		"S": return Color(1.0, 0.8, 0.2, 1.0)
		"A": return Color(0.3, 0.8, 1.0, 1.0)
		"B": return Color(0.3, 1.0, 0.4, 1.0)
		"C": return Color(1.0, 0.7, 0.2, 1.0)
		"D": return Color(1.0, 0.4, 0.3, 1.0)
		"F": return Color(0.7, 0.7, 0.7, 1.0)
		_: return Color(1.0, 1.0, 1.0, 1.0)

func _format_number(number: int) -> String:
	var text := str(number)
	var result := ""
	for i in range(text.length()):
		if i > 0 and (text.length() - i) % 3 == 0:
			result += ","
		result += text[i]
	return result

func _format_time(sec: float) -> String:
	var minutes := int(sec / 60.0)
	var seconds := int(sec) % 60
	var millis := int(round((sec - floor(sec)) * 1000.0)) % 1000
	return "%02d:%02d.%03d" % [minutes, seconds, millis]

func _on_retry_pressed() -> void:
	get_tree().paused = false
	retry_requested.emit()
	queue_free()

func _on_level_select_pressed() -> void:
	get_tree().paused = false
	level_select_requested.emit()
	queue_free()

func _on_main_menu_pressed() -> void:
	get_tree().paused = false
	main_menu_requested.emit()
	queue_free()
