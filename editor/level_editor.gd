extends Control
class_name LevelEditor

# ---------------------------------------------------------------------------
# Signal Rider — Level Editor
# ---------------------------------------------------------------------------
# Authors a level as data (see LevelData / LevelEventSchema):
#   * Track view  - world events by distance and lane
#   * Beat strip  - music events (Environment Shift) by song beat
#   * Palette / inspector / save-load / undo
# It only edits data. The runtime systems that act on these events are built
# in later phases of the Gameplay Events plan.
# ---------------------------------------------------------------------------

const THEME_PATH := "res://src/ui/themes/game_theme.tres"
const CHARTS_DIR := "res://charts"
const UNDO_LIMIT: int = 100

# --- state ---
var level: LevelData = LevelData.new()
var level_path: String = ""
var selected: LevelEvent = null
var chart: ChartData = null
var _dirty: bool = false
var _undo: Array[String] = []
var _redo: Array[String] = []
var _last_undo_key: String = ""
var _last_undo_msec: int = 0
var _tool: String = "select"

# --- ui ---
var track_view: LevelTrackView
var beat_strip: LevelBeatStrip
var btn_undo: Button
var btn_redo: Button
var lbl_status: Label
var lbl_cursor: Label
var lbl_hint: Label
var lbl_counts: Label
var inspector_box: VBoxContainer
var level_box: VBoxContainer
var chart_option: OptionButton
var env_option: OptionButton
var name_edit: LineEdit
var track_spin: SpinBox
var snap_option: OptionButton
var beat_snap_option: OptionButton
var tool_buttons: Dictionary = {}
var track_scroll: HScrollBar
var beat_scroll: HScrollBar
var btn_play: Button
var lbl_time: Label

# --- song playback ---
var _player: AudioStreamPlayer
var _song_pos: float = 0.0       # where playback is, or will resume from
var _clip := Vector2(0.0, 0.0)   # playable seconds of the song

func _ready() -> void:
	if ResourceLoader.exists(THEME_PATH):
		theme = load(THEME_PATH)
	_player = AudioStreamPlayer.new()
	add_child(_player)
	_player.finished.connect(_stop_song)
	_build_ui()
	if LevelPreview.is_active():
		_restore_session(LevelPreview.take_session())
	else:
		_new_level()

# ---------------------------------------------------------------------------
# UI construction
# ---------------------------------------------------------------------------

func _panel_style(accent: bool = false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.075, 0.051, 0.125)
	sb.border_color = Color(0.32, 0.23, 0.37)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb

