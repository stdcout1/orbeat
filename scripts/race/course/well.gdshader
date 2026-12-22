shader_type spatial;
render_mode unshaded, blend_premul_alpha, cull_front, depth_draw_never, shadows_disabled;

uniform float seed;
uniform float seconds;
uniform vec3 player;
uniform float belt_glow;

varying vec3 eye;
varying vec3 shell;
varying vec3 core;

void vertex() {
	shell = VERTEX;
	eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	core = (VIEW_MATRIX * vec4(player, 1.0)).xyz;
}

float hash(vec2 v) {
	vec3 p = fract(v.xyx * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x),
		mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

vec3 surface(vec3 n, vec3 gas, float detail) {
	float spin = 0.54 * seconds + 0.17 * sin(12.0 * n.y + 0.3 * seconds);
	vec2 flow = vec2(dot(n.xz, vec2(cos(spin), sin(spin))) + seed, n.y);
	float curl = noise(flow * vec2(2, 5));
	float bands = noise(flow * vec2(4, 22) + 1.7 * curl);
	float eddy = noise(flow * vec2(12, 64) + 1.3 * bands + curl);
	float foam = noise(flow * vec2(34, 175) + 1.8 * eddy);
	float cloud = 0.14 * curl + 0.45 * bands + 0.27 * eddy + 0.14 * foam;
	float wisps = noise(flow * vec2(77, 287) + foam * 2.7 + eddy);
	cloud += detail * 0.13 * (wisps - 0.5);
	float sun = smoothstep(-0.56, 0.96, dot(n, vec3(-0.78, -0.49, 0.1)));
	return gas * (0.065 + sun * (0.06 + 2.25 * cloud * cloud)) + vec3(0.005, 0.007, 0.017);
}

float dust(vec2 plane, float r) {
	float turn = 1.8 * seconds / r;
	vec2 phase = vec2(cos(turn), sin(turn));
	vec2 flow = vec2(dot(plane, phase), dot(plane, vec2(-phase.y, phase.x))) / r;
	float curl = noise(vec2(6.0 * r, 2.0 * flow.x));
	float eddy = noise(vec2(16.0 * r, 5.0 * flow.y) + 1.6 * curl);
	float depth = r + 0.08 * (curl - 0.5) + 0.06 * (eddy - 0.5);
	float belt = exp(-4.0 * abs(depth - 1.48)) + 0.38 * exp(-8.0 * abs(depth - 2.11));
	belt += 1.28 * exp(-48.0 * abs(depth - 1.29)) + 0.26 * exp(-44.0 * abs(depth - 2.41));
	float grain = noise(vec2(43.0 * r, 51.0 * flow.x) + 1.3 * eddy);
	float fleck = smoothstep(0.54, 0.85, grain) * smoothstep(0.26, 0.76, eddy);
	return belt * (0.14 + 3.2 * fleck + 0.35 * eddy * grain) * smoothstep(1.10, 1.25, depth);
}

void fragment() {
	vec3 ray = normalize(shell - eye);
	float t = -dot(eye, ray);
	vec3 closest = eye + ray * t;
	float r = length(closest);
	float pixel = fwidth(r);
	float detail = 1.0 - smoothstep(0.003, 0.013, pixel);
	vec3 gas = mix(vec3(0.036, 0.74, 0.66), vec3(0.91, 0.053, 0.024), smoothstep(0.31, 0.5, seed));
	vec3 color = vec3(0.0);
	float near_surface = t - sqrt(max(0.0, 1.0 - r * r));
	if (r < 1.0 && near_surface > 0.0) {
		color = surface(eye + near_surface * ray, gas, detail);
	}

	float d = abs(r - 1.0);
	float sun = smoothstep(0.0, 1.0, t) * max(0.0, dot(closest, vec3(-0.68, 0.64, -0.37)));
	float edge = exp(-d / max(0.007, pixel * 0.72));
	float curl = noise(closest.xy * 4.0 + seconds * 0.6);
	float storm = noise(closest.xy * 18.0 + curl * 2.2 - seconds * 0.9);
	float sparks = noise(closest.xy * 83.0 + 2.8 * storm + seconds * 1.7);
	storm += detail * 0.35 * (sparks - 0.5);
	float clearance = length(cross(VIEW, core));
	float passage = smoothstep(-0.43, -0.02, seconds);
	float gap = mix(0.46, 1.38, passage);
	float open = smoothstep(gap, gap + 0.60, clearance);
	float bank = passage * exp(-14.0 * abs(clearance - gap - 0.56));
	float fire = (0.25 + sun) * (exp(-22.0 * d) + 0.05 * exp(-6.0 * d));
	fire *= mix(0.06, 1.0, open);
	color += gas * exp(-9.0 * d) * (0.16 + 0.62 * storm * storm) * smoothstep(0.0, 1.0, t);

	float orbit = -eye.y / (abs(ray.y) > 0.00001 ? ray.y : 0.00001);
	vec2 plane = (eye + orbit * ray).xz;
	float orbit_radius = length(plane);
	bool occluded = r <= 1.0 && orbit >= near_surface;
	if (orbit > 0.0 && !occluded && orbit_radius > 1.1 && orbit_radius < 2.7 && open > 0.0) {
		float displaced = max(1.1, orbit_radius - 0.16 * passage * (1.0 - open));
		fire += belt_glow * (open + 1.8 * bank) * dust(plane, displaced) * smoothstep(0.0, 3.2, orbit);
	}

	color += fire * (vec3(0.92, 0.22, 0.04) + 0.29 * gas) + fire * fire * vec3(0.25, 0.34, 0.23);
	color *= mix(0.065, 1.0, smoothstep(0.34, 1.13, clearance));
	color += (vec3(1.8, 1.25, 0.81) + gas) * edge * smoothstep(0.0, 1.0, t);
	float passed = smoothstep(0.022, 0.146, seconds);
	float fade = smoothstep(-7.0, -5.0, seconds) * (1.0 - smoothstep(0.21, 0.46, seconds));
	fade *= mix(1.0, smoothstep(0.86, 2.45, clearance), passed);
	color *= 1.0 - 0.48 * smoothstep(0.055, 0.28, seconds);
	ALBEDO = fade * (OUTPUT_IS_SRGB ? sqrt(max(color, vec3(0.0))) : color);
	ALPHA = near_surface > 0.0 ? fade * (1.0 - smoothstep(1.0 - pixel, 1.0 + pixel, r)) : 0.0;
}
