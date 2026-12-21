shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

#include "res://scripts/race/gates/gate.gdshaderinc"

void fragment() {
	float y = max(0.0, bank.y - 1.18);
	vec2 flow = vec2(bank.x - 0.46 * seconds, y) + seed * 4.5 + MODEL_MATRIX[0].x * 1.73;
	float gust = haze(flow * vec2(0.76, 1.6));
	float curl = haze(flow * vec2(1.75, 4.5) + vec2(1.0, 2.2) * gust + 0.3 * seconds);
	float eddy = haze(flow * vec2(4.6, 12.0) + 2.7 * curl + 1.8 * gust);
	float ash = haze(flow * vec2(12.0, 30.0) + 2.2 * eddy);
	float cloud = 0.32 * gust + 0.32 * curl + 0.24 * eddy + 0.12 * ash;
	float heat = 0.26 + smoothstep(0.24, 0.84, cloud);

	vec2 cliff = vec2(bank.x + 0.08 * bank.z, y + 0.38 * abs(bank.z));
	float rock = haze(cliff * vec2(1.24, 0.65) + seed);
	float strata = haze(cliff * vec2(5.7, 1.8) + 2.1 * rock);
	float grain = haze(cliff * vec2(24.0, 8.4) + 2.9 * strata + 1.7 * rock);
	vec3 normal = NORMAL * sign(dot(NORMAL, VIEW));
	vec3 light = normalize(mat3(VIEW_MATRIX * MODEL_MATRIX) * vec3(0.24, -1.0, 0.08));
	float slope = max(0.0, dot(normal, light));
	float fold = cliff.y * 0.55 + 1.36 * rock + 0.42 * strata + 0.13 * grain;
	float seam = abs(fract(fold) - 0.5);
	float filament = exp(-47.0 * seam) + 0.34 * exp(-12.0 * seam);
	vec3 ruby = mix(vec3(0.28, 0.023, 0.13), vec3(0.96, 0.13, 0.027), rock);
	vec3 gold = mix(vec3(1.0, 0.18, 0.017), vec3(1.0, 0.63, 0.24), curl);
	vec3 color = vec3(0.009, 0.003, 0.024);
	float sheen = pow(strata, 3.0) * (0.46 + grain) * (1.0 - dot(normal, VIEW));
	color += vec3(0.17, 0.085, 0.37) * sheen;
	color += ruby * (0.22 + 1.42 * slope * slope) * (filament + 0.19 * grain + 0.6 * sheen) * rock;
	color += vec3(1.0, 0.33, 0.11) * (0.18 + 0.67 * slope) * filament * strata * strata;
	float fire = exp(-3.1 * y) * (3.4 * cloud * heat + filament) + exp(-26.0 * y) * 2.8;
	color += gold * fire + vec3(0.84, 0.76, 0.37) * fire * fire * 0.14;
	color += vec3(1.0, 0.39, 0.18) * 4.0 * glints(bank.xy);
	color *= 1.0 - smoothstep(23.0, 38.0, abs(bank.x) + 1.7 * ash);
	vec4 lit = expose(color, -VERTEX.z);
	ALBEDO = lit.rgb;
	ALPHA = lit.a;
}