func _btn_style(kind: String, accent_color: Color = Color(1, 0.78, 0.36)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(5)
	sb.set_border_width_all(1)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	match kind:
		"normal":
			sb.bg_color = Color(0.102, 0.075, 0.149)
			sb.border_color = Color(0.30, 0.22, 0.36)
		"hover":
			sb.bg_color = Color(0.165, 0.11, 0.235)
			sb.border_color = Color(1, 0.78, 0.36, 0.9)
		"pressed":
			sb.bg_color = Color(accent_color, 0.22)
			sb.border_color = accent_color
		"disabled":
			sb.bg_color = Color(0.055, 0.04, 0.085)
			sb.border_color = Color(0.18, 0.13, 0.22)
	return sb

func _style_button(b: Button, accent_color: Color = Color(1, 0.78, 0.36)) -> Button:
	b.add_theme_stylebox_override("normal", _btn_style("normal"))
	b.add_theme_stylebox_override("hover", _btn_style("hover"))
	b.add_theme_stylebox_override("pressed", _btn_style("pressed", accent_color))
	b.add_theme_stylebox_override("disabled", _btn_style("disabled"))
	b.focus_mode = Control.FOCUS_NONE
	return b

func _button(text: String, tip: String, handler: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	_style_button(b)
	b.pressed.connect(handler)
	return b

func _panel(min_w: float = 0.0) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _panel_style())
	if min_w > 0.0:
		p.custom_minimum_size = Vector2(min_w, 0)
	return p

func _label(text: String, size: int = 14, color: Color = Color(1.0, 0.94, 0.86)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.035, 0.02, 0.065)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 10
	root.offset_top = 10
	root.offset_right = -10
	root.offset_bottom = -10
	root.add_theme_constant_override("separation", 8)
	add_child(root)

	# --- toolbar
	var top := _panel()
	root.add_child(top)
	# A flow container wraps onto a second row instead of pushing the
	# inspector off the right edge of a small window.
	var bar := HFlowContainer.new()
	bar.add_theme_constant_override("h_separation", 8)
	bar.add_theme_constant_override("v_separation", 6)
	top.add_child(bar)
	bar.add_child(_button("← Menu", "Back to the main menu", _on_menu))
	bar.add_child(VSeparator.new())
	bar.add_child(_button("New", "New level (Ctrl+N)", _on_new))
	bar.add_child(_button("Open", "Open level (Ctrl+O)", _on_open))
	bar.add_child(_button("Save", "Save level (Ctrl+S)", _on_save))
	bar.add_child(_button("Save As", "Save level as…", _on_save_as))
	bar.add_child(VSeparator.new())
	btn_undo = _button("Undo", "Undo (Ctrl+Z)", _do_undo)
	btn_redo = _button("Redo", "Redo (Ctrl+Y)", _do_redo)
	bar.add_child(btn_undo)
	bar.add_child(btn_redo)
	bar.add_child(VSeparator.new())
	bar.add_child(_button("Validate", "Check the level for problems", _on_validate))
	bar.add_child(_button("Fit Track", "Show the whole track", func(): track_view.fit_all()))
	var preview_btn := _button("▶ Preview", "Play this level in the game (F5). Esc comes back here.", _on_preview)
	preview_btn.add_theme_color_override("font_color", Color(0.4, 0.93, 1.0))
	bar.add_child(preview_btn)
	var from_btn := _button("▶ From here", "Preview starting at the playhead (the cyan line): the song and the bike start there. Shift+F5.", _on_preview_from_here)
	from_btn.add_theme_color_override("font_color", Color(0.4, 0.93, 1.0))
	bar.add_child(from_btn)
	bar.add_child(VSeparator.new())
	bar.add_child(_label("Grid:"))
	snap_option = OptionButton.new()
	for v in [0.5, 1.0, 2.0, 5.0, 10.0]:
		snap_option.add_item("%s m" % String.num(v, 1).trim_suffix(".0"), int(v * 10))
	snap_option.select(1)
	snap_option.item_selected.connect(func(i: int): track_view.snap_m = snap_option.get_item_id(i) / 10.0)
	bar.add_child(snap_option)
	bar.add_child(_label("Beat snap:"))
	beat_snap_option = OptionButton.new()
	for pair in [["1/4", 25], ["1/2", 50], ["1", 100], ["2", 200], ["4", 400]]:
		beat_snap_option.add_item("%s beat" % pair[0], pair[1])
	beat_snap_option.select(2)
	beat_snap_option.item_selected.connect(func(i: int): beat_strip.snap_beats = beat_snap_option.get_item_id(i) / 100.0)
	bar.add_child(beat_snap_option)
	bar.add_child(VSeparator.new())
	bar.add_child(_button("⛶ Full screen", "Toggle full screen (F11)", FullscreenToggle.toggle))
	lbl_status = _label("Saved", 14, Color(0.4, 0.93, 1.0))
	bar.add_child(lbl_status)

	# --- content row
	var content := HBoxContainer.new()
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 8)
	root.add_child(content)

	content.add_child(_build_palette())

	var center := VBoxContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.add_theme_constant_override("separation", 6)
	content.add_child(center)

	var track_panel := _panel()
	track_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.add_child(track_panel)
	var track_box := VBoxContainer.new()
	track_panel.add_child(track_box)
	var track_head := HBoxContainer.new()
	track_head.add_theme_constant_override("separation", 6)
	track_box.add_child(track_head)
	var track_caption := _label("Track  —  distance (m) and run time (teal)  ·  wheel zooms, Shift+wheel pans", 13, Color(0.74, 0.64, 0.8))
	track_caption.clip_text = true
	track_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	track_head.add_child(track_caption)
	track_view = LevelTrackView.new()
	track_head.add_child(_button("−", "Zoom out", func(): track_view.zoom(1.4)))
	track_head.add_child(_button("+", "Zoom in", func(): track_view.zoom(0.7)))
	track_head.add_child(_button("Fit", "Show the whole track", func(): track_view.fit_all()))
	track_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	track_view.time_speed = NOTE_GUIDE_SPEED
	track_view.distance_of_beat = _beat_to_distance
	track_view.speed_bands = _speed_bands
	track_view.beat_of_distance = _distance_to_beat
	track_view.custom_minimum_size = Vector2(300, 150)
	track_box.add_child(track_view)
	track_scroll = _scrollbar()
	track_scroll.value_changed.connect(func(v: float): track_view.set_start(v))
	track_box.add_child(track_scroll)

	var beat_panel := _panel()
	center.add_child(beat_panel)
	var beat_box := VBoxContainer.new()
	beat_panel.add_child(beat_box)
	var song_bar := HBoxContainer.new()
	song_bar.add_theme_constant_override("separation", 8)
	beat_box.add_child(song_bar)
	btn_play = _button("▶ Play", "Play / pause the song (Space)", _toggle_song)
	btn_play.custom_minimum_size = Vector2(96, 0)
	song_bar.add_child(btn_play)
	song_bar.add_child(_button("■ Stop", "Stop and go back to the start", _stop_song))
	lbl_time = _label("0:00.0", 13, Color(0.4, 0.93, 1.0))
	lbl_time.custom_minimum_size = Vector2(150, 0)
	song_bar.add_child(lbl_time)
	# Clipped so this long caption can never force the window wider than the
	# screen (which pushed the inspector off the right edge).
	var song_caption := _label("Song  —  music-timed events and chart notes by beat (click the bar numbers to seek)", 13, Color(0.74, 0.64, 0.8))
	song_caption.clip_text = true
	song_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	song_bar.add_child(song_caption)
	beat_strip = LevelBeatStrip.new()
	beat_strip.custom_minimum_size = Vector2(300, 90)
	beat_box.add_child(beat_strip)
	beat_scroll = _scrollbar()
	beat_scroll.value_changed.connect(func(v: float): beat_strip.set_start(v))
	beat_box.add_child(beat_scroll)

	content.add_child(_build_inspector())

	# --- status bar
	var status := _panel()
	root.add_child(status)
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 20)
	status.add_child(srow)
	lbl_cursor = _label("", 13, Color(0.9, 0.82, 0.9))
	lbl_cursor.custom_minimum_size = Vector2(240, 0)
	srow.add_child(lbl_cursor)
	lbl_hint = _label("", 13, Color(0.69, 0.6, 0.74))
	lbl_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl_hint.clip_text = true
	srow.add_child(lbl_hint)

	# wiring
	track_view.place_requested.connect(_on_track_place)
	track_view.event_selected.connect(_select)
	track_view.edit_started.connect(func(): _push_undo("drag"))
	track_view.edit_changed.connect(_on_drag_changed)
	track_view.delete_requested.connect(_delete_event)
	track_view.cursor_info.connect(func(t: String): lbl_cursor.text = t)
	beat_strip.place_requested.connect(_on_beat_place)
	beat_strip.event_selected.connect(_select)
	beat_strip.edit_started.connect(func(): _push_undo("drag"))
	beat_strip.edit_changed.connect(_on_drag_changed)
	beat_strip.delete_requested.connect(_delete_event)
	beat_strip.seek_requested.connect(_seek_beat)
	track_view.seek_requested.connect(_on_track_seek)
	_set_tool("select")

