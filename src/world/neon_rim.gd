class_name NeonRim
extends RefCounted

# One shared overlay material for every hazard (rocks, animals, boxes), so a
# single value from EnvironmentSystem lights them all in neon looks.

static var _material: ShaderMaterial = null

static func get_material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = load("res://src/world/neon_rim.gdshader")
	return _material

static func set_intensity(value: float) -> void:
	get_material().set_shader_parameter("intensity", value)

## Add the glow to every mesh under a node.
static func apply_to(root: Node) -> void:
	for m in root.find_children("*", "MeshInstance3D", true, false):
		(m as MeshInstance3D).material_overlay = get_material()
