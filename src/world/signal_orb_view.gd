class_name SignalOrbView
extends Node3D

# ---------------------------------------------------------------------------
# Signal Rider — Signal Orb View (Phase 6)
# ---------------------------------------------------------------------------
# Purely visual. The orb follows behind the rider, is tethered by a thin beam,
# and changes colour / pulse / trail length from SignalSystem's state. It never
# modifies signal strength or gameplay state.
#
# The orb is built in code from low-poly primitives so there is no imported art
# dependency. The tether is a thin box aligned from the orb to the rider.
# ---------------------------------------------------------------------------

@export_group("Follow")
@export var bike_path: NodePath = ^"../Bike"
@export var signal_path: NodePath = ^"../SignalSystem"

## Distance behind the bike (along its local +Z). Kept short so the orb reads
## as part of the rider rather than a second HUD element.
@export var behind_distance: float = 1.25

## Side offset so the orb does not sit directly over the rear wheel.
@export var side_offset: float = 0.75

## Height above the bike origin.
@export var height_offset: float = 1.65

## Smoothing speed for the orb's follow position. Higher is snappier.
@export var follow_speed: float = 9.0

@export_group("Orb")
@export var orb_radius: float = 0.18

@export_group("Tether")
@export var tether_anchor_height: float = 1.05
@export var tether_thickness: float = 0.035

var bike: Node3D = null
var signal_system: Node = null

var _visual: Node3D
var _orb: MeshInstance3D
var _orb_material: StandardMaterial3D
var _light: OmniLight3D
var _tether: MeshInstance3D
var _tether_material: StandardMaterial3D
var _trail_root: Node3D
var _trail: Array[MeshInstance3D] = []
var _trail_materials: Array[StandardMaterial3D] = []
var _fragments: Array[Dictionary] = []

var _time: float = 0.0
var _dead: bool = false
var _has_started: bool = false
var _near_miss_pulse: float = 0.0

func _ready() -> void:
	add_to_group("signal_orb_view")
	bike = get_node_or_null(bike_path)
	if bike == null:
		bike = get_tree().get_first_node_in_group("bike")
	signal_system = get_node_or_null(signal_path)
	if signal_system == null:
		signal_system = get_tree().get_first_node_in_group("signal_system")

	_build_visuals()
	if signal_system != null and signal_system.has_signal("died"):
		signal_system.died.connect(_on_signal_died)
	if bike != null:
		var near = bike.get_node_or_null("NearMissSystem")
		if near != null and near.has_signal("near_miss"):
			near.connect("near_miss", _on_near_miss)

	if bike != null:
		global_position = _desired_position()
		rotation.y = bike.global_rotation.y
		_has_started = true

	if signal_system != null:
		_apply_visuals(float(signal_system.call("get_signal")), String(signal_system.call("get_state")), 0.0)

func _process(delta: float) -> void:
	_time += delta
	_near_miss_pulse = move_toward(_near_miss_pulse, 0.0, delta * 2.6)

	if not _dead and bike != null:
		var target := _desired_position()
		if not _has_started:
			global_position = target
			_has_started = true
		else:
			# Keep the longitudinal/height offsets rigid: a lag along bike
			# forward would pull the orb towards the chase camera at speed.
			# Smooth only the side offset for a little float.
			var smoothed := global_position.lerp(target, 1.0 - exp(-follow_speed * delta))
			smoothed.z = target.z
			smoothed.y = target.y
			global_position = smoothed
		rotation.y = bike.global_rotation.y

	_update_tether()
	_update_fragments(delta)

	if _dead or signal_system == null:
		return

	var value := float(signal_system.call("get_signal"))
	var state := String(signal_system.call("get_state"))
	_apply_visuals(value, state, delta)

func _desired_position() -> Vector3:
	if bike == null:
		return global_position
	var basis := bike.global_transform.basis
	return bike.global_position \
		+ basis.z * behind_distance \
		+ basis.x * side_offset \
		+ Vector3.UP * height_offset

