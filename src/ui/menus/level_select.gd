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
	chart_list.item_selected.connect(_on_item_selected)
	chart_list.item_activated.connect(_on_item_activated)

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
	for path in LevelData.list_levels():
		var level := LevelData.load_from(path)
		if level == null:
			continue
		var chart_info: Variant = null
		if not level.chart_path.is_empty():
			chart_info = _load_chart_info(level.chart_path)
		_charts.append({
			"path": path,
			"is_level": true,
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

func _populate_list() -> void:
	chart_list.clear()
	for chart in _charts:
		var index: int
		if bool(chart.get("is_level", false)):
			index = chart_list.add_item("%s  —  %s" % [String(chart["song"]), _format_time(float(chart["play_time"]))])
		else:
			index = chart_list.add_item("%s  —  %d BPM  —  %s  —  %d notes" % [
				String(chart["song"]),
				int(chart["bpm"]),
				_format_time(float(chart["duration"])),
				int(chart["note_count"]),
			])
		chart_list.set_item_tooltip(index, String(chart["path"]))

	if _charts.is_empty():
		chart_list.add_item("No charts found in res://charts/" if _is_debug_build else "No levels found")
		chart_list.set_item_disabled(0, true)
		btn_play.disabled = true
		info_song.text = "No charts available" if _is_debug_build else "No levels available"
		info_details.text = "Add a .json chart to res://charts/ or create one in the Chart Editor." if _is_debug_build else "Levels made in the Level Editor appear here."
		return

	chart_list.select(0)
	_on_item_selected(0)
	chart_list.grab_focus()

func _on_item_selected(index: int) -> void:
	if index < 0 or index >= _charts.size():
		_selected_index = -1
		btn_play.disabled = true
		info_song.text = "Select a chart to see details"
		info_details.text = ""
		return

	_selected_index = index
	var chart: Dictionary = _charts[index]
	btn_play.disabled = false
	info_song.text = String(chart["song"])

	if bool(chart.get("is_level", false)):
		info_details.text = "Time: %s" % _format_time(float(chart["play_time"]))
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
