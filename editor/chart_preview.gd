extends CanvasLayer
class_name ChartPreview

# Overlay for a preview started from the Chart Editor: Esc goes straight back
# to the editor with the same chart open, at the spot the preview started from.

const EDITOR_SCENE := "res://editor/chart_editor.tscn"

var _leaving := false

func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	var label := Label.new()
	label.text = "PREVIEW   ·   Esc: back to the chart editor   ·   R: restart"
	label.add_theme_color_override("font_color", Color(0.4, 0.93, 1.0))
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 5)
	label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 16)
	label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(label)

# _input runs before the HUD's Esc handling, so Esc never opens the pause menu.
func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and key.keycode == KEY_ESCAPE and not _leaving:
		_leaving = true
		get_viewport().set_input_as_handled()
		_back.call_deferred()

func _back() -> void:
	var tree := get_tree()
	tree.paused = false
	ProjectSettings.set_setting("signal_rider/preview_chart", "")
	ProjectSettings.set_setting("signal_rider/preview_from_editor", false)
	ProjectSettings.set_setting("signal_rider/preview_start_sec", -1.0)
	tree.change_scene_to_file(EDITOR_SCENE)   # the editor reopens "editor_return_chart"
