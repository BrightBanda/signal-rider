extends Control
class_name MainMenu


## True when run from the Godot editor; exported builds hide the editors.
@onready var _is_debug_build := OS.has_feature("editor")

# ---------------------------------------------------------------------------
# Signal Rider — Main Menu
# ---------------------------------------------------------------------------
# Entry point UI. A sunset savanna backdrop fills the right of the screen while
# the dark sidebar carries the logo, equalizer and navigation on the left.
# Handles navigation to Play, Chart Editor, Level Editor, Settings and Quit.
# ---------------------------------------------------------------------------

@onready var sidebar: Panel = $Sidebar
@onready var content_margin: MarginContainer = $Sidebar/Margin
@onready var content: VBoxContainer = $Sidebar/Margin/Content
@onready var logo: TextureRect = $Sidebar/Margin/Content/Logo
@onready var equalizer: Control = $Sidebar/Margin/Content/Equalizer
@onready var divider: HSeparator = $Sidebar/Margin/Content/Divider
@onready var button_container: VBoxContainer = $Sidebar/Margin/Content/ButtonContainer
@onready var btn_play: Button = $Sidebar/Margin/Content/ButtonContainer/BtnPlay
var btn_tutorial: Button
var _tutorial_instance: Control = null
@onready var btn_editor: Button = $Sidebar/Margin/Content/ButtonContainer/BtnEditor
@onready var btn_level_editor: Button = $Sidebar/Margin/Content/ButtonContainer/BtnLevelEditor
@onready var btn_settings: Button = $Sidebar/Margin/Content/ButtonContainer/BtnSettings
@onready var btn_quit: Button = $Sidebar/Margin/Content/ButtonContainer/BtnQuit
@onready var footer: VBoxContainer = $Sidebar/Margin/Content/Footer
@onready var hint_row: HBoxContainer = $Sidebar/Margin/Content/Footer/HintRow
@onready var footer_row: HBoxContainer = $Sidebar/Margin/Content/Footer/FooterRow
@onready var footer_icons: Control = $Sidebar/Margin/Content/Footer/FooterRow/Icons

var _settings_instance: Control = null
var _level_select_instance: Control = null
var _compact: bool = false
var _mouse_active: bool = false
var _hover_grace_ms: int = 0

@export var settings_menu_scene: PackedScene = preload("res://src/ui/menus/settings_menu.tscn")
@export var level_select_menu_scene: PackedScene = preload("res://src/ui/menus/level_select.tscn")

const MUSIC_PATH := "res://src/music/main menu song.mp3"
const MUSIC_START := 26.0   # the intro is skipped; the loop comes back to here
var _music: AudioStreamPlayer

func _start_menu_music() -> void:
	var stream := load(MUSIC_PATH) as AudioStreamMP3
	if stream == null:
		return
	stream.loop = true
	stream.loop_offset = MUSIC_START
	_music = AudioStreamPlayer.new()
	_music.name = "MenuMusic"
	_music.stream = stream
	_music.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_music)
	_update_music_volume()
	_music.play(MUSIC_START)

func _update_music_volume() -> void:
	if _music != null:
		_music.volume_db = linear_to_db(maxf(float(SettingsStore.get_value("music_volume")), 0.0001))

func _set_music_playing(on: bool) -> void:
	if _music == null:
		return
	if on and not _music.playing:
		_music.play(MUSIC_START)
	elif not on:
		_music.stop()

func _ready() -> void:
	_start_menu_music()
	if GameLoader.open_level_select:
		GameLoader.open_level_select = false
		_show_level_select.call_deferred()
	SettingsStore.apply_video()
	SettingsStore.apply_audio(get_tree())
	_hover_grace_ms = Time.get_ticks_msec() + 500

	# "Tutorial" is the second option, copied from Settings so it matches.
	btn_tutorial = btn_settings.duplicate() as Button
	btn_tutorial.name = "BtnTutorial"
	btn_tutorial.text = "TUTORIAL" if btn_settings.text == btn_settings.text.to_upper() else "Tutorial"
	btn_play.get_parent().add_child(btn_tutorial)
	btn_play.get_parent().move_child(btn_tutorial, btn_play.get_index() + 1)
	btn_tutorial.pressed.connect(_show_tutorial)
	btn_play.pressed.connect(_on_play_pressed)
	btn_editor.pressed.connect(_on_editor_pressed)
	btn_level_editor.pressed.connect(_on_level_editor_pressed)
	btn_settings.pressed.connect(_on_settings_pressed)
	btn_quit.pressed.connect(_on_quit_pressed)

	# Hovering a nav button moves the keyboard highlight there too, so the
	# warm focus fill always matches what the player is pointing at.
	for button in _nav_buttons():
		button.mouse_entered.connect(_on_button_hovered.bind(button))

	# (play button icon removed)
	_apply_responsive_layout()
	resized.connect(_apply_responsive_layout)

	# Focus the play button for gamepad/keyboard navigation.
	btn_play.grab_focus()

	# Hide editor buttons in release builds.
	if not _is_debug_build:
		btn_editor.visible = false
		btn_level_editor.visible = false

	# Ensure we're not in a sub-menu.
	_settings_instance = null
	_level_select_instance = null

