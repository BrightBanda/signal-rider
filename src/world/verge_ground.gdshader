shader_type spatial;

// Signal Rider — the land either side of the road. Its colour follows the
// biome regions of the track, blending over a short stretch at each border.

const int MAX_REGIONS = 8;

uniform int region_count = 1;
uniform float region_start[MAX_REGIONS];
uniform vec3 region_color[MAX_REGIONS] : source_color;
uniform float blend_length = 60.0;
uniform vec3 tint : source_color = vec3(1.0);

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
	float d = -world_pos.z;
	vec3 col = region_color[0];
	for (int i = 1; i < region_count; i++) {
		col = mix(col, region_color[i], smoothstep(-0.5, 0.5, (d - region_start[i]) / blend_length));
	}
	float n = noise(world_pos.xz * 0.08) * 0.6 + noise(world_pos.xz * 0.6) * 0.4;
	ALBEDO = col * (0.6 + 0.3 * n) * tint;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
