uniform vec3 response = vec3(1.0);
uniform float response_motion = 1.0;

vec3 recoil(vec2 p, inout vec2 displacement, inout vec2 split, inout float exposure) {
	vec2 aspect_ratio = vec2(aspect, 1.0);
	vec2 v = (p - orbs[0].xy) * aspect_ratio;
	float distance_uv = max(0.0001, length(v));
	float scale = max(orbs[0].z, 0.002);
	float radius = distance_uv / scale;
	vec2 axis = v / distance_uv / aspect_ratio;
	float wings = smoothstep(0.16, 0.78, distance_uv);
	float core = 1.0 - smoothstep(0.66, 1.21, radius);
	float lens = min(1.0, response_motion);
	bool kick = response_motion > 1.5;
	bool crash = response.x < 1.0;
	bool miss = !crash && response.y < 1.0;
	float age = crash ? response.x : (miss ? response.y : response.z);
	vec3 ink = vec3(0.0);
	vec3 tint;
	float bend;
	if (crash) {
		tint = vec3(0.46, 0.074, 0.014);
		bend = 0.012;
		float punch = 1.0 - smoothstep(0.03, 0.52, age);
		float ash = 1.0 - smoothstep(0.20, 1.0, age);
		ink = tint * ash * core * 0.8;
		ink += vec3(0.75, 0.05, 0.028) * punch * wings * 0.42 * lens;
		exposure *= 1.0 - ash * core * 0.67 - punch * lens * wings * 0.29;
		float bump = punch * sin(19.0 * age - 0.4);
		displacement += v / aspect_ratio * lens * (0.052 * bump - 0.033 * punch);
		if (kick) {
			float shear = mix(-0.82, 0.82, smoothstep(-scale, scale, v.y));
			displacement.x += 0.014 * punch * sin(age * 59.0 + shear);
			displacement.y += 0.008 * punch * cos(age * 42.0);
		}
		split += axis * punch * mix(0.002, kick ? 0.013 : 0.006, wings) * lens;
	} else if (miss) {
		tint = vec3(0.17, 0.024, 0.094);
		bend = 0.009;
		float loss = 1.0 - smoothstep(0.16, 1.0, age);
		exposure *= 1.0 - loss * (0.49 * core + 0.23 * wings * lens);
		float dip = smoothstep(0.0, 0.20, age) * loss;
		displacement += v / aspect_ratio * 0.026 * dip * lens;
		if (kick) {
			displacement.y -= 0.012 * loss * sin(15.0 * age);
			split += axis * loss * mix(0.001, 0.006, wings);
		}
	} else {
		tint = vec3(0.036, 0.188, 0.156);
		bend = -0.006;
		float glow = 1.0 - smoothstep(0.05, 0.94, age);
		displacement -= v / aspect_ratio * lens * wings * glow * (kick ? 0.080 : 0.043);
	}
	if (radius < 4.5) {
		vec2 q = v / scale;
		float flow = sin(q.x * 2.4 + sin(q.y * 3.2 - age * 5.0) + age * 3.0);
		float eddy = sin(q.y * 2.9 + flow * 1.6 + age * 5.0);
		float front = miss ? mix(2.25, 0.61, smoothstep(0.0, 0.90, age)) : 0.68 + 2.72 * sqrt(age);
		float d = radius - front - 0.21 * flow - 0.12 * eddy;
		float swell = exp(-d * d * 1.8) * (1.0 - smoothstep(0.16, 1.0, age));
		ink += tint * swell * (0.62 + 0.38 * eddy);
		vec2 warp = axis + vec2(flow, eddy) * 0.5 / aspect_ratio;
		displacement += warp * swell * lens * bend;
	}
	return ink;
}
