shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, depth_test_disabled, shadows_disabled;

#include "res://scripts/orb/cloud.gdshaderinc"

varying vec4 pearl;
varying vec4 tones;
varying vec2 p;

void vertex() {
	pearl = INSTANCE_CUSTOM;
	tones = COLOR;
	if (pearl.w >= 1.0) {
		p = vec2(UV.x - 0.5, 0.5 - UV.y) * 3.6;
	} else {
		float reach = max(1.7, pearl.y);
		p = vec2(mix(-reach, 3.4, UV.x), (0.5 - UV.y) * 1.9);
	}
	VERTEX.xy = p;
}

vec3 spray(float age) {
	float r = length(p);
	float spread = 1.0 - (1.0 - age) * (1.0 - age) * (1.0 - age);
	float angle = atan(p.y, p.x + 0.00001) + 0.39 * spread - 0.32 * r;
	const float jets = 15.0;
	float sector = fract(angle / TAU + tones.r) * jets;
	float id = floor(sector);
	vec3 jitter = fract(vec3(0.75488, 0.3123, 0.5836) * (id + id * id * 0.17 + 7.4 * tones.r));
	float side = fract(sector) - 0.5 + 0.51 * (jitter.x - 0.5);
	float reach = (0.49 + 0.91 * jitter.y) * (0.9 + 0.17 * tones.a);
	float head = 0.10 + spread * reach;
	float width = (0.017 + 0.038 * jitter.z) * (1.0 - 0.55 * age);
	float x = (r - head) / width;
	float y = side * (TAU / jets) * max(r, 0.31) / width;
	float tip = exp(-0.48 * x * x - y * y);
	float streak = exp(-abs(x) * (x > 0.0 ? 2.0 : 0.10 + age * age) - 3.0 * y * y);
	float vapor = exp(-0.021 * x * x - 0.17 * y * y);
	vec2 fleck = vec2(x - spread * (2.4 + 4.0 * jitter.x), y - jitter.y * 2.1);
	float bead = exp(-dot(fleck, fleck) * 2.8);
	float hue = jitter.z < 0.4 ? tones.r : (jitter.z < 0.7 ? tones.g : tones.b);
	vec3 pigment = pow(palette(-hue + 0.24 * (jitter.x - 0.5)), vec3(1.7));
	vec3 glint = (pigment + 0.27) * (tip * 2.3 + bead * 2.7) + pigment * (streak * 2.1 + vapor * 0.46);
	return glint * (1.0 - smoothstep(0.39, 0.5, abs(fract(sector) - 0.5))) * smoothstep(0.0, 0.13, age);
}

vec3 wake() {
	float focus = pearl.w > 0.0 ? 1.0 : smoothstep(0.6, 0.97, pearl.y);
	float feed = max(0.0, pearl.w);
	float weight = tones.a;
	float x = max(0.0, p.x);
	float tail = x / mix(3.3, 0.46, smoothstep(0.0, 0.66, feed));
	float y = p.y;
	float width = (0.14 - 0.1 * min(tail, 1.0)) * (1.0 + weight * 0.86);
	float wave = 3.6 * x + TIME * 5.0 + tones.r * TAU;
	float a = y / width + 0.63 * sin(wave);
	float b = y / width - 0.65 * sin(wave + 0.72);
	float stream = exp(-13.0 * a * a) + 0.74 * exp(-23.0 * b * b) + 0.33 * exp(-44.0 * y * y);
	stream *= smoothstep(0.08, 0.24, x) * (1.0 - smoothstep(0.0, 1.0, tail));
	float size = pearl.x;
	float falloff = dot(p, p) / (size * size);
	float aura = exp(-15.0 * falloff) + 0.14 * exp(-6.0 * falloff);
	aura *= 1.0 - 0.84 * smoothstep(0.16, 0.85, feed);
	vec3 tint = pow(palette(-tones.r), vec3(2.1));
	vec3 silk = pow(palette(-tones.r + 0.13 * tail + 0.33 * y), vec3(2.0));
	vec3 crown = vec3(0.0);
	if (pearl.w < 0.0) {
		tint = vec3(1.0, 0.07, 0.02);
		silk = tint * smoothstep(0.01, 0.24, -pearl.w) * 0.28;
	} else if (weight > 0.0) {
		float flare = smoothstep(0.0, 0.21, feed) * (1.0 - smoothstep(0.21, 0.63, feed));
		float angle = atan(p.y, p.x + 0.00001) + 1.42 * (TIME - 0.28 * feed);
		float sector = fract(angle / TAU) * (weight > 0.75 ? 3.0 : 2.0);
		float hue = sector < 1.0 ? tones.r : (sector < 2.0 ? tones.g : tones.b);
		float u = fract(sector);
		float band = sin(PI * u);
		float radius = size * (0.272 + 0.049 * u + flare * 0.064);
		float d = (length(p) - radius) / (0.021 + 0.015 * flare);
		crown = (0.055 + pow(palette(-hue), vec3(1.9))) * band * band * (1.75 + flare);
		crown *= exp(-d * d) + 0.24 * exp(-0.12 * d * d);
	}
	vec3 wet = vec3(0.0);
	if (feed > 0.0) {
		float gap = pearl.y;
		float u = clamp(-p.x / max(gap, 0.01), 0.0, 1.0);
		float pinch = sin(PI * u);
		float neck = smoothstep(0.0, 0.16, feed) * (1.0 - smoothstep(0.73, 0.97, feed));
		float width_at_u = mix(0.22 * size, 0.29, u) * (1.0 - 0.69 * pinch);
		float flow = sin(14.0 * u - 29.0 * feed) * pinch;
		float skin = abs(y + 0.023 * flow) - width_at_u - 0.013 * flow;
		float rim = exp(-abs(skin) * 48.0);
		float current = exp(-abs(y) * 20.0);
		wet = neck * smoothstep(0.0, 0.36, pinch) * ((silk + 0.22) * rim * 1.9
			+ tint * (0.68 * exp(-max(skin, 0.0) * 12.0) + current * (1.5 + flow)));
		crown *= 1.0 - smoothstep(0.02, 0.32, feed);
		stream *= 1.0 - smoothstep(0.2, 0.72, feed);
	}
	return (tint * aura + silk * stream * 0.82 + crown + wet) * (0.42 + 0.7 * focus);
}

void fragment() {
	ALBEDO = (pearl.w >= 1.0 ? spray(pearl.w - 1.0) : wake()) * pearl.z;
}
