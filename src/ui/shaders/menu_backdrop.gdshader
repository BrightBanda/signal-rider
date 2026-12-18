shader_type canvas_item;
render_mode unshaded;

// Signal Rider — main menu backdrop.
// Paints an Afro-futurist savanna sunset: layered sky, retro sun with a
// geometric neon halo, silhouette hills, and a perspective road carrying
// glowing lane lines and kente-style zigzag bands. Pure decoration.

uniform vec2 resolution = vec2(1280.0, 720.0);

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

vec3 sky_gradient(float y) {
	vec3 c = vec3(0.035, 0.016, 0.105);
	c = mix(c, vec3(0.105, 0.028, 0.225), smoothstep(0.0, 0.24, y));
	c = mix(c, vec3(0.32, 0.065, 0.36), smoothstep(0.20, 0.42, y));
	c = mix(c, vec3(0.72, 0.14, 0.36), smoothstep(0.38, 0.53, y));
	c = mix(c, vec3(1.0, 0.40, 0.22), smoothstep(0.50, 0.59, y));
	c = mix(c, vec3(1.0, 0.78, 0.37), smoothstep(0.57, 0.615, y));
	return c;
}

void fragment() {
	// Mirrored horizontally so the illustration frames the right side of the
	// screen while the menu sidebar sits on the left.
	vec2 uv = vec2(1.0 - UV.x, UV.y);
	float ar = resolution.x / max(resolution.y, 1.0);
	float t = TIME;
	float horizon = 0.61;

	// ---- sky -------------------------------------------------------------
	vec3 col = sky_gradient(uv.y);

	// fine twinkling stars in the upper sky
	vec2 grid = uv * vec2(ar * 42.0, 42.0);
	vec2 cell = floor(grid);
	vec2 local = fract(grid);
	float cell_rand = hash21(cell);
	vec2 star_at = vec2(hash21(cell + 1.7), hash21(cell + 3.1)) * 0.7 + 0.15;
	float star_r = 0.035 + 0.055 * hash21(cell + 5.9);
	float star = smoothstep(star_r + 0.03, star_r, length(local - star_at));
	star *= step(0.86, cell_rand) * smoothstep(0.50, 0.08, uv.y);
	float sparkle = 0.6 + 0.4 * sin(t * 1.8 + cell_rand * 31.0);
	col += vec3(1.0, 0.88, 0.78) * star * sparkle * 1.1;

	// soft cloud bands near the horizon
	float cloud = value_noise(vec2(uv.x * ar * 2.6 + t * 0.012, uv.y * 13.0 - t * 0.006));
	cloud = smoothstep(0.56, 0.86, cloud) * smoothstep(0.60, 0.48, uv.y) * smoothstep(0.30, 0.42, uv.y);
	col = mix(col, vec3(0.98, 0.48, 0.34), cloud * 0.22);

	// ---- sun -------------------------------------------------------------
	vec2 sun_pos = vec2(0.29, 0.535);
	vec2 sd = vec2((uv.x - sun_pos.x) * ar, uv.y - sun_pos.y);
	float sun_r = 0.105;
	float sd_len = length(sd);
	float norm = sd_len / sun_r;

	// wide warm glow
	float glow = exp(-sd_len * 7.5) * 0.42 + exp(-sd_len * 20.0) * 0.32;
	col += vec3(1.0, 0.46, 0.19) * glow * (1.0 - smoothstep(horizon, horizon + 0.08, uv.y) * 0.65);

	// retro banded sun disc
	float sun = smoothstep(sun_r + 0.003, sun_r - 0.004, sd_len);
	vec3 sun_col = mix(vec3(1.0, 0.91, 0.58), vec3(1.0, 0.34, 0.22), smoothstep(sun_pos.y - sun_r, sun_pos.y + sun_r, uv.y));
	float below = smoothstep(sun_pos.y - 0.01, sun_pos.y + 0.09, uv.y);
	float stripe_wave = fract((uv.y - sun_pos.y) * 56.0 - t * 0.04);
	float gap = smoothstep(0.10, 0.30, stripe_wave) * (1.0 - below * 0.55);
	sun *= mix(1.0, gap, below * 0.9);
	col = mix(col, sun_col, sun);

	// geometric neon halo around the sun (kente / adinkra feel)
	float ang = atan(sd.y, sd.x);
	float dash16 = step(0.36, fract(ang / 6.2831853 * 16.0 + t * 0.025));
	float dash24 = step(0.52, fract(ang / 6.2831853 * 24.0 - t * 0.018));
	float ring1 = smoothstep(0.022, 0.004, abs(norm - 1.46)) * dash16;
	float ring2 = smoothstep(0.012, 0.003, abs(norm - 1.70)) * dash24;
	float spokes = smoothstep(0.012, 0.002, abs(fract(ang / 6.2831853 * 16.0 + 0.5) - 0.5) * norm) * step(1.50, norm) * step(norm, 1.98);
	vec3 halo_col = mix(vec3(1.0, 0.78, 0.35), vec3(1.0, 0.24, 0.62), smoothstep(1.35, 2.0, norm));
	halo_col = mix(halo_col, vec3(0.25, 0.85, 1.0), smoothstep(1.75, 2.05, norm));
	float halo_mask = (ring1 + ring2 * 0.75 + spokes * 0.35) * smoothstep(horizon + 0.03, horizon - 0.12, uv.y);
	col += halo_col * halo_mask * 0.42;

	// ---- distant hills ---------------------------------------------------
	float far_top = horizon - 0.036 - 0.022 * sin(uv.x * 5.2 + 0.6) - 0.010 * sin(uv.x * 13.0 + 2.1);
	float far_mask = smoothstep(far_top - 0.0025, far_top + 0.0025, uv.y);
	vec3 far_col = mix(vec3(0.27, 0.075, 0.29), vec3(0.14, 0.035, 0.20), smoothstep(horizon - 0.05, horizon + 0.04, uv.y));
	col = mix(col, far_col, far_mask);

	float near_top = horizon - 0.010 - 0.018 * sin(uv.x * 4.1 + 2.4) - 0.008 * sin(uv.x * 11.0 + 0.4);
	float near_mask = smoothstep(near_top - 0.0025, near_top + 0.0025, uv.y);
	col = mix(col, vec3(0.075, 0.020, 0.12), near_mask);

	// ---- savanna ground --------------------------------------------------
	float ground_top = horizon + 0.004 + 0.005 * sin(uv.x * 7.0 + 1.0);
	float ground = smoothstep(ground_top - 0.002, ground_top + 0.002, uv.y);
	float depth = smoothstep(horizon, 1.02, uv.y);
	vec3 ground_col = mix(vec3(0.34, 0.115, 0.17), vec3(0.055, 0.020, 0.085), depth);
	float texture_n = value_noise(vec2(uv.x * ar * 4.5 + t * 0.012, uv.y * 24.0));
	ground_col += vec3(0.35, 0.13, 0.045) * texture_n * (1.0 - depth * 0.75) * 0.28;

	// warm light pooling under the sun
	float pool = exp(-abs(uv.x - sun_pos.x) * 4.2) * exp(-(uv.y - horizon) * 7.0);
	ground_col += vec3(1.0, 0.46, 0.16) * pool * 0.38;
	col = mix(col, ground_col, ground);

	// ---- perspective road ------------------------------------------------
	vec2 vp = vec2(0.345, horizon - 0.004);
	float dy = uv.y - vp.y;
	float road_mask = 0.0;
	if (dy > 0.0005) {
		float qx = (uv.x - vp.x) / dy;
		float qz = 1.0 / dy;
		float aqx = abs(qx);
		float halfw = 0.66;

		road_mask = (1.0 - smoothstep(halfw - 0.012, halfw + 0.012, aqx)) * smoothstep(0.0, 0.006, dy);

		// worn dark asphalt
		vec3 road_col = mix(vec3(0.15, 0.10, 0.19), vec3(0.045, 0.032, 0.085), smoothstep(0.0, 0.38, dy));
		road_col += vec3(0.28, 0.10, 0.12) * exp(-dy * 9.0) * 0.35;
		float grain = value_noise(vec2(qx * 34.0, qz * 22.0 + t * 1.6));
		road_col += vec3(0.06, 0.04, 0.08) * grain;

		// glowing edge lines: cyan on the left, magenta on the right
		float edge_dist = abs(aqx - halfw);
		float edge_line = smoothstep(0.024, 0.006, edge_dist) * smoothstep(0.006, 0.02, dy);
		float edge_glow = exp(-edge_dist * 21.0) * 0.45 * smoothstep(0.008, 0.05, dy);
		vec3 edge_col = mix(vec3(0.16, 0.90, 1.0), vec3(1.0, 0.20, 0.64), smoothstep(-0.10, 0.10, qx));
		// outer golden shoulder
		float shoulder = smoothstep(0.018, 0.004, abs(aqx - halfw - 0.055));
		vec3 shoulder_col = vec3(1.0, 0.72, 0.28);
		road_col = mix(road_col, shoulder_col, shoulder * 0.55 * smoothstep(0.012, 0.04, dy));

		// scrolling dashed centre line
		float centre = smoothstep(0.014, 0.004, aqx);
		float dash_phase = fract(qz * 3.4 + t * 1.05);
		float dash = centre * smoothstep(0.50, 0.55, dash_phase) * (1.0 - smoothstep(0.92, 0.97, dash_phase));
		road_col = mix(road_col, vec3(1.0, 0.84, 0.42), dash * smoothstep(0.015, 0.05, dy) * 0.9);

		// kente-style scrolling zigzag bands across the road
		float row = qz * 0.82 + t * 0.46;
		float v = fract(row);
		float row_id = floor(row);
		float zig = 0.5 + 0.30 * sin(qx * 10.5 + row_id * 1.65);
		float zig_line = smoothstep(0.055, 0.008, abs(v - zig));
		float diamond_x = abs(fract(qx * 1.65 + 0.5) - 0.5) * 2.0;
		float diamond_y = abs(v - 0.5) * 2.0;
		float diamond_ring = smoothstep(0.075, 0.010, abs(diamond_x + diamond_y - 0.55));
		float pattern_fade = smoothstep(0.02, 0.11, dy) * (1.0 - smoothstep(0.40, 0.46, dy) * 0.45);
		vec3 pattern_col = mix(vec3(1.0, 0.68, 0.24), vec3(0.98, 0.24, 0.60), smoothstep(-0.25, 0.25, sin(row_id * 0.9)));
		pattern_col = mix(pattern_col, vec3(0.30, 0.86, 1.0), smoothstep(0.62, 0.95, diamond_x + diamond_y));
		road_col = mix(road_col, pattern_col, (zig_line * 0.72 + diamond_ring * 0.62) * pattern_fade);

		// neon edge composite
		road_col = mix(road_col, edge_col, edge_line);
		road_col += edge_col * edge_glow;

		col = mix(col, road_col, road_mask);
	}

	// soft vignette to seat the scene
	vec2 vuv = (uv - 0.5) * vec2(ar, 1.0);
	float vig = smoothstep(0.55, 1.25, length(vuv));
	col *= 1.0 - vig * 0.34;

	COLOR = vec4(col, 1.0);
}
