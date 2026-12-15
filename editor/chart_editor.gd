extends Control
class_name ChartEditor

# ---------------------------------------------------------------------------
# Signal Rider — Chart Editor (Main Controller)
# ---------------------------------------------------------------------------
# Root node for the chart editor. Coordinates all components and services.
# ---------------------------------------------------------------------------

@onready var audio_player: EditorAudioPlayer = $Services/EditorAudioPlayer
@onready var chart_serializer: ChartSerializer = $Services/ChartSerializer
@onready var bpm_detector: BPMDetector = $Services/BPMDetector
@onready var waveform_analyzer: WaveformAnalyzer = $Services/WaveformAnalyzer
@onready var editor_state: ChartEditorState = $Services/ChartEditorState

@onready var toolbar: EditorToolbar = $UI/TopPanel/Toolbar
@onready var timeline: Timeline = $UI/TimelineArea/Timeline
@onready var audio_controls: AudioControls = $UI/BottomPanel/AudioControls
@onready var bpm_controls: BPMControls = $UI/BottomPanel/BPMControls
@onready var note_inspector: NoteInspector = $UI/BottomPanel/RightPanel/NoteInspector
@onready var song_info: SongInfoPanel = $UI/TopPanel/SongInfoPanel

var _current_chart: ChartData = null
var _current_audio_path: String = ""
var _waveform_data: WaveformData = null

func _ready() -> void:
	# Connect audio player signals
	audio_player.playback_started.connect(_on_playback_started)
	audio_player.playback_paused.connect(_on_playback_paused)
	audio_player.playback_stopped.connect(_on_playback_stopped)
	audio_player.position_changed.connect(_on_position_changed)
	audio_player.duration_changed.connect(_on_duration_changed)
	audio_player.audio_loaded.connect(_on_audio_loaded)
	audio_player.error_occurred.connect(_on_audio_error)
	
	# Connect toolbar signals
	toolbar.new_chart_requested.connect(_on_new_chart)
	toolbar.open_chart_requested.connect(_on_open_chart)
	toolbar.save_chart_requested.connect(_on_save_chart)
	toolbar.save_as_chart_requested.connect(_on_save_as_chart)
	toolbar.load_audio_requested.connect(_on_load_audio)
	toolbar.undo_requested.connect(_on_undo)
	toolbar.redo_requested.connect(_on_redo)
	toolbar.preview_requested.connect(_on_preview)
	
	# Connect timeline signals
	timeline.note_created.connect(_on_note_created)
	timeline.note_moved.connect(_on_note_moved)
	timeline.note_deleted.connect(_on_note_deleted)
	timeline.note_selected.connect(_on_note_selected)
	timeline.selection_changed.connect(_on_selection_changed)
	timeline.seek_requested.connect(_on_seek_requested)
	timeline.viewport_changed.connect(_on_timeline_viewport_changed)
	
	# Connect audio controls
	audio_controls.play_pause_requested.connect(_on_play_pause)
	audio_controls.stop_requested.connect(_on_stop)
	audio_controls.seek_requested.connect(_on_seek)
	audio_controls.speed_changed.connect(_on_speed_changed)
	audio_controls.zoom_in_requested.connect(_on_zoom_in)
	audio_controls.zoom_out_requested.connect(_on_zoom_out)
	
	# Connect BPM controls
	bpm_controls.bpm_changed.connect(_on_bpm_changed)
	bpm_controls.tap_tempo.connect(_on_tap_tempo)
	bpm_controls.tap_reset.connect(_on_tap_reset)
	bpm_controls.offset_changed.connect(_on_offset_changed)
	bpm_controls.detect_bpm_requested.connect(_on_detect_bpm_requested)
	
	# Connect note inspector
	note_inspector.note_updated.connect(_on_note_updated)
	note_inspector.note_delete_requested.connect(_on_inspector_delete_note)
	
	# Connect editor state
	editor_state.selection_changed.connect(_on_selection_changed)
	editor_state.undo_stack_changed.connect(_on_undo_stack_changed)
	editor_state.snap_settings_changed.connect(_on_snap_settings_changed)
	editor_state.viewport_changed.connect(_on_viewport_changed)
	editor_state.dirty_changed.connect(_on_dirty_changed)
	
	# Initialize editor state
	editor_state.set_chart(null)
	
	# Load default track for testing
	var default_track = "res://src/music/Inst.ogg"
	if FileAccess.file_exists(default_track):
		_on_audio_file_selected(default_track)
	
	# Set up input handling
	_set_up_shortcuts()
	
	print("Chart Editor ready")

