uniform mat3 sky_basis;
uniform float slope;
uniform sampler2D course_image : filter_linear, repeat_disable;
uniform bool coarse;
uniform float passage = -1.0;

vec3 etched_course(vec2 uv) {
	vec3 light = texture(course_image, uv).rgb;
	vec2 axis = vec2(aspect, 1.0);
	vec2 delta = (uv - orbs[0].xy) * axis;
	float radius = length(delta);
	float charge = smoothstep(0.28, 0.98, race_speed) * (0.58 + 0.42 * song_trip);
	float weight = charge * smoothstep(0.14, 0.56, radius);
	if (weight > 0.001) {
		vec2 ray = uv - mix(orbs[0].xy, horizon, 0.6);
		vec2 direction = normalize(ray * axis + vec2(0.00001));
		float wave = sin(14.0 * radius - 3.6 * clock + 4.0 * delta.y);
		float fibre = dot(direction, vec2(389.0, 246.0));
		float silk = 0.5 + 0.5 * sin(fibre + 1.9 * sin(0.43 * fibre) + wave);
		float glint = silk * silk * silk;
		vec2 step_uv = ray * (coarse ? 0.019 : 0.012) * weight * (1.0 + 0.35 * glint);
		vec3 streak = vec3(0.0);
		for (int i = 1; i <= 8; i++) {
			float t = float(i) / 8.0;
			vec3 sample_light = texture(course_image, uv - float(i) * step_uv).rgb;
			vec3 flare = max(sample_light - light, vec3(0.0));
			vec3 dye = mix(vec3(0.11, 0.94, 1.55), vec3(2.1, 0.12, 0.52), t);
			streak += flare * dye * (1.0 - 0.92 * t);
		}
		vec3 ink = prism(tone + 0.34 * wave + 0.23 * direction.y);
		light += weight * streak * (coarse ? 0.23 : 0.15) * (0.65 + glint * (0.7 + ink));
	}
	return light;
}

vec3 beacon(vec2 offset, vec3 color, float size) {
	vec2 p = offset / size;
	float fire = exp(-length(p) * 0.59);
	float crosslight = sky_line(p.y, 0.48) * sky_line(p.x, 7.8);
	crosslight += sky_line(p.x, 0.5) * sky_line(p.y, 4.8);
	return color * (0.25 * exp(-length(p) * 0.081) + 1.67 * fire + 0.86 * crosslight);
}

float ember_drift(vec2 surface, mat2 projection) {
	vec2 scale = vec2(198.0, 96.0);
	vec2 drift = surface * scale - 0.5;
	float embers = 0.0;
	for (int i = 0; i < 4; i++) {
		vec2 offset = vec2(float(i % 2), float(i / 2));
		vec3 seed = cell_hash(floor(drift) + offset);
		vec2 d = fract(drift) - offset + 0.87 * (0.5 - seed.xy);
		vec2 pixels = projection * (d / scale);
		float r2 = dot(pixels, pixels);
		float wick = exp(-0.66 * r2) + 0.14 * exp(-0.12 * r2);
		embers += wick * smoothstep(0.27, 1.0, seed.z) * (1.0 - smoothstep(0.36, 0.56, length(d)));
	}
	return embers;
}

mat2 dune_to_pixel(float horizontal, float sand_x, float spread, float q) {
	float tilt = 0.44 * horizontal - 0.065;
	float shear = 1.32 * sand_x;
	mat2 projection = mat2(vec2(spread, tilt * spread), vec2(shear, 2.0 * q + tilt * shear));
	return projection * (min(720.0, float(textureSize(world, 0).y)) / (2.0 * slope));
}