## A thick, easy-to-grab horizontal scrollbar.
func _scrollbar() -> HScrollBar:
	var bar := HScrollBar.new()
	bar.custom_minimum_size = Vector2(0, 18)
	bar.step = 0.0
	var groove := StyleBoxFlat.new()
	groove.bg_color = Color(0.035, 0.022, 0.065)
	groove.set_corner_radius_all(8)
	groove.content_margin_top = 9
	groove.content_margin_bottom = 9
	bar.add_theme_stylebox_override("scroll", groove)
	for pair in [["grabber", 0.7], ["grabber_highlight", 0.9], ["grabber_pressed", 1.0]]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.95, 0.67, 0.30, pair[1])
		sb.set_corner_radius_all(8)
		bar.add_theme_stylebox_override(pair[0], sb)
	return bar

func _sync_scrollbar(bar: HScrollBar, view: Vector2, total: float) -> void:
	bar.max_value = maxf(total, view.y)
	bar.page = view.y
	bar.set_value_no_signal(view.x)

func _process(_delta: float) -> void:
	_sync_scrollbar(track_scroll, track_view.get_view(), level.track_length)
	_sync_scrollbar(beat_scroll, beat_strip.get_view(), beat_strip.total_beats)
	if _player.playing:
		_song_pos = maxf(0.0, _player.get_playback_position() + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency())
		if _clip.y > 0.0 and _song_pos >= _clip.y:
			_stop_song()
			return
		_show_song_position(true)

# ---------------------------------------------------------------------------
# Song playback
# ---------------------------------------------------------------------------

func _load_song() -> void:
	_player.stop()
	_player.stream = null
	_clip = Vector2.ZERO
	if chart != null:
		var path := chart.song_path
		if not FileAccess.file_exists(path):
			for folder in ["res://assets/music", "res://src/music"]:
				if FileAccess.file_exists(folder.path_join(path.get_file())):
					path = folder.path_join(path.get_file())
					break
		if FileAccess.file_exists(path):
			_player.stream = load(path) as AudioStream
		_clip = Vector2(chart.clip_start_sec, chart.clip_end_sec)
		beat_strip.notes = chart.notes
		_refresh_note_marks()
		beat_strip.clip_beats = Vector2(_sec_to_beat(_clip.x), _sec_to_beat(_clip.y) if _clip.y > 0.0 else -1.0)
	else:
		beat_strip.notes = []
		track_view.set_note_marks(PackedFloat32Array(), PackedFloat32Array())
		beat_strip.clip_beats = Vector2(0.0, -1.0)
	btn_play.disabled = _player.stream == null
	_stop_song()

## The bike cruises at about this speed, so a note at time t is reached near
## t * speed metres. Real speed varies a little with pedalling, so the dots
## are a guide for placing events, not an exact position.
const NOTE_GUIDE_SPEED: float = Bike.RAIL_SPEED   # the game moves at exactly this speed in a level; also behind the time lines

## Track distance for a song time, and back (the guide speed again).
func _song_to_distance(sec: float) -> float:
	return maxf(sec - maxf(chart.clip_start_sec if chart != null else 0.0, 0.0), 0.0) * NOTE_GUIDE_SPEED

func _song_origin() -> float:
	return maxf(chart.clip_start_sec if chart != null else 0.0, 0.0)

func _distance_to_beat(distance: float) -> float:
	var sec := distance / NOTE_GUIDE_SPEED + _song_origin()
	if chart != null:
		return _sec_to_beat(sec)
	return sec * beat_strip.bpm / 60.0

func _beat_to_distance(beat: float) -> float:
	var sec := _beat_to_sec(beat) if chart != null else beat * 60.0 / beat_strip.bpm
	return maxf(sec - _song_origin(), 0.0) * NOTE_GUIDE_SPEED

func _on_track_seek(distance: float) -> void:
	if _player.stream == null:
		return
	var origin := maxf(chart.clip_start_sec if chart != null else 0.0, 0.0)
	_seek_beat(_sec_to_beat(distance / NOTE_GUIDE_SPEED + origin))

