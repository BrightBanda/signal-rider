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
	
	# Connect note inspector
	note_inspector.note_updated.connect(_on_note_updated)
	note_inspector.note_delete_requested.connect(_on_inspector_delete_note)
	
	# Connect editor state
	editor_state.selection_changed.connect(_on_selection_changed)
	editor_state.undo_stack_changed.connect(_on_undo_stack_changed)
	editor_state.snap_settings_changed.connect(_on_snap_settings_changed)
	editor_state.viewport_changed.connect(_on_viewport_changed)
	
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
	if event is InputEventKey and event.pressed:
		match event.get_action():
			"editor_play_pause":
				_on_play_pause()
			"editor_stop":
				_on_stop()
			"editor_undo":
				_on_undo()
			"editor_redo":
				_on_redo()
			"editor_save":
				_on_save_chart()
			"editor_add_short":
				_on_add_note_shortcut("short")
			"editor_add_long":
				_on_add_note_shortcut("long")
			"editor_add_double":
				_on_add_note_shortcut("double")
			"editor_delete":
				_on_delete_selected()
			"editor_duplicate":
				_on_duplicate_selected()
			"editor_select_all":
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
	
	toolbar.set_chart_saved(true)
	print("New chart created")

func _on_open_chart() -> void:
	if not _confirm_discard_changes():
		return
	
	var dialog = FileDialog.new()
	add_child(dialog)
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.filters = ["*.json"]
	dialog.current_dir = ChartSerializer.get_charts_dir()
	dialog.file_selected.connect(_on_chart_file_selected)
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
	
	toolbar.set_chart_saved(true)
	print("Loaded chart: %s" % file_path)

func _on_save_chart() -> void:
	if _current_chart == null:
		return
	
	if _current_chart.song_path.is_empty() and not _current_audio_path.is_empty():
		_current_chart.song_path = _current_audio_path
	
	var file_path = _current_chart.song_path.get_base_dir().path_join(_current_chart.song_path.get_file().get_basename() + ".json")
	if not FileAccess.file_exists(file_path):
		_on_save_as_chart()
		return
	
	var err = chart_serializer.save_chart(_current_chart, file_path)
	if err == OK:
		toolbar.set_chart_saved(true)
		print("Chart saved: %s" % file_path)
	else:
		push_error("Failed to save chart: %s" % file_path)

func _on_save_as_chart() -> void:
	if _current_chart == null:
		return
	
	var dialog = FileDialog.new()
	add_child(dialog)
	dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	dialog.filters = ["*.json"]
	dialog.current_dir = ChartSerializer.get_charts_dir()
	dialog.file_selected.connect(_on_save_as_file_selected)
	dialog.popup_centered()

func _on_save_as_file_selected(file_path: String) -> void:
	if _current_chart == null:
		return
	
	if not _current_audio_path.is_empty():
		_current_chart.song_path = _current_audio_path
	
	var err = chart_serializer.save_chart(_current_chart, file_path)
	if err == OK:
		toolbar.set_chart_saved(true)
		print("Chart saved as: %s" % file_path)
	else:
		push_error("Failed to save chart: %s" % file_path)

func _on_load_audio() -> void:
	var dialog = FileDialog.new()
	add_child(dialog)
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.filters = ["*.wav", "*.ogg", "*.mp3"]
	dialog.current_dir = "res://assets/music/"
	dialog.file_selected.connect(_on_audio_file_selected)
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
	editor_state.undo()

func _on_redo() -> void:
	editor_state.redo()

func _on_preview() -> void:
	if _current_chart == null:
		return
	
	# Save to temp file
	var temp_path = chart_serializer.save_temp_chart(_current_chart)
	if temp_path.is_empty():
		return
	
	# Launch gameplay scene with chart path
	# This would typically use OS.execute or change scene
	# For now, just print the path
	print("Preview chart saved to: %s" % temp_path)
	print("To preview, run the game with chart: %s" % temp_path)
	
	# TODO: Actually launch the gameplay scene
	# get_tree().change_scene_to_file("res://src/main.tscn")
	# Pass chart path via autoload or command line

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
		new_note.id = ChartNote._generate_id_static(new_note.beat)
		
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

# ---------------------------------------------------------------------------
# Note Inspector Callbacks
# ---------------------------------------------------------------------------

func _on_note_updated(note: ChartNote, property_name: String, old_value: Variant, new_value: Variant) -> void:
	var old_data = note.to_dict()
	# Apply the change (already done by inspector)
	var new_data = note.to_dict()
	
	var cmd = editor_state.create_change_note_command(note, old_data, new_data)
	editor_state.record_command(cmd)
	# Execute already happened
	
	timeline.update_note(note)
	toolbar.set_chart_saved(false)

func _on_inspector_delete_note(note: ChartNote) -> void:
	_on_note_deleted(note)

# ---------------------------------------------------------------------------
# Editor State Callbacks
# ---------------------------------------------------------------------------

func _on_undo_stack_changed(can_undo: bool, can_redo: bool) -> void:
	toolbar.set_undo_redo_enabled(can_undo, can_redo)

func _on_snap_settings_changed() -> void:
	timeline.set_snap_settings(editor_state.snap_enabled, editor_state.snap_division)

func _on_viewport_changed() -> void:
	timeline.set_viewport(editor_state.viewport_start_beat, editor_state.viewport_beats_visible)

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _confirm_discard_changes() -> bool:
	# TODO: Check if chart has unsaved changes
	return true