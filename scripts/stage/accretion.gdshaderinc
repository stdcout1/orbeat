uniform float flyby_seed = 0.0;

float transit_shadow() {
	return flyby_visibility * smoothstep(0.026, 0.122, flyby_radius_heights);
}

float disk_plasma(float depth, float sweep, float detail) {
	vec2 flow = vec2(depth, sweep - clock * 0.56 + flyby_seed * TAU);
	float curl = sky_noise(flow * vec2(2.8, 1.6));
	float eddies = sky_noise(flow * vec2(8.0, 4.5) + curl * 1.3);
	if (detail > 0.0) {
		float strands = sky_noise(flow * vec2(18.5, 10.0) + eddies * 0.8);
		eddies = mix(eddies, strands, 0.61 * detail);
	}
	float heat = mix(curl, eddies, 0.51);
	return (0.24 + 1.92 * heat * heat) * sky_line(depth + 0.14 * (curl - 0.5), 0.41);
}

vec3 satellite(vec3 sky, vec2 p, float edge) {
	float angle = flyby_seed * TAU + clock * 0.65;
	vec2 orbit = vec2(cos(angle) * 2.44, sin(angle) * 1.68);
	vec2 moon = p - orbit;
	float d = length(moon) - 0.13;
	float phase = smoothstep(-0.04, 0.23, -dot(orbit, moon));
	float rim = sky_line(d, max(0.009, edge)) * phase;
	return sky * smoothstep(-edge, edge, d) + rim * vec3(1.0, 0.77, 0.58);
}

vec3 accretion_disk(vec2 q, float r, float pixels) {
	float detail = smoothstep(64.0, 155.0, pixels);
	float limb = r - 1.0;
	float approach = smoothstep(0.047, 0.223, flyby_radius_heights);
	float zoom = transit_shadow();
	float focus = 1.0 + 0.31 * approach + 1.04 * zoom;
	float upper = 1.0 - smoothstep(-0.2, 0.2, q.y);
	float scale = 1.0 + (5.1 - 2.7 * upper) * abs(q.y) / max(1.0, r);
	float arch = ((limb - 0.054) * scale - 0.82) * focus;
	float fire = 0.0;
	if (arch > -0.72 && arch < 2.2) {
		float angle = atan(abs(q.y), q.x + 0.0001);
		float far_side = disk_plasma(arch, angle, detail) * (1.94 + upper);
		fire = far_side * smoothstep(-0.72, -0.25, arch) * (1.0 - smoothstep(1.1, 2.2, arch));
	}
	float opening = 0.135 + 0.075 * sin(TAU * flyby_seed * 2.0);
	float lane = (q.y - opening * sky_line(q.x, 2.15)) * focus / (0.17 + 0.29 * opening);
	if (abs(lane) < 2.5) {
		float front = 3.71 * disk_plasma(lane, q.x * 0.76, detail) + 0.84 * sky_line(lane, 0.19);
		fire += front * (1.0 - smoothstep(1.2, 2.5, abs(lane))) * sky_line(q.x, 2.14);
	}
	fire += 0.12 * sky_line(limb, 0.16) + 0.043 * sky_line(limb - 0.18, 0.57);
	fire += 0.041 * sky_line(lane, 2.04) * sky_line(q.x, 2.33);
	fire *= 0.88 - 0.23 * q.x / max(1.0, r);
	fire *= 1.0 - 0.78 * approach * (1.0 - smoothstep(0.05, 3.65, fire));
	vec3 ember = mix(vec3(1.68, 0.65, 0.35), vec3(1.25, 0.24, 0.82), 0.5 - 0.5 * cos(TAU * flyby_seed));
	ember = mix(ember, vec3(0.31, 0.64, 1.41), smoothstep(0.0, 1.0, -sin(TAU * flyby_seed)));
	vec3 arc = 1.0 - exp(-fire * ember) + vec3(0.12, 0.21, 0.22) * smoothstep(1.25, 3.68, fire);
	return arc * (1.0 - 0.16 * zoom);
}

vec3 event_horizon(vec3 sky, vec2 p, float r, float height) {
	if (flyby_visibility <= 0.0 || r > 5.5) { return sky; }
	float pixels = max(1.0, flyby_radius_heights * height);
	float tilt = 0.53 * cos(TAU * flyby_seed) - 0.14;
	vec2 q = mat2(vec2(cos(tilt), sin(tilt)), vec2(-sin(tilt), cos(tilt))) * p;
	float limb = r - 1.0;
	float edge = 1.0 / pixels;
	vec3 body = sky * smoothstep(-edge, edge, limb) * (1.0 - 0.78 * sky_line(limb, 1.10));
	body += accretion_disk(q, r, pixels);
	body += vec3(1.0, 0.84, 0.61) * 0.84 * sky_line(limb, max(0.0056, 0.61 * edge));
	if (flyby_seed > 0.4) { body = satellite(body, q, edge); }
	return mix(sky, body, flyby_visibility * (1.0 - smoothstep(3.0, 5.5, r)));
}
