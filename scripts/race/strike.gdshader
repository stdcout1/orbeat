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
	float a = atan(p.y, p.x + 0.00001);
	float angle = 2.0 * a + 2.6 * TIME - 2.0 * release + 3.0 * r;
	float curl = sin(angle + 0.47 * sin(7.0 * a + 2.0 * release));
	float crest = r - 0.69 - 0.068 * curl;
	float fringe = exp(-crest * crest * 680.0) + 0.31 * exp(-crest * crest * 71.0);
	float sweep = 0.51 + 0.49 * sin(angle + 1.4);
	vec3 tint = pow(orb_palette(0.18 + 0.42 * curl), vec3(1.6));
	ALBEDO = tint * fringe * sweep * charge * 1.14;
}
