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
@onready var timeline: Timeline = $UI/Content/TimelinePanel/TimelineLayout/Timeline
@onready var timeline_scroll: HScrollBar = $UI/Content/TimelinePanel/TimelineLayout/TimelineScroll
@onready var audio_controls: AudioControls = $UI/BottomPanel/AudioControls
@onready var bpm_controls: BPMControls = $UI/SongPanel/SongBar/BPMControls
@onready var note_inspector: NoteInspector = $UI/Content/SidePanel/NoteInspector
@onready var song_info: SongInfoPanel = $UI/SongPanel/SongBar/SongInfoPanel
@onready var clip_controls: ClipControls = $UI/ClipPanel/ClipControls

## A P press held longer than this (seconds) becomes a long note.
const HOLD_TO_LONG_SEC: float = 0.22

var _current_chart: ChartData = null
var _current_chart_path: String = ""
var _current_audio_path: String = ""
var _waveform_data: WaveformData = null
var _updating_scroll: bool = false
var _transport_playing: bool = false
# P-to-place state: the note created by the current P press (if still held).
var _p_note: ChartNote = null
var _p_start_beat: float = 0.0
var _p_start_msec: int = 0
var _p_start_audio_sec: float = 0.0
var _pending_preview: bool = false
var _preview_start: float = -1.0   # seconds; -1 = from the beginning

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
	toolbar.menu_requested.connect(_on_menu_requested)
	toolbar.new_chart_requested.connect(_on_new_chart)
	toolbar.open_chart_requested.connect(_on_open_chart)
	toolbar.save_chart_requested.connect(_on_save_chart)
	toolbar.save_as_chart_requested.connect(_on_save_as_chart)
	toolbar.load_audio_requested.connect(_on_load_audio)
	toolbar.undo_requested.connect(_on_undo)
	toolbar.redo_requested.connect(_on_redo)
	toolbar.preview_requested.connect(_on_preview)
	toolbar.preview_from_here_requested.connect(func() -> void: _on_preview(true))
	toolbar.stop_requested.connect(_on_stop)

	# Connect timeline signals
	timeline.note_created.connect(_on_note_created)
	timeline.note_moved.connect(_on_note_moved)
	timeline.note_deleted.connect(_on_note_deleted)
	timeline.note_selected.connect(_on_note_selected)
	timeline.range_selected.connect(_on_range_selected)
	timeline.note_resized.connect(_on_note_resized)
	timeline.seek_requested.connect(_on_seek_requested)
	timeline.viewport_changed.connect(_on_timeline_viewport_changed)

	# Connect audio controls
	audio_controls.play_requested.connect(_on_play)
	audio_controls.pause_requested.connect(_on_pause)
	audio_controls.stop_requested.connect(_on_stop)
	audio_controls.seek_requested.connect(_on_seek)
	audio_controls.speed_changed.connect(_on_speed_changed)
	audio_controls.zoom_in_requested.connect(_on_zoom_in)
	audio_controls.zoom_out_requested.connect(_on_zoom_out)
	audio_controls.zoom_slider_changed.connect(_on_zoom_slider)
	audio_controls.zoom_fit_requested.connect(_on_zoom_fit)
	timeline_scroll.value_changed.connect(_on_scroll_changed)

	# Clip (song start / end)
	timeline.clip_dragged.connect(_commit_clip)
	clip_controls.start_changed.connect(func(v: float): _commit_clip(v, _current_chart.clip_end_sec if _current_chart else 0.0))
	clip_controls.end_changed.connect(func(v: float): _commit_clip(_current_chart.clip_start_sec if _current_chart else 0.0, v))
	clip_controls.set_start_here_requested.connect(func(): _commit_clip(timeline.get_playhead_position(), _current_chart.clip_end_sec if _current_chart else 0.0))
	clip_controls.set_end_here_requested.connect(func(): _commit_clip(_current_chart.clip_start_sec if _current_chart else 0.0, timeline.get_playhead_position()))
	clip_controls.reset_requested.connect(func(): _commit_clip(0.0, 0.0))
	clip_controls.play_clip_requested.connect(_play_clip)

	# Connect BPM controls
	bpm_controls.bpm_changed.connect(_on_bpm_changed)
	bpm_controls.tap_tempo.connect(_on_tap_tempo)
	bpm_controls.tap_reset.connect(_on_tap_reset)
	bpm_controls.offset_changed.connect(_on_offset_changed)
	bpm_controls.detect_bpm_requested.connect(_on_detect_bpm_requested)
	bpm_controls.time_signature_changed.connect(_on_time_signature_changed)

	# Connect note inspector
	note_inspector.note_updated.connect(_on_note_updated)
	note_inspector.duplicate_requested.connect(_on_duplicate_selected)
	note_inspector.delete_requested.connect(_on_delete_selected)
	note_inspector.snap_toggled.connect(_on_snap_toggled)
	note_inspector.grid_division_selected.connect(_on_snap_division_selected)

	# Connect editor state
	editor_state.selection_changed.connect(_on_selection_changed)
	editor_state.undo_stack_changed.connect(_on_undo_stack_changed)
	editor_state.snap_settings_changed.connect(_on_snap_settings_changed)
	editor_state.viewport_changed.connect(_on_viewport_changed)
	editor_state.dirty_changed.connect(_on_dirty_changed)

	_sync_snap_controls()
	set_process(true)

	# Start with a real, editable chart and the bundled practice track.
	_create_new_chart()
	var default_track = "res://assets/music/Inst.ogg"
	if not FileAccess.file_exists(default_track):
		default_track = "res://src/music/Inst.ogg"
	if FileAccess.file_exists(default_track):
		_on_audio_file_selected(default_track)

	# Set up input handling
	_set_up_shortcuts()

	_reopen_after_preview()
	print("Chart Editor ready")

