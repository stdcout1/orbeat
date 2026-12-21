shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

#include "res://scripts/race/gates/gate.gdshaderinc"

void fragment() {
	float root = max(length(bank.xy) - 1.30, 0.0);
	float v = UV.y;
	// MSAA can sample outside the narrow triangle at a petal tip.
	float edge = max(0.0, min(UV.x, 1.0 - UV.x));
	float facing = min(1.0, abs(dot(NORMAL, VIEW)));
	float silk = haze(1.78 * bank.xy + seed);
	float vein = UV.x * 13.0 + sin(7.0 * v) + 1.5 * silk;
	float strand = haze(vec2(vein, 3.2 * v) + seed);
	float sheen = haze(vec2(2.7 * vein + 2.6 * strand, 8.0 * v));
	float thread = pow(sheen, 4.0) * (1.42 - strand);
	float ripple = 0.5 + 0.5 * sin(6.0 * v + bank.z + 2.2 * silk + 0.22 * sin(3.6 * seconds));
	vec3 petal = mix(vec3(0.061, 0.024, 0.34), vec3(0.43, 0.023, 0.16), ripple);
	vec3 film = opal(4.68 + 0.60 * bank.z + 0.63 * silk + seed);
	vec3 color = vec3(0.007, 0.003, 0.027) + petal * (0.032 + 0.27 * strand * silk);
	color += film * (0.21 * pow(1.0 - facing, 3.0) + 0.24 * thread + 0.096 * strand * strand * strand);
	color += mix(petal, film, silk) * (1.26 * exp(-47.0 * edge) + 0.22 * exp(-9.0 * edge));
	vec3 iris = mix(vec3(1.0, 0.22, 0.29), vec3(0.97, 0.72, 0.21), silk);
	color += iris * (4.3 * exp(-24.0 * root) + 2.7 * exp(-4.5 * root) * (thread + strand * strand));
	color += glints(bank.xy) * 2.1;
	vec4 lit = expose(color, -VERTEX.z);
	ALBEDO = lit.rgb;
	ALPHA = lit.a;
}
