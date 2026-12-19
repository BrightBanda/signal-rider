class_name GameManager
extends Node

# ---------------------------------------------------------------------------
# Signal Rider — Game Manager (Phases 1–6)
# ---------------------------------------------------------------------------
# Owns high-level scene state. Phase 6 adds the Signal Orb / run-end flow;
# later phases will grow run structure, segments and scoring here.
# ---------------------------------------------------------------------------

signal game_over(stats: Dictionary)
signal restart_requested
signal main_menu_requested

const ChartSerializerScript = preload("res://editor/services/chart_serializer.gd")

@onready var bike: CharacterBody3D = _find_bike()

var signal_system: SignalSystem = null
var music: AudioStreamPlayer = null
var rewards: RhythmRewards = null
var level_runtime: LevelRuntime = null

var _game_over: bool = false
var _run_start_time: float = 0.0
var _last_music_cut_msec: int = -1000

func _find_bike() -> CharacterBody3D:
	var b = get_node("../Bike")
	if b:
		return b as CharacterBody3D
	# Fallback: search the tree
	var found = get_tree().get_first_node_in_group("bike")
	if found:
		return found as CharacterBody3D
	return null

func _ready() -> void:
	signal_system = get_node_or_null("../SignalSystem")
	# Fallback: find by group if node path fails (e.g., scene recovery)
	if signal_system == null:
		signal_system = get_tree().get_first_node_in_group("signal_system")
	
	music = get_node_or_null("../MusicConductor") as AudioStreamPlayer
	if music == null:
		music = get_tree().get_first_node_in_group("music_conductor") as AudioStreamPlayer
	
	rewards = get_node_or_null("../RhythmRewards")

	var hud = get_node_or_null("../HUD")
	if hud != null:
		if hud.has_signal("retry_requested"):
			hud.retry_requested.connect(restart)
		if hud.has_signal("main_menu_requested"):
			hud.main_menu_requested.connect(go_to_main_menu)
		if hud.has_signal("level_select_requested"):
			hud.level_select_requested.connect(go_to_level_select)
	
	if signal_system != null and signal_system.has_signal("died"):
		signal_system.died.connect(_on_signal_died)
	else:
		push_warning("GameManager: SignalSystem not found; run-end flow is inactive.")

	# Crash/stumble briefly ducks the music (visual-only impact feedback).
	var rider := bike as Bike
	if rider != null:
		if not rider.crashed.is_connected(_on_bike_crashed):
			rider.crashed.connect(_on_bike_crashed)
		if not rider.stunned.is_connected(_on_bike_stunned):
			rider.stunned.connect(_on_bike_stunned)
	
	if get_node_or_null("../SfxPlayer") == null:
		var sfx := SfxPlayer.new()
		sfx.name = "SfxPlayer"
		get_parent().add_child.call_deferred(sfx)

	_run_start_time = Time.get_ticks_msec() / 1000.0
	# The run's clock starts when the loading screen lets go, not when the scene was built.
	if GameLoader.holding:
		GameLoader.finished.connect(func() -> void: _run_start_time = Time.get_ticks_msec() / 1000.0, CONNECT_ONE_SHOT)

	print("Signal Rider — Phases 1–7: Bicycle + Rhythm + Signal Orb")
	print("Controls: A/D = change lane, P = pedal stroke on the beat (hold for long notes), S = tuck, R = restart")
	print("Track test: 1 = flat, 2 = downhill, 3 = uphill")

	if bike:
		if bike.has_method("get_speed"):
			print("Bike speed: %f" % bike.get_speed())
	else:
		print("WARNING: Bike node not found — GameManager cannot reference it.")

	# Configure the authored chart after MusicConductor and RhythmJudge have
	# finished their own _ready calls.
	call_deferred("_load_session_chart")

## Load the chart chosen in level select, or the saved chart launched by the
## editor's Preview button. A plain gameplay launch keeps the practice loop.
func _load_session_chart() -> void:
	if LevelPreview.is_active():
		_start_level(LevelData.from_dict(LevelPreview.session["level"]))
		add_child(LevelPreview.new())
		return
	var level_path := String(ProjectSettings.get_setting("signal_rider/selected_level", ""))
	if not level_path.is_empty():
		_load_session_level(level_path)
		return
	_add_default_scenery()
	var preview_path := String(ProjectSettings.get_setting("signal_rider/preview_chart", ""))
	var chart_path := preview_path
	if chart_path.is_empty():
		chart_path = String(ProjectSettings.get_setting("signal_rider/selected_chart", ""))
	if chart_path.is_empty():
		return

	if not FileAccess.file_exists(chart_path):
		push_warning("GameManager: chart file not found: %s" % chart_path)
		if not preview_path.is_empty():
			_clear_preview_settings()
		return

	var serializer = ChartSerializerScript.new()
	var chart: ChartData = serializer.load_chart(chart_path)
	if chart == null:
		return

	_apply_chart(chart, not preview_path.is_empty())
	if not preview_path.is_empty():
		add_child(ChartPreview.new())
		var from_sec := float(ProjectSettings.get_setting("signal_rider/preview_start_sec", -1.0))
		if from_sec > 0.0 and music is MusicConductor:
			(music as MusicConductor).begin_clip(from_sec, (music as MusicConductor).clip_end_sec)