func _refresh_note_marks() -> void:
	var starts := PackedFloat32Array()
	var ends := PackedFloat32Array()
	if chart != null:
		var origin := maxf(chart.clip_start_sec, 0.0)
		for n in chart.notes:
			starts.append(maxf(_beat_to_sec(n.beat) - origin, 0.0) * NOTE_GUIDE_SPEED)
			ends.append(maxf(_beat_to_sec(n.beat + n.duration) - origin, 0.0) * NOTE_GUIDE_SPEED)
	track_view.set_note_marks(starts, ends)

func _sec_to_beat(sec: float) -> float:
	if chart == null:
		return 0.0
	return (sec - chart.offset_sec) * chart.bpm / 60.0

func _beat_to_sec(beat: float) -> float:
	if chart == null:
		return 0.0
	return beat * 60.0 / chart.bpm + chart.offset_sec

## Stretches of the song that run faster or slower, in the track's own units
## (base metres): [[d0, d1, speed_at_d0, speed_at_d1], ...].
func _speed_bands() -> Array:
	if level == null or chart == null:
		return []
	var map := SpeedMap.from_events(level.events, _beat_to_sec, _song_origin(), level.track_length / NOTE_GUIDE_SPEED + 60.0)
	var out: Array = []
	for seg in map.segments(level.track_length / NOTE_GUIDE_SPEED):
		out.append([float(seg["t0"]) * NOTE_GUIDE_SPEED, float(seg["t1"]) * NOTE_GUIDE_SPEED, float(seg["m0"]), float(seg["m1"])])
	return out

func _toggle_song() -> void:
	if _player.stream == null:
		lbl_hint.text = "Choose a chart in the Level panel to hear its song."
		return
	if _player.playing:
		_player.stop()      # _song_pos keeps the place
	else:
		_player.play(_song_pos)
	_update_play_button()

func _stop_song() -> void:
	_player.stop()
	_song_pos = _clip.x
	_update_play_button()
	_show_song_position(false)

func _seek_beat(beat: float) -> void:
	if _player.stream == null:
		return
	_song_pos = clampf(_beat_to_sec(beat), 0.0, maxf(0.0, _player.stream.get_length() - 0.05))
	if _player.playing:
		_player.play(_song_pos)
	_show_song_position(false)

func _update_play_button() -> void:
	btn_play.text = "Pause" if _player.playing else "▶ Play"

func _show_song_position(follow: bool) -> void:
	var beat := _sec_to_beat(_song_pos)
	beat_strip.set_playhead(beat, follow)
	track_view.set_playhead(_song_to_distance(_song_pos), follow)
	lbl_time.text = "%d:%04.1f   beat %.1f" % [int(_song_pos) / 60, fmod(_song_pos, 60.0), beat]

# ---------------------------------------------------------------------------
# Preview
# ---------------------------------------------------------------------------

func _on_preview_from_here() -> void:
	_on_preview(true)

func _on_preview(from_here: bool = false) -> void:
	var errors := level.validate()
	if not errors.is_empty():
		_show_message("Fix these problems before previewing:\n\n- " + "\n- ".join(errors))
		return
	_player.stop()
	LevelPreview.start(get_tree(), {
		"level": level.to_dict(),
		"path": level_path,
		"dirty": _dirty,
		"undo": _undo.duplicate(),
		"redo": _redo.duplicate(),
		"selected": selected.id if selected != null else -1,
		"track_view": track_view.get_view(),
		"beat_view": beat_strip.get_view(),
		"song_pos": _song_pos,
		# -1 = play from the start. Otherwise the song time to begin at, and the
		# matching track distance (same mapping the playhead uses).
		"start_sec": _song_pos if from_here else -1.0,
		"start_distance": _song_to_distance(_song_pos) if from_here else 0.0,
	})

func _restore_session(state: Dictionary) -> void:
	level = LevelData.from_dict(state["level"])
	level_path = state["path"]
	_undo.assign(state["undo"])
	_redo.assign(state["redo"])
	_apply_level()
	_select(level.find_event(state["selected"]))
	_song_pos = state["song_pos"]
	_show_song_position(false)
	_dirty = state["dirty"]
	_update_status()
	# The views have no size yet on the first frame.
	var tv: Vector2 = state["track_view"]
	var bv: Vector2 = state["beat_view"]
	track_view.set_view(tv.x, tv.y)
	beat_strip.set_view(bv.x, bv.y)

func _build_palette() -> Control:
	var panel := _panel(190)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)
	box.add_child(_label("Event Palette", 20))
	var group := ButtonGroup.new()
	var select_btn := _tool_button("Select / Move", "select", Color(1.0, 0.78, 0.36), group)
	box.add_child(select_btn)
	box.add_child(HSeparator.new())
	box.add_child(_label("World events", 12, Color(0.72, 0.62, 0.8)))
	for type_name in LevelEventSchema.type_names():
		if LevelEventSchema.get_trigger(type_name) == LevelEventSchema.TRIGGER_WORLD:
			box.add_child(_tool_button(LevelEventSchema.get_label(type_name), type_name, LevelEventSchema.get_color(type_name), group))
	box.add_child(_label("Music events", 12, Color(0.72, 0.62, 0.8)))
	for type_name in LevelEventSchema.type_names():
		if LevelEventSchema.get_trigger(type_name) == LevelEventSchema.TRIGGER_BEAT:
			box.add_child(_tool_button(LevelEventSchema.get_label(type_name), type_name, LevelEventSchema.get_color(type_name), group))
	box.add_child(HSeparator.new())
	lbl_counts = _label("", 12, Color(0.74, 0.64, 0.8))
	box.add_child(lbl_counts)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(spacer)
	var help := _label("Pick an event, then click the track\n(or the song strip for music events).\nEsc / right-click returns to Select.\nDel deletes · Ctrl+D duplicates.", 12, Color(0.69, 0.6, 0.74))
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(help)
	return panel

