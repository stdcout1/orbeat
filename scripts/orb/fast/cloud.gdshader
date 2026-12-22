shader_type spatial;
render_mode unshaded, blend_add, cull_front, depth_draw_never, depth_test_disabled, shadows_disabled;

#include "res://scripts/orb/cloud.gdshaderinc"
#include "res://scripts/world/value_noise.gdshaderinc"

uniform vec4 puffs[16];
uniform int puff_count = 0;
uniform float bound = 2.3;
uniform vec2 jitter_axis;
uniform float wobble = 0.17;
uniform vec3 core_position;
uniform float core_radius;
uniform vec4 wisps[6];
uniform int wisp_count = 0;
uniform float charge = 0.0;
uniform vec2 infusion;

varying vec3 ray;
varying vec3 core_view;
varying vec3 core_local;
varying vec3 eye;

void vertex() {
	mat4 to_local = inverse(MODELVIEW_MATRIX);
	core_view = (VIEW_MATRIX * vec4(core_position, 1.0)).xyz;
	core_local = race_hue >= 0.0 ? (to_local * vec4(core_view, 1.0)).xyz : vec3(0.0);
	eye = to_local[3].xyz - core_local;
	ray = VERTEX - to_local[3].xyz;
}

void fragment() {
	vec3 rd = normalize(ray);
	vec3 p = eye - dot(eye, rd) * rd;
	float intake = 0.0;
	if (wisp_count > 0) {
		vec3 dir = p / max(length(p), 0.001);
		for (int i = 0; i < wisp_count; i++) {
			float cone = smoothstep(0.92, 1.0, dot(dir, wisps[i].xyz));
			intake = max(intake, cone * wisps[i].w);
		}
		intake *= 1.0 - smoothstep(1.05, 1.54, length(p));
		p *= 1.0 - 0.46 * intake;
	}
	bool tidal = race_hue >= 0.0;
	float pulse = 0.79 + 0.21 * swell + 0.17 * energy;
	if (tidal) {
		p += core_local * max(dot(p, core_local), 0.0) * 7.0;
		p /= pulse;
	}
	float radius = length(p);
	if (radius > (tidal ? 1.35 : bound)) {
		discard;
	}
	float t = flow_time;
	float angle = tidal ? 1.8 * radius - 0.58 * t - 0.38 * sin(1.4 * t) : 0.0;
	vec2 q = cos(angle) * p.xy + sin(angle) * vec2(-p.y, p.x);
	vec2 warp = vec2(
		value_noise(vec3(2.9 * q, seed + 0.37 * t)),
		value_noise(vec3(2.9 * q, seed + 5.2 - 0.31 * t))
	) - 0.5;
	vec2 curl = q + (0.33 + wobble) * warp;
	float fold = value_noise(vec3(4.7 * curl, seed + 0.51 * t));
	float grain = value_noise(vec3(14.0 * curl + 2.0 * fold, seed - 0.43 * t));
	float strand = 1.0 - smoothstep(0.0, 0.17, abs(fold + 0.24 * grain - 0.60));
	if (tidal) {
		float edge = length(vec3(q + 0.28 * warp, p.z)) + 0.16 * fold + 0.08 * grain - 0.12;
		float body = 1.0 - smoothstep(0.51, 0.85, edge);
		float veil = 1.0 - smoothstep(0.0, 0.19, abs(edge - 0.64));
		float light = body * (0.65 + 0.74 * strand + 0.70 * grain) + veil * (0.68 + strand);
		float hue = 0.81 + 0.69 * radius + 0.4 * warp.y + 0.1 * sin(t * 0.7);
		vec3 ink = orb_palette(hue);
		vec3 col = ink * ink * (light + intake * body);
		float d = length(cross(core_view, VIEW)) / (core_radius * pulse);
		vec3 tint = orb_palette(0.0);
		vec3 surge = tint;
		if (infusion.y > 0.0) {
			vec3 pigment = pow(palette(-infusion.x), vec3(1.7));
			float rim = exp(-abs(d - 0.87 - 0.24 * charge) * 9.0);
			float dye = min(1.0, infusion.y * (0.78 + 0.22 * rim));
			col = mix(col, (pigment + 0.18) * max(col.r, max(col.g, col.b)), dye);
			col += pigment * infusion.y * rim * 0.56;
			surge = mix(tint, pigment, infusion.y);
		}
		vec3 halo = tint * exp(-d * d * 3.4) * 0.25;
		vec3 core = mix(tint, vec3(1.0), 0.52) * exp(-d * d * 30.0);
		surge *= exp(-d * d * 1.66) * charge;
		ALBEDO = (col * (0.43 + 0.21 * charge) + halo + core * 1.8 + surge) * radiant();
	} else {
		vec3 smoke = vec3(curl, p.z);
		float density = 0.0;
		for (int i = 0; i < puff_count; i++) {
			vec3 delta = smoke - puffs[i].xyz * (1.25 + 0.35 * swell);
			float size = puffs[i].w * (1.55 + 0.35 * swell);
			density += max(0.0, 1.0 - dot(delta, delta) / (size * size));
		}
		vec3 ink = orb_palette(cloud_hue(radius + 0.16) + 0.08 * warp.x);
		float light = min(density, 1.0) * (0.52 + 0.32 * strand + 0.67 * grain);
		float core = exp(-radius * radius * 60.0) * 3.2 + exp(-radius * radius * 14.0) * 0.6;
		ALBEDO = (ink * ink * light + vec3(1.0, 0.96, 0.88) * core) * radiant();
	}
}
