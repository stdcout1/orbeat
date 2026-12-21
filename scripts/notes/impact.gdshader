shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

#include "res://scripts/orb/cloud.gdshaderinc"

varying vec4 burst;

void vertex() {
	burst = INSTANCE_CUSTOM;
	MODELVIEW_MATRIX = mat4(vec4(1,0,0,0), vec4(0,1,0,0), vec4(0,0,1,0), MODELVIEW_MATRIX[3]);
}

vec3 sparks(float angle, float radius, float age, float cells, float width) {
	float sector = angle * cells;
	float id = floor(sector);
	vec3 random = fract(sin((id + burst.z) * vec3(13.21, 46.7, 7.13)) * 1325.7);
	float side = (fract(sector) - 0.2 - 0.6 * random.x) * TAU * radius / cells;
	float distance = radius - (0.21 + 0.77 * random.y) * age;
	float span = (0.014 + 0.12 * random.z * random.z) * (1.0 - 0.87 * age);
	vec2 delta = vec2(side / width, distance / span);
	float streak = exp(-dot(delta, delta));
	vec3 tint = pow(palette(burst.x + random.z * 0.7), vec3(2.2));
	return (tint + 0.085) * streak * 2.15;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float radius = length(p);
	float angle = atan(p.y, p.x + 0.00001) / TAU + 0.5;
	float age = burst.y;
	float travel = 1.0 - (1.0 - age) * (1.0 - age);
	float edge = radius - 0.12 - 0.68 * travel;
	float width = max(fwidth(radius) * 0.8, 0.004);
	float wave = exp(-edge * edge / (width * width)) + 0.18 * exp(-edge * edge * 1600.0);
	vec3 shock = pow(palette(burst.x + angle + edge * 6.0 + travel), vec3(2.3));
	vec3 light = (shock + 0.04) * wave * (1.0 - smoothstep(0.02, 0.6, age));
	light += sparks(angle, radius, travel, 41.0, width);
	light += sparks(fract(angle + 0.25), radius, travel, 83.0, width * 0.63) * 0.6;
	ALBEDO = light * burst.w * (1.0 - smoothstep(0.1, 1.0, age));
}
