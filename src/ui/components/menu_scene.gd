extends SubViewportContainer
class_name MenuScene

# A real 3D scene for the main menu, rendered with the game's own sky, terrain
# and low-poly props in their black silhouette style. A rider pedals down a
# neon-edged road towards the sunset; the camera drifts slowly.

const ROAD_SHADER := preload("res://src/ui/shaders/menu_road.gdshader")
const RIDER_SCENE := "res://assets/riders/rider.glb"
const BIKE_SCENE := "res://assets/riders/bike.glb"
const BIKE_POS := Vector3(2.0, 0.5, 0.0)   # right of centre so the sidebar stays clear
const CAM_BASE := Vector3(0.6, 1.5, 5.5)

const LOOK := {
	"sky_top": Color(0.07, 0.03, 0.22), "sky_mid": Color(0.52, 0.1, 0.5), "sky_horizon": Color(1.0, 0.5, 0.26),
	"ground_horizon": Color(0.55, 0.2, 0.3), "ground_bottom": Color(0.04, 0.0, 0.08),
	"disc_color": Color(1.0, 0.86, 0.42), "disc": 1.0, "stars": 1.0, "silhouette": 1.0,
	"fog_color": Color(0.5, 0.12, 0.35), "ground_tint": Color(0.3, 0.12, 0.32),
}

var _viewport: SubViewport
var _camera: Camera3D
var _scenery: Scenery
var _wheels: Array[Node3D] = []
var _t: float = 0.0

func _ready() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.handle_input_locally = false
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_viewport)
	_build_environment()
	_build_world()
	_build_rider()
	_camera = Camera3D.new()
	_camera.fov = 52.0
	_camera.far = 900.0
	_viewport.add_child(_camera)
	_camera.position = CAM_BASE
	_camera.current = true

func _process(delta: float) -> void:
	_t += delta
	if _camera == null:
		return
	# Slow drift and bob, so the picture is never quite still.
	_camera.position = CAM_BASE + Vector3(sin(_t * 0.23) * 0.35, sin(_t * 0.37) * 0.07, sin(_t * 0.17) * 0.3)
	_camera.look_at(Vector3(2.4, 1.4, -40.0), Vector3.UP)
	for w in _wheels:
		w.rotate_x(-9.0 * delta)

func _exit_tree() -> void:
	var m := LowPolyProps.material()
	m.set_shader_parameter("sil_color", Vector3(0.07, 0.025, 0.13))
	m.set_shader_parameter("rim_color", Vector3(1.0, 0.45, 0.75))
	m.set_shader_parameter("rim_amount", 1.0)

func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.45, 0.25, 0.5)
	env.ambient_light_energy = 0.6
	env.fog_enabled = true
	env.fog_light_color = LOOK["fog_color"]
	env.fog_density = 0.0022
	env.fog_sky_affect = 0.0
	env.glow_enabled = true
	env.glow_intensity = 1.0
	env.glow_bloom = 0.1
	var we := WorldEnvironment.new()
	we.environment = env
	_viewport.add_child(we)
	StylizedSky.apply(StylizedSky.install(we), LOOK)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.55, 0.35)
	sun.light_energy = 0.5
	sun.rotation_degrees = Vector3(-8.0, 0.0, 0.0)   # shines from the horizon at the camera
	_viewport.add_child(sun)

func _build_world() -> void:
	_scenery = Scenery.new()
	_viewport.add_child(_scenery)
	_scenery.build([{"distance": 0.0, "biome": "savanna"}], 400.0, 7)
	_scenery.position.z = 40.0      # scenery runs from z=+100 behind the start to -z ahead
	_scenery.set_tint(LOOK["ground_tint"])
	_scenery.set_style(1.0)
	# Pure black silhouettes with only a faint warm rim. The material is shared
	# with the game, so _exit_tree puts these back.
	var m := LowPolyProps.material()
	m.set_shader_parameter("sil_color", Vector3(0.015, 0.005, 0.03))
	m.set_shader_parameter("rim_color", Vector3(1.0, 0.55, 0.3))
	m.set_shader_parameter("rim_amount", 0.12)
	var road := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(10.0, 700.0)
	road.mesh = plane
	road.position = Vector3(0.0, 0.5, -300.0)
	var mat := ShaderMaterial.new()
	mat.shader = ROAD_SHADER
	road.material_override = mat
	road.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_viewport.add_child(road)

func _build_rider() -> void:
	var holder := Node3D.new()
	holder.position = BIKE_POS
	holder.rotation_degrees.y = 0.0
	_viewport.add_child(holder)
	var bike_node: Node3D = load(BIKE_SCENE).instantiate()
	var rider: Node3D = load(RIDER_SCENE).instantiate()
	rider.rotation_degrees.y = 180.0      # same orientation the game uses
	holder.add_child(bike_node)
	holder.add_child(rider)
	for w in ["WheelFront", "WheelRear"]:
		var wn := bike_node.find_child(w, true, false) as Node3D
		if wn != null:
			_wheels.append(wn)
	var ap := rider.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ap != null and ap.has_animation("Pedal"):
		ap.get_animation("Pedal").loop_mode = Animation.LOOP_LINEAR
		ap.play("Pedal")
		ap.speed_scale = 1.6
	# Black silhouette, rim-lit by the sun behind the rider.
	var sil := ShaderMaterial.new()
	sil.shader = load("res://src/ui/shaders/menu_rim.gdshader")
	for m in holder.find_children("*", "MeshInstance3D", true, false):
		(m as MeshInstance3D).material_override = sil
