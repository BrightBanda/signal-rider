shader_type spatial;
render_mode unshaded, cull_disabled;

// Menu road: dark asphalt, a pink and a cyan edge line and a scrolling gold
// dashed centre line. Lines are emissive so the glow picks them up.

uniform vec3 asphalt : source_color = vec3(0.05, 0.02, 0.1);
uniform vec3 edge_left : source_color = vec3(1.0, 0.2, 0.7);
uniform vec3 edge_right : source_color = vec3(0.1, 0.95, 1.0);
uniform vec3 centre : source_color = vec3(1.0, 0.75, 0.25);
uniform float scroll_speed = 14.0;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float x = wpos.x;
	vec3 col = asphalt;
	float el = smoothstep(0.22, 0.1, abs(x + 4.75));
	float er = smoothstep(0.22, 0.1, abs(x - 4.75));
	col = mix(col, edge_left * 2.2, el);
	col = mix(col, edge_right * 2.2, er);
	float dash = step(0.5, fract((wpos.z - TIME * scroll_speed) / 6.0));
	float c = smoothstep(0.14, 0.08, abs(x)) * dash;
	col = mix(col, centre * 1.6, c);
	ALBEDO = col;
}
