extends Control

# Signal Rider — reusable main menu backdrop.
# Builds the sunset shader layer and the crisp silhouette overlay in code so
# the scene file stays small and the backdrop always fills its parent.

const BACKDROP_SHADER := preload("res://src/ui/shaders/menu_backdrop.gdshader")
const FOREGROUND_SCRIPT := preload("res://src/ui/components/menu_foreground.gd")

var _sky: ColorRect = null
var _foreground: Control = null

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_sky = ColorRect.new()
	_sky.name = "Sky"
	_sky.color = Color.BLACK
	_sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_sky)
	_sky.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var material := ShaderMaterial.new()
	material.shader = BACKDROP_SHADER
	_sky.material = material

	_foreground = FOREGROUND_SCRIPT.new()
	_foreground.name = "Foreground"
	add_child(_foreground)
	_foreground.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	resized.connect(_update_resolution)
	_update_resolution()

func _update_resolution() -> void:
	if _sky != null and _sky.material is ShaderMaterial:
		var res := size
		if res.x < 2.0 or res.y < 2.0:
			res = get_viewport_rect().size
		(_sky.material as ShaderMaterial).set_shader_parameter("resolution", res)