func _set_up_shortcuts() -> void:
	# Shortcuts are handled via InputMap actions
	# Define them in project settings or here programmatically
	var actions = [
		["editor_play_pause", KEY_SPACE],
		["editor_stop", KEY_ESCAPE],
		["editor_undo", KEY_Z, true],  # Ctrl+Z
		["editor_redo", KEY_Y, true],  # Ctrl+Y
		["editor_save", KEY_S, true],  # Ctrl+S
		["editor_add_short", KEY_1],
		["editor_add_long", KEY_2],
		["editor_add_double", KEY_3],
		["editor_delete", KEY_DELETE],
		["editor_duplicate", KEY_D, true],  # Ctrl+D
		["editor_select_all", KEY_A, true],  # Ctrl+A
	]
	
	for action in actions:
		var name = action[0]
		var key = action[1]
		var ctrl = action.size() > 2 and action[2]
		
		if not InputMap.has_action(name):
			InputMap.add_action(name)
		
		var event = InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		if ctrl:
			event.ctrl_pressed = true
		InputMap.action_add_event(name, event)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		# InputEvent has no get_action() in Godot 4; match actions with
		# is_action_pressed (exact_match so Ctrl+Z doesn't also fire plain-Z
		# style actions and vice versa).
		if event.is_action_pressed("editor_play_pause", false, true):
			_on_play_pause()
		elif event.is_action_pressed("editor_stop", false, true):
			_on_stop()
		elif event.is_action_pressed("editor_undo", false, true):
			_on_undo()
		elif event.is_action_pressed("editor_redo", false, true):
			_on_redo()
		elif event.is_action_pressed("editor_save", false, true):
			_on_save_chart()
		elif event.is_action_pressed("editor_add_short", false, true):
			_on_add_note_shortcut("short")
		elif event.is_action_pressed("editor_add_long", false, true):
			_on_add_note_shortcut("long")
		elif event.is_action_pressed("editor_add_double", false, true):
			_on_add_note_shortcut("double")
		elif event.is_action_pressed("editor_delete", false, true):
			_on_delete_selected()
		elif event.is_action_pressed("editor_duplicate", false, true):
			_on_duplicate_selected()
		elif event.is_action_pressed("editor_select_all", false, true):
			editor_state.select_all()

func _on_add_note_shortcut(note_type: String) -> void:
	if audio_player.is_playing():
		var beat = _time_to_beat(audio_player.get_playback_position())
		beat = editor_state.snap_beat(beat)
		_create_note_at_beat(beat, note_type)
	else:
		# Add at playhead position if not playing
		var beat = _time_to_beat(timeline.get_playhead_position())
		beat = editor_state.snap_beat(beat)
		_create_note_at_beat(beat, note_type)

func _create_note_at_beat(beat: float, note_type: String) -> void:
	if _current_chart == null:
		return
	
	var note = ChartNote.new(beat, note_type)
	if note_type == "long":
		note.duration = 2.0  # Default 2 beats
	elif note_type == "double":
		note.spacing = 0.5  # Default half beat spacing
	
	# IDs are beat-derived; avoid collisions when several notes share a beat
	_current_chart.ensure_unique_note_id(note)
	
	var cmd = editor_state.create_add_note_command(note)
	editor_state.record_command(cmd)
	cmd.execute.call()
	
	timeline.add_note(note)
	note_inspector.set_note(note)
	editor_state.select_note(note)