func _update_tether() -> void:
	if _tether == null or _dead or bike == null:
		return
	var anchor := bike.global_position + Vector3.UP * tether_anchor_height
	var delta_vec := anchor - global_position
	var length := delta_vec.length()
	if length < 0.05:
		_tether.visible = false
		return
	_tether.visible = true
	_tether.global_position = (global_position + anchor) * 0.5
	# BoxMesh is one unit long on local Z. look_at points -Z at the anchor, so
	# scaling Z stretches the beam between the orb and the rider.
	_tether.look_at(anchor, Vector3.UP)
	_tether.scale = Vector3(1.0, 1.0, length)

func _apply_visuals(_value: float, state: String, _delta: float) -> void:
	var color := _state_color(state)
	var pulse_rate := 2.2
	var pulse_amount := 0.055
	var trail_count := 4
	var energy := 2.8

	match state:
		"healthy":
			pulse_rate = 2.2
			pulse_amount = 0.055
			trail_count = 4
			energy = 3.4
		"stable":
			pulse_rate = 3.4
			pulse_amount = 0.075
			trail_count = 3
			energy = 2.7
		"low":
			pulse_rate = 6.0
			pulse_amount = 0.11
			trail_count = 2
			energy = 2.1
		"critical":
			pulse_rate = 10.0
			pulse_amount = 0.16
			trail_count = 1
			energy = 2.6
		"dead":
			trail_count = 0
			energy = 0.0

	var flicker := 1.0
	if state == "stable":
		flicker = 0.94 + 0.06 * sin(_time * 11.0)
	elif state == "low":
		flicker = 0.78 + 0.22 * absf(sin(_time * 13.0))
	elif state == "critical":
		flicker = 0.62 + 0.38 * absf(sin(_time * 19.0))

	var pulse := 1.0 + sin(_time * pulse_rate) * pulse_amount
	var near_pulse := _near_miss_pulse * _near_miss_pulse
	var orb_color := color.lerp(Color(1.0, 0.98, 0.85), near_pulse * 0.7)
	_orb.scale = Vector3.ONE * (pulse + near_pulse * 0.3)
	_orb_material.albedo_color = Color(orb_color.r, orb_color.g, orb_color.b, 1.0)
	_orb_material.emission = orb_color
	_orb_material.emission_energy_multiplier = energy * flicker * (1.0 + near_pulse * 1.4)

	_light.light_color = orb_color
	_light.light_energy = (1.8 if state != "dead" else 0.0) * flicker * (1.0 + near_pulse)

	_tether_material.albedo_color = Color(color.r, color.g, color.b, 0.45)
	_tether_material.emission = color
	_tether_material.emission_energy_multiplier = 1.4 * flicker

	for i in range(_trail.size()):
		var node := _trail[i]
		var mat := _trail_materials[i]
		var visible := i < trail_count
		node.visible = visible
		if not visible:
			continue
		var fade := 1.0 - float(i) / maxf(float(trail_count), 1.0) * 0.65
		var scale := (1.0 - float(i) * 0.18) * pulse
		node.scale = Vector3.ONE * scale
		node.position = Vector3(0.0, 0.0, 0.25 + float(i) * 0.18)
		mat.albedo_color = Color(color.r, color.g, color.b, 0.28 * fade)
		mat.emission = color
		mat.emission_energy_multiplier = 1.1 * fade * flicker

func _state_color(state: String) -> Color:
	match state:
		"healthy":
			return Color(1.0, 0.92, 0.63)
		"stable":
			return Color(1.0, 0.74, 0.20)
		"low":
			return Color(1.0, 0.36, 0.08)
		"critical":
			return Color(1.0, 0.07, 0.04)
		_:
			return Color(0.35, 0.08, 0.06)

