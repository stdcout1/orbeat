shader_type spatial;
render_mode unshaded, blend_add, cull_front, depth_draw_never, depth_test_disabled, shadows_disabled;

#include "res://scripts/orb/cloud.gdshaderinc"

// Raymarched plasma smoke inside a bounding sphere. The puffs (centre xyz, radius w) come from
// the Sculta model; noise swirls and warps them into wisps. Dense and detailed in the middle,
// thin and transparent at the edges, with a white-hot supernova core.
uniform vec4 puffs[16];
uniform int puff_count = 0;
uniform float bound = 2.3;
uniform float wobble = 0.17;
uniform vec3 core_position;
uniform float core_radius;
uniform vec4 wisps[6];
uniform int wisp_count = 0;
uniform float charge = 0.0;
uniform vec2 infusion;

const int STEPS = 48;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x),
			mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x),
			mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

float fbm(vec3 p) {
	float a = 0.5;
	float s = 0.0;
	for (int i = 0; i < 3; i++) {
		s += a * noise(p);
		p = p * 2.03 + 1.7;
		a *= 0.5;
	}
	return s;
}

varying vec3 cam_local;
varying vec3 frag_local;
varying vec3 core_view;
varying vec3 core_local;

void vertex() {
	mat4 to_local = inverse(MODEL_MATRIX);
	core_view = (VIEW_MATRIX * vec4(core_position, 1.0)).xyz;
	core_local = (to_local * vec4(core_position, 1.0)).xyz;
	frag_local = VERTEX;
	cam_local = (to_local * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

void fragment() {
	float t = flow_time;
	vec3 ro = cam_local;
	vec3 rd = normalize(frag_local - cam_local);
	float b = dot(ro, rd);
	float h = b * b - (dot(ro, ro) - bound * bound);
	if (h < 0.0) {
		discard;
	}
	h = sqrt(h);
	float t0 = max(-b - h, 0.0);
	float dt = (-b + h - t0) / float(STEPS);
	// Interleaved-gradient offset: hides step banding without per-frame grain.
	float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	bool tidal = race_hue >= 0.0;
	float pulse = 0.79 + 0.21 * swell + 0.17 * energy;
	float spin = -0.58 * t - 0.38 * sin(1.4 * t);
	mat2 turn = mat2(vec2(cos(spin), sin(spin)), vec2(-sin(spin), cos(spin)));
	float twist = tidal ? 1.65 + 0.5 * sin(t) : 0.0;
	float spread = 1.25 + 0.35 * swell;
	float puff_scale = 1.55 + 0.35 * swell;
	float churn = 0.9 + 0.35 * swell + 2.0 * wobble;
	vec3 col = vec3(0.0);
	float trans = 1.0;
	// Transmittance from the eye to where the ray passes closest to the core.
	float closest = -b;
	float core_trans = 1.0;
	for (int i = 0; i < STEPS; i++) {
		vec3 p = ro + rd * (t0 + (float(i) + jitter) * dt);
		float intake = 0.0;
		if (tidal) {
			p -= core_local;
			if (wisp_count > 0) {
				vec3 dir = p / max(length(p), 0.001);
				for (int j = 0; j < wisp_count; j++) {
					float cone = smoothstep(0.92, 1.0, dot(dir, wisps[j].xyz));
					intake = max(intake, cone * wisps[j].w);
				}
				intake *= 1.0 - smoothstep(1.05, 1.54, length(p));
				p *= 1.0 - 0.46 * intake;
			}
			float rear_compression = max(dot(p, core_local), 0.0) * 7.0;
			p += core_local * rear_compression;
			p.xy = turn * p.xy / pulse;
		}
		float rad = length(p);
		float ang = 0.6 * sin(t * 0.3 + p.y * 1.7) + 0.07 * t + rad * twist;
		vec3 q = vec3(cos(ang) * p.x - sin(ang) * p.z, p.y, sin(ang) * p.x + cos(ang) * p.z);
		bool near = rad < 0.9;
		for (int k = 0; k < 16 && !near; k++) {
			if (k >= puff_count) {
				break;
			}
			vec3 d = q - puffs[k].xyz * spread;
			float r = puffs[k].w * puff_scale + 0.6;
			near = dot(d, d) < r * r;
		}
		if (!near) {
			continue;
		}
		vec3 warp = vec3(
			fbm(q * 1.6 + vec3(0.0, t * 0.25, seed)),
			fbm(q * 1.6 + vec3(5.2, -t * 0.2, seed)),
			fbm(q * 1.6 + vec3(-3.1, t * 0.18, seed))) - 0.5;
		vec3 w = q + warp * churn;
		float body = 0.0;
		for (int k = 0; k < 16; k++) {
			if (k >= puff_count) {
				break;
			}
			vec3 d = w - puffs[k].xyz * spread;
			float r = puffs[k].w * puff_scale;
			body += exp(-dot(d, d) / (r * r) * 1.6);
		}
		float n = fbm(w * 3.1 + vec3(0.0, -t * 0.4, 0.0));
		float wisp = fbm(w * 4.2 + warp * 2.0 + vec3(t * 0.3, 0.0, -t * 0.2));
		float edge = 1.0 - smoothstep(bound * 0.55, bound * 0.95, rad);
		float detail = smoothstep(0.35, 1.3, body);
		float shape = mix(n * 1.1, n * wisp * 1.7, detail);
		float dens = max(body * (0.15 + 1.3 * shape) - 0.32, 0.0) * edge
			* smoothstep(0.12, 0.95, body) * mix(0.45, 1.0, detail);
		float hue = cloud_hue(rad) + 0.08 * warp.x;
		if (tidal) {
			hue = 0.81 + 0.69 * rad + 0.4 * warp.y + 0.1 * sin(t * 0.7);
			float veil = (length(q + warp * 0.54) - 0.67 + 0.28 * (wisp - 0.45)) * 16.0;
			float fold = 1.0 - smoothstep(0.0, 0.18, abs(n - 0.49));
			dens = dens * (0.05 + 0.38 * fold) + exp(-veil * veil) * (0.30 + 3.7 * fold);
			dens += intake * smoothstep(0.15, 0.62, rad) * edge * (0.13 + 0.79 * fold);
		}
		float shell_r = fract(0.5 * breath_cycles) * 1.5;
		float torn = smoothstep(0.45, 0.8, wisp);
		float front = (rad + 0.25 * (n - 0.5) - shell_r) / 0.10;
		float shell = exp(-front * front)
			* (1.0 - smoothstep(0.3, 1.5, shell_r)) * torn * dens * 3.0;
		vec3 ink = pow(orb_palette(hue), vec3(2.2)) * 2.4;
		if (!tidal) {
			ink = mix(ink, vec3(1.0, 0.92, 0.75) * 2.0, exp(-rad * rad * 14.0) * 0.6);
		}
		vec3 emit = ink * dens * (0.5 + 0.9 * wisp) * (1.0 + 1.2 * exp(-rad * rad * 6.0))
			+ orb_palette(hue + 0.5) * shell;
		col += trans * emit * dt * 1.6;
		if (t0 + (float(i) + jitter) * dt < closest) {
			core_trans = trans;
		}
		trans *= exp(-dens * mix(0.7, 2.6, detail) * dt * 2.0);
		if (trans < 0.02) {
			break;
		}
	}
	if (tidal) {
		float d = length(cross(core_view, VIEW)) / (core_radius * pulse);
		vec3 pigment = pow(palette(-infusion.x), vec3(1.7));
		float rim = exp(-abs(d - 0.87 - 0.24 * charge) * 9.0);
		float ink = min(1.0, infusion.y * (0.78 + 0.22 * rim));
		col = mix(col, (pigment + 0.18) * max(col.r, max(col.g, col.b)), ink);
		col += pigment * infusion.y * rim * 0.56;
		vec3 halo = orb_palette(0.0) * exp(-d * d * 3.4) * 0.25;
		vec3 core = mix(orb_palette(0.0), vec3(1.0), 0.52) * exp(-d * d * 30.0);
		vec3 surge = mix(pow(orb_palette(0.07), vec3(1.5)), pigment, infusion.y)
			* exp(-d * d * 1.66) * charge;
		ALBEDO = (col * (0.43 + 0.21 * charge) + halo + core * 1.8 + surge) * radiant();
	} else {
		float miss = dot(ro, ro) - b * b;
		float core = exp(-miss * 60.0) * (12.0 + 6.0 * swell) * 0.229
			+ exp(-miss * 14.0) * 1.2 * 0.474;
		col += max(core_trans, 0.55) * vec3(1.0, 0.96, 0.88) * core * 1.6;
		ALBEDO = col * radiant();
	}
}