func _time_to_beat(time_sec: float) -> float:
	if _current_chart == null or _current_chart.bpm <= 0.0:
		return 0.0
	return (time_sec - _current_chart.offset_sec) * _current_chart.bpm / 60.0

func _beat_to_time(beat: float) -> float:
	if _current_chart == null or _current_chart.bpm <= 0.0:
		return 0.0
	return beat * 60.0 / _current_chart.bpm + _current_chart.offset_sec

# ---------------------------------------------------------------------------
# Toolbar Callbacks
# ---------------------------------------------------------------------------

func _on_new_chart() -> void:
	if _confirm_discard_changes():
		_create_new_chart()

func _create_new_chart() -> void:
	_current_chart = ChartData.new()
	_current_audio_path = ""
	_waveform_data = null
	
	editor_state.set_chart(_current_chart)
	timeline.set_chart(_current_chart)
	song_info.set_chart(_current_chart)
	note_inspector.set_note(null)
	
	audio_player.load_audio(null)
	
	_sync_music_controls()
	toolbar.set_chart_saved(true)
	editor_state.mark_clean()
	print("New chart created")

func _make_file_dialog(handler: Callable) -> FileDialog:
	var dialog = FileDialog.new()
	add_child(dialog)
	dialog.file_selected.connect(handler)
	# Free the dialog once it is done with so dialogs don't accumulate
	dialog.file_selected.connect(dialog.queue_free)
	if dialog.has_signal("canceled"):
		dialog.canceled.connect(dialog.queue_free)
	return dialog


func _on_open_chart() -> void:
	if not _confirm_discard_changes():
		return
	
	var dialog = _make_file_dialog(_on_chart_file_selected)
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.filters = ["*.json"]
	dialog.current_dir = ChartSerializer.get_charts_dir()
	dialog.popup_centered()

func _on_chart_file_selected(file_path: String) -> void:
	var chart = chart_serializer.load_chart(file_path)
	if chart == null:
		return
	
	_current_chart = chart
	_current_audio_path = chart.song_path
	
	editor_state.set_chart(_current_chart)
	timeline.set_chart(_current_chart)
	song_info.set_chart(_current_chart)
	note_inspector.set_note(null)
	
	# Load audio
	if not _current_audio_path.is_empty() and FileAccess.file_exists(_current_audio_path):
		audio_player.load_audio_from_path(_current_audio_path)
		_load_waveform_data()
	else:
		audio_player.load_audio(null)
		_waveform_data = null
		timeline.set_waveform_data(null)
	
	_sync_music_controls()
	toolbar.set_chart_saved(true)
	editor_state.mark_clean()
	print("Loaded chart: %s" % file_path)

func _on_save_chart() -> void:
	if _current_chart == null:
		return
	
	if _current_chart.song_path.is_empty() and not _current_audio_path.is_empty():
		_current_chart.song_path = _current_audio_path
	
	# Validate chart before saving
	var errors = _current_chart.validate()
	if errors.size() > 0:
		var error_msg = "Chart validation failed:\n"
		for err in errors:
			error_msg += "  - " + err + "\n"
		push_error(error_msg)
		return
	
	var file_path = _current_chart.song_path.get_base_dir().path_join(_current_chart.song_path.get_file().get_basename() + ".json")
	if not FileAccess.file_exists(file_path):
		_on_save_as_chart()
		return
	
	var err = chart_serializer.save_chart(_current_chart, file_path)
	if err == OK:
		toolbar.set_chart_saved(true)
		editor_state.mark_clean()
		print("Chart saved: %s" % file_path)
	else:
		push_error("Failed to save chart: %s" % file_path)

