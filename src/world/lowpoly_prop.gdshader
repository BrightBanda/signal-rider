shader_type spatial;
render_mode cull_disabled, specular_disabled;

// Signal Rider — flat-shaded low-poly material for scenery and terrain.
// Colours come from the mesh (vertex colours); every face is shaded flat from
// screen-space derivatives. `neon` melts the colours into a dark silhouette
// with a glowing rim, like the main menu.

uniform vec3 tint : source_color = vec3(1.0);
uniform float neon = 0.0;
uniform vec3 sil_color : source_color = vec3(0.07, 0.025, 0.13);
uniform vec3 rim_color : source_color = vec3(1.0, 0.45, 0.75);
uniform float rim_amount = 1.0;
uniform float sil_amount = 1.0;

void fragment() {
	vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	NORMAL = n;
	vec3 base = COLOR.rgb * tint;
	float luma = dot(COLOR.rgb, vec3(0.3, 0.55, 0.15));
	vec3 sil = sil_color * (0.7 + 0.8 * luma);
	ALBEDO = mix(base, sil, clamp(neon * sil_amount, 0.0, 1.0));
	float fres = pow(1.0 - clamp(abs(dot(n, VIEW)), 0.0, 1.0), 2.5);
	EMISSION = rim_color * fres * neon * rim_amount * 1.3;
	ROUGHNESS = 1.0;
}
