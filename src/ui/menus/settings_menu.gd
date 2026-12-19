extends Control
class_name SettingsMenu

# ---------------------------------------------------------------------------
# Signal Rider — Settings Menu
# ---------------------------------------------------------------------------
# Audio, video and gameplay settings stored in user://settings.cfg.
# ---------------------------------------------------------------------------

signal settings_closed

@onready var btn_close: Button = $Center/Panel/Margin/Content/Header/BtnClose
@onready var tabs: TabContainer = $Center/Panel/Margin/Content/Tabs

# Audio
@onready var master_slider: HSlider = $Center/Panel/Margin/Content/Tabs/AudioTab/AudioMasterSlider
@onready var music_slider: HSlider = $Center/Panel/Margin/Content/Tabs/AudioTab/AudioMusicSlider
@onready var sfx_slider: HSlider = $Center/Panel/Margin/Content/Tabs/AudioTab/AudioSFXSlider
@onready var master_label: Label = $Center/Panel/Margin/Content/Tabs/AudioTab/AudioMasterLabel
@onready var music_label: Label = $Center/Panel/Margin/Content/Tabs/AudioTab/AudioMusicLabel
@onready var sfx_label: Label = $Center/Panel/Margin/Content/Tabs/AudioTab/AudioSFXLabel

# Video
@onready var vsync_check: CheckBox = $Center/Panel/Margin/Content/Tabs/VideoTab/VideoVSync
@onready var fullscreen_check: CheckBox = $Center/Panel/Margin/Content/Tabs/VideoTab/VideoFullscreen
@onready var resolution_option: OptionButton = $Center/Panel/Margin/Content/Tabs/VideoTab/VideoResolution

# Gameplay
@onready var calibration_spin: SpinBox = $Center/Panel/Margin/Content/Tabs/GameplayTab/GameplayCalibration
@onready var timing_window_spin: SpinBox = $Center/Panel/Margin/Content/Tabs/GameplayTab/GameplayTimingWindow
@onready var approach_spin: SpinBox = $Center/Panel/Margin/Content/Tabs/GameplayTab/GameplayApproach

var note_hit_slider: HSlider
var note_hit_label: Label

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_add_note_hit_slider()
	_add_clear_data()

	btn_close.pressed.connect(_on_close_pressed)
	_setup_sliders()
	_setup_video_options()
	_load_settings()
	_setup_tab_titles()

	# Connect only after loading so setup does not write or apply values.
	master_slider.value_changed.connect(_on_master_changed)
	music_slider.value_changed.connect(_on_music_changed)
	sfx_slider.value_changed.connect(_on_sfx_changed)
	vsync_check.toggled.connect(_on_vsync_changed)
	fullscreen_check.toggled.connect(_on_fullscreen_changed)
	resolution_option.item_selected.connect(_on_resolution_changed)
	calibration_spin.value_changed.connect(_on_calibration_changed)
	timing_window_spin.value_changed.connect(_on_timing_window_changed)
	approach_spin.value_changed.connect(_on_approach_changed)

	btn_close.grab_focus()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			_on_close_pressed()
			get_viewport().set_input_as_handled()

## "Note Hit Sound" slider under the SFX one, copied from it so it looks the same.
func _add_note_hit_slider() -> void:
	note_hit_label = sfx_label.duplicate() as Label
	note_hit_slider = sfx_slider.duplicate() as HSlider
	var parent := sfx_slider.get_parent()
	parent.add_child(note_hit_label)
	parent.move_child(note_hit_label, sfx_slider.get_index() + 1)
	parent.add_child(note_hit_slider)
	parent.move_child(note_hit_slider, note_hit_label.get_index() + 1)
	note_hit_slider.min_value = 0.0
	note_hit_slider.max_value = 1.0
	note_hit_slider.step = 0.01
	note_hit_slider.value = float(SettingsStore.get_value("note_hit_volume"))
	_update_note_hit_label()
	note_hit_slider.value_changed.connect(func(v: float) -> void:
		SettingsStore.set_value("note_hit_volume", v)
		_update_note_hit_label())

func _update_note_hit_label() -> void:
	var v := note_hit_slider.value
	note_hit_label.text = "Note Hit Sound   " + ("Off" if v <= 0.001 else "%d%%" % roundi(v * 100.0))

