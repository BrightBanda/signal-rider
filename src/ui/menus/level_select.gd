extends Control
class_name LevelSelect

# ---------------------------------------------------------------------------
# Signal Rider — Level/Chart Select Menu
# ---------------------------------------------------------------------------
# Lists available charts from res://charts/ and lets the player pick one.
# ---------------------------------------------------------------------------

signal level_selected(chart_path: String)
signal back_requested

## True when run from the Godot editor. Exported builds (debug or release) are
## the player-facing game: no editors, and only Level Editor levels are listed.
var _is_debug_build := OS.has_feature("editor")

@onready var btn_back: Button = $Center/Panel/Margin/Content/Header/BtnBack
@onready var chart_list: ItemList = $Center/Panel/Margin/Content/ChartList
@onready var info_song: Label = $Center/Panel/Margin/Content/ChartInfo/InfoSong
@onready var info_details: Label = $Center/Panel/Margin/Content/ChartInfo/InfoDetails
@onready var btn_play: Button = $Center/Panel/Margin/Content/BtnPlaySelected

var _charts: Array[Dictionary] = []
var _selected_index: int = -1

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

	btn_back.pressed.connect(_on_back_pressed)
	btn_play.pressed.connect(_on_play_pressed)
	_build_list_view()

	_scan_charts()
	_populate_list()
	if _charts.is_empty():
		btn_back.grab_focus()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			_on_back_pressed()
			get_viewport().set_input_as_handled()

func _scan_charts() -> void:
	_charts.clear()
	# In release builds, only show editor-created levels (from res://levels/)
	if _is_debug_build:
		var dir := DirAccess.open("res://charts/")
		if dir == null:
			push_warning("LevelSelect: charts directory not found")
			return

		dir.list_dir_begin()
		var file_name := dir.get_next()
		while file_name != "":
			if not dir.current_is_dir() and file_name.to_lower().ends_with(".json"):
				var chart_path := "res://charts/" + file_name
				var chart_data = _load_chart_info(chart_path)
				if chart_data != null:
					_charts.append(chart_data)
			file_name = dir.get_next()
		dir.list_dir_end()
		_charts.sort_custom(_sort_by_song_name)

	_scan_levels()

## Levels made in the Level Editor are listed after the plain charts.
func _scan_levels() -> void:
	# Release builds follow the playlist: its order, without the hidden levels.
	for path in LevelPlaylist.arrange(LevelData.list_levels(), _is_debug_build):
		var level := LevelData.load_from(path)
		if level == null:
			continue
		var chart_info: Variant = null
		if not level.chart_path.is_empty():
			chart_info = _load_chart_info(level.chart_path)
		_charts.append({
			"path": path,
			"is_level": true,
			"hidden": LevelPlaylist.is_hidden(path),
			"song": level.level_name,
			"play_time": level.track_length / Bike.RAIL_SPEED,
			"song_path": level.song_path,
			"bpm": float(chart_info["bpm"]) if chart_info != null else 0.0,
			"duration": float(chart_info["duration"]) if chart_info != null else 0.0,
			"note_count": int(chart_info["note_count"]) if chart_info != null else 0,
			"version": level.version,
			"author": "%d events" % level.events.size(),
		})

