extends Window
class_name SettingsMenu

# ---------------------------------------------------------------------------
# Signal Rider — Settings Menu
# ---------------------------------------------------------------------------
# Handles audio, video, gameplay, and control settings.
# Settings are saved to ProjectSettings for persistence.
# ---------------------------------------------------------------------------

signal settings_closed

@onready var btn_close: Button = $VBoxContainer/Header/BtnClose
@onready var tabs: TabContainer = $VBoxContainer/Tabs

# Audio
@onready var master_slider: HSlider = $VBoxContainer/Tabs/AudioTab/AudioMasterSlider
@onready var music_slider: HSlider = $VBoxContainer/Tabs/AudioTab/AudioMusicSlider
@onready var sfx_slider: HSlider = $VBoxContainer/Tabs/AudioTab/AudioSFXSlider

# Video
@onready var vsync_check: CheckBox = $VBoxContainer/Tabs/VideoTab/VideoVSync
@onready var fullscreen_check: CheckBox = $VBoxContainer/Tabs/VideoTab/VideoFullscreen
@onready var resolution_option: OptionButton = $VBoxContainer/Tabs/VideoTab/VideoResolution

# Gameplay
@onready var calibration_spin: SpinBox = $VBoxContainer/Tabs/GameplayTab/GameplayCalibration
@onready var timing_window_spin: SpinBox = $VBoxContainer/Tabs/GameplayTab/GameplayTimingWindow
@onready var approach_spin: SpinBox = $VBoxContainer/Tabs/GameplayTab/GameplayApproach

const SETTINGS_PREFIX = "signal_rider/"

func _ready() -> void:
	btn_close.pressed.connect(_on_close_pressed)
	
	_setup_sliders()
	_setup_video_options()
	_load_settings()
	
	# Connect change signals
	master_slider.value_changed.connect(_on_master_changed)
	music_slider.value_changed.connect(_on_music_changed)
	sfx_slider.value_changed.connect(_on_sfx_changed)
	vsync_check.toggled.connect(_on_vsync_changed)
	fullscreen_check.toggled.connect(_on_fullscreen_changed)
	resolution_option.item_selected.connect(_on_resolution_changed)
	calibration_spin.value_changed.connect(_on_calibration_changed)
	timing_window_spin.value_changed.connect(_on_timing_window_changed)
	approach_spin.value_changed.connect(_on_approach_changed)

func _setup_sliders() -> void:
	for slider in [master_slider, music_slider, sfx_slider]:
		slider.min_value = 0.0
		slider.max_value = 1.0
		slider.step = 0.01

func _setup_video_options() -> void:
	resolution_option.clear()
	var resolutions = [
		Vector2(1280, 720),
		Vector2(1366, 768),
		Vector2(1600, 900),
		Vector2(1920, 1080),
		Vector2(2560, 1440),
		Vector2(3840, 2160),
	]
	for res in resolutions:
		resolution_option.add_item("%dx%d" % [int(res.x), int(res.y)])
	
	# Try to select current resolution
	var current = DisplayServer.window_get_size()
	for i in range(resolutions.size()):
		if resolutions[i] == current:
			resolution_option.select(i)
			break

func _load_settings() -> void:
	# Audio
	master_slider.value = ProjectSettings.get_setting("%smaster_volume" % SETTINGS_PREFIX, 1.0)
	music_slider.value = ProjectSettings.get_setting("%smusic_volume" % SETTINGS_PREFIX, 1.0)
	sfx_slider.value = ProjectSettings.get_setting("%ssfx_volume" % SETTINGS_PREFIX, 1.0)
	
	# Apply audio volumes immediately
	_set_master_volume(master_slider.value)
	
	# Video
	vsync_check.button_pressed = ProjectSettings.get_setting("%svsync" % SETTINGS_PREFIX, true)
	fullscreen_check.button_pressed = ProjectSettings.get_setting("%sfullscreen" % SETTINGS_PREFIX, true)
	
	# Gameplay
	calibration_spin.value = ProjectSettings.get_setting("%scalibration_offset_ms" % SETTINGS_PREFIX, 0.0)
	timing_window_spin.value = ProjectSettings.get_setting("%stiming_window_ms" % SETTINGS_PREFIX, 150.0)
	approach_spin.value = ProjectSettings.get_setting("%sapproach_seconds" % SETTINGS_PREFIX, 2.0)

func _save_setting(key: String, value: Variant) -> void:
	ProjectSettings.set_setting("%s%s" % [SETTINGS_PREFIX, key], value)
	ProjectSettings.save()

# Audio callbacks
func _on_master_changed(value: float) -> void:
	_save_setting("master_volume", value)
	_set_master_volume(value)

func _on_music_changed(value: float) -> void:
	_save_setting("music_volume", value)
	# Music volume applied via MusicConductor when it exists
	if has_node("/root/Main/MusicConductor"):
		var conductor = get_node("/root/Main/MusicConductor")
		if conductor != null:
			conductor.volume_db = lerpf(-80.0, 0.0, value * master_slider.value)

func _on_sfx_changed(value: float) -> void:
	_save_setting("sfx_volume", value)

func _set_master_volume(value: float) -> void:
	# -80 dB to 0 dB
	var db = lerpf(-80.0, 0.0, value)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Master"), db)

# Video callbacks
func _on_vsync_changed(pressed: bool) -> void:
	_save_setting("vsync", pressed)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if pressed else DisplayServer.VSYNC_DISABLED)

func _on_fullscreen_changed(pressed: bool) -> void:
	_save_setting("fullscreen", pressed)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if pressed else DisplayServer.WINDOW_MODE_WINDOWED)

func _on_resolution_changed(index: int) -> void:
	var resolutions = [
		Vector2(1280, 720),
		Vector2(1366, 768),
		Vector2(1600, 900),
		Vector2(1920, 1080),
		Vector2(2560, 1440),
		Vector2(3840, 2160),
	]
	if index >= 0 and index < resolutions.size():
		var res = resolutions[index]
		DisplayServer.window_set_size(Vector2i(int(res.x), int(res.y)))

# Gameplay callbacks
func _on_calibration_changed(value: float) -> void:
	_save_setting("calibration_offset_ms", value)
	# Apply to MusicConductor if in game
	if has_node("/root/Main/MusicConductor"):
		var conductor = get_node("/root/Main/MusicConductor")
		if conductor != null:
			conductor.set_calibration_offset_ms(value)

func _on_timing_window_changed(value: float) -> void:
	_save_setting("timing_window_ms", value)
	if has_node("/root/Main/MusicConductor"):
		var conductor = get_node("/root/Main/MusicConductor")
		if conductor != null:
			conductor.set_input_buffer_ms(value)

func _on_approach_changed(value: float) -> void:
	_save_setting("approach_seconds", value)
	if has_node("/root/Main/RhythmJudge"):
		var judge = get_node("/root/Main/RhythmJudge")
		if judge != null:
			judge.approach_seconds = value

func _on_close_pressed() -> void:
	settings_closed.emit()
	queue_free()

func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_on_close_pressed()