## Coming back from a preview (Esc): reopen the chart that was being edited,
## with the playhead where it was.
func _reopen_after_preview() -> void:
	var path := String(ProjectSettings.get_setting("signal_rider/editor_return_chart", ""))
	if path.is_empty():
		return
	var pos := float(ProjectSettings.get_setting("signal_rider/editor_return_pos", 0.0))
	ProjectSettings.set_setting("signal_rider/editor_return_chart", "")
	if not FileAccess.file_exists(path):
		return
	_on_chart_file_selected(path)
	timeline.set_playhead_position(pos)
	if audio_player.has_method("seek"):
		audio_player.seek(pos)

func _sync_snap_controls() -> void:
	note_inspector.sync_snap(editor_state.snap_enabled, editor_state.snap_division)
	timeline.set_snap_settings(editor_state.snap_enabled, editor_state.snap_division)

func _on_snap_toggled(enabled: bool) -> void:
	editor_state.set_snap_enabled(enabled)

func _on_snap_division_selected(division: int) -> void:
	editor_state.set_snap_division(division)

func _set_up_shortcuts() -> void:
	# Shortcuts are handled via InputMap actions
	# Define them in project settings or here programmatically
	var actions = [
		["editor_play_pause", KEY_SPACE],
		["editor_stop", KEY_ESCAPE],
		["editor_new", KEY_N, true],  # Ctrl+N
		["editor_open", KEY_O, true],  # Ctrl+O
		["editor_undo", KEY_Z, true],  # Ctrl+Z
		["editor_redo", KEY_Y, true],  # Ctrl+Y
		["editor_save", KEY_S, true],  # Ctrl+S
		["editor_place_note", KEY_P],
		["editor_clip_start", KEY_BRACKETLEFT],
		["editor_clip_end", KEY_BRACKETRIGHT],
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
		var already_registered := false
		for existing in InputMap.action_get_events(name):
			if existing is InputEventKey and existing.keycode == event.keycode and existing.ctrl_pressed == event.ctrl_pressed:
				already_registered = true
				break
		if not already_registered:
			InputMap.action_add_event(name, event)

func _unhandled_input(event: InputEvent) -> void:
	# P: tap = short note at the playhead, hold = long note (release ends it).
	if event is InputEventKey and event.keycode == KEY_P and not event.ctrl_pressed and not event.echo:
		if event.pressed:
			_begin_place_note()
		else:
			_end_place_note()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		# InputEvent has no get_action() in Godot 4; match actions with
		# is_action_pressed (exact_match so Ctrl+Z doesn't also fire plain-Z
		# style actions and vice versa).
		if event.is_action_pressed("editor_play_pause", false, true):
			_on_play_pause()
		elif event.is_action_pressed("editor_stop", false, true):
			_on_stop()
		elif event.is_action_pressed("editor_new", false, true):
			_on_new_chart()
		elif event.is_action_pressed("editor_open", false, true):
			_on_open_chart()
		elif event.is_action_pressed("editor_undo", false, true):
			_on_undo()
		elif event.is_action_pressed("editor_redo", false, true):
			_on_redo()
		elif event.is_action_pressed("editor_save", false, true):
			_on_save_chart()
		elif event.is_action_pressed("editor_clip_start", false, true):
			clip_controls.set_start_here_requested.emit()
		elif event.is_action_pressed("editor_clip_end", false, true):
			clip_controls.set_end_here_requested.emit()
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

func _create_note_at_beat(beat: float, note_type: String) -> ChartNote:
	if _current_chart == null:
		return null

	beat = editor_state.snap_beat(maxf(0.0, beat))
	if _current_chart.song_length_beats > 0.0:
		beat = minf(beat, _current_chart.song_length_beats)

	var note = ChartNote.new(beat, note_type)
	if note_type == "long":
		note.duration = 1.0  # Default 1 beat
	elif note_type == "double":
		note.spacing = 0.5  # Default half beat spacing
	
	# IDs are beat-derived; avoid collisions when several notes share a beat
	_current_chart.ensure_unique_note_id(note)
	
	var cmd = editor_state.create_add_note_command(note)
	editor_state.record_command(cmd)
	cmd.execute.call()
	
	timeline.add_note(note)
	editor_state.select_note(note)
	note_inspector.set_note(note)
	_refresh_chart_views()
	return note

## Current song position in beats (audio clock while playing, else the playhead).
func _current_beat_now() -> float:
	if audio_player.is_playing():
		return _time_to_beat(audio_player.get_playback_position())
	return _time_to_beat(timeline.get_playhead_position())

func _begin_place_note() -> void:
	if _current_chart == null or _p_note != null:
		return
	var beat := editor_state.snap_beat(maxf(0.0, _current_beat_now()))
	# One note per spot: pressing P on an existing note just selects it.
	for existing in _current_chart.notes:
		if absf(existing.beat - beat) < 0.001:
			editor_state.select_note(existing)
			note_inspector.set_note(existing)
			return
	var note := _create_note_at_beat(beat, "short")
	if note == null:
		return
	_p_note = note
	_p_start_msec = Time.get_ticks_msec()
	_p_start_audio_sec = audio_player.get_playback_position()

## Seconds the current P press has been held (song time while playing).
func _p_held_sec() -> float:
	if audio_player.is_playing():
		return maxf(0.0, audio_player.get_playback_position() - _p_start_audio_sec)
	return float(Time.get_ticks_msec() - _p_start_msec) / 1000.0

func _process(_delta: float) -> void:
	# Keep the transport buttons and playhead mode in step with the real
	# audio state, whatever changed it (song end, clip end, seeks).
	var playing_now := audio_player.is_playing()
	if playing_now != _transport_playing:
		_transport_playing = playing_now
		audio_controls.set_playing(playing_now)
		timeline.set_playing(playing_now)
	_enforce_clip_end()
	if _p_note == null:
		return
	if not Input.is_key_pressed(KEY_P):
		_end_place_note()  # key-up was lost (focus change)
		return
	var held := _p_held_sec()
	if held >= HOLD_TO_LONG_SEC and _current_chart.bpm > 0.0:
		_p_note.note_type = "long"
		_p_note.duration = maxf(0.05, held * _current_chart.bpm / 60.0)
		timeline.update_note(_p_note)
		note_inspector.set_note(_p_note)

func _end_place_note() -> void:
	var note := _p_note
	_p_note = null
	if note == null or note.note_type != "long":
		return
	# Snap the end of the hold to the grid, keeping at least one grid step.
	var step := 1.0 / editor_state.snap_division if editor_state.snap_enabled and editor_state.snap_division > 0 else 0.25
	var end_beat := editor_state.snap_beat(note.beat + note.duration)
	note.duration = maxf(step, end_beat - note.beat)
	var new_data := note.to_dict()
	var old_data := new_data.duplicate()
	old_data["type"] = "short"
	old_data["duration"] = 0.0
	editor_state.record_command(editor_state.create_change_note_command(note, old_data, new_data))
	timeline.update_note(note)
	note_inspector.set_note(note)
	_refresh_chart_views()

# ---------------------------------------------------------------------------
# Clip (the played part of the song)
# ---------------------------------------------------------------------------

## Change the clip (end 0 = until the song ends). Undoable.
func _commit_clip(start_sec: float, end_sec: float) -> void:
	if _current_chart == null:
		return
	var duration := _current_chart.song_length_sec
	start_sec = clampf(start_sec, 0.0, maxf(duration - 0.5, 0.0))
	if end_sec > 0.0:
		end_sec = clampf(end_sec, start_sec + 0.5, duration)
		if end_sec >= duration - 0.001:
			end_sec = 0.0
	var old_start := _current_chart.clip_start_sec
	var old_end := _current_chart.clip_end_sec
	if is_equal_approx(old_start, start_sec) and is_equal_approx(old_end, end_sec):
		_sync_clip_ui()
		return
	editor_state.record_command({
		"type": "clip",
		"description": "Change clip",
		"execute": _apply_clip.bind(start_sec, end_sec),
		"undo": _apply_clip.bind(old_start, old_end),
	})
	_apply_clip(start_sec, end_sec)

func _apply_clip(start_sec: float, end_sec: float) -> void:
	if _current_chart == null:
		return
	_current_chart.clip_start_sec = start_sec
	_current_chart.clip_end_sec = end_sec
	_sync_clip_ui()

func _sync_clip_ui() -> void:
	if _current_chart == null:
		return
	clip_controls.set_clip(_current_chart.clip_start_sec, _current_chart.clip_end_sec, _current_chart.song_length_sec)
	timeline.set_clip(_current_chart.clip_start_sec, _current_chart.clip_end_sec)

## Before playing: if the playhead is outside the clip, jump to the clip start.
func _move_into_clip() -> void:
	if _current_chart == null or not _current_chart.has_clip():
		return
	var pos := audio_player.get_playback_position()
	var end := _current_chart.get_clip_end_sec()
	if pos < _current_chart.clip_start_sec - 0.001 or pos >= end - 0.05:
		audio_player.seek(_current_chart.clip_start_sec)
		timeline.set_playhead_position(_current_chart.clip_start_sec)

func _play_clip() -> void:
	if _current_chart == null:
		return
	audio_player.seek(_current_chart.clip_start_sec)
	timeline.set_playhead_position(_current_chart.clip_start_sec)
	if not audio_player.is_playing():
		audio_player.toggle_play_pause()

## Stop playback at the clip end and return to the clip start.
func _enforce_clip_end() -> void:
	if _current_chart == null or _current_chart.clip_end_sec <= 0.0 or not audio_player.is_playing():
		return
	if audio_player.get_playback_position() >= _current_chart.clip_end_sec:
		audio_player.toggle_play_pause()
		audio_player.seek(_current_chart.clip_start_sec)
		timeline.set_playhead_position(_current_chart.clip_start_sec)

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

func _on_menu_requested() -> void:
	_with_discard_confirmation(_go_to_main_menu)

func _go_to_main_menu() -> void:
	get_tree().change_scene_to_file("res://src/ui/menus/main_menu.tscn")

func _on_new_chart() -> void:
	_with_discard_confirmation(_new_chart_flow)

func _new_chart_flow() -> void:
	_create_new_chart()
	# A chart is only saveable once it has audio; ask for it right away.
	_on_load_audio()

func _create_new_chart() -> void:
	_current_chart = ChartData.new()
	_current_chart_path = ""
	_current_audio_path = ""
	_waveform_data = null

	editor_state.set_chart(_current_chart)
	note_inspector.set_chart(_current_chart)
	timeline.set_chart(_current_chart)
	timeline.set_waveform_data(null)
	timeline.reset_view()
	timeline.set_playhead_position(0.0)
	editor_state.set_viewport(0.0, 32.0)
	note_inspector.set_note(null)

	audio_player.load_audio(null)
	_sync_music_controls()
	_refresh_chart_views()
	toolbar.set_chart_saved(true)
	editor_state.mark_clean()
	print("New chart created")

## Show a discard confirmation only when the chart has unsaved changes. The
## action is called after the dialog is dismissed; this keeps the signal
## callbacks synchronous and avoids leaking a dialog that was never awaited.
func _with_discard_confirmation(action: Callable) -> void:
	if not editor_state.is_dirty():
		action.call()
		return

	var dialog := ConfirmationDialog.new()
	dialog.title = "Unsaved Changes"
	dialog.dialog_text = "Discard the unsaved changes in this chart?"
	dialog.ok_button_text = "Discard"
	add_child(dialog)
	dialog.confirmed.connect(func():
		dialog.hide()
		dialog.queue_free()
		action.call_deferred()
	)
	if dialog.has_signal("canceled"):
		dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered()

func _make_file_dialog(handler: Callable, cancel_handler: Callable = Callable()) -> FileDialog:
	var dialog = FileDialog.new()
	add_child(dialog)
	dialog.file_selected.connect(handler)
	# Free the dialog once it is done with so dialogs don't accumulate.
	dialog.file_selected.connect(dialog.queue_free)
	if dialog.has_signal("canceled"):
		dialog.canceled.connect(func():
			if cancel_handler.is_valid():
				cancel_handler.call()
			dialog.queue_free()
		)
	return dialog


func _on_open_chart() -> void:
	_with_discard_confirmation(_open_chart_dialog)

func _open_chart_dialog() -> void:
	var dialog = _make_file_dialog(_on_chart_file_selected)
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.filters = ["*.json ; Signal Rider charts"]
	dialog.current_dir = ChartSerializer.get_charts_dir()
	dialog.popup_centered()

func _on_chart_file_selected(file_path: String) -> void:
	var chart = chart_serializer.load_chart(file_path)
	if chart == null:
		return

	_current_chart = chart
	_current_chart_path = file_path
	_current_audio_path = chart.song_path

	# Old charts may store only a filename. Resolve it to the project music
	# folder so opening a chart still loads its audio.
	if not _current_audio_path.is_empty() and not FileAccess.file_exists(_current_audio_path):
		var fallback = "res://assets/music/".path_join(_current_audio_path.get_file())
		if FileAccess.file_exists(fallback):
			_current_audio_path = fallback
			_current_chart.song_path = fallback

	editor_state.set_chart(_current_chart)
	note_inspector.set_chart(_current_chart)
	timeline.set_chart(_current_chart)
	timeline.reset_view()
	timeline.set_playhead_position(0.0)
	editor_state.set_viewport(0.0, 32.0)
	note_inspector.set_note(null)

	# Load audio
	if not _current_audio_path.is_empty() and FileAccess.file_exists(_current_audio_path):
		audio_player.load_audio_from_path(_current_audio_path)
		_load_waveform_data()
	else:
		audio_player.load_audio(null)
		_waveform_data = null
		timeline.set_waveform_data(null)
		timeline.set_duration(_current_chart.song_length_sec)

	_sync_music_controls()
	_refresh_chart_views()
	toolbar.set_chart_saved(true)
	editor_state.mark_clean()
	print("Loaded chart: %s" % file_path)

func _on_save_chart() -> void:
	if _current_chart == null:
		return

	if _current_chart.song_path.is_empty() and not _current_audio_path.is_empty():
		_current_chart.song_path = _current_audio_path

	if _current_chart_path.is_empty():
		_on_save_as_chart()
		return

	_save_chart_to_path(_current_chart_path)

func _on_save_as_chart() -> void:
	if _current_chart == null:
		return

	var dialog = _make_file_dialog(_on_save_as_file_selected, func(): _pending_preview = false)
	dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	dialog.filters = ["*.json ; Signal Rider charts"]
	dialog.current_dir = ChartSerializer.get_charts_dir()
	if not _current_chart_path.is_empty():
		dialog.current_file = _current_chart_path.get_file()
	elif not _current_chart.song_path.is_empty():
		dialog.current_file = _current_chart.song_path.get_file().get_basename() + ".json"
	dialog.popup_centered()

func _on_save_as_file_selected(file_path: String) -> void:
	if _current_chart == null:
		return
	file_path = _normalise_chart_path(file_path)
	_current_chart_path = file_path
	var saved := _save_chart_to_path(file_path)
	var should_preview := _pending_preview
	_pending_preview = false
	if saved and should_preview:
		_launch_preview(true)

func _normalise_chart_path(file_path: String) -> String:
	var path = file_path.strip_edges()
	if path.is_empty():
		return path
	if not path.ends_with(".json"):
		path += ".json"
	return path

func _save_chart_to_path(file_path: String) -> bool:
	if _current_chart == null:
		return false
	if not _current_audio_path.is_empty():
		_current_chart.song_path = _current_audio_path

	if not _validate_chart():
		return false

	_current_chart.modified_timestamp = int(Time.get_unix_time_from_system())
	var err = chart_serializer.save_chart(_current_chart, file_path)
	if err != OK:
		push_error("Failed to save chart: %s" % file_path)
		_show_error("Could not save the chart to:\n%s" % file_path)
		return false

	_current_chart_path = _normalise_chart_path(file_path)
	toolbar.set_chart_saved(true)
	editor_state.mark_clean()
	_refresh_chart_views()
	print("Chart saved: %s" % _current_chart_path)
	return true

func _validate_chart() -> bool:
	var errors = _current_chart.validate()
	if errors.is_empty():
		return true
	var error_msg = "Chart validation failed:\n"
	for err in errors:
		error_msg += "  - " + err + "\n"
	push_error(error_msg)
	_show_error(error_msg.strip_edges())
	return false

func _show_error(message: String) -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "Chart Editor"
	dialog.dialog_text = message
	add_child(dialog)
	if dialog.has_signal("confirmed"):
		dialog.confirmed.connect(dialog.queue_free)
	if dialog.has_signal("canceled"):
		dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered()

## Folders scanned for songs. Drop an .ogg/.wav/.mp3 into any of them and it
## shows up in the Load Audio list (the list is rescanned every time).
const MUSIC_DIRS: Array[String] = ["res://assets/music", "res://src/music"]
const AUDIO_EXTENSIONS: Array[String] = ["ogg", "wav", "mp3"]

func _list_music_files() -> Array[String]:
	var found: Array[String] = []
	for dir_path in MUSIC_DIRS:
		_collect_audio(dir_path, found)
	found.sort_custom(func(a: String, b: String): return a.get_file().naturalnocasecmp_to(b.get_file()) < 0)
	return found

func _collect_audio(dir_path: String, into: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for sub in dir.get_directories():
		_collect_audio(dir_path.path_join(sub), into)
	for file_name in dir.get_files():
		# Imported projects may list "song.ogg.import" only; strip it.
		var clean := file_name.trim_suffix(".import")
		if clean.get_extension().to_lower() in AUDIO_EXTENSIONS:
			var full := dir_path.path_join(clean)
			if full not in into:
				into.append(full)

func _on_load_audio() -> void:
	var files := _list_music_files()
	var dialog := ConfirmationDialog.new()
	dialog.title = "Load Audio"
	dialog.ok_button_text = "Load"
	dialog.min_size = Vector2i(560, 380)
	var box := VBoxContainer.new()
	dialog.add_child(box)
	var heading := Label.new()
	heading.text = "Songs found in: %s" % ", ".join(MUSIC_DIRS)
	box.add_child(heading)
	var list := ItemList.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.custom_minimum_size = Vector2(520, 260)
	box.add_child(list)
	for path in files:
		var idx := list.add_item("%s    (%s)" % [path.get_file(), path.get_base_dir().trim_prefix("res://")])
		list.set_item_metadata(idx, path)
		if path == _current_audio_path:
			list.select(idx)
	if files.is_empty():
		list.add_item("No audio files found - use Browse…")
		list.set_item_disabled(0, true)
	dialog.get_ok_button().disabled = list.get_selected_items().is_empty()
	list.item_selected.connect(func(_i: int): dialog.get_ok_button().disabled = false)
	var choose := func(index: int):
		dialog.hide()
		dialog.queue_free()
		_on_audio_file_selected(String(list.get_item_metadata(index)))
	list.item_activated.connect(choose)
	dialog.confirmed.connect(func():
		var picked := list.get_selected_items()
		if not picked.is_empty():
			choose.call(picked[0])
		else:
			dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	var browse := dialog.add_button("Browse…", false, "browse")
	dialog.custom_action.connect(func(action: StringName):
		if action == &"browse":
			dialog.hide()
			dialog.queue_free()
			_browse_for_audio())
	add_child(dialog)
	dialog.popup_centered()

func _browse_for_audio() -> void:
	var dialog = _make_file_dialog(_on_audio_file_selected)
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.filters = ["*.ogg, *.wav, *.mp3 ; Audio files"]
	dialog.current_dir = _current_audio_path.get_base_dir() if not _current_audio_path.is_empty() else MUSIC_DIRS[0]
	dialog.popup_centered_ratio(0.7)

func _on_audio_file_selected(file_path: String) -> void:
	# A chart is needed before an audio file can be attached.
	if _current_chart == null:
		_create_new_chart()

	# Copy audio to assets/music/ if it lives elsewhere.
	var project_music_dir = "res://assets/music/"
	var audio_file_name = file_path.get_file()

	# Songs already inside the project (assets/music, src/music, ...) are used in place.
	if not file_path.begins_with("res://"):
		var dest_path = project_music_dir.path_join(audio_file_name)
		if not FileAccess.file_exists(dest_path):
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

	_current_chart.song_path = file_path
	_current_chart.song_length_sec = audio_player.get_duration()
	_current_chart.update_song_length_beats()
	_current_chart.clip_start_sec = 0.0
	_current_chart.clip_end_sec = 0.0
	_refresh_chart_views()
	timeline.set_chart(_current_chart)
	toolbar.set_chart_saved(false)
	editor_state.set_dirty(true)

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
	
	# OGG/MP3 have no PCM access in Godot; decode through ffmpeg when present.
	var decoded := WaveformAnalyzer.analyze_with_ffmpeg(file_path)
	if decoded == null:
		push_warning("No waveform for %s: install ffmpeg or run tools/waveform_import.gd." % file_path.get_file())
	return decoded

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
	elif selection.size() > 1:
		note_inspector.set_multi_selection(selection.size())
	else:
		note_inspector.set_note(null)
	_refresh_chart_views()

func _on_preview(from_here: bool = false) -> void:
	if _current_chart == null:
		return
	_preview_start = timeline.get_playhead_position() if from_here else -1.0

	# Validate chart before preview.
	if not _validate_chart():
		return

	# Preview runs from a saved chart so leaving the editor never discards
	# unsaved work. Ask for a path first when this chart has never been saved.
	if _current_chart_path.is_empty():
		_pending_preview = true
		_on_save_as_chart()
		return

	_launch_preview()

func _launch_preview(already_saved: bool = false) -> void:
	if _current_chart == null or _current_chart_path.is_empty():
		return
	if not already_saved and not _save_chart_to_path(_current_chart_path):
		return

	# The path is session state only and is cleared when returning to the
	# main menu. GameManager consumes it when the gameplay scene starts.
	ProjectSettings.set_setting("signal_rider/preview_chart", _current_chart_path)
	ProjectSettings.set_setting("signal_rider/preview_from_editor", true)
	ProjectSettings.set_setting("signal_rider/preview_start_sec", _preview_start)
	# Esc in the preview reopens this chart where we left off.
	ProjectSettings.set_setting("signal_rider/editor_return_chart", _current_chart_path)
	ProjectSettings.set_setting("signal_rider/editor_return_pos", timeline.get_playhead_position())

	print("Previewing chart: %s" % _current_chart_path)
	GameLoader.load_scene("res://src/main.tscn", "Preparing preview...", GameLoader.assets_for_session())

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
	var effective_duration = duration_sec
	if _current_chart:
		if duration_sec > 0.0:
			_current_chart.song_length_sec = duration_sec
			_current_chart.update_song_length_beats()
		else:
			# Keep the chart's known length when audio is unavailable.
			effective_duration = _current_chart.song_length_sec
		_refresh_chart_views()
	timeline.set_duration(effective_duration)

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
	_refresh_chart_views()
	if note.selected:
		note_inspector.set_note(note)

func _on_note_deleted(note: ChartNote) -> void:
	if _current_chart == null or note == null:
		return
	var cmd = editor_state.create_remove_note_command(note)
	editor_state.record_command(cmd)
	cmd.execute.call()

	timeline.remove_note(note)
	note_inspector.set_note(null)
	_refresh_chart_views()

func _on_note_selected(note: ChartNote) -> void:
	editor_state.select_note(note)
	note_inspector.set_note(note)
	_refresh_chart_views()

func _on_range_selected(start_beat: float, end_beat: float, additive: bool) -> void:
	if abs(end_beat - start_beat) < 0.001:
		if not additive:
			editor_state.clear_selection()
		return
	editor_state.select_range(start_beat, end_beat, additive)

func _on_selection_changed() -> void:
	var selection = editor_state.get_selection()
	timeline.set_selection(selection)

	if selection.size() == 1:
		note_inspector.set_note(selection[0])
	elif selection.size() > 1:
		note_inspector.set_multi_selection(selection.size())
	else:
		note_inspector.set_note(null)

func _on_seek_requested(position_sec: float) -> void:
	audio_player.seek(position_sec)

func _on_delete_selected() -> void:
	var selection = editor_state.get_selection()
	if selection.is_empty():
		return
	for note in selection.duplicate():
		_on_note_deleted(note)
	editor_state.clear_selection()
	note_inspector.set_note(null)
	_refresh_chart_views()

func _on_duplicate_selected() -> void:
	if _current_chart == null:
		return
	var selection = editor_state.get_selection()
	if selection.is_empty():
		return

	editor_state.clear_selection()
	var duplicated: Array[ChartNote] = []
	for note in selection:
		var new_note = note.duplicate()
		new_note.selected = false
		new_note.beat = editor_state.snap_beat(note.beat + 1.0)  # Duplicate 1 beat later
		if _current_chart.song_length_beats > 0.0:
			new_note.beat = minf(new_note.beat, _current_chart.song_length_beats)
		_current_chart.ensure_unique_note_id(new_note)

		var cmd = editor_state.create_add_note_command(new_note)
		editor_state.record_command(cmd)
		cmd.execute.call()
		timeline.add_note(new_note)
		duplicated.append(new_note)

	for new_note in duplicated:
		editor_state.select_note(new_note, true)
	_refresh_chart_views()

func _on_note_resized(note: ChartNote, old_duration: float, new_duration: float) -> void:
	if note == null:
		return
	# The timeline applies the drag live; apply it again here so the command
	# snapshot is correct even if this callback is invoked directly.
	note.duration = new_duration
	if abs(new_duration - old_duration) < 0.001:
		return
	var new_data = note.to_dict()
	var old_data = new_data.duplicate()
	old_data["duration"] = old_duration
	var cmd = editor_state.create_change_note_command(note, old_data, new_data)
	editor_state.record_command(cmd)
	timeline.update_note(note)
	_refresh_chart_views()
	if note.selected:
		note_inspector.set_note(note)

# ---------------------------------------------------------------------------
# Audio Controls Callbacks
# ---------------------------------------------------------------------------

func _on_play() -> void:
	if not audio_player.is_playing():
		_move_into_clip()
		audio_player.toggle_play_pause()

func _on_pause() -> void:
	if audio_player.is_playing():
		audio_player.toggle_play_pause()

func _on_play_pause() -> void:
	if not audio_player.is_playing():
		_move_into_clip()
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

const MIN_VISIBLE_BEATS: float = 4.0

## Slider 0 = whole song, 1 = MIN_VISIBLE_BEATS (logarithmic).
func _on_zoom_slider(value: float) -> void:
	var total := maxf(timeline.get_total_beats(), MIN_VISIBLE_BEATS * 2.0)
	var visible := total * pow(MIN_VISIBLE_BEATS / total, value)
	var center := editor_state.viewport_start_beat + editor_state.viewport_beats_visible * 0.5
	editor_state.set_viewport(maxf(0.0, center - visible * 0.5), visible)

func _on_zoom_fit() -> void:
	editor_state.set_viewport(0.0, timeline.get_total_beats())

func _on_scroll_changed(value: float) -> void:
	if _updating_scroll:
		return
	editor_state.set_viewport(value, editor_state.viewport_beats_visible)

func _sync_scroll_and_zoom() -> void:
	var total := timeline.get_total_beats()
	var visible := editor_state.viewport_beats_visible
	_updating_scroll = true
	timeline_scroll.min_value = 0.0
	timeline_scroll.max_value = maxf(total, editor_state.viewport_start_beat + visible)
	timeline_scroll.page = visible
	timeline_scroll.value = editor_state.viewport_start_beat
	_updating_scroll = false
	var t := maxf(total, MIN_VISIBLE_BEATS * 2.0)
	var z := log(clampf(visible, MIN_VISIBLE_BEATS, t) / t) / log(MIN_VISIBLE_BEATS / t)
	audio_controls.set_zoom_value(z)

# ---------------------------------------------------------------------------
# BPM Controls Callbacks
# ---------------------------------------------------------------------------

func _on_bpm_changed(bpm: float) -> void:
	if _current_chart == null:
		return

	_current_chart.bpm = bpm
	_current_chart.update_song_length_beats()

	_refresh_chart_views()
	timeline.queue_redraw()
	toolbar.set_chart_saved(false)
	editor_state.set_dirty(true)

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
	_refresh_chart_views()
	timeline.queue_redraw()
	toolbar.set_chart_saved(false)
	editor_state.set_dirty(true)

func _on_time_signature_changed(beats: int, unit: int) -> void:
	if _current_chart == null:
		return
	_current_chart.time_signature = [beats, unit]
	timeline.queue_redraw()
	toolbar.set_chart_saved(false)
	editor_state.set_dirty(true)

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
	_refresh_chart_views()
	note_inspector.set_note(note)
	toolbar.set_chart_saved(false)

# ---------------------------------------------------------------------------
# Editor State Callbacks
# ---------------------------------------------------------------------------

func _on_dirty_changed(dirty: bool) -> void:
	toolbar.set_chart_saved(not dirty)

func _on_undo_stack_changed(can_undo: bool, can_redo: bool) -> void:
	toolbar.set_undo_redo_enabled(can_undo, can_redo)

func _on_snap_settings_changed() -> void:
	_sync_snap_controls()

func _on_viewport_changed() -> void:
	timeline.set_viewport(editor_state.viewport_start_beat, editor_state.viewport_beats_visible)
	_sync_scroll_and_zoom()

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
	if _current_chart.time_signature is Array and _current_chart.time_signature.size() >= 2:
		bpm_controls.set_time_signature(int(_current_chart.time_signature[0]), int(_current_chart.time_signature[1]))

func _refresh_chart_views() -> void:
	song_info.set_chart(_current_chart)
	_sync_clip_ui()
	_sync_scroll_and_zoom()
	if _current_chart == null or _current_chart.song_path.is_empty():
		toolbar.set_song_name("No song loaded")
	else:
		toolbar.set_song_name(_current_chart.song_path.get_file())
