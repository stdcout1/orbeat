shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled;

#include "res://scripts/orb/cloud.gdshaderinc"

uniform float brightness : hint_range(0.0, 4.0) = 1.0;
uniform float judge : hint_range(0.0, 1.0) = 0.0;
uniform float iridescence : hint_range(0.0, 1.0) = 0.08;

varying vec4 flight;
varying float depth;
varying float across;

void vertex() {
	flight = INSTANCE_CUSTOM;
	depth = -VERTEX.y / max(flight.w, 0.001);
	vec3 eye = -MODELVIEW_MATRIX[3].xyz;
	vec3 right = cross(MODELVIEW_MATRIX[1].xyz, eye);
	right /= max(length(right), 0.0001);
	across = dot(right, mat3(MODELVIEW_MATRIX) * VERTEX) / max(length(VERTEX.xz), 0.001);
}

void fragment() {
	float near = max(flight.y, judge);
	float fresnel = 1.0 - clamp(dot(VIEW, NORMAL), 0.0, 1.0);
	float side = clamp(across, -1.0, 1.0);
	float rim = smoothstep(0.65, 0.97, abs(side));
	float light = dot(NORMAL, normalize(vec3(-0.4, 0.7, 0.5)));
	float fire = 1.0 - smoothstep(0.0, 0.28, depth);
	float vein = exp(-side * side * 44.0) * (1.0 - smoothstep(0.44, 1.0, depth));
	float hue = flight.x + 0.065 * light + 0.03 * near;
	hue += iridescence * (0.63 * depth + 0.26 * side + 0.12 * sin(11.0 * depth + light * 4.0));
	float glint = depth + 0.19 * light - 0.63;
	vec3 crystal = pow(palette(hue), vec3(3.6)) * (0.11 + 1.1 * light * light);
	crystal += pow(palette(hue + 0.08), vec3(2.5)) * exp(-120.0 * glint * glint) * 0.56;
	vec3 fringe = pow(palette(hue + side * (0.1 + 0.37 * rim)), vec3(3.0));
	crystal += fringe * (rim * 0.75 + fresnel * fresnel * 0.55);
	crystal += (0.11 + palette(hue - 0.04)) * (vein * 0.4 + fire * 2.4);
	crystal += vec3(0.9, 0.97, 1.0) * (fire * fire + pow(max(light, 0.0), 16.0));
	ALBEDO = crystal * brightness * (1.0 + 0.45 * near) * flight.z;
}
