extends Control
class_name MainMenu

# ---------------------------------------------------------------------------
# Signal Rider — Main Menu
# ---------------------------------------------------------------------------
# Entry point UI. Handles navigation to Play, Editor, Settings, Quit.
# ---------------------------------------------------------------------------

@onready var btn_play: Button = $Content/ButtonContainer/BtnPlay
@onready var btn_editor: Button = $Content/ButtonContainer/BtnEditor
@onready var btn_settings: Button = $Content/ButtonContainer/BtnSettings
@onready var btn_quit: Button = $Content/ButtonContainer/BtnQuit

var _settings_instance: Control = null
var _level_select_instance: Control = null

@export var settings_menu_scene: PackedScene = preload("res://src/ui/menus/settings_menu.tscn")
@export var level_select_menu_scene: PackedScene = preload("res://src/ui/menus/level_select.tscn")

func _ready() -> void:
	btn_play.pressed.connect(_on_play_pressed)
	btn_editor.pressed.connect(_on_editor_pressed)
	btn_settings.pressed.connect(_on_settings_pressed)
	btn_quit.pressed.connect(_on_quit_pressed)
	
	# Focus the play button for gamepad/keyboard navigation
	btn_play.grab_focus()
	
	# Ensure we're not in a sub-menu
	_settings_instance = null
	_level_select_instance = null

func _on_play_pressed() -> void:
	# Show level select instead of directly starting
	_show_level_select()

func _on_editor_pressed() -> void:
	get_tree().change_scene_to_file("res://editor/chart_editor.tscn")

func _on_settings_pressed() -> void:
	_show_settings()

func _on_quit_pressed() -> void:
	get_tree().quit()

func _show_settings() -> void:
	if _settings_instance == null:
		_settings_instance = settings_menu_scene.instantiate()
		_settings_instance.settings_closed.connect(_on_settings_closed)
		add_child(_settings_instance)
		_settings_instance.popup_centered()

func _on_settings_closed() -> void:
	if _settings_instance != null:
		_settings_instance.queue_free()
		_settings_instance = null
	btn_settings.grab_focus()

func _show_level_select() -> void:
	if _level_select_instance == null:
		_level_select_instance = level_select_menu_scene.instantiate()
		_level_select_instance.level_selected.connect(_on_level_selected)
		_level_select_instance.back_requested.connect(_on_level_select_back)
		add_child(_level_select_instance)
		_level_select_instance.popup_centered()

func _on_level_selected(chart_path: String) -> void:
	# Store selected chart for the game scene
	ProjectSettings.set_setting("signal_rider/selected_chart", chart_path)
	ProjectSettings.save()
	get_tree().change_scene_to_file("res://src/main.tscn")

func _on_level_select_back() -> void:
	if _level_select_instance != null:
		_level_select_instance.queue_free()
		_level_select_instance = null
	btn_play.grab_focus()