func _load_chart_info(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null

	var text := file.get_as_text()
	file.close()

	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("LevelSelect: invalid chart JSON at %s" % path)
		return null

	var data: Dictionary = parsed
	var song := String(data.get("song", "Unknown"))
	if song.get_extension().to_lower() in ["ogg", "wav", "mp3"]:
		song = song.get_basename()
	song = song.replace("_", " ").strip_edges().capitalize()
	if song.is_empty():
		song = path.get_file().get_basename()

	return {
		"path": path,
		"song": song,
		"song_path": String(data.get("song_path", "")),
		"bpm": float(data.get("bpm", 0.0)),
		"duration": float(data.get("song_length_sec", 0.0)),
		"note_count": (data.get("notes", []) as Array).size(),
		"version": int(data.get("version", 0)),
		"author": String(data.get("author", "")),
	}

func _sort_by_song_name(a: Dictionary, b: Dictionary) -> int:
	var left := String(a["song"]).to_lower()
	var right := String(b["song"]).to_lower()
	if left == right:
		return 0
	return -1 if left < right else 1

const GRADE_COLORS := {
	"S": Color(1.0, 0.8, 0.2), "A": Color(0.3, 0.8, 1.0), "B": Color(0.3, 1.0, 0.4),
	"C": Color(1.0, 0.9, 0.3), "D": Color(1.0, 0.6, 0.2), "F": Color(1.0, 0.35, 0.35),
}
const COL_TIME := 76
const COL_SCORE := 110
const COL_GRADE := 58

var _rows: Array[Button] = []
var _keep_index := -1
var _order_bar: HBoxContainer
var _list_box: VBoxContainer

## One scrolling list: a header, then a row per level (name, time, best score, grade).
func _build_list_view() -> void:
	chart_list.visible = false
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = chart_list.custom_minimum_size
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	scroll.follow_focus = true   # arrow keys bring the focused row into view
	scroll.get_v_scroll_bar().custom_minimum_size.x = 14
	var holder := VBoxContainer.new()
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.add_theme_constant_override("separation", 6)
	scroll.add_child(holder)
	var head := MarginContainer.new()
	head.add_theme_constant_override("margin_left", 14)
	head.add_theme_constant_override("margin_right", 14)
	head.add_child(_make_cells("LEVEL", "TIME", "BEST", "GRADE", true))
	holder.add_child(head)
	_list_box = VBoxContainer.new()
	_list_box.add_theme_constant_override("separation", 6)
	holder.add_child(_list_box)
	chart_list.get_parent().add_child(scroll)
	chart_list.get_parent().move_child(scroll, chart_list.get_index() + 1)
	if _is_debug_build:
		_build_order_bar()
	var title := get_node_or_null("Center/Panel/Margin/Content/Header/Title") as Label
	if title != null:
		title.text = "SELECT LEVEL"

## Playlist tools, only when running from the Godot editor: they decide which
## Level Editor levels ship in the release build, and in what order.
func _build_order_bar() -> void:
	_order_bar = HBoxContainer.new()
	_order_bar.add_theme_constant_override("separation", 8)
	var label := Label.new()
	label.text = "Release playlist:"
	label.theme_type_variation = &"small_note"
	_order_bar.add_child(label)
	for spec in [["▲ Move up", -1], ["▼ Move down", 1]]:
		var b := Button.new()
		b.text = spec[0]
		b.pressed.connect(_move_selected.bind(int(spec[1])))
		_order_bar.add_child(b)
	var hide_btn := Button.new()
	hide_btn.text = "Hide / Show"
	hide_btn.tooltip_text = "Hidden levels are left out of the release build"
	hide_btn.pressed.connect(_toggle_hidden)
	_order_bar.add_child(hide_btn)
	btn_play.get_parent().add_child(_order_bar)
	btn_play.get_parent().move_child(_order_bar, btn_play.get_index())

func _selected_level() -> bool:
	return _selected_index >= 0 and _selected_index < _charts.size() and bool(_charts[_selected_index].get("is_level", false))

func _move_selected(delta: int) -> void:
	var other := _selected_index + delta
	if not _selected_level() or other < 0 or other >= _charts.size() or not bool(_charts[other].get("is_level", false)):
		return
	var tmp: Dictionary = _charts[_selected_index]
	_charts[_selected_index] = _charts[other]
	_charts[other] = tmp
	_save_playlist(other)

func _toggle_hidden() -> void:
	if not _selected_level():
		return
	_charts[_selected_index]["hidden"] = not bool(_charts[_selected_index].get("hidden", false))
	_save_playlist(_selected_index)

func _save_playlist(select_index: int) -> void:
	var ordered: Array = []
	var hidden: Array = []
	for c in _charts:
		if bool(c.get("is_level", false)):
			ordered.append(c["path"])
			if bool(c.get("hidden", false)):
				hidden.append(c["path"])
	LevelPlaylist.save(ordered, hidden)
	_keep_index = select_index
	_populate_list()

func _make_cells(name_text: String, time_text: String, score_text: String, grade_text: String, header: bool) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var texts := [name_text, time_text, score_text, grade_text]
	var widths := [0, COL_TIME, COL_SCORE, COL_GRADE]
	for i in 4:
		var l := Label.new()
		l.text = texts[i]
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.clip_text = true
		if i == 0:
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		else:
			l.custom_minimum_size.x = widths[i]
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if i < 3 else HORIZONTAL_ALIGNMENT_CENTER
		if header:
			l.add_theme_font_size_override("font_size", 11)
			l.add_theme_color_override("font_color", Color(0.72, 0.65, 0.78))
		elif i == 0:
			l.add_theme_font_size_override("font_size", 17)
		else:
			l.add_theme_font_size_override("font_size", 15)
		if not header and i == 3 and GRADE_COLORS.has(grade_text):
			l.add_theme_color_override("font_color", GRADE_COLORS[grade_text])
			l.add_theme_font_size_override("font_size", 20)
		row.add_child(l)
	return row

func _populate_list() -> void:
	for r in _rows:
		_list_box.remove_child(r)
		r.queue_free()
	_rows.clear()
	for i in _charts.size():
		var chart: Dictionary = _charts[i]
		var best := SaveStore.get_best(String(chart["path"]))
		var secs := float(chart["play_time"]) if chart.has("play_time") else float(chart["duration"])
		var row := Button.new()
		row.custom_minimum_size = Vector2(0, 46)
		row.toggle_mode = true
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.tooltip_text = String(chart["path"])
		var cells := _make_cells(String(chart["song"]) + ("   (hidden in the release build)" if bool(chart.get("hidden", false)) else ""), _format_time(secs),
			_format_number(int(best["score"])) if not best.is_empty() else "—",
			String(best["grade"]) if not best.is_empty() else "—", false)
		cells.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 14)
		row.add_child(cells)
		if bool(chart.get("hidden", false)):
			row.modulate = Color(1, 1, 1, 0.45)
		row.focus_entered.connect(_on_item_selected.bind(i))
		row.pressed.connect(_on_row_pressed.bind(i))
		row.gui_input.connect(func(e: InputEvent) -> void:
			if e is InputEventMouseButton and e.double_click and e.button_index == MOUSE_BUTTON_LEFT:
				_on_item_activated(i))
		_list_box.add_child(row)
		_rows.append(row)

	if _charts.is_empty():
		btn_play.disabled = true
		info_song.text = "No charts available" if _is_debug_build else "No levels available"
		info_details.text = "Add a .json chart to res://charts/ or create one in the Chart Editor." if _is_debug_build else "Levels made in the Level Editor appear here."
		return

	var pick := clampi(_keep_index, 0, _rows.size() - 1) if _keep_index >= 0 else 0
	_keep_index = -1
	_on_item_selected(pick)
	_rows[pick].grab_focus()