## "Clear Data" at the bottom of the Gameplay tab: wipes progress and settings.
func _add_clear_data() -> void:
	var tab := calibration_spin.get_parent()
	var btn := Button.new()
	btn.text = "Clear Data"
	btn.tooltip_text = "Delete all saved scores, grades and settings"
	tab.add_child(btn)
	var dialog := ConfirmationDialog.new()
	dialog.title = "Clear Data"
	dialog.dialog_text = "Delete all saved scores, grades and settings?\nThis cannot be undone."
	dialog.ok_button_text = "Clear"
	dialog.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(dialog)
	btn.pressed.connect(dialog.popup_centered)
	dialog.confirmed.connect(func() -> void:
		SaveStore.clear()
		SettingsStore.reset()
		_load_settings()
		note_hit_slider.value = float(SettingsStore.get_value("note_hit_volume")))

func _setup_tab_titles() -> void:
	tabs.set_tab_title(0, "Audio")
	tabs.set_tab_title(1, "Video")
	tabs.set_tab_title(2, "Gameplay")
	tabs.set_tab_title(3, "Controls")
	tabs.current_tab = 0

func _setup_sliders() -> void:
	for slider in [master_slider, music_slider, sfx_slider]:
		slider.min_value = 0.0
		slider.max_value = 1.0
		slider.step = 0.01

func _setup_video_options() -> void:
	resolution_option.clear()
	for resolution in SettingsStore.RESOLUTIONS:
		resolution_option.add_item("%dx%d" % [resolution.x, resolution.y])

	var saved := Vector2i(
		int(SettingsStore.get_value("window_width")),
		int(SettingsStore.get_value("window_height"))
	)
	var selected := 0
	for i in range(SettingsStore.RESOLUTIONS.size()):
		if SettingsStore.RESOLUTIONS[i] == saved:
			selected = i
			break
	resolution_option.select(selected)

func _load_settings() -> void:
	master_slider.value = float(SettingsStore.get_value("master_volume"))
	music_slider.value = float(SettingsStore.get_value("music_volume"))
	sfx_slider.value = float(SettingsStore.get_value("sfx_volume"))
	_update_audio_labels()

	vsync_check.button_pressed = bool(SettingsStore.get_value("vsync"))
	fullscreen_check.button_pressed = bool(SettingsStore.get_value("fullscreen"))

	calibration_spin.value = float(SettingsStore.get_value("calibration_offset_ms"))
	timing_window_spin.value = float(SettingsStore.get_value("timing_window_ms"))
	approach_spin.value = float(SettingsStore.get_value("approach_seconds"))

func _update_audio_labels() -> void:
	master_label.text = "Master Volume   %d%%" % roundi(master_slider.value * 100.0)
	music_label.text = "Music Volume   %d%%" % roundi(music_slider.value * 100.0)
	sfx_label.text = "SFX Volume   %d%%" % roundi(sfx_slider.value * 100.0)

# Audio callbacks
func _on_master_changed(value: float) -> void:
	SettingsStore.set_value("master_volume", value)
	_update_audio_labels()
	SettingsStore.apply_audio(get_tree())

func _on_music_changed(value: float) -> void:
	SettingsStore.set_value("music_volume", value)
	_update_audio_labels()
	SettingsStore.apply_audio(get_tree())

func _on_sfx_changed(value: float) -> void:
	SettingsStore.set_value("sfx_volume", value)
	_update_audio_labels()
	SettingsStore.apply_audio(get_tree())

# Video callbacks
func _on_vsync_changed(pressed: bool) -> void:
	SettingsStore.set_value("vsync", pressed)
	SettingsStore.set_value("video_configured", true)
	SettingsStore.apply_video()

func _on_fullscreen_changed(pressed: bool) -> void:
	SettingsStore.set_value("fullscreen", pressed)
	SettingsStore.set_value("video_configured", true)
	SettingsStore.apply_video()

func _on_resolution_changed(index: int) -> void:
	if index < 0 or index >= SettingsStore.RESOLUTIONS.size():
		return
	var resolution := SettingsStore.RESOLUTIONS[index]
	SettingsStore.set_value("window_width", resolution.x)
	SettingsStore.set_value("window_height", resolution.y)
	SettingsStore.set_value("video_configured", true)
	SettingsStore.apply_video()

# Gameplay callbacks
func _on_calibration_changed(value: float) -> void:
	SettingsStore.set_value("calibration_offset_ms", value)
	SettingsStore.apply_gameplay(get_tree())

func _on_timing_window_changed(value: float) -> void:
	SettingsStore.set_value("timing_window_ms", value)
	SettingsStore.apply_gameplay(get_tree())

func _on_approach_changed(value: float) -> void:
	SettingsStore.set_value("approach_seconds", value)
	SettingsStore.apply_gameplay(get_tree())

func _on_close_pressed() -> void:
	settings_closed.emit()
	queue_free()
