shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled;

#include "res://scripts/orb/cloud.gdshaderinc"

// Fine glittering motes drifting off the cloud's edge, each its own hue in the cycle.
uniform float amount = 0.72;
varying float pick;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX
		* mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
		vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0));
	pick = fract(float(INSTANCE_ID) * 0.6180339);
}

void fragment() {
	float d = length(UV - 0.5) * 2.0;
	float mote = exp(-d * d * 9.0) + 0.15 * exp(-d * d * 2.0);
	vec3 ink = pow(orb_palette(cloud_hue(0.0) + 0.55 * pick), vec3(1.4));
	ALBEDO = ink * mote * COLOR.a * (2.2 + 3.0 * pick * pick) * amount * radiant();
}