func _on_row_pressed(index: int) -> void:
	_on_item_selected(index)
	if Input.is_action_just_pressed("ui_accept"):   # Enter plays; a mouse click only selects
		_on_play_pressed()

func _format_number(n: int) -> String:
	var t := str(n)
	var out := ""
	for i in t.length():
		if i > 0 and (t.length() - i) % 3 == 0:
			out += ","
		out += t[i]
	return out

func _on_item_selected(index: int) -> void:
	if index < 0 or index >= _charts.size():
		_selected_index = -1
		btn_play.disabled = true
		info_song.text = "Select a chart to see details"
		info_details.text = ""
		return

	_selected_index = index
	for i in _rows.size():
		_rows[i].set_pressed_no_signal(i == index)
	var chart: Dictionary = _charts[index]
	btn_play.disabled = false
	info_song.text = String(chart["song"])

	if bool(chart.get("is_level", false)):
		var best := SaveStore.get_best(String(chart["path"]))
		info_details.text = "Time: %s" % _format_time(float(chart["play_time"])) + ("" if best.is_empty() else "   |   Best: %s  (%.1f%%)   |   Played %d×" % [_format_number(int(best["score"])), float(best["accuracy"]) * 100.0, int(best["plays"])])
		return
	var details := "BPM: %d   |   Duration: %s   |   Notes: %d" % [
		int(chart["bpm"]),
		_format_time(float(chart["duration"])),
		int(chart["note_count"]),
	]
	var author := String(chart.get("author", ""))
	if not author.is_empty():
		details += "   |   By: %s" % author
	details += "\n%s" % String(chart["path"]).get_file()
	info_details.text = details

func _on_item_activated(index: int) -> void:
	_on_item_selected(index)
	_on_play_pressed()

func _on_play_pressed() -> void:
	if _selected_index >= 0 and _selected_index < _charts.size():
		btn_play.disabled = true
		level_selected.emit(String(_charts[_selected_index]["path"]))

func _on_back_pressed() -> void:
	back_requested.emit()
	queue_free()

func _format_time(sec: float) -> String:
	var minutes := int(sec / 60.0)
	var seconds := int(sec) % 60
	return "%02d:%02d" % [minutes, seconds]
