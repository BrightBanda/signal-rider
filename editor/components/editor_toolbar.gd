extends HBoxContainer
class_name EditorToolbar

# ---------------------------------------------------------------------------
# Signal Rider — Editor Toolbar
# ---------------------------------------------------------------------------
# Top toolbar with file operations, undo/redo, and preview.
# ---------------------------------------------------------------------------

signal menu_requested
signal new_chart_requested
signal open_chart_requested
signal save_chart_requested
signal save_as_chart_requested
signal load_audio_requested
signal undo_requested
signal redo_requested
signal preview_requested

@onready var btn_menu: Button = $Menu
@onready var btn_new: Button = $New
@onready var btn_open: Button = $Open
@onready var btn_save: Button = $Save
@onready var btn_save_as: Button = $SaveAs
@onready var btn_load_audio: Button = $LoadAudio
@onready var btn_undo: Button = $Undo
@onready var btn_redo: Button = $Redo
@onready var btn_preview: Button = $Preview
@onready var lbl_status: Label = $StatusLabel
@onready var lbl_song: Label = $SongLabel

var _chart_saved: bool = true

func _ready() -> void:
	btn_menu.pressed.connect(menu_requested.emit)
	btn_new.pressed.connect(new_chart_requested.emit)
	btn_open.pressed.connect(open_chart_requested.emit)
	btn_save.pressed.connect(save_chart_requested.emit)
	btn_save_as.pressed.connect(save_as_chart_requested.emit)
	btn_load_audio.pressed.connect(load_audio_requested.emit)
	btn_undo.pressed.connect(undo_requested.emit)
	btn_redo.pressed.connect(redo_requested.emit)
	btn_preview.pressed.connect(preview_requested.emit)
	
	btn_undo.disabled = true
	btn_redo.disabled = true
	btn_save.disabled = true
	btn_save_as.disabled = true

func set_chart_saved(saved: bool) -> void:
	_chart_saved = saved
	_update_status()

func set_undo_redo_enabled(can_undo: bool, can_redo: bool) -> void:
	btn_undo.disabled = not can_undo
	btn_redo.disabled = not can_redo

func set_song_name(name: String) -> void:
	lbl_song.text = name if not name.is_empty() else "No song loaded"

func _update_status() -> void:
	# Save actions must stay available in both clean and dirty states;
	# previously they were disabled in _ready and never re-enabled.
	btn_save.disabled = false
	btn_save_as.disabled = false
	if _chart_saved:
		lbl_status.text = "Saved"
		lbl_status.add_theme_color_override("font_color", Color(0.4, 0.8, 0.4))
	else:
		lbl_status.text = "Unsaved changes"
		lbl_status.add_theme_color_override("font_color", Color(1.0, 0.8, 0.3))