func _on_save_as_chart() -> void:
	if _current_chart == null:
		return
	
	var dialog = _make_file_dialog(_on_save_as_file_selected)
	dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	dialog.filters = ["*.json"]
	dialog.current_dir = ChartSerializer.get_charts_dir()
	dialog.popup_centered()

func _on_save_as_file_selected(file_path: String) -> void:
	if _current_chart == null:
		return
	
	if not _current_audio_path.is_empty():
		_current_chart.song_path = _current_audio_path
	
	# Validate chart before saving
	var errors = _current_chart.validate()
	if errors.size() > 0:
		var error_msg = "Chart validation failed:\n"
		for err in errors:
			error_msg += "  - " + err + "\n"
		push_error(error_msg)
		return
	
	var err = chart_serializer.save_chart(_current_chart, file_path)
	if err == OK:
		toolbar.set_chart_saved(true)
		editor_state.mark_clean()
		print("Chart saved as: %s" % file_path)
	else:
		push_error("Failed to save chart: %s" % file_path)

func _on_load_audio() -> void:
	var dialog = _make_file_dialog(_on_audio_file_selected)
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.filters = ["*.wav", "*.ogg", "*.mp3"]
	dialog.current_dir = "res://assets/music/"
	dialog.popup_centered()

func _on_audio_file_selected(file_path: String) -> void:
	# Copy audio to assets/music/ if not already there
	var project_music_dir = "res://assets/music/"
	var audio_file_name = file_path.get_file()
	
	if not file_path.begins_with(project_music_dir):
		var dest_path = project_music_dir.path_join(audio_file_name)
		if not FileAccess.file_exists(dest_path):
			# Ensure directory exists
			var mkdir_err = DirAccess.make_dir_recursive_absolute(project_music_dir)
			if mkdir_err != OK:
				push_warning("Could not create music directory")
				return
			var copy_err = DirAccess.copy_absolute(file_path, dest_path)
			if copy_err != OK:
				push_warning("Could not copy audio to assets/music/: %s" % copy_err)
				return
			file_path = dest_path
			print("Audio copied to: %s" % file_path)
		else:
			file_path = dest_path
	
	_current_audio_path = file_path
	audio_player.load_audio_from_path(file_path)
	_load_waveform_data()
	
	if _current_chart:
		_current_chart.song_path = file_path
		_current_chart.song_length_sec = audio_player.get_duration()
		_current_chart.update_song_length_beats()
		song_info.set_chart(_current_chart)
		timeline.set_chart(_current_chart)
	
	toolbar.set_chart_saved(false)

func _load_waveform_data() -> void:
	if _current_audio_path.is_empty():
		return
	
	var waveform_path = _current_audio_path.get_base_dir().path_join(_current_audio_path.get_file().get_basename() + ".waveform.tres")
	
	if FileAccess.file_exists(waveform_path):
		_waveform_data = WaveformAnalyzer.load_waveform_data(waveform_path)
		timeline.set_waveform_data(_waveform_data)
	else:
		# Auto-generate waveform from WAV if possible
		_waveform_data = _generate_waveform_from_audio(_current_audio_path)
		if _waveform_data:
			# Save the generated waveform for future use
			var err = WaveformAnalyzer.save_waveform_data(_waveform_data, waveform_path)
			if err == OK:
				print("Waveform generated and saved: %s" % waveform_path)
			else:
				push_warning("Could not save waveform data: %s" % err)
		else:
			print("No waveform data found. Run waveform analyzer to generate.")
		timeline.set_waveform_data(_waveform_data)

## Auto-generate waveform data from an audio file (WAV only for direct PCM access)
func _generate_waveform_from_audio(file_path: String) -> WaveformData:
	var stream = ResourceLoader.load(file_path)
	if stream == null:
		return null
	
	if stream is AudioStreamWAV:
		return WaveformAnalyzer.analyze_wav_stream(stream)
	
	# For OGG/MP3, we can't directly access PCM data in Godot 4
	# Return null so the user knows to run the import tool
	push_warning("Direct waveform analysis not available for %s files. Use waveform_import.gd tool." % stream.get_class())
	return null

