extends Node

# ---------------------------------------------------------------------------
# Signal Rider — Game loader (autoload "GameLoader")
# ---------------------------------------------------------------------------
# One path into every gameplay scene: the level select, the editors' previews
# and retry/restart all go through load_scene().
#
#   1. The loading screen covers everything (own top canvas layer, so it
#      survives the scene change).
#   2. The scene and the assets the run will need (song, car/deer models) load
#      on background threads, with a real progress bar.
#   3. The scene is swapped in. The game is "held" while this screen is up:
#        - the music is muted and its clock frozen (MusicConductor.hold),
#        - the signal orb does not drain, input is ignored.
#      The tree is NOT paused, so animations, physics and shaders run and the
#      first frames (rider pose, props, shader compiles) happen behind the
#      screen instead of in front of the player.
#   4. After a short warm-up the screen fades out, then the hold is released:
#      music, movement and notes all start together on the same frame.
#
# `holding` is the only flag other systems read.
# ---------------------------------------------------------------------------

signal finished

const SCREEN := preload("res://src/ui/loading/loading_screen.tscn")
const MIN_SHOW := 0.8       # seconds, so it never flashes
const WARM_FRAMES := 45     # frames the new scene renders behind the screen
const FADE := 0.4
const MENU_SCENE := "res://src/ui/menus/main_menu.tscn"

var _sfx_task: int = -1
## Set to make the main menu open its level list as soon as it appears.
var open_level_select: bool = false
var holding: bool = false
var busy: bool = false
var _kept: Array = []        # preloaded resources, kept alive until the next load

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

## Show the loading screen, load `path` (plus `assets`), switch to it and start
## the run once it is ready.
func load_scene(path: String, text: String = "Loading...", assets: Array = []) -> void:
	if busy:
		return
	busy = true
	holding = true
	_run(path, text, assets)

## Restart the current gameplay scene through the same path.
func reload_current(text: String = "Restarting...") -> void:
	var scene := get_tree().current_scene
	if scene == null or scene.scene_file_path.is_empty():
		return
	load_scene(scene.scene_file_path, text, assets_for_session())

func _run(path: String, text: String, assets: Array) -> void:
	if path != MENU_SCENE:
		var sfx_task := WorkerThreadPool.add_task(SfxBank.warm)   # sound effects are built while loading
		_sfx_task = sfx_task
	var tree := get_tree()
	tree.paused = false
	var layer := CanvasLayer.new()
	layer.layer = 128
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	var screen := SCREEN.instantiate() as LoadingScreen
	layer.add_child(screen)
	tree.root.add_child(layer)
	screen.set_status(text)
	screen.set_fraction(0.0)
	var started := Time.get_ticks_msec()
	var is_menu := path == MENU_SCENE   # menus are light: short screen, little warm-up
	var min_show := 0.05 if is_menu else MIN_SHOW
	var warm_frames := 2 if is_menu else WARM_FRAMES
	var fade := 0.15 if is_menu else FADE
	_kept.clear()

	# 1. Load on background threads.
	var wanted: Array[String] = [path]
	for a in assets:
		if String(a) != "" and ResourceLoader.exists(String(a)) and not wanted.has(String(a)):
			wanted.append(String(a))
	for p in wanted:
		ResourceLoader.load_threaded_request(p)
	while true:
		var pending := false
		var progress := 0.0
		for p in wanted:
			var info: Array = []
			var status := ResourceLoader.load_threaded_get_status(p, info)
			if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				pending = true
				progress += float(info[0]) if info.size() > 0 else 0.0
			else:
				progress += 1.0
		screen.set_fraction(0.45 * progress / float(wanted.size()))
		if not pending:
			break
		await tree.process_frame
	var packed := ResourceLoader.load_threaded_get(path) as PackedScene
	for i in range(1, wanted.size()):
		_kept.append(ResourceLoader.load_threaded_get(wanted[i]))
	if packed == null:
		push_error("GameLoader: could not load %s" % path)
		_finish(layer, true)
		return
	while float(Time.get_ticks_msec() - started) / 1000.0 < min_show:
		screen.set_fraction(minf(0.45 + 0.1 * float(Time.get_ticks_msec() - started) / (min_show * 1000.0), 0.55))
		await tree.process_frame

	# 2. Build the world behind the screen.
	screen.set_status("Building the world...")
	screen.set_fraction(0.55)
	await tree.process_frame
	if _sfx_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_sfx_task)
		_sfx_task = -1
	tree.change_scene_to_packed(packed)
	await tree.scene_changed

	# 3. Warm up: let the scene finish setting itself up and draw some frames.
	screen.set_status("Getting ready...")
	var wait_for_level := _expects_level()
	var guard := 0
	while wait_for_level and tree.get_first_node_in_group("level_runtime") == null and guard < 300:
		guard += 1
		await tree.process_frame
	for i in warm_frames:
		screen.set_fraction(0.6 + 0.4 * float(i) / float(warm_frames))
		await tree.process_frame

	# 4. Uncover, then start.
	screen.set_fraction(1.0)
	var tw := create_tween()
	tw.tween_property(screen, "modulate:a", 0.0, fade)
	await tw.finished
	_finish(layer, false)

func _finish(layer: Node, _failed: bool) -> void:
	holding = false
	get_tree().call_group("music_conductor", "release_hold")
	layer.queue_free()
	busy = false
	finished.emit()

func _expects_level() -> bool:
	return LevelPreview.is_active() or String(ProjectSettings.get_setting("signal_rider/selected_level", "")) != ""

# --- what the next run needs ---------------------------------------------------

## The song and models the current selection will use, so they are already in
## memory when the scene needs them.
func assets_for_session() -> Array:
	var out: Array = []
	var level: LevelData = null
	var chart_path := ""
	if LevelPreview.is_active():
		level = LevelData.from_dict(LevelPreview.session["level"])
	else:
		var level_path := String(ProjectSettings.get_setting("signal_rider/selected_level", ""))
		if level_path != "":
			level = LevelData.load_from(level_path)
		else:
			chart_path = String(ProjectSettings.get_setting("signal_rider/preview_chart", ""))
			if chart_path == "":
				chart_path = String(ProjectSettings.get_setting("signal_rider/selected_chart", ""))
	if level != null:
		chart_path = level.chart_path
		for ev in level.events:
			var kind := ""
			if ev.type == "obstacle":
				kind = String(ev.params.get("kind", ""))
			elif ev.type == "oncoming_vehicle":
				kind = String(ev.params.get("vehicle", ""))
				if kind == "deer":
					_add_unique(out, VehicleSystem.STAG_MODEL)
				if kind == "car":
					_add_unique(out, CarModels.model_path("nissan"))
					_add_unique(out, CarModels.model_path("range_rover"))
			if CarModels.has_model(kind):
				_add_unique(out, CarModels.model_path(kind))
	if chart_path != "" and FileAccess.file_exists(chart_path):
		var chart = load("res://editor/services/chart_serializer.gd").new().load_chart(chart_path)
		if chart != null:
			_add_unique(out, _resolve_audio(String(chart.song_path)))
	return out

func _add_unique(list: Array, item: String) -> void:
	if item != "" and not list.has(item):
		list.append(item)

func _resolve_audio(path: String) -> String:
	if path.is_empty() or FileAccess.file_exists(path):
		return path
	for folder in ["res://assets/music/", "res://src/music/"]:
		var candidate: String = String(folder).path_join(path.get_file())
		if FileAccess.file_exists(candidate):
			return candidate
	return path