vec3 night_dunes(vec2 p, float depth) {
	float q = sqrt(depth + 0.04);
	float spread = 0.9 + 1.32 * q;
	vec2 sand = vec2((p.x - 0.086) / spread, q + 0.057 - 0.00113 * passage);
	float wind = 0.042 * sin(19.0 * sand.x + 3.8 * sand.y) + 0.02 * sin(32.0 * sand.x - 7.0 * sand.y);
	vec2 drift = vec2(sand.x, sand.y + wind);
	float dust = sky_cloud(drift * vec2(5.4, 14.0));
	float crest = sin(32.0 * drift.y + 2.6 * dust);
	float ridge = sky_line(crest, 0.28);
	float islands = smoothstep(0.16, 0.68, sky_noise(sand * vec2(9.0, 14.0)));
	float fires = islands * (0.07 + 0.93 * ridge);

	float embers = ember_drift(sand, dune_to_pixel(p.x, sand.x, spread, q));

	vec3 smoke = mix(vec3(0.011, 0.016, 0.046), vec3(0.075, 0.095, 0.158), dust);
	smoke *= 0.78 + 0.46 * crest + 0.15 * ridge;
	smoke += vec3(0.23, 0.096, 0.045) * islands * (0.13 + 0.87 * sky_line(crest, 0.55));
	vec3 flame = mix(vec3(1.0, 0.31, 0.08), vec3(1.0, 0.81, 0.49), min(embers, 1.0));
	return smoke + flame * (1.41 * embers * fires);
}

vec3 landfall(vec2 uv, vec3 sky) {
	vec2 screen = (uv - 0.5) * vec2(aspect, -1.0);
	vec3 ray = sky_basis * vec3(screen * (2.0 * slope), -1.0);
	vec2 p = ray.xy / max(0.02, -ray.z);
	float ground = p.y + 0.196 + 0.22 * p.x * p.x - 0.065 * p.x;
	float latitude = ground + 0.008 * sin(22.0 * p.x);
	float field = sky_cloud(p * vec2(5.6, 18.0) + 7.6);
	float river = ground + 0.025 * (field - 0.5);
	float dawn = sky_line(p.x - 0.16, 0.12);
	vec3 tint = mix(vec3(0.10, 0.47, 0.84), vec3(1.0, 0.51, 0.30), dawn);
	float horizon_light = sky_line(ground, 0.0013) + 0.31 * sky_line(ground, 0.006);
	horizon_light += (0.3 + 0.7 * field) * sky_line(river, 0.038) * 0.42;
	float atmosphere = 0.5 + 0.34 * dawn + 0.43 * field;
	vec3 rim = tint * horizon_light * atmosphere;
	rim += vec3(0.1, 0.17, 0.49) * sky_line(latitude, 0.10) * field;
	vec2 d = p - vec2(-0.207, 0.142);
	float ribbon = d.y - 0.14 * d.x - 0.049 * sin(6.8 * d.x) + 0.076 * (field - 0.52);
	vec3 stars = vec3(0.25,0.53,0.86) * sky_line(ribbon,0.026) * field * field * 0.58;
	stars += beacon(d, vec3(1.0,0.81,0.56), 0.0037);
	stars += beacon(d - vec2(-0.052,0.024), vec3(0.36,0.81,1.0), 0.0024);
	stars += beacon(d - vec2(0.078,-0.018), vec3(0.74,0.70,1.0), 0.0015);
	stars += beacon(p - vec2(0.16,-0.1912),vec3(0.90,0.54,0.31), 0.0031);
	sky *= 0.45 + 0.55 * smoothstep(-0.07, 0.036, ground);
	if (passage >= 0.0 && ground < -0.008) {
		float depth = -ground;
		float opening = smoothstep(0.008, 0.046, depth);
		opening *= smoothstep(0.12, 0.19, length((uv - orbs[0].xy) * vec2(aspect, 1.0)));
		opening *= 1.0 - smoothstep(0.82, 0.91, uv.y) * (1.0 - smoothstep(0.14, 0.29, abs(uv.x - 0.5)));
		sky = sky * (1.0 - 0.68 * opening) + night_dunes(p, depth) * opening;
	}
	return sky * (1.0 - 0.42 * sky_line(ground, 0.054)) + rim + stars;
}