func _on_undo() -> void:
	if editor_state.undo():
		_refresh_views_after_history_change()

func _on_redo() -> void:
	if editor_state.redo():
		_refresh_views_after_history_change()

## Undo/redo mutate ChartData directly; refresh the views that display it
## (the state only notifies the toolbar about stack availability).
func _refresh_views_after_history_change() -> void:
	timeline.queue_redraw()
	var selection = editor_state.get_selection()
	if selection.size() == 1:
		note_inspector.set_note(selection[0])
	else:
		note_inspector.set_note(null)
	song_info.set_chart(_current_chart)

func _on_preview() -> void:
	if _current_chart == null:
		return
	
	# Validate chart before preview
	var errors = _current_chart.validate()
	if errors.size() > 0:
		var error_msg = "Chart validation failed:\n"
		for err in errors:
			error_msg += "  - " + err + "\n"
		push_error(error_msg)
		return
	
	# Save chart to temp file for preview
	var temp_path = chart_serializer.save_temp_chart(_current_chart)
	if temp_path.is_empty():
		return
	
	# Write preview chart path to a well-known location for gameplay to read
	var preview_info_path = OS.get_cache_dir().path_join("signal_rider_editor").path_join("preview_chart_path.txt")
	var preview_dir = OS.get_cache_dir().path_join("signal_rider_editor")
	DirAccess.make_dir_recursive_absolute(preview_dir)
	var file = FileAccess.open(preview_info_path, FileAccess.WRITE)
	if file:
		file.store_string(temp_path)
		file.close()
	
	# Mark editor as clean (preview doesn't count as a save, but changes are preserved)
	# _dirty state is preserved so user can return and continue editing
	
	# Launch gameplay scene
	print("Preview chart saved to: %s" % temp_path)
	print("Preview chart path written to: %s" % preview_info_path)
	print("Switching to gameplay scene: res://src/main.tscn")
	
	# Change to gameplay scene
	# NOTE: Gameplay side needs to:
	#   1. Read chart path from preview_info_path
	#   2. Load chart using ChartSerializer
	#   3. Load the referenced audio file
	#   4. Initialize MusicConductor with chart BPM and offset
	#   5. Load chart notes into RhythmJudge (needs linear_mode support)
	#   6. Provide "Return to Editor" to change scene back to chart_editor.tscn
	var scene_change_err = get_tree().change_scene_to_file("res://src/main.tscn")
	if scene_change_err != OK:
		push_error("Failed to change to gameplay scene: %s" % scene_change_err)

# ---------------------------------------------------------------------------
# Audio Player Callbacks
# ---------------------------------------------------------------------------

func _on_playback_started() -> void:
	audio_controls.set_playing(true)
	timeline.set_playing(true)

func _on_playback_paused() -> void:
	audio_controls.set_playing(false)
	timeline.set_playing(false)

func _on_playback_stopped() -> void:
	audio_controls.set_playing(false)
	timeline.set_playing(false)
	timeline.set_playhead_position(0.0)

func _on_position_changed(position_sec: float) -> void:
	audio_controls.set_playback_position(position_sec, audio_player.get_duration())
	timeline.set_playhead_position(position_sec)

func _on_duration_changed(duration_sec: float) -> void:
	audio_controls.set_duration(duration_sec)
	timeline.set_duration(duration_sec)
	if _current_chart:
		_current_chart.song_length_sec = duration_sec
		_current_chart.update_song_length_beats()
		song_info.set_chart(_current_chart)
		timeline.set_chart(_current_chart)