## Play a level from the Level Editor: its chart supplies the song and notes,
## and a LevelRuntime plays its world and music events on top.
## Plain chart runs have no level, so give them savanna along the whole road.
func _add_default_scenery() -> void:
	var scenery := Scenery.new()
	scenery.name = "Scenery"
	get_parent().add_child(scenery)
	scenery.build([], 600.0)
	# Plain chart runs get the same stylised sky as levels (natural look).
	StylizedSky.apply(StylizedSky.install(get_node_or_null("../WorldEnvironment") as WorldEnvironment), EnvironmentPresets.get_preset("natural"))

func _load_session_level(level_path: String) -> void:
	var level := LevelData.load_from(level_path)
	if level == null:
		push_warning("GameManager: could not load level %s" % level_path)
		return
	_start_level(level)

func _start_level(level: LevelData) -> void:
	var errors := level.validate()
	if not errors.is_empty():
		push_warning("GameManager: level has problems: %s" % "; ".join(errors))
	if not level.chart_path.is_empty() and FileAccess.file_exists(level.chart_path):
		var chart: ChartData = ChartSerializerScript.new().load_chart(level.chart_path)
		if chart != null:
			_apply_chart(chart, false)
	else:
		push_warning("GameManager: level '%s' has no chart; playing without notes or music." % level.level_name)
	# The scene ships a few test fragments; a level brings its own, so drop them
	# (otherwise levels without fragments still show "0 / 5").
	var pickups := get_node_or_null("../Pickups")
	if pickups != null:
		for c in pickups.get_children():
			c.queue_free()
	if signal_system != null:
		signal_system.reset_fragment_counters()
	level_runtime = LevelRuntime.new()
	level_runtime.name = "LevelRuntime"
	get_parent().add_child(level_runtime)
	level_runtime.setup(level, bike as Bike, music as MusicConductor, get_node_or_null("../Obstacles") as Node3D)
	_apply_preview_start()
	var hud = get_node_or_null("../HUD")
	if hud != null and hud.has_method("show_message"):
		hud.show_message("Level: %s" % level.level_name, 2.0)

## "Preview from here": start the song, the notes and the bike partway in.
func _apply_preview_start() -> void:
	if not LevelPreview.is_active():
		return
	var start_sec := float(LevelPreview.session.get("start_sec", -1.0))
	if start_sec < 0.0:
		return
	var distance := float(LevelPreview.session.get("start_distance", 0.0))
	var conductor := music as MusicConductor
	if conductor != null:
		conductor.begin_clip(start_sec, conductor.clip_end_sec)
		if level_runtime != null:
			distance = level_runtime.speed_map.base_to_real(distance)   # the session holds base metres
			level_runtime.skip_to(distance, conductor.get_beat_position(start_sec))
	# The debug track selector parks the bike at the start on a deferred call,
	# so wait for it before moving the bike.
	await get_tree().process_frame
	await get_tree().process_frame
	if bike is Bike:
		var b := bike as Bike
		b.global_position.z = -distance
		b.speed = maxf(b.speed, b.cruise_speed)

