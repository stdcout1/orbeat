shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, shadows_disabled;

#include "res://scripts/orb/cloud.gdshaderinc"

uniform float charge;
uniform float release;

void vertex() {
	float radius = length(MODELVIEW_MATRIX[0].xyz);
	MODELVIEW_MATRIX = mat4(vec4(radius, 0, 0, 0), vec4(0, radius, 0, 0),
		vec4(0, 0, radius, 0), MODELVIEW_MATRIX[3]);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float flow = sin(6.0 * p.x - 4.0 * release + sin(8.0 * p.y + 3.0 * release));
	float eddy = sin(7.0 * p.y + 2.4 * flow + 6.0 * release);
	float front = r - 0.51 - 0.09 * flow - 0.05 * eddy;
	float veil = exp(-front * front * 34.0) * (0.17 + 0.12 * eddy);
	ALBEDO = orb_palette(0.21 + 0.35 * flow) * veil * charge;
}