func _on_audio_loaded(stream: AudioStream) -> void:
	if stream:
		print("Audio loaded: %s (%.2fs)" % [stream.get_class(), audio_player.get_duration()])
	else:
		print("Audio unloaded")

func _on_audio_error(message: String) -> void:
	push_error("Audio error: %s" % message)

# ---------------------------------------------------------------------------
# Timeline Callbacks
# ---------------------------------------------------------------------------

func _on_note_created(beat: float, note_type: String) -> void:
	_create_note_at_beat(beat, note_type)

func _on_note_moved(note: ChartNote, old_beat: float, new_beat: float) -> void:
	new_beat = editor_state.snap_beat(new_beat)
	if abs(new_beat - old_beat) < 0.001:
		return
	
	var cmd = editor_state.create_move_note_command(note, old_beat, new_beat)
	editor_state.record_command(cmd)
	cmd.execute.call()
	
	timeline.update_note(note)
	note_inspector.set_note(note)

func _on_note_deleted(note: ChartNote) -> void:
	var cmd = editor_state.create_remove_note_command(note)
	editor_state.record_command(cmd)
	cmd.execute.call()
	
	timeline.remove_note(note)
	note_inspector.set_note(null)

func _on_note_selected(note: ChartNote) -> void:
	editor_state.select_note(note)
	note_inspector.set_note(note)

func _on_selection_changed() -> void:
	var selection = editor_state.get_selection()
	timeline.set_selection(selection)
	
	if selection.size() == 1:
		note_inspector.set_note(selection[0])
	else:
		note_inspector.set_note(null)

func _on_seek_requested(position_sec: float) -> void:
	audio_player.seek(position_sec)

func _on_delete_selected() -> void:
	var selection = editor_state.get_selection()
	for note in selection:
		_on_note_deleted(note)

func _on_duplicate_selected() -> void:
	var selection = editor_state.get_selection()
	for note in selection:
		var new_note = note.duplicate()
		new_note.beat = editor_state.snap_beat(note.beat + 1.0)  # Duplicate 1 beat later
		_current_chart.ensure_unique_note_id(new_note)
		
		var cmd = editor_state.create_add_note_command(new_note)
		editor_state.record_command(cmd)
		cmd.execute.call()
		
		timeline.add_note(new_note)

# ---------------------------------------------------------------------------
# Audio Controls Callbacks
# ---------------------------------------------------------------------------

func _on_play_pause() -> void:
	audio_player.toggle_play_pause()

func _on_stop() -> void:
	audio_player.stop()

func _on_seek(position_sec: float) -> void:
	audio_player.seek(position_sec)

func _on_speed_changed(speed: float) -> void:
	audio_player.set_playback_speed(speed)

func _on_zoom_in() -> void:
	timeline.zoom_in()

func _on_zoom_out() -> void:
	timeline.zoom_out()

# ---------------------------------------------------------------------------
# BPM Controls Callbacks
# ---------------------------------------------------------------------------

func _on_bpm_changed(bpm: float) -> void:
	if _current_chart == null:
		return
	
	var old_bpm = _current_chart.bpm
	_current_chart.bpm = bpm
	_current_chart.update_song_length_beats()
	
	song_info.set_chart(_current_chart)
	timeline.set_chart(_current_chart)
	
	toolbar.set_chart_saved(false)

func _on_tap_tempo() -> void:
	bpm_detector.tap()
	var bpm = bpm_detector.get_tap_bpm()
	var count = bpm_detector.get_tap_count()
	bpm_controls.set_tap_info(count, bpm)
	if bpm > 0.0:
		bpm_controls.set_bpm(bpm)
		_on_bpm_changed(bpm)

func _on_tap_reset() -> void:
	bpm_detector.reset_tap()
	bpm_controls.reset_tap_display()

func _on_offset_changed(offset_sec: float) -> void:
	if _current_chart == null:
		return
	
	_current_chart.offset_sec = offset_sec
	timeline.set_chart(_current_chart)
	toolbar.set_chart_saved(false)

