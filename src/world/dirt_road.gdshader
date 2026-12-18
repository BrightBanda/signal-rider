shader_type spatial;
render_mode specular_disabled, cull_disabled;

// Signal Rider — low-poly dirt road. Flat-coloured triangular patches in a few
// shades, paler wheel lanes, ragged dark shoulders. Everything comes from world
// position, so stretching the track mesh never stretches the pattern.
//
// Neon looks (neon_pattern) draw the menu's African-pattern waves and
// diamonds in light on the road. Ramps also use this shader; `glow` lights
// the whole surface.

uniform vec3 dirt_color : source_color = vec3(0.769, 0.692, 0.403);
uniform vec3 sand_color : source_color = vec3(0.859, 0.806, 0.744);
uniform vec3 tint : source_color = vec3(1.0);
uniform vec3 glow_color : source_color = vec3(0.75, 0.3, 1.0);
uniform float glow = 0.0;
uniform float neon_pattern = 0.0;
uniform vec3 wave_cyan : source_color = vec3(0.2, 0.95, 1.0);
uniform vec3 wave_pink : source_color = vec3(1.0, 0.25, 0.65);
uniform vec3 diamond_gold : source_color = vec3(1.0, 0.78, 0.3);

varying vec3 world_pos;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float line(float d, float w) {
	return 1.0 - smoothstep(w * 0.5, w, d);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;

	// Triangular patches: a skewed grid split along its diagonal.
	vec2 q = vec2(p.x + p.y * 0.5, p.y * 0.866) / 2.4;
	vec2 cell = floor(q);
	vec2 f = fract(q);
	float up = step(1.0, f.x + f.y);
	float id = hash(cell + up * vec2(0.37, 0.71));
	float shade = floor(id * 4.0) / 3.0;
	vec3 col = dirt_color * (0.82 + 0.2 * shade);

	// Paler, flatter wheel lanes.
	float lane = abs(fract(p.x / 3.4 + 0.5) - 0.5) * 3.4;
	float rut = 1.0 - smoothstep(0.42, 0.5, abs(lane - 0.5));
	col = mix(col, sand_color * (0.8 + 0.12 * shade), rut * 0.4);

	// Rocky, darker shoulders.
	float shoulder = smoothstep(5.1, 5.45, abs(p.x));
	col = mix(col, dirt_color * (0.42 + 0.14 * shade), shoulder);

	ALBEDO = col * 0.62 * tint;
	ROUGHNESS = 1.0;

	// Ramp platform: a lit surface with a grid.
	vec2 grid = abs(fract(p * vec2(1.0 / 3.4, 0.5) + 0.5) - 0.5);
	float grid_line = 1.0 - smoothstep(0.0, 0.05, min(grid.x, grid.y));
	vec3 emit = glow_color * glow * (1.0 + 1.5 * grid_line);
	ALBEDO = mix(ALBEDO, glow_color * 0.5, glow * 0.8);

	// Neon pattern: waves along the road and diamonds in each lane.
	if (neon_pattern > 0.01) {
		float edge_fade = 1.0 - smoothstep(4.6, 5.2, abs(p.x));
		float w1 = abs(p.x - 1.6 * sin(p.y * 0.28));
		float w2 = abs(p.x + 1.8 * sin(p.y * 0.23 + 2.1) - 0.2);
		float w3 = abs(p.x - 2.6 * sin(p.y * 0.19 + 4.0));
		vec3 pat = wave_cyan * line(w1, 0.14) + wave_pink * line(w2, 0.14) + wave_cyan * 0.6 * line(w3, 0.1);
		float lane_i = clamp(round(p.x / 3.4), -1.0, 1.0);
		vec2 dpos = vec2(p.x - lane_i * 3.4, (fract(p.y / 18.0) - 0.5) * 18.0);
		float dia = abs(dpos.x) / 1.15 + abs(dpos.y) / 2.8;
		pat += diamond_gold * line(abs(dia - 1.0), 0.1) * 1.3;
		emit += pat * neon_pattern * edge_fade * 0.85;
	}
	EMISSION = emit;
}