func _tool_button(text: String, tool_name: String, color: Color, group: ButtonGroup) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.button_group = group
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_NONE
	for state in ["normal", "hover", "pressed", "disabled"]:
		var sb := _btn_style(state, color)
		sb.border_width_left = 6
		sb.border_color = color if state != "hover" else color.lightened(0.3)
		if state == "pressed":
			sb.bg_color = Color(color, 0.25)
		b.add_theme_stylebox_override(state, sb)
	b.toggled.connect(func(on: bool):
		if on:
			_set_tool(tool_name))
	tool_buttons[tool_name] = b
	if tool_name == "select":
		b.button_pressed = true
	return b

func _build_inspector() -> Control:
	var panel := _panel(290)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 8)
	scroll.add_child(box)

	box.add_child(_label("Level", 20))
	level_box = VBoxContainer.new()
	level_box.add_theme_constant_override("separation", 5)
	box.add_child(level_box)
	level_box.add_child(_label("Name:", 13))
	name_edit = LineEdit.new()
	name_edit.text_changed.connect(func(t: String):
		level.level_name = t
		level.level_id = _slug(t)
		_mark_dirty())
	level_box.add_child(name_edit)
	level_box.add_child(_label("Chart (song and tempo):", 13))
	chart_option = OptionButton.new()
	chart_option.item_selected.connect(_on_chart_selected)
	level_box.add_child(chart_option)
	level_box.add_child(_label("Starting environment:", 13))
	env_option = OptionButton.new()
	for p in ["natural", "sunset", "neon", "night"]:
		env_option.add_item(p.capitalize())
	env_option.item_selected.connect(func(i: int):
		_push_undo("env")
		level.environment = ["natural", "sunset", "neon", "night"][i]
		_mark_dirty())
	level_box.add_child(env_option)
	level_box.add_child(_label("Track length (m):", 13))
	track_spin = SpinBox.new()
	track_spin.min_value = 50
	track_spin.max_value = LevelData.MAX_TRACK_LENGTH
	track_spin.step = 10
	track_spin.value_changed.connect(func(v: float):
		_push_undo("track_len")
		level.track_length = v
		track_view.queue_redraw()
		_mark_dirty())
	level_box.add_child(track_spin)
	box.add_child(HSeparator.new())
	box.add_child(_label("Event", 20))
	inspector_box = VBoxContainer.new()
	inspector_box.add_theme_constant_override("separation", 5)
	box.add_child(inspector_box)
	return panel

func _slug(text: String) -> String:
	var s := text.strip_edges().to_lower()
	var out := ""
	for ch in s:
		out += ch if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") else "_"
	while out.contains("__"):
		out = out.replace("__", "_")
	out = out.strip_edges().trim_prefix("_").trim_suffix("_")
	return out if not out.is_empty() else "level"

# ---------------------------------------------------------------------------
# Tools & selection
# ---------------------------------------------------------------------------

func _set_tool(tool_name: String) -> void:
	_tool = tool_name
	if track_view == null or beat_strip == null or lbl_hint == null:
		return
	track_view.set_tool(tool_name)
	beat_strip.set_tool(tool_name)
	if tool_buttons.has(tool_name) and not (tool_buttons[tool_name] as Button).button_pressed:
		(tool_buttons[tool_name] as Button).set_pressed_no_signal(true)
	if tool_name == "select":
		lbl_hint.text = "Select: click an event to edit it, drag to move, drag a wind zone's right edge to resize, right-click to delete."
	elif LevelEventSchema.get_trigger(tool_name) == LevelEventSchema.TRIGGER_BEAT:
		lbl_hint.text = "%s: click the Track or the Song strip where it should happen (the track position is turned into a beat)." % LevelEventSchema.get_label(tool_name)
	else:
		lbl_hint.text = "%s: click the Track to place it (it snaps to the grid). Right-click to stop placing." % LevelEventSchema.get_label(tool_name)

func _select(ev: LevelEvent) -> void:
	selected = ev
	track_view.set_selected(ev)
	beat_strip.set_selected(ev)
	_rebuild_inspector()

func _on_track_place(type_name: String, distance: float, lane: int) -> void:
	if type_name == "":
		_set_tool("select")
		return
	if LevelEventSchema.get_trigger(type_name) != LevelEventSchema.TRIGGER_WORLD:
		# Music-timed events can be placed on the track too: the distance is
		# turned into the beat the bike reaches it at.
		var beat := _distance_to_beat(distance)
		var snap := beat_strip.snap_beats
		_on_beat_place(type_name, maxf(0.0, roundf(beat / snap) * snap if snap > 0.0 else beat))
		return
	_push_undo("place")
	var ev := level.new_event(type_name)
	ev.distance = distance
	if LevelEventSchema.is_lane_bound(type_name):
		ev.lane = lane
	if LevelEventSchema.has_length(type_name):
		ev.length = minf(ev.length, maxf(1.0, level.track_length - ev.distance))
	if type_name == "sprint_jump":
		ev.distance = maxf(ev.distance, float(ev.params["trigger_offset"]))
	_select(ev)
	_refresh_counts()
	_mark_dirty()

