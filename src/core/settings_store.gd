class_name SettingsStore
extends RefCounted

# ---------------------------------------------------------------------------
# Signal Rider — Settings Store
# ---------------------------------------------------------------------------
# Small persistent wrapper around user://settings.cfg. Menus write here and
# the HUD/conductor read from it, so settings survive scene changes and runs.
# ---------------------------------------------------------------------------

const PATH := "user://settings.cfg"
const SECTION := "settings"

const DEFAULTS := {
	"master_volume": 0.8,
	"music_volume": 0.7,
	"sfx_volume": 0.8,
	"note_hit_volume": 0.8,   # 0 turns the note hit sound off
	"tutorial_seen": false,   # the tutorial opens by itself the first time Play is pressed
	"vsync": true,
	"fullscreen": false,
	"video_configured": false,
	"window_width": 1152,
	"window_height": 648,
	"calibration_offset_ms": 0.0,
	"timing_window_ms": 150.0,
	"approach_seconds": 2.0,
}

const RESOLUTIONS: Array[Vector2i] = [
	Vector2i(1152, 648),
	Vector2i(1280, 720),
	Vector2i(1366, 768),
	Vector2i(1600, 900),
	Vector2i(1920, 1080),
	Vector2i(2560, 1440),
	Vector2i(3840, 2160),
]

static var _config: ConfigFile = null

static func _ensure_loaded() -> void:
	if _config != null:
		return
	_config = ConfigFile.new()
	_config.load(PATH)
	for key in DEFAULTS.keys():
		if not _config.has_section_key(SECTION, key):
			_config.set_value(SECTION, key, DEFAULTS[key])

static func get_value(key: String, fallback: Variant = null) -> Variant:
	_ensure_loaded()
	if _config.has_section_key(SECTION, key):
		return _config.get_value(SECTION, key)
	if DEFAULTS.has(key):
		return DEFAULTS[key]
	return fallback

static func set_value(key: String, value: Variant) -> void:
	_ensure_loaded()
	_config.set_value(SECTION, key, value)
	_config.save(PATH)

static func has_saved_settings() -> bool:
	return FileAccess.file_exists(PATH)

static func reset() -> void:
	_config = ConfigFile.new()
	for key in DEFAULTS.keys():
		_config.set_value(SECTION, key, DEFAULTS[key])
	_config.save(PATH)
	apply_all()

static func apply_all(tree: SceneTree = null) -> void:
	apply_video()
	apply_audio(tree)
	apply_gameplay(tree)

static func apply_audio(tree: SceneTree = null) -> void:
	var tree_ref := tree if tree != null else Engine.get_main_loop() as SceneTree
	var master := clampf(float(get_value("master_volume")), 0.0, 1.0)
	var music := clampf(float(get_value("music_volume")), 0.0, 1.0)
	var sfx := clampf(float(get_value("sfx_volume")), 0.0, 1.0)

	var master_bus := AudioServer.get_bus_index("Master")
	if master_bus >= 0:
		AudioServer.set_bus_volume_db(master_bus, linear_to_db(maxf(master, 0.0001)))

	var sfx_bus := AudioServer.get_bus_index("SFX")
	if sfx_bus >= 0:
		AudioServer.set_bus_volume_db(sfx_bus, linear_to_db(maxf(master * sfx, 0.0001)))

	var conductor := _find(tree_ref, "music_conductor")
	if conductor != null and conductor is AudioStreamPlayer:
		conductor.set("volume_db", linear_to_db(maxf(master * music, 0.0001)))

static func apply_video() -> void:
	# Don't resize or switch modes until the player has explicitly changed a
	# video setting. Saving an audio preference must not reset the window.
	if not has_saved_settings() or not bool(get_value("video_configured")):
		return

	var vsync := bool(get_value("vsync"))
	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED
	)

	var fullscreen := bool(get_value("fullscreen"))
	DisplayServer.window_set_mode(
		DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen
		else DisplayServer.WINDOW_MODE_WINDOWED
	)

	if not fullscreen:
		var width := int(get_value("window_width"))
		var height := int(get_value("window_height"))
		var target := Vector2i(width, height)
		if DisplayServer.window_get_size() != target:
			DisplayServer.window_set_size(target)

static func apply_gameplay(tree: SceneTree = null) -> void:
	var tree_ref := tree if tree != null else Engine.get_main_loop() as SceneTree
	var conductor := _find(tree_ref, "music_conductor")
	if conductor != null:
		if conductor.has_method("set_calibration_offset_ms"):
			conductor.set_calibration_offset_ms(float(get_value("calibration_offset_ms")))
		if conductor.has_method("set_input_buffer_ms"):
			conductor.set_input_buffer_ms(float(get_value("timing_window_ms")))

	var judge := _find(tree_ref, "rhythm_judge")
	if judge != null:
		judge.set("approach_seconds", float(get_value("approach_seconds")))

static func _find(tree: SceneTree, group: String) -> Node:
	if tree == null:
		return null
	return tree.get_first_node_in_group(group)
