extends Window
class_name LevelSelect

# ---------------------------------------------------------------------------
# Signal Rider — Level/Chart Select Menu
# ---------------------------------------------------------------------------
# Lists available charts from res://charts/ and lets the player pick one.
# ---------------------------------------------------------------------------

signal level_selected(chart_path: String)
signal back_requested

@onready var btn_back: Button = $VBoxContainer/Header/BtnBack
@onready var chart_list: ItemList = $VBoxContainer/ChartList
@onready var info_song: Label = $VBoxContainer/ChartInfo/InfoSong
@onready var info_details: Label = $VBoxContainer/ChartInfo/InfoDetails
@onready var btn_play: Button = $VBoxContainer/BtnPlaySelected

var _charts: Array[Dictionary] = []
var _selected_index: int = -1

func _ready() -> void:
	btn_back.pressed.connect(back_requested.emit)
	btn_play.pressed.connect(_on_play_pressed)
	chart_list.item_selected.connect(_on_item_selected)
	
	_scan_charts()
	_populate_list()

func _scan_charts() -> void:
	_charts.clear()
	var dir = DirAccess.open("res://charts/")
	if dir == null:
		push_warning("LevelSelect: charts directory not found")
		return
	
	dir.list_dir_begin()
	var file_name = dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".json"):
			var chart_path = "res://charts/" + file_name
			var chart_data = _load_chart_info(chart_path)
			if chart_data:
				_charts.append(chart_data)
		file_name = dir.get_next()
	dir.list_dir_end()
	
	# Sort by song name
	_charts.sort_custom(_sort_by_song_name)

func _load_chart_info(path: String) -> Variant:
	var file = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	
	var text = file.get_as_text()
	file.close()
	
	var json = JSON.parse_string(text)
	if json.get("error") != OK:
		return null
	
	var data = json.get("result")
	return {
		"path": path,
		"song": data.get("song", "Unknown"),
		"song_path": data.get("song_path", ""),
		"bpm": data.get("bpm", 0.0),
		"duration": data.get("song_length_sec", 0.0),
		"note_count": data.get("notes", []).size(),
		"version": data.get("version", 0)
	}

func _sort_by_song_name(a: Dictionary, b: Dictionary) -> int:
	return a["song"].to_lower().compare_to(b["song"].to_lower())

func _populate_list() -> void:
	chart_list.clear()
	for i in range(_charts.size()):
		var chart = _charts[i]
		var duration_str = _format_time(chart["duration"])
		chart_list.add_item("%s  —  %d BPM  —  %s  —  %d notes" % [
			chart["song"],
			int(chart["bpm"]),
			duration_str,
			chart["note_count"]
		])
	
	if _charts.size() > 0:
		chart_list.select(0)
		_on_item_selected(0)

func _on_item_selected(index: int) -> void:
	if index < 0 or index >= _charts.size():
		_selected_index = -1
		btn_play.disabled = true
		info_song.text = "Select a chart to see details"
		info_details.text = ""
		return
	
	_selected_index = index
	var chart = _charts[index]
	btn_play.disabled = false
	info_song.text = chart["song"]
	info_details.text = "BPM: %d  |  Duration: %s  |  Notes: %d  |  File: %s" % [
		int(chart["bpm"]),
		_format_time(chart["duration"]),
		chart["note_count"],
		chart["path"].get_file()
	]

func _on_play_pressed() -> void:
	if _selected_index >= 0 and _selected_index < _charts.size():
		level_selected.emit(_charts[_selected_index]["path"])

func _format_time(sec: float) -> String:
	var minutes = int(sec / 60)
	var seconds = int(sec) % 60
	return "%02d:%02d" % [minutes, seconds]

func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		back_requested.emit()