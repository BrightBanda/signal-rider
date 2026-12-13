extends VBoxContainer
class_name SongInfoPanel

# ---------------------------------------------------------------------------
# Signal Rider — Song Info Panel
# ---------------------------------------------------------------------------
# Displays current song metadata and chart info.
# ---------------------------------------------------------------------------

@onready var lbl_song: Label = $SongName
@onready var lbl_duration: Label = $Duration
@onready var lbl_bpm: Label = $BPM
@onready var lbl_time_sig: Label = $TimeSignature
@onready var lbl_offset: Label = $Offset
@onready var lbl_notes: Label = $NoteCount

func _ready() -> void:
	clear()

func clear() -> void:
	lbl_song.text = "Song: —"
	lbl_duration.text = "Duration: —"
	lbl_bpm.text = "BPM: —"
	lbl_time_sig.text = "Time Sig: —"
	lbl_offset.text = "Offset: —"
	lbl_notes.text = "Notes: 0"

func set_chart(chart: ChartData) -> void:
	if chart == null:
		clear()
		return
	
	var song_name = chart.song_path.get_file() if not chart.song_path.is_empty() else "No audio"
	lbl_song.text = "Song: %s" % song_name
	lbl_duration.text = "Duration: %.2fs (%.1f beats)" % [chart.song_length_sec, chart.song_length_beats]
	lbl_bpm.text = "BPM: %.1f" % chart.bpm
	lbl_time_sig.text = "Time Sig: %d/%d" % [chart.time_signature[0], chart.time_signature[1]]
	lbl_offset.text = "Offset: %.3fs" % chart.offset_sec
	lbl_notes.text = "Notes: %d" % chart.notes.size()