extends VBoxContainer
class_name SongInfoPanel

# ---------------------------------------------------------------------------
# Signal Rider — Song Info Panel
# ---------------------------------------------------------------------------
# Song name and duration shown at the left of the song bar.
# ---------------------------------------------------------------------------

@onready var lbl_song: Label = $SongName
@onready var lbl_duration: Label = $Duration

func _ready() -> void:
	clear()

func clear() -> void:
	lbl_song.text = "Song: —"
	lbl_duration.text = "Duration: —"

func set_chart(chart: ChartData) -> void:
	if chart == null:
		clear()
		return
	var song_name := chart.song_path.get_file() if not chart.song_path.is_empty() else "No audio"
	lbl_song.text = "Song: %s" % song_name
	var total := maxf(chart.song_length_sec, 0.0)
	lbl_duration.text = "Duration: %d:%04.1f" % [int(total) / 60, fmod(total, 60.0)]
