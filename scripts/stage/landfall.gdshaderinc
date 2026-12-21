uniform mat3 sky_basis;
uniform float slope;
uniform sampler2D course_image : filter_linear, repeat_disable;
uniform bool coarse;
uniform float passage = -1.0;

vec3 etched_course(vec2 uv) {
	float charge = smoothstep(0.28, 0.98, race_speed) * (0.58 + 0.42 * song_trip);
	vec2 resolution = vec2(textureSize(course_image, 0));
	vec2 axis = vec2(aspect, 1.0);
	vec2 delta = (uv - orbs[0].xy) * axis;
	float peripheral = smoothstep(0.082, 0.40, length(delta));
	float weight = charge * (0.16 + 0.84 * peripheral);
	float pitch = coarse ? 92.0 : 172.0;
	vec2 tile = (floor(uv * axis * pitch) + 0.5) / (axis * pitch);
	vec2 cell = (tile - horizon) * axis;
	float edge = sin(13.0 * cell.y + 4.2 * cell.x - clock * 2.1);
	float haze = sin(11.0 * length(cell) - 3.0 * clock + 1.1 * edge);
	float rip = sin(48.0 * cell.x + 26.0 * cell.y + 2.6 * haze + clock);
	vec2 shift = vec2(haze + 0.36 * rip, edge - 0.26 * rip) * (coarse ? 0.0052 : 0.0036);
	vec2 p = mix(uv, tile + shift / axis, weight);
	vec2 bleed = normalize(delta + vec2(0.00001)) * weight * (coarse ? 3.4 : 2.1) / resolution;
	vec3 light = texture(course_image, p).rgb;
	if (weight > 0.01) {
		vec3 fringe = vec3(texture(course_image, p + bleed).r, light.g, texture(course_image, p - bleed).b);
		vec3 ink = prism(tone + 0.09 * edge + 0.06 * haze + 0.05 * clock);
		light = mix(light, fringe, weight * 0.76);
		light += weight * brightest(light) * ink * (0.09 + 0.06 * rip);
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

vec3 ports(vec2 p, float depth, float opening) {
	float q = sqrt(max(0.0, depth));
	vec2 surface = vec2((p.x - 0.086) / (1.0 + 1.76 * q), q - 0.00113 * passage);
	surface.x += 0.145 * q;
	vec2 map = surface * vec2(5.8, 8.2);
	float inland = 0.69 * sky_noise(map) + 0.23 * sky_noise(map * 2.83 + 7.3);
	float shore = sky_line(inland - 0.486, 0.032);
	float shelf = smoothstep(0.45, 0.51, inland);
	float ports = smoothstep(0.35, 0.73, sky_noise(map * 4.1 - 5.6));
	float districts = sky_noise(map * vec2(17.0, 14.0));
	float blocks = smoothstep(0.45, 0.86, districts);
	float city = (0.09 + 0.56 * shore + 0.24 * shelf) * (0.24 + 0.76 * ports);
	float marks = city * (0.31 + 1.82 * blocks);
	vec3 sodium = mix(vec3(1.0, 0.35, 0.09), vec3(1.0, 0.84, 0.52), blocks);
	vec3 low_cloud = vec3(0.043, 0.103, 0.21) * (0.25 + shelf * 0.51 + shore * 0.45);
	return (low_cloud + sodium * marks) * opening;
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
		sky = sky * (1.0 - 0.68 * opening) + ports(p, depth, opening);
	}
	return sky * (1.0 - 0.42 * sky_line(ground, 0.054)) + rim + stars;
}