func _on_beat_place(type_name: String, beat: float) -> void:
	_push_undo("place")
	var ev := level.new_event(type_name)
	ev.beat = beat
	_select(ev)
	_refresh_counts()
	_mark_dirty()

func _on_drag_changed() -> void:
	_mark_dirty()
	_update_inspector_values()

func _delete_event(ev: LevelEvent) -> void:
	if ev == null:
		return
	_push_undo("delete")
	level.remove_event(ev)
	if selected == ev:
		_select(null)
	track_view.queue_redraw()
	beat_strip.queue_redraw()
	_refresh_counts()
	_mark_dirty()

func _duplicate_selected() -> void:
	if selected == null:
		return
	_push_undo("dup")
	var copy := selected.duplicate_event(level.take_id())
	if copy.is_music_event():
		copy.beat += 4.0
	else:
		copy.distance = minf(copy.distance + 10.0, level.track_length)
	level.add_existing(copy)
	_select(copy)
	_refresh_counts()
	_mark_dirty()

# ---------------------------------------------------------------------------
# Inspector
# ---------------------------------------------------------------------------

var _value_setters: Array[Callable] = []

func _rebuild_inspector() -> void:
	for c in inspector_box.get_children():
		c.queue_free()
	_value_setters.clear()
	if selected == null:
		var l := _label("Nothing selected.\nChoose an event in the palette and place it, or click one.", 13, Color(0.69, 0.6, 0.74))
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		inspector_box.add_child(l)
		return
	var ev := selected
	var title := HBoxContainer.new()
	title.add_theme_constant_override("separation", 8)
	var sw := ColorRect.new()
	sw.custom_minimum_size = Vector2(22, 22)
	sw.color = LevelEventSchema.get_color(ev.type)
	title.add_child(sw)
	title.add_child(_label("%s  #%d" % [LevelEventSchema.get_label(ev.type), ev.id], 16))
	inspector_box.add_child(title)
	var trig := _label("Trigger: %s" % ("song beat" if ev.is_music_event() else "track distance"), 12, Color(0.72, 0.62, 0.8))
	inspector_box.add_child(trig)

	if ev.is_music_event():
		_add_number("Beat", 0.0, 100000.0, 0.25, ev.beat, func(v): ev.beat = v, func(): return ev.beat, "beat")
	else:
		_add_number("Jump point (m)" if ev.type == "sprint_jump" else "Distance (m)", 0.0, level.track_length, 0.5, ev.distance, func(v): ev.distance = v, func(): return ev.distance, "distance")
		if LevelEventSchema.is_lane_bound(ev.type):
			inspector_box.add_child(_label("Lane", 13))
			var lane_opt := OptionButton.new()
			for n in LevelEventSchema.LANE_NAMES:
				lane_opt.add_item(n)
			lane_opt.select(clampi(ev.lane, 0, 2))
			lane_opt.item_selected.connect(func(i: int):
				_push_undo("lane")
				ev.lane = i
				_after_inspector_edit())
			inspector_box.add_child(lane_opt)
			_value_setters.append(func(): lane_opt.select(clampi(ev.lane, 0, 2)))
		if LevelEventSchema.has_length(ev.type):
			_add_number("Length (m)", 1.0, level.track_length, 0.5, ev.length, func(v): ev.length = v, func(): return ev.length, "length")
	for spec in LevelEventSchema.param_specs(ev.type):
		_add_param(ev, spec)
	if ev.type == "sprint_jump":
		var info := _label("", 12, Color(0.85, 0.8, 0.95))
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		inspector_box.add_child(info)
		var refresh := func() -> void: info.text = _sprint_summary(ev)
		refresh.call()
		_value_setters.append(refresh)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var dup := _button("Duplicate", "Ctrl+D", _duplicate_selected)
	dup.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var del := _button("Delete", "Del", func(): _delete_event(selected))
	del.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(dup)
	row.add_child(del)
	inspector_box.add_child(row)

## Where each part of a Sprint Jump falls, in metres and run time.
func _sprint_summary(ev: LevelEvent) -> String:
	var zone := float(ev.params.get("sprint_zone_length", 70.0))
	var offset := float(ev.params.get("trigger_offset", 150.0))
	var points := [
		["Warning message", ev.distance - offset],
		["Ramp starts", ev.distance - zone - SprintJumpSystem.LEAD_IN],
		["Start mashing P", ev.distance - zone],
		["JUMP", ev.distance],
	]
	var lines: PackedStringArray = []
	for pt in points:
		var d: float = maxf(float(pt[1]), 0.0)
		var sec := d / NOTE_GUIDE_SPEED
		lines.append("%s: %.0f m  (%d:%02d)" % [pt[0], d, int(sec) / 60, int(sec) % 60])
	return "\n".join(lines)

func _add_number(label_text: String, min_v: float, max_v: float, step: float, value: float, setter: Callable, getter: Callable, undo_key: String) -> void:
	inspector_box.add_child(_label(label_text, 13))
	var spin := SpinBox.new()
	spin.min_value = min_v
	spin.max_value = max_v
	spin.step = step
	spin.set_value_no_signal(value)
	spin.value_changed.connect(func(v: float):
		_push_undo(undo_key)
		setter.call(v)
		_after_inspector_edit())
	inspector_box.add_child(spin)
	_value_setters.append(func(): spin.set_value_no_signal(getter.call()))

