shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, shadows_disabled;

#include "res://scripts/orb/cloud.gdshaderinc"

uniform int KICK;
uniform int SNARE;
uniform int HIHAT;
uniform int CYMBAL;
uniform int RIDE;
uniform int TOM;
uniform int BASS;
uniform int GUITAR;
uniform int VOCALS;

varying vec4 pearl;
varying vec4 tones;
varying vec2 face;

void vertex() {
	pearl = INSTANCE_CUSTOM;
	tones = COLOR;
	int voice = int(pearl.x);
	face = NORMAL.xy;
	float a = atan(face.y, face.x + 0.00001);
	float edge = dot(face, face);
	vec2 shape = vec2(1.0);
	if (voice == SNARE) {
		shape *= 1.0 + 0.105 * edge * cos(6.0 * a);
	} else if (voice == HIHAT) {
		shape = vec2(1.24 - 0.26 * exp(-40.0 * face.y * face.y), 0.76);
	} else if (voice == CYMBAL) {
		shape *= 1.0 + 0.15 * edge * sin(5.0 * a);
	} else if (voice == RIDE) {
		shape = vec2(1.25, 0.77);
		VERTEX.y += 0.34 * VERTEX.x;
	} else if (voice == TOM) {
		shape *= 1.0 + 0.13 * edge * sin(3.0 * a);
	} else if (voice == BASS) {
		shape = vec2(1.24, 0.86 - 0.16 * cos(5.0 * face.x));
	} else if (voice == GUITAR) {
		shape = vec2(0.94 + 0.38 * face.y, 1.12);
	} else if (voice == VOCALS) {
		shape = vec2(0.85 - 0.32 * face.y, 1.21);
	}
	VERTEX.xy *= shape;
}

float thread(float distance_to_line) {
	float d = distance_to_line / max(fwidth(distance_to_line), 0.043);
	return exp(-d * d);
}

void fragment() {
	int voice = int(pearl.x + 0.5);
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float r2 = 1.0 - facing * facing;
	float light = clamp(dot(NORMAL, normalize(vec3(-0.45, 0.67, 0.57))), -1.0, 1.0);
	float gleam = pow(clamp(dot(NORMAL, normalize(vec3(-0.35, 0.45, 0.82))), 0.0, 1.0), 86.0);
	float rim = smoothstep(0.66, 0.98, r2);
	float vein = sin(8.0 * NORMAL.y + 5.0 * NORMAL.x + 7.0 * facing + 2.5 * TIME);
	float h = -tones.r + 0.025 * vein;
	vec3 dye = pow(palette(h), vec3(2.6));
	vec3 fire = pow(palette(h + 0.045), vec3(1.8));
	vec3 pearl_light = 0.12 + 0.88 * palette(h - 0.04);
	float focus = smoothstep(0.61, 0.97, pearl.y);
	float core = exp(-10.5 * r2);
	vec3 glass = dye * (0.15 + 0.42 * max(0.0, light));
	float caustic = sin(5.2 * facing + 1.4 * vein + 1.15 * TIME);
	glass += fire * (0.08 + 0.65 * pow(abs(caustic), 5.0)) * smoothstep(0.16, 0.81, r2);
	glass += pearl_light * (0.44 + light * light) * rim * 1.9;
	glass += (fire + 0.16) * core * (1.18 + 1.66 * focus);
	glass += vec3(2.5, 2.6, 3.0) * gleam;
	float mark = 0.0;
	if (voice == KICK || voice == TOM || voice == RIDE) {
		mark = thread(length(face) - 0.61 - 0.04 * sin(6.0 * TIME));
	} else if (voice == SNARE) {
		mark = thread(abs(face.y + 0.28 * face.x) - 0.25);
	} else if (voice == HIHAT) {
		mark = thread(abs(face.y) - 0.12);
	} else if (voice == GUITAR) {
		mark = thread(abs(face.x - 0.22 * face.y) - 0.19);
	} else if (voice == BASS || voice == VOCALS) {
		mark = thread(face.y - 0.31 * sin(5.0 * face.x + TIME * 3.5));
	}
	glass += pearl_light * mark * 0.76;
	if (pearl.w < 0.0) {
		glass = vec3(1.0, 0.085, 0.014) * (0.1 + rim + 0.3 * light * light + core);
		glass += vec3(1.0, 0.55, 0.17) * gleam;
	}
	float melt = smoothstep(0.13, 0.66, pearl.w);
	glass = mix(glass, (fire * 1.6 + 0.36 * pearl_light) * (0.67 + 0.46 * core), melt);
	ALBEDO = glass * (0.62 + 0.58 * focus);
	ALPHA = pearl.z * (0.91 + 0.07 * focus) * (1.0 - melt);
}
