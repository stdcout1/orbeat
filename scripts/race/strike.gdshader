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
	float r2 = dot(p, p);
	float a = atan(p.y, p.x + 0.00001);
	float fold = sin(5.0 * a + 5.0 * r2 - 2.0 * release + sin(7.0 * a));
	float mist = exp(-r2 * (9.0 + 3.0 * fold));
	float flash = exp(-r2 * 36.0) + 0.67 * exp(-abs(p.y) * 39.0 - p.x * p.x * 6.0);
	vec3 tint = pow(orb_palette(0.21 + 0.35 * fold), vec3(1.6));
	ALBEDO = (tint * mist * 0.78 + (tint + 0.49) * flash * (1.0 - release)) * charge;
}
