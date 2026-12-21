uniform float seconds;
uniform float seed;
varying vec3 bank;

void vertex() {
	bank = VERTEX;
}

vec3 mark(vec2 cell) {
	vec3 p = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.xxy + p.yzz) * p.zyx);
}

float haze(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mark(i).x, mark(i + vec2(1, 0)).x, f.x),
		mix(mark(i + vec2(0, 1)).x, mark(i + vec2(1, 1)).x, f.x), f.y);
}

vec3 opal(float phase) {
	vec3 flame = 0.5 + 0.5 * cos(phase + vec3(0.0, 4.2, 2.1));
	return 0.038 + flame * flame;
}

float glints(vec2 p) {
	vec2 cell = p * 3.3;
	vec3 id = mark(floor(cell));
	vec2 d = abs(fract(cell) - mix(vec2(0.26), vec2(0.74), id.xy));
	float size = mix(110.0, 29.0, id.y);
	float burst = exp(-size * dot(d, d) - 65.0 * min(d.x, d.y));
	float pulse = 0.5 + 0.5 * sin(seconds * 4.6 + 37.0 * id.x);
	return burst * pulse * pulse * smoothstep(0.78, 1.0, id.z);
}

vec4 expose(vec3 light, float depth) {
	float fade = smoothstep(-7.0, -5.0, seconds) * (1.0 - smoothstep(0.09, 0.34, seconds));
	fade *= smoothstep(1.6, 4.0, depth);
	return vec4(OUTPUT_IS_SRGB ? sqrt(light) : light * fade, fade);
}