func _add_param(ev: LevelEvent, spec: Dictionary) -> void:
	var key := String(spec["key"])
	inspector_box.add_child(_label(String(spec["label"]), 13))
	if String(spec["kind"]) == "enum":
		var opt := OptionButton.new()
		var options: Array = spec["options"]
		for o in options:
			opt.add_item(String(o).replace("_", " ").capitalize())
		opt.select(maxi(options.find(String(ev.params.get(key, spec["default"]))), 0))
		opt.item_selected.connect(func(i: int):
			_push_undo("p_" + key)
			ev.params[key] = options[i]
			_after_inspector_edit())
		inspector_box.add_child(opt)
	else:
		var spin := SpinBox.new()
		spin.min_value = float(spec["min"])
		spin.max_value = float(spec["max"])
		spin.step = float(spec["step"])
		spin.set_value_no_signal(float(ev.params.get(key, spec["default"])))
		var is_int := String(spec["kind"]) == "int"
		spin.value_changed.connect(func(v: float):
			_push_undo("p_" + key)
			ev.params[key] = int(v) if is_int else v
			_after_inspector_edit())
		inspector_box.add_child(spin)

func _update_inspector_values() -> void:
	for setter in _value_setters:
		setter.call()

func _after_inspector_edit() -> void:
	track_view.queue_redraw()
	beat_strip.queue_redraw()
	_mark_dirty()

# ---------------------------------------------------------------------------
# Level / chart
# ---------------------------------------------------------------------------

func _list_charts() -> Array[String]:
	var out: Array[String] = []
	var dir := DirAccess.open(CHARTS_DIR)
	if dir != null:
		for f in dir.get_files():
			if f.ends_with(".json"):
				out.append(CHARTS_DIR.path_join(f))
	out.sort()
	return out

func _refresh_chart_option() -> void:
	chart_option.clear()
	chart_option.add_item("(no chart)")
	chart_option.set_item_metadata(0, "")
	var selected_idx := 0
	for path in _list_charts():
		chart_option.add_item(path.get_file())
		var idx := chart_option.item_count - 1
		chart_option.set_item_metadata(idx, path)
		if path == level.chart_path:
			selected_idx = idx
	chart_option.select(selected_idx)

func _on_chart_selected(index: int) -> void:
	_push_undo("chart")
	level.chart_path = String(chart_option.get_item_metadata(index))
	_load_chart_info()
	_mark_dirty()

func _load_chart_info() -> void:
	chart = null
	if not level.chart_path.is_empty() and FileAccess.file_exists(level.chart_path):
		chart = ChartSerializer.new().load_chart(level.chart_path)
	if chart != null:
		level.song_path = chart.song_path
		var bpb := int(chart.time_signature[0]) if chart.time_signature.size() > 0 else 4
		beat_strip.set_song(chart.bpm, chart.song_length_beats, bpb)
	else:
		level.song_path = ""
		beat_strip.set_song(120.0, 128.0, 4)
	_load_song()

func _apply_level() -> void:
	selected = null
	track_view.set_level(level)
	beat_strip.set_level(level)
	track_view.set_selected(null)
	beat_strip.set_selected(null)
	name_edit.text = level.level_name
	track_spin.set_value_no_signal(level.track_length)
	env_option.select(maxi(["natural", "sunset", "neon", "night"].find(level.environment), 0))
	_refresh_chart_option()
	_load_chart_info()
	_rebuild_inspector()
	_refresh_counts()

func _new_level() -> void:
	level = LevelData.new()
	level.chart_path = ""
	level_path = ""
	_undo.clear()
	_redo.clear()
	_apply_level()
	track_view.fit_all()
	_dirty = false
	_update_status()

func _refresh_counts() -> void:
	var counts: Dictionary = {}
	for ev in level.events:
		counts[ev.type] = int(counts.get(ev.type, 0)) + 1
	var lines: Array[String] = ["%d events" % level.events.size()]
	for t in LevelEventSchema.type_names():
		if counts.has(t):
			lines.append("  %s: %d" % [LevelEventSchema.get_label(t), counts[t]])
	lbl_counts.text = "\n".join(lines)

# ---------------------------------------------------------------------------
# Undo / dirty / status
# ---------------------------------------------------------------------------

func _snapshot() -> String:
	return JSON.stringify(level.to_dict())

## Records the state *before* a change. Rapid repeated edits of the same field
## (e.g. holding a spin-box arrow) collapse into one undo step.
func _push_undo(key: String) -> void:
	var now := Time.get_ticks_msec()
	if key == _last_undo_key and now - _last_undo_msec < 700 and key != "place" and key != "delete":
		_last_undo_msec = now
		return
	_last_undo_key = key
	_last_undo_msec = now
	_undo.append(_snapshot())
	if _undo.size() > UNDO_LIMIT:
		_undo.remove_at(0)
	_redo.clear()
	_update_status()

func _restore(json: String) -> void:
	var data = JSON.parse_string(json)
	if not (data is Dictionary):
		return
	var sel_id := selected.id if selected != null else -1
	var keep_chart := level.chart_path
	level = LevelData.from_dict(data)
	track_view.set_level(level)
	beat_strip.set_level(level)
	name_edit.text = level.level_name
	track_spin.set_value_no_signal(level.track_length)
	env_option.select(maxi(["natural", "sunset", "neon", "night"].find(level.environment), 0))
	if level.chart_path != keep_chart:
		_refresh_chart_option()
		_load_chart_info()
	_select(level.find_event(sel_id))
	_refresh_counts()
	_mark_dirty()

