shader_type spatial;
render_mode unshaded, blend_add, shadows_disabled, depth_draw_never;

uniform float side;
uniform float seconds;
varying vec3 eye;
varying vec3 shell;

void vertex() {
	VERTEX *= 1.32;
	shell = VERTEX;
	eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

float seed(vec2 p) {
	vec3 k = fract(p.xyx * vec3(0.1231, 0.1130, 0.0973));
	k += dot(k, k.yzx + 33.33);
	return fract((k.x + k.y) * k.z);
}

float chalk(vec2 p) {
	vec2 f = fract(p);
	f *= f * (3.0 - 2.0 * f);
	vec2 i = floor(p);
	return mix(mix(seed(i), seed(i + vec2(1.0, 0.0)), f.x),
		mix(seed(i + vec2(0.0, 1.0)), seed(i + 1.0), f.x), f.y);
}

void fragment() {
	vec3 ray = normalize(shell - eye);
	vec3 d = eye - dot(eye, ray) * ray;
	float r = length(d);
	vec2 arc = vec2(-side * d.x + 0.42 * d.z, d.y);
	float puff = chalk(arc * 5.8 + seconds * 0.26);
	float drift = chalk(18.0 * arc - 2.6 * puff + 0.53 * seconds);
	float wind = abs(r - 1.0 + (drift - 0.5) * 0.13 + (puff - 0.5) * 0.076);
	float fine = chalk(68.0 * arc + 4.1 * drift);
	float speck = seed(floor(155.0 * arc + drift * 4.1));
	float sand = pow(speck, 8.0) * (0.17 + 1.74 * fine * fine);
	float edge = (0.048 + 0.4 * drift * fine + sand) * exp(-11.0 * wind);
	edge += 0.16 * exp(-25.0 * wind) * (0.35 + puff);
	edge *= smoothstep(0.75, 0.98, r) * (1.0 - smoothstep(1.15, 1.31, r));
	vec3 dye = side < 0.0 ? vec3(0.23,0.84,1.0) : vec3(1.0,0.38,0.23);
	dye = mix(dye, vec3(0.66,0.18,1.0), 0.68 * puff);
	vec3 light = (dye + 0.18 * fine) * edge * smoothstep(-7.0, -5.0, seconds)
		* (1.0 - smoothstep(0.09, 0.49, seconds));
	ALBEDO = OUTPUT_IS_SRGB ? sqrt(max(light, vec3(0.0))) : light;
	ALPHA = 1.0;
}
