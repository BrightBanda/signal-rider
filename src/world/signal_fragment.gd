class_name SignalFragment
extends Area3D

# ---------------------------------------------------------------------------
# Signal Rider — Signal Fragment pickup (Phase 6)
# ---------------------------------------------------------------------------
# A small purple orb that refills the Signal Orb by +10% when the bike passes
# through it. Detection is left to SignalSystem; this node only calls the public
# collect_fragment() API. It is intentionally not a health pickup scene with a
# traditional UI icon.
# ---------------------------------------------------------------------------

@export var signal_system_path: NodePath = ^""
@export var bob_height: float = 0.18
@export var bob_speed: float = 2.2
@export var spin_speed: float = 1.4

var signal_system: SignalSystem = null
var _base_y: float = 0.0
var _time: float = 0.0

func _ready() -> void:
	add_to_group("signal_fragment")
	_base_y = position.y
	signal_system = _find_signal_system()
	_build_visuals()
	body_entered.connect(_on_body_entered)
	
	# Register this fragment with the SignalSystem for tracking
	if signal_system != null and signal_system.has_method("register_fragment_spawned"):
		signal_system.register_fragment_spawned()

func _process(delta: float) -> void:
	_time += delta
	position.y = _base_y + sin(_time * bob_speed) * bob_height
	rotate_y(spin_speed * delta)

func _find_signal_system() -> Node:
	if not signal_system_path.is_empty():
		var configured := get_node_or_null(signal_system_path)
		if configured != null:
			return configured
	return get_tree().get_first_node_in_group("signal_system")

func _on_body_entered(body: Node) -> void:
	if body == null:
		return
	if not body.is_in_group("bike") and not body.has_method("get_speed"):
		return
	if signal_system == null:
		signal_system = _find_signal_system()
	if signal_system != null and signal_system.has_method("collect_fragment"):
		signal_system.collect_fragment()
	queue_free()

func _build_visuals() -> void:
	var collision := CollisionShape3D.new()
	collision.name = "PickupShape"
	var shape := SphereShape3D.new()
	shape.radius = 0.65
	collision.shape = shape
	add_child(collision)

	var core_mesh := SphereMesh.new()
	core_mesh.radius = 0.28
	core_mesh.height = 0.56
	core_mesh.radial_segments = 12
	core_mesh.rings = 6

	var core_material := StandardMaterial3D.new()
	core_material.albedo_color = Color(0.62, 0.24, 1.0, 1.0)
	core_material.emission_enabled = true
	core_material.emission = Color(0.55, 0.2, 1.0)
	core_material.emission_energy_multiplier = 3.2
	core_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var core := MeshInstance3D.new()
	core.name = "Core"
	core.mesh = core_mesh
	core.material_override = core_material
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(core)

	var halo_mesh := SphereMesh.new()
	halo_mesh.radius = 0.43
	halo_mesh.height = 0.86
	halo_mesh.radial_segments = 12
	halo_mesh.rings = 6

	var halo_material := StandardMaterial3D.new()
	halo_material.albedo_color = Color(0.72, 0.42, 1.0, 0.22)
	halo_material.emission_enabled = true
	halo_material.emission = Color(0.55, 0.2, 1.0)
	halo_material.emission_energy_multiplier = 1.4
	halo_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	halo_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	var halo := MeshInstance3D.new()
	halo.name = "Halo"
	halo.mesh = halo_mesh
	halo.material_override = halo_material
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(halo)

	var light := OmniLight3D.new()
	light.name = "Glow"
	light.light_color = Color(0.55, 0.2, 1.0)
	light.light_energy = 1.2
	light.omni_range = 3.0
	light.shadow_enabled = false
	add_child(light)
