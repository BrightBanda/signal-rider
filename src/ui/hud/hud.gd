extends CanvasLayer
class_name HUD

# ---------------------------------------------------------------------------
# Signal Rider — Game HUD
# ---------------------------------------------------------------------------
# Displays score, combo, signal meter, speed, beat circle, and manages
# pause/game over menus.
# ---------------------------------------------------------------------------

@onready var score_label: Label = $TopLeft/ScoreLabel
@onready var combo_container: HBoxContainer = $TopLeft/ComboContainer
@onready var combo_value: Label = $TopLeft/ComboContainer/ComboValue
@onready var signal_bar: ProgressBar = $TopRight/SignalMeter/SignalBarContainer/SignalBarBG/SignalBar
@onready var signal_text: Label = $TopRight/SignalMeter/SignalBarContainer/SignalText
@onready var speed_value: Label = $TopRight/SpeedContainer/SpeedValue
@onready var beat_circle: Control = $BottomCenter/BeatCircle
@onready var center_message: Label = $CenterMessage

var _pause_menu: Window = null
var _game_over_menu: Window = null

@export var pause_menu_scene: PackedScene = preload("res://src/ui/menus/pause_menu.tscn")
@export var game_over_scene: PackedScene = preload("res://src/ui/menus/game_over.tscn")

var _score: int = 0
var _combo: int = 0
var _max_combo: int = 0

signal pause_requested
signal retry_requested
signal main_menu_requested

func _ready() -> void:
	# Connect to RhythmRewards for score/combo updates
	var rewards = get_node_or_null("/root/Main/RhythmRewards")
	if rewards != null:
		rewards.score_changed.connect(_on_score_changed)
		rewards.combo_changed.connect(_on_combo_changed)
		rewards.perfect_hit.connect(_on_perfect_hit)
	
	# Connect to SignalSystem for signal meter
	var signal_system = get_node_or_null("/root/Main/SignalSystem")
	if signal_system != null:
		signal_system.signal_collected.connect(_on_signal_collected)
		signal_system.signal_spawned.connect(_on_signal_spawned)
	
	# Connect to GameManager for game over
	var game_manager = get_node_or_null("/root/Main/GameManager")
	if game_manager != null:
		game_manager.game_over.connect(_on_game_over)
	
	# Connect to Bike for speed
	var bike = get_node_or_null("/root/Main/Bike")
	if bike != null:
		# Bike emits speed_changed or we can poll in _process
		pass
	
	# Input for pause
	set_process_input(true)
	
	# Initially hide combo
	combo_container.visible = false
	
	# Hide center message
	center_message.visible = false

func _process(delta: float) -> void:
	_update_speed()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		# Don't pause if game over menu is open
		if _game_over_menu == null:
			_toggle_pause()

func _toggle_pause() -> void:
	if _pause_menu == null:
		_pause_menu = pause_menu_scene.instantiate()
		_pause_menu.resume_requested.connect(_on_pause_resume)
		_pause_menu.restart_requested.connect(_on_pause_restart)
		_pause_menu.main_menu_requested.connect(_on_pause_main_menu)
		add_child(_pause_menu)
		_pause_menu.popup_centered()
	else:
		_on_pause_resume()

func _on_pause_resume() -> void:
	if _pause_menu != null:
		_pause_menu.queue_free()
		_pause_menu = null

func _on_pause_restart() -> void:
	retry_requested.emit()

func _on_pause_main_menu() -> void:
	main_menu_requested.emit()

func _on_game_over(stats: Dictionary) -> void:
	if _game_over_menu == null:
		_game_over_menu = game_over_scene.instantiate()
		_game_over_menu.retry_requested.connect(_on_game_over_retry)
		_game_over_menu.main_menu_requested.connect(_on_game_over_main_menu)
		add_child(_game_over_menu)
		_game_over_menu.set_stats(stats)
		_game_over_menu.popup_centered()

func _on_game_over_retry() -> void:
	retry_requested.emit()

func _on_game_over_main_menu() -> void:
	main_menu_requested.emit()

# Score/Combo callbacks
func _on_score_changed(score: int) -> void:
	_score = score
	score_label.text = _format_number(score)

func _on_combo_changed(combo: int) -> void:
	_combo = combo
	if combo > 0:
		combo_container.visible = true
		combo_value.text = str(combo)
		if combo > _max_combo:
			_max_combo = combo
	else:
		combo_container.visible = false

func _on_perfect_hit() -> void:
	# Visual feedback handled by BeatCircle
	pass

# Signal callbacks
var _signal_collected: int = 0
var _signal_total: int = 0

func _on_signal_collected() -> void:
	_signal_collected += 1
	_update_signal_display()

func _on_signal_spawned() -> void:
	_signal_total += 1
	_update_signal_display()

func _update_signal_display() -> void:
	signal_bar.max_value = max(_signal_total, 1)
	signal_bar.value = _signal_collected
	signal_text.text = "%d / %d" % [_signal_collected, _signal_total]

func _update_speed() -> void:
	var bike = get_node_or_null("/root/Main/Bike")
	if bike != null and bike.has_method("get_speed"):
		var speed = bike.get_speed()
		# Convert to km/h (assuming 1 unit = 1 m/s, so * 3.6)
		var kmh = speed * 3.6
		speed_value.text = "%.0f km/h" % kmh
		
		# Color based on speed
		if kmh < 15:
			speed_value.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3, 1))
		elif kmh < 25:
			speed_value.add_theme_color_override("font_color", Color(1.0, 0.8, 0.2, 1))
		else:
			speed_value.add_theme_color_override("font_color", Color(0.3, 1.0, 0.5, 1))

func show_message(text: String, duration: float = 2.0) -> void:
	center_message.text = text
	center_message.visible = true
	await get_tree().create_timer(duration).timeout
	center_message.visible = false

func _format_number(num: int) -> String:
	var str = str(num)
	var result = ""
	for i in range(str.length()):
		if i > 0 and (str.length() - i) % 3 == 0:
			result += ","
		result += str[i]
	return result

func get_max_combo() -> int:
	return _max_combo

func get_score() -> int:
	return _score