func _do_undo() -> void:
	if _undo.is_empty():
		return
	_redo.append(_snapshot())
	_last_undo_key = ""
	_restore(_undo.pop_back())

func _do_redo() -> void:
	if _redo.is_empty():
		return
	_undo.append(_snapshot())
	_last_undo_key = ""
	_restore(_redo.pop_back())

func _mark_dirty() -> void:
	_dirty = true
	_update_status()

func _update_status() -> void:
	btn_undo.disabled = _undo.is_empty()
	btn_redo.disabled = _redo.is_empty()
	var issues := level.validate().size()
	var text := "Unsaved changes" if _dirty else "Saved"
	var col := Color(1.0, 0.82, 0.45) if _dirty else Color(0.4, 0.93, 1.0)
	if issues > 0:
		text += "  ·  %d issue%s" % [issues, "" if issues == 1 else "s"]
		col = Color(1.0, 0.56, 0.38)
	lbl_status.text = text
	lbl_status.add_theme_color_override("font_color", col)
	var title := level_path.get_file() if not level_path.is_empty() else "untitled"
	lbl_cursor.tooltip_text = title

# ---------------------------------------------------------------------------
# Toolbar actions
# ---------------------------------------------------------------------------

func _confirm_discard(action: Callable) -> void:
	if not _dirty:
		action.call()
		return
	var dialog := ConfirmationDialog.new()
	dialog.title = "Unsaved Changes"
	dialog.dialog_text = "Discard the unsaved changes in this level?"
	dialog.ok_button_text = "Discard"
	add_child(dialog)
	dialog.confirmed.connect(func():
		dialog.queue_free()
		action.call_deferred())
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered()

func _on_menu() -> void:
	_confirm_discard(func(): get_tree().change_scene_to_file("res://src/ui/menus/main_menu.tscn"))

func _on_new() -> void:
	_confirm_discard(_new_level)

func _file_dialog(mode: FileDialog.FileMode, handler: Callable) -> FileDialog:
	var dialog := FileDialog.new()
	dialog.file_mode = mode
	dialog.access = FileDialog.ACCESS_RESOURCES
	dialog.filters = ["*.json ; Signal Rider levels"]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(LevelData.LEVELS_DIR))
	dialog.current_dir = LevelData.LEVELS_DIR
	add_child(dialog)
	dialog.file_selected.connect(func(p: String):
		dialog.queue_free()
		handler.call(p))
	dialog.canceled.connect(dialog.queue_free)
	return dialog

func _on_open() -> void:
	_confirm_discard(func(): _file_dialog(FileDialog.FILE_MODE_OPEN_FILE, _open_path).popup_centered_ratio(0.7))

func _open_path(path: String) -> void:
	var loaded := LevelData.load_from(path)
	if loaded == null:
		_show_message("Could not read this level file:\n%s" % path)
		return
	level = loaded
	level_path = path
	_undo.clear()
	_redo.clear()
	_apply_level()
	track_view.fit_all()
	_dirty = false
	_update_status()

func _on_save() -> void:
	if level_path.is_empty():
		_on_save_as()
	else:
		_save_to(level_path)

func _on_save_as() -> void:
	var dialog := _file_dialog(FileDialog.FILE_MODE_SAVE_FILE, func(p: String):
		if not p.ends_with(".json"):
			p += ".json"
		level_path = p
		_save_to(p))
	dialog.current_file = (level.level_id if not level.level_id.is_empty() else "level") + ".json"
	dialog.popup_centered_ratio(0.7)

func _save_to(path: String) -> void:
	var errors := level.validate()
	if not errors.is_empty():
		_show_message("Fix these problems before saving:\n\n- " + "\n- ".join(errors))
		return
	var err := level.save_to(path)
	if err != OK:
		_show_message("Could not save the level to:\n%s" % path)
		return
	_dirty = false
	_update_status()
	lbl_hint.text = "Saved %s" % path

func _on_validate() -> void:
	var errors := level.validate()
	_show_message("The level is valid (%d events)." % level.events.size() if errors.is_empty() else "Problems found:\n\n- " + "\n- ".join(errors))

func _show_message(text: String) -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "Level Editor"
	dialog.dialog_text = text
	add_child(dialog)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered()

# ---------------------------------------------------------------------------
# Keyboard
# ---------------------------------------------------------------------------

func _unhandled_key_input(event: InputEvent) -> void:
	var e := event as InputEventKey
	if e == null or not e.pressed or e.echo:
		return
	if e.ctrl_pressed:
		match e.keycode:
			KEY_Z:
				_do_undo()
			KEY_Y:
				_do_redo()
			KEY_S:
				_on_save()
			KEY_D:
				_duplicate_selected()
			KEY_N:
				_on_new()
			KEY_O:
				_on_open()
			_:
				return
		get_viewport().set_input_as_handled()
		return
	match e.keycode:
		KEY_SPACE:
			_toggle_song()
		KEY_F5:
			_on_preview(e.shift_pressed)
		KEY_DELETE, KEY_BACKSPACE:
			_delete_event(selected)
		KEY_ESCAPE:
			_set_tool("select")
		_:
			return
	get_viewport().set_input_as_handled()
