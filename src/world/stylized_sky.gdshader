shader_type sky;

// Signal Rider — stylised sky: a three-stop gradient, a low sun (or moon)
// ahead of the rider, stars, and two layers of far hills. All colours are set
// by EnvironmentSystem from the current look.

uniform vec3 sky_top : source_color = vec3(0.3, 0.48, 0.78);
uniform vec3 sky_mid : source_color = vec3(0.5, 0.65, 0.85);
uniform vec3 sky_horizon : source_color = vec3(0.78, 0.83, 0.9);
uniform vec3 ground_horizon : source_color = vec3(0.6, 0.56, 0.48);
uniform vec3 ground_bottom : source_color = vec3(0.18, 0.16, 0.14);
uniform vec3 disc_color : source_color = vec3(1.0, 0.9, 0.5);
uniform float disc = 0.0;
uniform float stars = 0.0;
uniform float silhouette = 0.0;
uniform vec3 sun_dir = vec3(0.22, 0.075, -1.0);

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float ridge(float a, float seed) {
	return 0.5 + 0.5 * (0.55 * sin(a * 2.0 + seed) + 0.3 * sin(a * 5.3 + seed * 2.1) + 0.15 * sin(a * 11.0 + seed * 3.7));
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float h = d.y;
	vec3 col;
	if (h >= 0.0) {
		col = mix(sky_horizon, sky_mid, smoothstep(0.0, 0.1, h));
		col = mix(col, sky_top, smoothstep(0.06, 0.42, h));
	} else {
		col = mix(ground_horizon, ground_bottom, smoothstep(0.0, 0.5, -h));
	}

	float az = atan(d.x, -d.z);

	// Stars, fading in above the haze.
	vec2 g = vec2(az * 55.0, h * 120.0);
	vec2 cell = floor(g);
	vec2 at = fract(g) - 0.5;
	float rnd = hash21(cell);
	float star = step(0.975, rnd) * (1.0 - smoothstep(0.08, 0.3, length(at)));
	star *= 0.6 + 0.4 * sin(TIME * 2.0 + rnd * 40.0);
	col += vec3(0.9, 0.85, 1.0) * star * stars * smoothstep(0.06, 0.4, h);

	// Sun / moon disc with a soft halo.
	vec3 sd = normalize(sun_dir);
	float cs = dot(d, sd);
	float halo = pow(max(cs, 0.0), 40.0);
	col += disc_color * halo * 0.45 * disc;
	col = mix(col, disc_color, smoothstep(0.9984, 0.9990, cs) * disc);

	// Far hills: two ridges, the nearer one darker.
	vec3 hill_far = mix(mix(sky_horizon, sky_top, 0.35), ground_bottom + vec3(0.1, 0.03, 0.16), silhouette);
	vec3 hill_near = mix(mix(sky_horizon, sky_top, 0.2) * 0.8, ground_bottom + vec3(0.03, 0.01, 0.07), silhouette);
	float far_h = 0.02 + 0.07 * ridge(az, 1.3);
	float near_h = 0.005 + 0.04 * ridge(az * 1.7, 4.1);
	col = mix(col, hill_far, 1.0 - smoothstep(far_h - 0.004, far_h + 0.004, h));
	col = mix(col, hill_near, 1.0 - smoothstep(near_h - 0.004, near_h + 0.004, h));

	COLOR = col;
}