func _nav_buttons() -> Array[Button]:
	var btns: Array[Button] = [btn_play, btn_tutorial, btn_settings, btn_quit]
	if _is_debug_build:
		btns = [btn_play, btn_tutorial, btn_editor, btn_level_editor, btn_settings, btn_quit]
	return btns

func _setup_play_icon() -> void:
	var icon := load("res://assets/ui/icon_waveform.png") as Texture2D
	if icon != null:
		btn_play.icon = icon
		btn_play.expand_icon = false
		btn_play.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn_play.add_theme_constant_override("h_separation", 12)

func _input(event: InputEvent) -> void:
	# Only let hover move the focus highlight after the player actually moves
	# the mouse, so a stationary pointer at launch can't steal focus from PLAY.
	if event is InputEventMouseMotion and Time.get_ticks_msec() >= _hover_grace_ms:
		_mouse_active = true

func _on_button_hovered(button: Button) -> void:
	if not _mouse_active or button == null:
		return
	if button.is_visible_in_tree() and not button.disabled:
		button.grab_focus()

## Keeps the sidebar and its contents balanced from 960x540 up to 1080p.
func _apply_responsive_layout() -> void:
	if sidebar == null or size.y < 2.0:
		return
	var view := size
	_compact = view.y < 640.0
	var side_w := clampf(view.x * 0.35, 372.0 if _compact else 420.0, 560.0)
	sidebar.offset_left = 0.0
	sidebar.offset_right = side_w

	content_margin.offset_left = 34.0 if _compact else 44.0
	content_margin.offset_right = -24.0 if _compact else -30.0
	content_margin.offset_top = 14.0 if _compact else 24.0
	content_margin.offset_bottom = -14.0 if _compact else -24.0

	content.add_theme_constant_override("separation", 5 if _compact else 8)
	logo.custom_minimum_size = Vector2(0.0, 100.0 if _compact else 140.0)
	equalizer.custom_minimum_size = Vector2(0.0, 16.0 if _compact else 24.0)
	equalizer.bar_width = 3.0 if _compact else 4.0
	divider.visible = not _compact

	button_container.add_theme_constant_override("separation", 6 if _compact else 9)
	btn_play.custom_minimum_size = Vector2(0.0, 44.0 if _compact else 54.0)
	for button in [btn_editor, btn_level_editor, btn_settings, btn_quit]:
		button.custom_minimum_size = Vector2(0.0, 35.0 if _compact else 44.0)
		button.add_theme_font_size_override("font_size", 13 if _compact else 14)

	footer.add_theme_constant_override("separation", 5 if _compact else 8)
	hint_row.add_theme_constant_override("separation", 4 if _compact else 6)
	hint_row.visible = not _compact or view.y >= 500.0
	footer_icons.visible = false

func _on_play_pressed() -> void:
	# First time: show the tutorial, then carry on to the level list.
	if not bool(SettingsStore.get_value("tutorial_seen")):
		_show_tutorial(true)
		return
	_show_level_select()

func _show_tutorial(then_level_select: bool = false) -> void:
	if _tutorial_instance != null:
		return
	_tutorial_instance = TutorialMenu.new()
	_tutorial_instance.closed.connect(func() -> void:
		_tutorial_instance = null
		if then_level_select:
			_show_level_select()
		else:
			btn_tutorial.grab_focus())
	add_child(_tutorial_instance)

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
	_update_music_volume()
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
	_set_music_playing(false)   # the level list is quiet

func _on_level_selected(chart_path: String) -> void:
	# Keep the selection in memory for the gameplay scene. Do not write
	# project.godot: chart choice is session state, not a project setting.
	var is_level := chart_path.begins_with(LevelData.LEVELS_DIR)
	ProjectSettings.set_setting("signal_rider/selected_level", chart_path if is_level else "")
	ProjectSettings.set_setting("signal_rider/selected_chart", "" if is_level else chart_path)

	GameLoader.load_scene("res://src/main.tscn", "Preparing track...", GameLoader.assets_for_session())

func _on_level_select_back() -> void:
	_level_select_instance = null
	_set_music_playing(true)
	btn_play.grab_focus()