func _on_detect_bpm_requested() -> void:
	if _waveform_data == null or _waveform_data.peaks.is_empty():
		push_warning("No waveform data available for BPM detection. Run the waveform analyzer first.")
		return
	
	var results = bpm_detector.detect_bpm_from_waveform(
		_waveform_data.peaks,
		_waveform_data.window_size_sec,
		_waveform_data.duration_sec
	)
	if results.is_empty():
		push_warning("BPM detection found no candidates in the waveform data.")
		return
	
	# Normalize half/double-time ambiguity into the common range, then
	# push through the spinbox so bpm_changed -> _on_bpm_changed applies it.
	var detected_bpm = BPMDetector.normalize_bpm(float(results[0]["bpm"]))
	var confidence = float(results[0].get("confidence", 0.0))
	if detected_bpm > 0.0:
		bpm_controls.set_bpm(detected_bpm)
		# set_bpm only emits bpm_changed when the spin value actually
		# changes; apply explicitly so detection always takes effect.
		_on_bpm_changed(detected_bpm)
	print("Detected BPM: %.1f (confidence %.2f)" % [detected_bpm, confidence])

# ---------------------------------------------------------------------------
# Note Inspector Callbacks
# ---------------------------------------------------------------------------

func _on_note_updated(note: ChartNote, property_name: String, old_value: Variant, new_value: Variant) -> void:
	# The inspector has already applied the change to the note, so the
	# "old" snapshot must be reconstructed from the signal's old_value;
	# capturing note.to_dict() here would make old == new and undo a no-op.
	var new_data = note.to_dict()
	var old_data = new_data.duplicate()
	match property_name:
		"beat":
			old_data["beat"] = old_value
		"duration":
			old_data["duration"] = old_value
		"spacing":
			old_data["spacing"] = old_value
		"type":
			old_data["type"] = old_value
	
	var cmd = editor_state.create_change_note_command(note, old_data, new_data)
	editor_state.record_command(cmd)
	# Execute already happened in the inspector
	
	if property_name == "beat" and _current_chart:
		_current_chart.sort_notes()
	
	timeline.update_note(note)
	toolbar.set_chart_saved(false)

func _on_inspector_delete_note(note: ChartNote) -> void:
	_on_note_deleted(note)

# ---------------------------------------------------------------------------
# Editor State Callbacks
# ---------------------------------------------------------------------------

func _on_dirty_changed(dirty: bool) -> void:
	toolbar.set_chart_saved(not dirty)

func _on_undo_stack_changed(can_undo: bool, can_redo: bool) -> void:
	toolbar.set_undo_redo_enabled(can_undo, can_redo)

func _on_snap_settings_changed() -> void:
	timeline.set_snap_settings(editor_state.snap_enabled, editor_state.snap_division)

func _on_viewport_changed() -> void:
	timeline.set_viewport(editor_state.viewport_start_beat, editor_state.viewport_beats_visible)

func _on_timeline_viewport_changed(start_beat: float, beats_visible: float) -> void:
	# Timeline zoom/scroll/pan/gesture interactions update the shared
	# state (which echoes the same values back to the timeline).
	editor_state.set_viewport(start_beat, beats_visible)

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

## Push the current chart's BPM/offset into the BPM controls UI.
## Note: set_bpm()/set_audio_offset() emit their changed signals, so
## callers that load a chart restore the saved/clean state afterwards.
func _sync_music_controls() -> void:
	if _current_chart == null:
		return
	bpm_controls.set_bpm(_current_chart.bpm)
	bpm_controls.set_audio_offset(_current_chart.offset_sec)

func _confirm_discard_changes() -> bool:
	# TODO: Show a real confirmation dialog and wait for the answer.
	# Creating an AcceptDialog here without adding it to the tree (or
	# awaiting it) only leaked an orphan node, so just proceed for now.
	return true