shader_type spatial;
render_mode unshaded, cull_back;

// A black silhouette lit from behind by the setting sun: only the edges that
// face the sun glow, in sunset orange, with a thin hot-yellow core.

uniform vec3 base_color : source_color = vec3(0.012, 0.005, 0.025);
uniform vec3 rim_color : source_color = vec3(1.0, 0.42, 0.12);
uniform vec3 hot_color : source_color = vec3(1.0, 0.85, 0.45);
uniform vec3 sun_dir = vec3(0.22, 0.12, -1.0);   // world direction towards the sun
uniform float strength = 4.5;
uniform float width = 1.7;

void fragment() {
	vec3 n = normalize(NORMAL);
	vec3 v = normalize(VIEW);
	float edge = pow(1.0 - clamp(dot(n, v), 0.0, 1.0), width);
	// view-space direction to the sun
	vec3 sd = normalize((VIEW_MATRIX * vec4(normalize(sun_dir), 0.0)).xyz);
	float facing = clamp(dot(n, sd) * 0.5 + 0.5, 0.0, 1.0);
	float lit = edge * pow(facing, 1.5);
	vec3 col = base_color + rim_color * lit * strength;
	col += hot_color * pow(lit, 3.0) * strength * 0.8;
	ALBEDO = col;
}
