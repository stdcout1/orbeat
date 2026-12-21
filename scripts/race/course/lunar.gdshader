shader_type spatial;
render_mode unshaded, depth_draw_never, shadows_disabled;

uniform float side;
uniform float seconds;
uniform vec3 player;

varying vec3 stone;
varying vec3 relief;
varying vec3 gaze;
varying vec3 core;

struct Terrain {
	vec3 gradient;
	float height;
};

void crater(inout Terrain land, vec3 p, vec3 center, float radius) {
	vec3 delta = p - normalize(center);
	float r = length(delta) / radius;
	float wall = clamp((r - 0.44) / 0.53, 0.0, 1.0);
	float rim = clamp((r - 0.97) / 0.38, 0.0, 1.0);
	float h = 0.29 * wall * wall * (3.0 - 2.0 * wall) - 0.21;
	h -= 0.08 * rim * rim * (3.0 - 2.0 * rim);
	float slope = 3.28 * wall * (1.0 - wall) - 1.26 * rim * (1.0 - rim);
	land.gradient += slope * delta / max(r * radius, 0.0001);
	land.height += radius * h;
}

void vertex() {
	vec3 inward = vec3(-side, 1.0, 1.0);
	vec3 p = NORMAL * inward;
	Terrain land = Terrain(vec3(0.0), 0.0);
	crater(land, p, vec3(0.25, 0.38, 0.91), 0.30);
	crater(land, p, vec3(-0.44, -0.31, 0.84), 0.24);
	crater(land, p, vec3(0.59, -0.41, 0.70), 0.20);
	crater(land, p, vec3(-0.60, 0.48, 0.64), 0.17);
	crater(land, p, vec3(0.86, 0.23, 0.43), 0.15);
	crater(land, p, vec3(0.19, -0.73, 0.64), 0.13);
	crater(land, p, vec3(-0.27, 0.52, 0.80), 0.11);
	crater(land, p, vec3(0.37, -0.22, 0.92), 0.087);
	crater(land, p, vec3(0.09, 0.82, 0.56), 0.082);
	crater(land, p, vec3(-0.61, -0.56, 0.57), 0.078);
	crater(land, p, vec3(-0.30, 0.31, 0.91), 0.066);
	crater(land, p, vec3(0.45, -0.09, 0.89), 0.052);
	crater(land, p, vec3(-0.73, 0.09, 0.68), 0.090);
	crater(land, p, vec3(-0.14, -0.69, 0.71), 0.061);
	crater(land, p, vec3(0.84, -0.36, 0.42), 0.076);
	VERTEX *= 1.0 + land.height;
	stone = p * (1.0 + land.height);
	relief = p - (land.gradient - p * dot(p, land.gradient));
	vec3 eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	gaze = (eye - VERTEX) * inward;
	core = (VIEW_MATRIX * vec4(player, 1.0)).xyz;
}

float hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float rock(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec3 x = vec3(1, 0, 0), y = vec3(0, 1, 0), z = vec3(0, 0, 1);
	return mix(mix(mix(hash(i), hash(i + x), f.x), mix(hash(i + y), hash(i + x + y), f.x), f.y),
		mix(mix(hash(i + z), hash(i + x + z), f.x), mix(hash(i + y + z), hash(i + 1.0), f.x), f.y), f.z);
}

void fragment() {
	vec3 p = normalize(stone);
	vec3 eye = normalize(gaze);
	float limb = clamp(dot(p, eye), 0.0, 1.0);
	float plain = rock(4.2 * p + side);
	float ridge = rock(13.0 * p + 2.0 * plain);
	float grit = rock(39.0 * p + 1.6 * ridge);
	float dust = rock(118.0 * p + 1.8 * grit);
	float grain = 0.42 * plain + 0.27 * ridge + 0.19 * grit + 0.12 * dust;
	vec3 rough = p * (1.0 + 0.015 * ridge + 0.004 * grit + 0.0012 * dust);
	vec3 facet = normalize(cross(dFdx(rough), dFdy(rough)));
	vec3 n = normalize(relief + (facet * sign(dot(p, facet)) - p) * 0.27);
	float sun = dot(n, normalize(vec3(0.84, 0.52, 0.18)));
	float day = smoothstep(-0.05, 0.92, sun);
	float basin = smoothstep(0.935, 1.015, length(stone));
	float chalk = mix(0.15, 0.79, smoothstep(0.26, 0.77, grain)) * (0.43 + 0.55 * basin);
	vec3 pearl = side < 0.0 ? vec3(0.13, 0.59, 0.86) : vec3(0.93, 0.34, 0.17);
	vec3 shade = side < 0.0 ? vec3(0.038, 0.043, 0.17) : vec3(0.14, 0.037, 0.093);
	vec3 color = chalk * (shade * (0.47 + 0.55 * n.z) + pearl * (1.18 * day + 0.17 * max(sun, 0.0)));
	color += pearl * (0.32 + 0.83 * grain) * pow(1.0 - limb, 4.4);
	color += (pearl + 0.28) * day * pow(1.0 - limb, 2.6) * 1.06;
	float drift = rock(6.2 * p + 1.2 * plain + vec3(0.0, seconds * 0.24, 0.0));
	float silt = rock(p * 44.0 + drift * 3.1);
	vec3 ash = mix(vec3(0.058, 0.026, 0.14), vec3(0.46, 0.064, 0.4), drift * silt * 1.27);
	float plume = smoothstep(0.25, 0.79, drift + 0.22 * (silt - 0.5));
	color = mix(color, ash * (0.44 + 0.74 * day), 0.64 * plume);
	color += pearl * (dust * silt * 0.16 + 0.056 * sin(39.0 * drift + grit));

	float fracture = p.y + 0.23 - 0.15 * p.x + 0.19 * (grain - 0.5) + 0.084 * sin(p.x * 7.0);
	float fork = abs(fracture + 0.23 * (p.x + 0.14) + 0.13 * (ridge - 0.5));
	float vein = min(abs(fracture), 1.7 * fork + 0.03 * abs(p.x + 0.14));
	float flare = 0.6 + 0.4 * sin(6.2 * seconds - 4.0 * p.x);
	float width = max(0.006, 0.56 * fwidth(fracture));
	float gold = exp(-vein / width) * (1.4 + flare) + exp(-21.0 * vein) * 0.48;
	color += vec3(1.0, 0.38, 0.09) * gold + vec3(0.32, 0.26, 0.14) * gold * gold;

	float clearance = length(cross(VIEW, core));
	color *= mix(0.08, 1.0, smoothstep(0.34, 1.13, clearance));
	ALBEDO = OUTPUT_IS_SRGB ? sqrt(max(color, vec3(0.0))) : color;
	ALPHA = smoothstep(-7.0, -5.0, seconds) * (1.0 - smoothstep(0.09, 0.49, seconds))
		* (0.80 + 0.20 * smoothstep(0.12, 0.61, limb + 0.2 * dust));
}
