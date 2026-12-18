extends Node3D
class_name BikeHeadlight

# A dynamo lamp on the front of the bike. It only shows at night: the look's
# "headlight" value fades it in. Like a real dynamo it flickers, faster the
# quicker the wheel spins, and it dims when you slow down. The beam lights the
# road ahead, which makes animals and obstacles easier to see.

const BASE_ENERGY := 45.0
const FLICKER_RATE := 0.75    # flicker cycles per metre of travel

var bike: Bike = null
var amount: float = 0.0        # 0 off .. 1 full night
var _spot: SpotLight3D
var _lamp: MeshInstance3D
var _lamp_mat: StandardMaterial3D
var _phase: float = 0.0

func setup(p_bike: Bike) -> void:
	bike = p_bike
	bike.add_child(self)
	position = Vector3(0.0, 1.05, -0.9)
	_spot = SpotLight3D.new()
	_spot.rotation_degrees = Vector3(-8.0, 0.0, 0.0)   # forward (-Z), slightly down
	_spot.spot_range = 40.0
	_spot.spot_angle = 34.0
	_spot.spot_attenuation = 0.5
	_spot.light_color = Color(1.0, 0.93, 0.7)
	_spot.shadow_enabled = false
	_spot.visible = false
	add_child(_spot)
	_lamp_mat = StandardMaterial3D.new()
	_lamp_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_lamp_mat.albedo_color = Color(1.0, 0.95, 0.75)
	var s := SphereMesh.new()
	s.radius = 0.07
	s.height = 0.14
	s.radial_segments = 8
	s.rings = 4
	_lamp = MeshInstance3D.new()
	_lamp.mesh = s
	_lamp.material_override = _lamp_mat
	_lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lamp.visible = false
	add_child(_lamp)

func set_amount(a: float) -> void:
	amount = clampf(a, 0.0, 1.0)
	visible = amount > 0.01

func _process(delta: float) -> void:
	if amount <= 0.01 or bike == null:
		_spot.visible = false
		_lamp.visible = false
		return
	var v := bike.get_travel_speed()
	_phase += v * FLICKER_RATE * delta * TAU
	# Dynamo output rises with wheel speed; a pulse rides on top of it.
	var strength := clampf(0.45 + v / 30.0, 0.45, 1.0)
	var pulse := 0.62 + 0.38 * absf(sin(_phase * 0.5))
	var jitter := 1.0 - 0.18 * float(fmod(_phase * 3.7, 1.0) > 0.85)
	var f := strength * pulse * jitter * amount
	_spot.visible = true
	_spot.light_energy = BASE_ENERGY * f
	_lamp.visible = true
	_lamp_mat.albedo_color = Color(1.0, 0.95, 0.75) * (0.4 + 0.9 * f)
