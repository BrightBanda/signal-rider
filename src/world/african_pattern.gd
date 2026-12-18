class_name AfricanPattern
extends MeshInstance3D

# ---------------------------------------------------------------------------
# Signal Rider — Neon African pattern backdrop (visual only)
# ---------------------------------------------------------------------------
# A large open ring around the rider, far behind the scenery, that carries
# kente-style bands, zigzags, diamonds and triangles in soft neon colours. It
# is faded in by EnvironmentSystem only while the "neon" environment is active
# and stays faint so it reads as atmosphere, never as part of the road.
#
# The ring follows the bike's position (not its height), so it always sits on
# the horizon. Nothing here affects gameplay or the event clocks.
# ---------------------------------------------------------------------------

const RADIUS: float = 520.0
const HEIGHT: float = 220.0
const BASE_Y: float = -20.0
const MAX_ALPHA: float = 0.3

const SHADER_CODE := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;

uniform float strength : hint_range(0.0, 1.0) = 0.0;
uniform float max_alpha = 0.3;
uniform vec4 neon_magenta : source_color = vec4(1.0, 0.08, 0.72, 1.0);
uniform vec4 neon_cyan : source_color = vec4(0.05, 0.95, 1.0, 1.0);
uniform vec4 neon_gold : source_color = vec4(1.0, 0.72, 0.12, 1.0);
uniform vec4 neon_violet : source_color = vec4(0.55, 0.15, 1.0, 1.0);

varying float height;

float line_mask(float d, float width) {
	return 1.0 - smoothstep(0.0, width, abs(d));
}

void vertex() {
	height = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
}

void fragment() {
	// 120 pattern units around the ring; one unit is ~27 m tall at the ring.
	float x = UV.x * 120.0;
	float z = height / 27.0;
	float band_period = 4.0;
	float band = floor(z / band_period);
	float v = fract(z / band_period);
	float kind = mod(band, 3.0);

	vec3 col = vec3(0.0);
	float alpha = 0.0;

	float borders = max(line_mask(v - 0.05, 0.02), line_mask(v - 0.95, 0.02));
	col = mix(col, neon_gold.rgb, borders);
	alpha = max(alpha, borders * 0.9);

	if (kind < 1.0) {
		float tri = abs(fract(x / 2.4) * 2.0 - 1.0);
		float zig_a = line_mask(v - (0.26 + 0.48 * tri), 0.05);
		float zig_b = line_mask(v - (0.74 - 0.48 * tri), 0.045);
		col = mix(col, neon_cyan.rgb, zig_a);
		col = mix(col, neon_magenta.rgb, zig_b);
		alpha = max(alpha, max(zig_a, zig_b) * 0.9);
		float cx = (fract(x / 12.0 + 0.5) - 0.5) * 12.0;
		float r = length(vec2(cx, (v - 0.5) * 4.0 * 1.2));
		float ring = line_mask(r - 1.3, 0.1);
		float dot_motif = 1.0 - smoothstep(0.2, 0.32, r);
		col = mix(col, neon_gold.rgb, ring);
		col = mix(col, neon_violet.rgb, dot_motif);
		alpha = max(alpha, max(ring, dot_motif) * 0.9);
	} else if (kind < 2.0) {
		float dx = abs(fract(x / 3.0 + 0.5) - 0.5) * 2.0;
		float dy = abs(v - 0.5) * 2.0;
		float ring = line_mask(dx + dy - 0.62, 0.12);
		float centre = 1.0 - smoothstep(0.12, 0.2, dx + dy);
		col = mix(col, neon_violet.rgb, ring);
		col = mix(col, neon_gold.rgb, centre);
		alpha = max(alpha, max(ring, centre) * 0.9);
	} else {
		float tri = abs(fract(x / 2.4 + 0.5) - 0.5) * 2.0;
		float dy = abs(v - 0.55) * 2.0;
		float fill = step(dy, (1.0 - tri) * 0.5);
		col = mix(col, neon_magenta.rgb, fill);
		alpha = max(alpha, fill * 0.6);
		float base = line_mask(v - 0.8, 0.03);
		col = mix(col, neon_cyan.rgb, base);
		alpha = max(alpha, base * 0.9);
	}

	// Fade out towards the ground and the sky so it hangs on the horizon.
	float mask = smoothstep(0.0, 30.0, height) * (1.0 - smoothstep(110.0, 190.0, height));
	float shimmer = 0.85 + 0.15 * sin(TIME * 1.5 + band * 1.7);
	ALBEDO = col * 1.4;
	ALPHA = clamp(alpha * mask * shimmer * strength * max_alpha, 0.0, 1.0);
	if (ALPHA < 0.005) {
		discard;
	}
}
"""

var strength: float = 0.0

var _material: ShaderMaterial = null
var _bike: Node3D = null

func _ready() -> void:
	var ring := CylinderMesh.new()
	ring.top_radius = RADIUS
	ring.bottom_radius = RADIUS
	ring.height = HEIGHT
	ring.radial_segments = 96
	ring.rings = 1
	ring.cap_top = false
	ring.cap_bottom = false
	mesh = ring
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	position.y = BASE_Y + HEIGHT * 0.5
	var shader := Shader.new()
	shader.code = SHADER_CODE
	_material = ShaderMaterial.new()
	_material.shader = shader
	_material.set_shader_parameter("max_alpha", MAX_ALPHA)
	material_override = _material
	set_strength(strength)

func _process(_delta: float) -> void:
	if _bike == null or not is_instance_valid(_bike):
		_bike = get_tree().get_first_node_in_group("bike") as Node3D
	if _bike != null:
		global_position = Vector3(_bike.global_position.x, position.y, _bike.global_position.z)

func set_strength(value: float) -> void:
	strength = clampf(value, 0.0, 1.0)
	visible = strength > 0.001
	if _material != null:
		_material.set_shader_parameter("strength", strength)
