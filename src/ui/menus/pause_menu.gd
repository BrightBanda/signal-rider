extends Window
class_name PauseMenu

# ---------------------------------------------------------------------------
# Signal Rider — Pause Menu
# ---------------------------------------------------------------------------
# In-game pause overlay with Resume, Restart, Settings, Main Menu.
# ---------------------------------------------------------------------------

signal resume_requested
signal restart_requested
signal main_menu_requested

@onready var btn_resume: Button = $VBoxContainer/BtnResume
@onready var btn_restart: Button = $VBoxContainer/BtnRestart
@onready var btn_settings: Button = $VBoxContainer/BtnSettings
@onready var btn_main_menu: Button = $VBoxContainer/BtnMainMenu

var _settings_instance: Control = null
var _was_paused: bool = false

@export var settings_menu_scene: PackedScene = preload("res://src/ui/menus/settings_menu.tscn")

func _ready() -> void:
	btn_resume.pressed.connect(_on_resume_pressed)
	btn_restart.pressed.connect(_on_restart_pressed)
	btn_settings.pressed.connect(_on_settings_pressed)
	btn_main_menu.pressed.connect(_on_main_menu_pressed)
	
	# Pause the game when opened
	_was_paused = get_tree().paused
	if not _was_paused:
		get_tree().paused = true
	
	# Focus resume button for keyboard/gamepad
	btn_resume.grab_focus()

func _on_resume_pressed() -> void:
	_close()

func _on_restart_pressed() -> void:
	restart_requested.emit()
	_close()

func _on_settings_pressed() -> void:
	if _settings_instance == null:
		_settings_instance = settings_menu_scene.instantiate()
		_settings_instance.settings_closed.connect(_on_settings_closed)
		add_child(_settings_instance)
		_settings_instance.popup_centered()
		# Settings menu handles its own pause state

func _on_settings_closed() -> void:
	if _settings_instance != null:
		_settings_instance.queue_free()
		_settings_instance = null
	btn_settings.grab_focus()

func _on_main_menu_pressed() -> void:
	main_menu_requested.emit()
	_close()

func _close() -> void:
	# Only unpause if we were the ones who paused
	if not _was_paused:
		get_tree().paused = false
	resume_requested.emit()
	queue_free()

func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_ESCAPE or event.keycode == KEY_P:
			_on_resume_pressed()