func _apply_chart(chart: ChartData, is_preview: bool) -> void:
	var entries: Array = []
	for i in range(chart.notes.size()):
		var entry: Dictionary = chart.notes[i].to_dict()
		entry["index"] = i
		entries.append(entry)

	var judge = get_node_or_null("../RhythmJudge")
	if judge != null and judge.has_method("load_linear_chart"):
		judge.load_linear_chart(entries)
	else:
		push_warning("GameManager: RhythmJudge cannot load an authored chart.")

	if music != null and music is MusicConductor:
		var conductor := music as MusicConductor
		var stream: AudioStream = null
		var audio_path := _resolve_audio_path(chart.song_path)
		if not audio_path.is_empty():
			stream = ResourceLoader.load(audio_path) as AudioStream
		if stream != null:
			conductor.stop()
			conductor.use_generated_track = false
			conductor.stream = stream
			conductor.volume_db = -8.0
		else:
			push_warning("GameManager: chart audio missing, keeping generated music: %s" % chart.song_path)
			conductor.use_generated_track = true
		conductor.chart_offset_sec = chart.offset_sec
		conductor.beats_per_bar = maxi(int(chart.time_signature[0]) if chart.time_signature.size() > 0 else 4, 1)
		conductor.auto_start = true
		conductor.set_bpm(maxf(chart.bpm, 1.0))
		if not conductor.playing:
			conductor.play()
			conductor.hold_if_loading()
		conductor.begin_clip(chart.clip_start_sec, chart.clip_end_sec)
		if not conductor.clip_ended.is_connected(_on_clip_ended):
			conductor.clip_ended.connect(_on_clip_ended)

	var hud = get_node_or_null("../HUD")
	if hud != null and hud.has_method("show_message"):
		var label := "Preview" if is_preview else "Chart"
		hud.show_message("%s: %s" % [label, chart.song_path.get_file()], 2.0)

	print("Loaded authored chart: %s (%d notes, %.1f BPM)" % [
		chart.song_path.get_file(),
		chart.notes.size(),
		chart.bpm,
	])

func _resolve_audio_path(path: String) -> String:
	if path.is_empty():
		return path
	if FileAccess.file_exists(path):
		return path
	# Older charts stored only the audio filename.
	var folders: Array[String] = ["res://assets/music/", "res://src/music/"]
	for folder in folders:
		var candidate: String = folder.path_join(path.get_file())
		if FileAccess.file_exists(candidate):
			return candidate
	return path

func _clear_preview_settings() -> void:
	ProjectSettings.set_setting("signal_rider/preview_chart", "")
	ProjectSettings.set_setting("signal_rider/preview_from_editor", false)

func _process(_delta: float) -> void:
	# Phase 6 owns the Signal Orb; run flow stays here for later phases.
	pass

func _on_signal_died() -> void:
	_end_run(false)

func _on_bike_crashed(_collider: Node) -> void:
	_cut_music_for_crash()

func _on_bike_stunned(_seconds: float) -> void:
	_cut_music_for_crash()

## A crash emits both crashed and stunned in the same frame; only cut once.
func _cut_music_for_crash() -> void:
	var now := Time.get_ticks_msec()
	if now - _last_music_cut_msec < 100:
		return
	_last_music_cut_msec = now
	if music != null and music is MusicConductor:
		(music as MusicConductor).cut_for(0.5)

## The chart's clip reached its end: the song is finished.
func _on_clip_ended() -> void:
	_end_run(true)

func _end_run(completed: bool) -> void:
	if _game_over:
		return
	_game_over = true
	
	var run_time = Time.get_ticks_msec() / 1000.0 - _run_start_time
	
	# Collect stats
	var stats = {
		"score": 0,
		"max_combo": 0,
		"accuracy": 0.0,
		"signal_collected": 0,
		"signal_total": 0,
		"distance": 0.0,
		"time": run_time,
		"completed": completed,
	}
	
	if rewards != null:
		if rewards.has_method("get_score"):
			stats["score"] = rewards.get_score()
		if rewards.has_method("get_max_combo"):
			stats["max_combo"] = rewards.get_max_combo()
		if rewards.has_method("get_accuracy"):
			stats["accuracy"] = rewards.get_accuracy()
	
	if signal_system != null:
		if signal_system.has_method("get_collected_count"):
			stats["signal_collected"] = signal_system.get_collected_count()
		if signal_system.has_method("get_total_count"):
			stats["signal_total"] = signal_system.get_total_count()
	
	if bike != null:
		if bike.has_method("get_distance"):
			stats["distance"] = bike.get_distance()
	
	print("SONG COMPLETE — run ended." if completed else "SIGNAL LOST — run ended.")
	
	if bike != null:
		bike.set_physics_process(false)
	if music != null and music.has_method("stop"):
		music.stop()
	
	if not LevelPreview.is_active():
		var played := String(ProjectSettings.get_setting("signal_rider/selected_level", ""))
		if played.is_empty():
			played = String(ProjectSettings.get_setting("signal_rider/selected_chart", ""))
		SaveStore.record_run(played, stats)

	game_over.emit(stats)

func is_game_over() -> bool:
	return _game_over

func restart() -> void:
	get_tree().paused = false
	GameLoader.reload_current()

func go_to_level_select() -> void:
	GameLoader.open_level_select = true
	go_to_main_menu()

func go_to_main_menu() -> void:
	get_tree().paused = false
	if LevelPreview.is_active():
		LevelPreview.back_to_editor(get_tree())
		return
	if bool(ProjectSettings.get_setting("signal_rider/preview_from_editor", false)):
		_clear_preview_settings()
	GameLoader.load_scene(GameLoader.MENU_SCENE, "Back to the menu...")
