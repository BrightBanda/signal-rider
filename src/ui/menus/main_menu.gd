extends Control
class_name MainMenu

# ---------------------------------------------------------------------------
# Signal Rider — Main Menu
# ---------------------------------------------------------------------------
# Entry point UI. Handles navigation to Play, Editor, Settings, Quit.
# ---------------------------------------------------------------------------

@onready var btn_play: Button = $Center/Panel/Margin/Content/ButtonContainer/BtnPlay
@onready var btn_editor: Button = $Center/Panel/Margin/Content/ButtonContainer/BtnEditor
@onready var btn_level_editor: Button = $Center/Panel/Margin/Content/ButtonContainer/BtnLevelEditor
@onready var btn_settings: Button = $Center/Panel/Margin/Content/ButtonContainer/BtnSettings
@onready var btn_quit: Button = $Center/Panel/Margin/Content/ButtonContainer/BtnQuit

var _settings_instance: Control = null
var _level_select_instance: Control = null

@export var settings_menu_scene: PackedScene = preload("res://src/ui/menus/settings_menu.tscn")
@export var level_select_menu_scene: PackedScene = preload("res://src/ui/menus/level_select.tscn")

func _ready() -> void:
	SettingsStore.apply_video()
	SettingsStore.apply_audio(get_tree())

	btn_play.pressed.connect(_on_play_pressed)
	btn_editor.pressed.connect(_on_editor_pressed)
	btn_level_editor.pressed.connect(_on_level_editor_pressed)
	btn_settings.pressed.connect(_on_settings_pressed)
	btn_quit.pressed.connect(_on_quit_pressed)

	# Focus the play button for gamepad/keyboard navigation.
	btn_play.grab_focus()

	# Ensure we're not in a sub-menu.
	_settings_instance = null
	_level_select_instance = null

func _on_play_pressed() -> void:
	_show_level_select()

func _on_editor_pressed() -> void:
	get_tree().change_scene_to_file("res://editor/chart_editor.tscn")

func _on_level_editor_pressed() -> void:
	get_tree().change_scene_to_file("res://editor/level_editor.tscn")

func _on_settings_pressed() -> void:
	_show_settings()

func _on_quit_pressed() -> void:
	get_tree().quit()

func _show_settings() -> void:
	if _settings_instance != null:
		btn_settings.grab_focus()
		return
	_settings_instance = settings_menu_scene.instantiate() as Control
	_settings_instance.settings_closed.connect(_on_settings_closed)
	_settings_instance.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_settings_instance)

func _on_settings_closed() -> void:
	_settings_instance = null
	btn_settings.grab_focus()

func _show_level_select() -> void:
	if _level_select_instance != null:
		btn_play.grab_focus()
		return
	_level_select_instance = level_select_menu_scene.instantiate() as Control
	_level_select_instance.level_selected.connect(_on_level_selected)
	_level_select_instance.back_requested.connect(_on_level_select_back)
	_level_select_instance.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_level_select_instance)

func _on_level_selected(chart_path: String) -> void:
	# Keep the selection in memory for the gameplay scene. Do not write
	# project.godot: chart choice is session state, not a project setting.
	var is_level := chart_path.begins_with(LevelData.LEVELS_DIR)
	ProjectSettings.set_setting("signal_rider/selected_level", chart_path if is_level else "")
	ProjectSettings.set_setting("signal_rider/selected_chart", "" if is_level else chart_path)
	get_tree().change_scene_to_file("res://src/main.tscn")

func _on_level_select_back() -> void:
	_level_select_instance = null
	btn_play.grab_focus()
