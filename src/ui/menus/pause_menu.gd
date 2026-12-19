extends Control
class_name PauseMenu

# ---------------------------------------------------------------------------
# Signal Rider — Pause Menu
# ---------------------------------------------------------------------------
# In-game pause overlay with Resume, Restart, Settings, Main Menu.
# ---------------------------------------------------------------------------

signal resume_requested
signal restart_requested
signal main_menu_requested
signal level_select_requested

@onready var btn_resume: Button = $Center/Panel/Margin/Content/BtnResume
@onready var btn_restart: Button = $Center/Panel/Margin/Content/BtnRestart
@onready var btn_settings: Button = $Center/Panel/Margin/Content/BtnSettings
@onready var btn_main_menu: Button = $Center/Panel/Margin/Content/BtnMainMenu

var _settings_instance: Control = null
var _was_paused: bool = false

@export var settings_menu_scene: PackedScene = preload("res://src/ui/menus/settings_menu.tscn")

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

	btn_resume.pressed.connect(_on_resume_pressed)
	btn_restart.pressed.connect(_on_restart_pressed)
	btn_settings.pressed.connect(_on_settings_pressed)
	btn_main_menu.pressed.connect(_on_main_menu_pressed)
	var btn_levels := Button.new()
	btn_levels.text = "Level Select"
	btn_levels.custom_minimum_size = btn_main_menu.custom_minimum_size
	btn_main_menu.get_parent().add_child(btn_levels)
	btn_main_menu.get_parent().move_child(btn_levels, btn_main_menu.get_index())
	btn_levels.pressed.connect(_on_level_select_pressed)

	# Pause the game when opened.
	_was_paused = get_tree().paused
	if not _was_paused:
		get_tree().paused = true

	btn_resume.grab_focus()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if _settings_instance != null:
			return
		if event.keycode == KEY_ESCAPE or event.keycode == KEY_P:
			_on_resume_pressed()
			get_viewport().set_input_as_handled()

func _on_resume_pressed() -> void:
	_close()

func _on_restart_pressed() -> void:
	_close()
	restart_requested.emit()

func _on_settings_pressed() -> void:
	if _settings_instance != null:
		return
	_settings_instance = settings_menu_scene.instantiate() as Control
	_settings_instance.settings_closed.connect(_on_settings_closed)
	_settings_instance.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_settings_instance)

func _on_settings_closed() -> void:
	_settings_instance = null
	btn_settings.grab_focus()

func _on_level_select_pressed() -> void:
	_close()
	level_select_requested.emit()

func _on_main_menu_pressed() -> void:
	_close()
	main_menu_requested.emit()

func _close() -> void:
	# Only unpause if we were the ones who paused.
	if not _was_paused:
		get_tree().paused = false
	resume_requested.emit()
	queue_free()
