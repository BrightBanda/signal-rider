extends CanvasLayer
class_name LevelPreview

# ---------------------------------------------------------------------------
# Signal Rider — Level preview session
# ---------------------------------------------------------------------------
# The Level Editor's Preview runs the real game scene with the level as it is
# in the editor (saved or not). The static part remembers the whole editing
# session while the game scene is loaded; the instance is a small overlay in
# the game that sends Esc back to the editor.
# ---------------------------------------------------------------------------

const EDITOR_SCENE := "res://editor/level_editor.tscn"
const GAME_SCENE := "res://src/main.tscn"

static var session: Dictionary = {}   # editor state; empty when not previewing

static func is_active() -> bool:
	return not session.is_empty()

static func start(tree: SceneTree, state: Dictionary) -> void:
	session = state
	GameLoader.load_scene(GAME_SCENE, "Preparing preview...", GameLoader.assets_for_session())

static func back_to_editor(tree: SceneTree) -> void:
	tree.paused = false
	tree.change_scene_to_file(EDITOR_SCENE)

## The editor takes its state back exactly once.
static func take_session() -> Dictionary:
	var out := session
	session = {}
	return out

var _leaving: bool = false

func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS   # works while paused / game over
	var label := Label.new()
	label.text = "PREVIEW   ·   Esc: back to editor   ·   R: restart"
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
		LevelPreview.back_to_editor.call_deferred(get_tree())
