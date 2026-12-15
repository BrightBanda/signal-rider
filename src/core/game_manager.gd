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

var _game_over: bool = false
var _run_start_time: float = 0.0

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
	
	if signal_system != null and signal_system.has_signal("died"):
		signal_system.died.connect(_on_signal_died)
	else:
		push_warning("GameManager: SignalSystem not found; run-end flow is inactive.")
	
	_run_start_time = Time.get_ticks_msec() / 1000.0

	print("Signal Rider — Phases 1–7: Bicycle + Rhythm + Signal Orb")
	print("Controls: A/D = change lane, P = pedal stroke on the beat (hold for long notes), R = restart")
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
	
	game_over.emit(stats)

func is_game_over() -> bool:
	return _game_over

func restart() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()

func go_to_main_menu() -> void:
	get_tree().paused = false
	if bool(ProjectSettings.get_setting("signal_rider/preview_from_editor", false)):
		_clear_preview_settings()
	get_tree().change_scene_to_file("res://src/ui/menus/main_menu.tscn")
