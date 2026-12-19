extends Control
class_name LoadingScreen

# ---------------------------------------------------------------------------
# Signal Rider — Loading Screen
# ---------------------------------------------------------------------------
# Full-screen overlay with a spinner and a status line. It sits on its own
# top canvas layer, so it survives the scene change and covers the new scene
# while it builds (levels build their whole world in _ready). Once the new
# scene is up it fades out and frees itself.
#
#   LoadingScreen.go_to_scene(get_tree(), "res://src/main.tscn", "Preparing track...")
# ---------------------------------------------------------------------------

const SCENE := preload("res://src/ui/loading/loading_screen.tscn")
const MIN_SHOW := 0.6      # seconds, so it never just flashes
const FADE := 0.35
const WARM_FRAMES := 40    # frames the new scene renders (paused) before we uncover it

## True from go_to_scene() until the screen has faded. The game holds its music
## and stays paused while this is set.
static var active: bool = false

@onready var spinner: Control = $CenterContainer/VBox/Spinner
@onready var progress_label: Label = $CenterContainer/VBox/ProgressLabel

var _angle: float = 0.0
var _spinner_speed: float = 4.0  # rad/sec
var _path: String = ""
var _elapsed: float = 0.0
var _switched: bool = false
var _fading: bool = false

## Show the loading screen over the current scene and switch to `path`.
static func go_to_scene(tree: SceneTree, path: String, text: String = "Loading...") -> LoadingScreen:
	active = true
	var layer := CanvasLayer.new()
	layer.layer = 128
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	var screen := SCENE.instantiate() as LoadingScreen
	layer.add_child(screen)
	tree.root.add_child(layer)
	screen.set_progress(text)
	screen._begin(path)
	return screen

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	spinner.pivot_offset = spinner.custom_minimum_size * 0.5
	mouse_filter = Control.MOUSE_FILTER_STOP   # swallow clicks while loading

func _begin(path: String) -> void:
	_path = path
	ResourceLoader.load_threaded_request(path)

func _process(delta: float) -> void:
	_angle += _spinner_speed * delta
	spinner.rotation = _angle
	_elapsed += delta
	if _path == "" or _fading:
		return
	if not _switched:
		var status := ResourceLoader.load_threaded_get_status(_path)
		if status == ResourceLoader.THREAD_LOAD_FAILED or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			set_progress("Could not load the game.")
			_path = ""
			return
		if status == ResourceLoader.THREAD_LOAD_LOADED and _elapsed >= MIN_SHOW:
			_switched = true
			set_progress("Building the world...")
			var packed := ResourceLoader.load_threaded_get(_path) as PackedScene
			get_tree().paused = true   # the game waits behind this screen
			get_tree().change_scene_to_packed(packed)
			_wait_for_scene()

func _wait_for_scene() -> void:
	await get_tree().scene_changed
	# The world builds and the first frames render while the tree is paused, so
	# shaders compile and the scene settles behind this screen, not after it.
	for i in WARM_FRAMES:
		await get_tree().process_frame
	set_progress("Ready")
	_fading = true
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, FADE)
	await tw.finished
	# Only now does the game start: music, movement and notes.
	get_tree().call_group("music_conductor", "release_hold")
	get_tree().paused = false
	active = false
	get_parent().queue_free()

func set_progress(text: String) -> void:
	progress_label.text = text
