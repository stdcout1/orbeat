shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec3 tint : source_color;
uniform float light;
uniform float seconds;
uniform float pass;

void vertex() {
	MODELVIEW_MATRIX[0] = vec4(1.0, 0.0, 0.0, 0.0);
	MODELVIEW_MATRIX[1] = vec4(0.0, 1.0, 0.0, 0.0);
	MODELVIEW_MATRIX[2] = vec4(0.0, 0.0, 1.0, 0.0);
}

void fragment() {
	vec2 p = (UV - 0.5) * vec2(5.6, 2.8);
	float beat = 3.4 * seconds + dot(tint, vec3(2.0, 3.0, 4.0));
	float r = length(p);
	float aa = max(0.001, fwidth(r));
	float shell = 1.0 - smoothstep(1.0 - aa, 1.0 + aa, r);
	float edge = exp(-9.0 * abs(r - 0.92));
	float curve = p.y - 0.15 * p.x * p.x;
	float mask = length(vec2(0.4 * max(0.0, abs(p.x) - 0.36), 0.52 * (curve + 0.12)));
	float visor = 1.0 - smoothstep(0.2 - aa, 0.2 + aa, mask);
	float streak = p.x + 0.43 * p.y + 0.17 * sin(beat);
	float sheen = exp(-15.0 * abs(streak + 0.35)) + 0.6 * exp(-26.0 * abs(streak + 0.13));
	vec3 ice = tint + vec3(0.32);
	vec3 dome = tint * (0.38 - 0.27 * p.y) + ice * (1.18 * edge + 0.28 * max(0.0, -p.y));
	dome = mix(dome, 0.048 * tint + ice * (0.09 + 0.48 * sheen), visor);

	float t = clamp((abs(p.x) - 0.65) / (1.75 + 0.32 * pass), 0.0, 1.0);
	float y = p.y + 0.42 * t * t + 0.19 * t * sin(beat - 3.0 * t);
	float width = 0.28 * (1.0 - t);
	float feather = min(abs(y + 0.21) - width, abs(y - 0.32 + t * 0.3) - 0.16 + 0.23 * t);
	float wing = (1.0 - smoothstep(-aa, aa, feather)) * (1.0 - smoothstep(0.85, 1.0, t));
	float glint = exp(-9.0 * abs(y + width + 0.21));
	vec3 plume = tint * (0.28 + t) + ice * glint;
	float aura = exp(-7.0 * abs(r - 1.0));
	ALBEDO = mix(mix(tint, plume, wing), dome, shell);
	ALPHA = max(max(wing * 0.43, shell * 0.84), aura * 0.30) * light;
}