func _build_visuals() -> void:
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)

	var sphere := SphereMesh.new()
	sphere.radius = orb_radius
	sphere.height = orb_radius * 2.0
	sphere.radial_segments = 16
	sphere.rings = 8

	_orb_material = _make_material(Color(1.0, 0.92, 0.63), 1.0)
	_orb = MeshInstance3D.new()
	_orb.name = "Orb"
	_orb.mesh = sphere
	_orb.material_override = _orb_material
	_visual.add_child(_orb)

	_light = OmniLight3D.new()
	_light.name = "Glow"
	_light.omni_range = 4.0
	_light.light_energy = 1.8
	_light.light_color = Color(1.0, 0.92, 0.63)
	_light.shadow_enabled = false
	_visual.add_child(_light)

	var beam := BoxMesh.new()
	beam.size = Vector3(tether_thickness, tether_thickness, 1.0)
	_tether_material = _make_material(Color(1.0, 0.92, 0.63), 0.45)
	_tether = MeshInstance3D.new()
	_tether.name = "Tether"
	_tether.mesh = beam
	_tether.material_override = _tether_material
	_visual.add_child(_tether)

	_trail_root = Node3D.new()
	_trail_root.name = "Trail"
	_visual.add_child(_trail_root)

	var trail_sphere := SphereMesh.new()
	trail_sphere.radius = 0.105
	trail_sphere.height = 0.21
	trail_sphere.radial_segments = 8
	trail_sphere.rings = 4

	for i in range(4):
		var mat := _make_material(Color(1.0, 0.92, 0.63), 0.22, true)
		var node := MeshInstance3D.new()
		node.name = "Trail%d" % i
		node.mesh = trail_sphere
		node.material_override = mat
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_trail_root.add_child(node)
		_trail.append(node)
		_trail_materials.append(mat)

func _make_material(color: Color, alpha: float, transparent: bool = false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(color.r, color.g, color.b, alpha)
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 2.8
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if transparent:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material

func _on_signal_died() -> void:
	if _dead:
		return
	_dead = true
	if _orb != null:
		_orb.visible = false
	if _tether != null:
		_tether.visible = false
	if _light != null:
		_light.light_energy = 0.0
	for node in _trail:
		node.visible = false
	_spawn_fragments()

func _spawn_fragments() -> void:
	var fragment_mesh := SphereMesh.new()
	fragment_mesh.radius = 0.06
	fragment_mesh.height = 0.12
	fragment_mesh.radial_segments = 6
	fragment_mesh.rings = 3
	var fragment_material := _make_material(Color(1.0, 0.18, 0.08), 1.0)

	for i in range(8):
		var node := MeshInstance3D.new()
		node.name = "Shard%d" % i
		node.mesh = fragment_mesh
		node.material_override = fragment_material
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
		var angle := TAU * float(i) / 8.0
		_fragments.append({
			"node": node,
			"velocity": Vector3(cos(angle) * 1.4, 1.1 + 0.35 * float(i % 3), sin(angle) * 1.4),
			"life": 0.85,
		})

func _update_fragments(delta: float) -> void:
	if _fragments.is_empty():
		return
	for i in range(_fragments.size() - 1, -1, -1):
		var data := _fragments[i]
		var node: MeshInstance3D = data["node"]
		var velocity: Vector3 = data["velocity"]
		var life := float(data["life"]) - delta
		if life <= 0.0 or not is_instance_valid(node):
			if is_instance_valid(node):
				node.queue_free()
			_fragments.remove_at(i)
			continue
		velocity.y -= 2.2 * delta
		node.position += velocity * delta
		var fade := clampf(life / 0.85, 0.0, 1.0)
		node.scale = Vector3.ONE * fade
		data["life"] = life
		data["velocity"] = velocity

# ---------------------------------------------------------------------------
# Test / documentation helpers
# ---------------------------------------------------------------------------

func _on_near_miss(_obstacle: Node = null) -> void:
	_near_miss_pulse = 1.0

func get_fragment_count() -> int:
	return _fragments.size()

func get_near_miss_pulse() -> float:
	return _near_miss_pulse

func get_visual_state_color() -> Color:
	if _orb_material == null:
		return Color.BLACK
	return _orb_material.emission

func get_trail_count() -> int:
	var count := 0
	for node in _trail:
		if node.visible:
			count += 1
	return count
