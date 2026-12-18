shader_type spatial;

// Signal Rider — dirt road. The two base colours are the materials from
// src/props ("Dirt 1" and "sandysoil"); grain, ruts and pebbles are added here
// because those materials are flat colours. Everything is computed from world
// position, so stretching the track mesh never stretches the pattern.

uniform vec3 dirt_color : source_color = vec3(0.769, 0.692, 0.403);
uniform vec3 sand_color : source_color = vec3(0.859, 0.806, 0.744);
uniform vec3 tint : source_color = vec3(1.0);
uniform vec3 glow_color : source_color = vec3(0.75, 0.3, 1.0);
uniform float glow = 0.0;   // neon platform: lit surface with a grid

varying vec3 world_pos;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;
	float patches = noise(p * vec2(0.45, 0.18)) * 0.7 + noise(p * 1.7) * 0.3;
	vec3 col = mix(dirt_color * 0.72, dirt_color, patches);

	// Packed, paler sand where wheels run down each lane.
	float lane = abs(fract(p.x / 3.4 + 0.5) - 0.5) * 3.4;
	float rut = 1.0 - smoothstep(0.25, 1.1, abs(lane - 0.45) + (noise(p * 0.9) - 0.5) * 0.5);
	col = mix(col, sand_color * 0.82, rut * 0.55);

	// Pebbles fade out with distance so they never shimmer.
	float near = 1.0 - smoothstep(20.0, 55.0, -VERTEX.z);
	vec2 cell = floor(p * 5.0);
	vec2 at = fract(p * 5.0) - 0.5 - (vec2(hash(cell + 3.0), hash(cell + 5.0)) - 0.5) * 0.5;
	float stone = (1.0 - smoothstep(0.12, 0.24, length(at))) * step(0.86, hash(cell)) * near;
	col = mix(col, mix(dirt_color * 0.45, sand_color, step(0.5, hash(cell + 9.0))), stone * 0.75);
	col *= 0.94 + 0.12 * noise(p * 11.0) * near;

	// Darker, ragged shoulders.
	float shoulder = smoothstep(4.9, 5.9, abs(p.x) + (noise(p * 0.8) - 0.5) * 1.2);
	col = mix(col, dirt_color * 0.55, shoulder);

	ALBEDO = col * 0.66 * tint;
	// Neon look (ramps): the surface itself glows, with a bright grid.
	vec2 grid = abs(fract(p * vec2(1.0 / 3.4, 0.5) + 0.5) - 0.5);
	float lines = 1.0 - smoothstep(0.0, 0.05, min(grid.x, grid.y));
	EMISSION = glow_color * glow * (0.45 + 1.6 * lines);
	ALBEDO = mix(ALBEDO, glow_color * 0.35, glow * 0.8);
	ROUGHNESS = 0.95;
	SPECULAR = 0.1;
}
