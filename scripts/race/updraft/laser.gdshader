shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

#include "res://scripts/race/gates/gate.gdshaderinc"

uniform float beat;

float line(float x, float width) {
	float blur = max(width, 0.56 * fwidth(x));
	return exp(-abs(x) / blur) * width / blur;
}

void fragment() {
	float x = UV.x;
	float y = UV.y;
	float z = UV2.y;
	float pulse = exp(-4.5 * fract(beat));
	float light = 0.5 + 0.5 * sin(2.8 * y - 6.3 * seconds + 0.38 * sin(8.0 * y));
	float cloud = haze(vec2(1.2 * x, 0.48 * y + 0.56 * seconds));
	float heat = haze(vec2(4.7 * x, 1.12 * y - 0.78 * seconds) + 2.3 * cloud);
	vec3 scarlet = mix(vec3(0.68, 0.007, 0.074), vec3(1.0, 0.072, 0.018), cloud);
	vec3 fire = mix(vec3(1.0, 0.18, 0.024), vec3(1.0, 0.64, 0.23), light);
	float rib = sin(x * 4.8);
	float loom = sin(x * 3.4 + 0.84 * abs(y) + 0.25 * sin(y + 2.1 * seconds));
	float cord = (0.31 + heat * 0.7) * (0.38 * exp(-5.0 * abs(rib)) + 1.95 * line(rib, 0.082));
	float veil = heat * (0.07 + 0.14 * cloud + 0.16 * line(loom, 0.09));
	vec3 color = scarlet * (0.024 + veil + cord) * (0.75 + 0.49 * pulse);
	color += scarlet * exp(-3.7 * x) * (0.78 + heat + light * 0.74);
	color += fire * (5.8 * line(x, 0.044) + 0.72 * line(x - 0.16, 0.019));
	float notch = x - abs(y) * 0.77;
	float arrow = line(notch - 0.19, 0.034) + 0.58 * line(notch - 0.43, 0.018);
	float tip = exp(-17.0 * abs(y) - 1.8 * x) * (0.29 + 0.85 * pulse);
	color += vec3(1.0, 0.78, 0.56) * (arrow * (1.0 - smoothstep(0.31, 0.53, abs(y))) + tip) * 3.5;
	color += glints(UV) * fire * 3.0;
	if (UV2.x > 0.5) {
		float rails = line(sin(PI * z * 5.0), 0.085);
		float edge = line(1.0 - z, 0.016) + line(z, 0.018);
		color = scarlet * (0.18 + 0.17 * cloud + 0.51 * rails) + fire * 4.7 * edge;
	}
	float fade = smoothstep(-2.35, -1.35, seconds) * (1.0 - smoothstep(0.094, 0.27, seconds));
	ALBEDO = color;
	ALPHA = fade * (0.82 + 0.18 * smoothstep(0.24, 0.75, color.r));
}
