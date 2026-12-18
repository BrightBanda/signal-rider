shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, fog_disabled;

// Signal Rider — neon outline for hazards (rocks, animals). Used as a
// material overlay, so the model keeps its own look and this only adds a glow
// that is strongest on the silhouette. Intensity 0 hides it entirely.

uniform vec3 glow_color : source_color = vec3(1.0, 0.28, 0.45);
uniform float intensity = 0.0;

void fragment() {
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.0);
	ALBEDO = glow_color * (0.22 + 1.8 * rim) * intensity;
	ALPHA = clamp(intensity, 0.0, 1.0);
}
