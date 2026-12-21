shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

#include "res://scripts/orb/cloud.gdshaderinc"

varying vec4 flight;

void vertex() {
	flight = INSTANCE_CUSTOM;
	VERTEX.xy = vec2((UV.x - 0.5) * 1.36, 0.54 - UV.y * (4.8 + flight.y));
}

float motes(vec2 p) {
	vec2 id = floor(p);
	vec3 random = fract(sin(id.x * vec3(9.8, 5.1, 7.1) + id.y * vec3(4.1, 5.5, 8.9)) * 817.0);
	vec2 d = fract(p) - mix(vec2(0.25), vec2(0.75), random.xy);
	return exp(-dot(d, d) * 155.0) * smoothstep(0.64, 0.94, random.z);
}

void fragment() {
	float x = UV.x * 2.0 - 1.0;
	float d = UV.y * (4.8 + flight.y) - 0.54;
	float tip = exp(-31.0 * (x * x + d * d));
	float t = max(0.0, d - flight.w * 0.68);
	float tail = smoothstep(0.0, 0.48, t) * (1.0 - smoothstep(0.34, 1.0, UV.y));
	float side = abs(x) - 0.21 - 0.09 * sin(t * 2.3 + flight.x * TAU);
	float wisps = exp(-640.0 * side * side) * (1.0 - smoothstep(0.0, 2.8, t));
	float dust = motes(vec2(x * 3.0, t * 2.4 - 7.0 * flight.y + flight.x * 36.0));
	float streak = exp(-155.0 * x * x) + 0.25 * exp(-11.0 * x * x) + 0.54 * wisps;
	vec3 tint = pow(palette(flight.x + 0.075 * t + 0.65 * x), vec3(2.6));
	vec3 halo = pow(palette(flight.x - 0.05), vec3(1.8));
	ALBEDO = (tint * (streak + dust) * tail + halo * tip * 1.35) * (0.72 + 0.84 * flight.y) * flight.z;
}
