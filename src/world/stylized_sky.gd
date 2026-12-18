class_name StylizedSky
extends RefCounted

# Swaps a WorldEnvironment's procedural sky for the stylised sky shader and
# returns its material. Used by level runs (EnvironmentSystem) and plain chart
# runs, so every run has the same sky.

static func install(world_env: WorldEnvironment) -> ShaderMaterial:
	if world_env == null or world_env.environment == null:
		return null
	var env := world_env.environment
	var mat := ShaderMaterial.new()
	mat.shader = load("res://src/world/stylized_sky.gdshader")
	var sky := Sky.new()
	sky.sky_material = mat
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	env.sky = sky
	return mat

static func apply(mat: ShaderMaterial, look: Dictionary) -> void:
	if mat == null:
		return
	mat.set_shader_parameter("sky_top", look["sky_top"])
	mat.set_shader_parameter("sky_mid", look["sky_mid"])
	mat.set_shader_parameter("sky_horizon", look["sky_horizon"])
	mat.set_shader_parameter("ground_horizon", look["ground_horizon"])
	mat.set_shader_parameter("ground_bottom", look["ground_bottom"])
	mat.set_shader_parameter("disc_color", look["disc_color"])
	mat.set_shader_parameter("disc", look["disc"])
	mat.set_shader_parameter("stars", look["stars"])
	mat.set_shader_parameter("silhouette", look["silhouette"])
