uniform vec3 response = vec3(1.0);
uniform float response_motion = 1.0;

float ridge(float x, float thickness) {
	return 1.0 - smoothstep(thickness * 0.38, thickness, abs(x));
}

vec3 recoil(vec2 p, inout vec2 displacement, inout vec2 split, inout float exposure) {
	vec2 aspect_ratio = vec2(aspect, 1.0);
	vec2 v = (p - orbs[0].xy) * aspect_ratio;
	float distance_uv = max(0.0001, length(v));
	float radius = distance_uv / max(orbs[0].z, 0.002);
	float angle = atan(v.y, v.x + 0.00001);
	vec2 axis = v / distance_uv / aspect_ratio;
	float wings = smoothstep(0.16, 0.78, distance_uv);
	float core = 1.0 - smoothstep(0.66, 1.21, radius);
	float lens = min(1.0, response_motion);
	bool kick = response_motion > 1.5;
	vec3 ink = vec3(0.0);
	if (response.x < 1.0) {
		float age = response.x;
		float punch = (1.0 - smoothstep(0.03, 0.52, age));
		float ash = (1.0 - smoothstep(0.20, 1.0, age));
		float ripple = sin(5.0 * angle + 1.4 * sin(11.0 * angle - age));
		float shock = radius - 0.68 - 2.72 * sqrt(age) - 0.23 * ripple * age;
		float ring = ridge(shock, 0.08) + 0.22 * ridge(shock, 0.28);
		vec2 spoke = vec2((angle + PI) * (27.0 / TAU), 3.0);
		vec3 shard = cell_hash(floor(spoke));
		float spark = ridge(fract(spoke.x) - 0.5, 0.055 + 0.16 * shard.y);
		spark *= ridge(radius - 0.75 - (1.3 + 4.8 * shard.x) * sqrt(age), 0.46);
		float crack = ridge(radius - 0.98 - 0.18 * ripple + 0.11 * sin(19.0 * angle), 0.144);
		ink += vec3(1.0, 0.17, 0.055) * ash * (1.35 * crack + 0.30 * ring + 0.56 * core);
		ink += vec3(1.0, 0.69, 0.39) * ash * (spark * 1.33 + 0.48 * ring);
		ink += vec3(0.75, 0.05, 0.028) * punch * wings * 0.42 * lens;
		exposure *= 1.0 - ash * core * 0.87 - punch * lens * wings * 0.29;
		float bump = punch * sin(19.0 * age - 0.4);
		displacement += v / aspect_ratio * lens * (0.052 * bump - 0.033 * punch);
		displacement += axis * ash * lens * ridge(shock, 0.65) * 0.014;
		if (kick) {
			displacement.x += 0.014 * punch * sin(age * 59.0 + 0.82 * sign(v.y));
			displacement.y += 0.008 * punch * cos(age * 42.0);
		}
		split += axis * punch * (kick ? 0.013 : 0.006) * lens;
	} else if (response.y < 1.0) {
		float age = response.y;
		float loss = 1.0 - smoothstep(0.16, 1.0, age);
		float fall = radius - mix(2.25, 0.61, smoothstep(0.0, 0.90, age));
		float broken = smoothstep(0.03, 0.44, sin(2.0 * angle + 0.9 - 1.75 * age));
		ink = vec3(0.92, 0.21, 0.51) * loss * broken * (ridge(fall, 0.096) + 0.16 * ridge(fall, 0.34));
		exposure *= 1.0 - loss * (0.49 * core + 0.23 * wings * lens);
		float dip = smoothstep(0.0, 0.20, age) * loss;
		displacement += v / aspect_ratio * 0.026 * dip * lens;
		displacement += axis * dip * lens * 0.011 * ridge(fall, 1.4);
		if (kick) {
			displacement.y -= 0.012 * loss * sin(15.0 * age);
			split += axis * loss * 0.006;
		}
	} else if (response.z < 1.0) {
		float age = response.z;
		float glow = (1.0 - smoothstep(0.05, 0.94, age));
		float wrap = angle + 0.18 * radius - 2.8 * age;
		float curl = abs(cos(wrap)) - 0.92 + 0.05 * sin(4.8 * radius - 27.0 * age);
		float ribbon = ridge(curl, 0.046) + 0.23 * ridge(curl, 0.25);
		float tip = smoothstep(0.72, 1.08, radius) * (1.0 - smoothstep(1.6, 3.2 + 5.0 * age, radius));
		float channel = (angle + PI) * 14.0;
		float dust = ridge(sin(channel), 0.075) * ridge(radius - 1.0 - age * 13.0, 1.6);
		ink = vec3(0.24, 1.0, 0.76) * glow * (0.67 * ribbon * tip + 0.36 * dust);
		ink += vec3(1.0, 0.93, 0.53) * glow * ridge(radius - 1.04 - 0.05 * cos(4.0 * wrap), 0.087);
		displacement -= v / aspect_ratio * lens * wings * glow * (kick ? 0.080 : 0.043);
	}
	return ink;
}
