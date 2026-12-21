shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled;

uniform float seconds;
uniform float front;
uniform float edge;
uniform vec2 center;

varying vec2 offset;

void vertex() {
	offset = VERTEX.xy;
}

void fragment() {
	float t = seconds * 2.6;
	float x = front * (center.x + offset.x) - edge;
	float y = center.y + offset.y;
	float billow = sin(3.0 * y + t) + 0.5 * sin(7.0 * y - 3.0 * t) + 0.22 * sin(19.0 * y + t);
	float width = max(0.026, 0.6 * fwidth(x));
	float line = exp(-abs(x) / width) + 0.45 * exp(-9.0 * abs(x));
	float ripple = 0.5 + 0.5 * cos(12.0 * x + 2.0 * billow + 5.0 * t);
	float flame = (0.3 + 0.4 * ripple) * exp(-3.0 * abs(x - 0.16 - 0.08 * billow));
	float rise = 0.42 + 0.58 * smoothstep(-1.2, -0.09, seconds);
	float heat = (line + flame + smoothstep(0.0, 0.3, x) * 0.046) * rise;
	heat *= 1.0 - smoothstep(7.0, 16.0, length(offset));
	vec3 fire = vec3(0.61, 0.045, 0.008) * heat + vec3(0.32, 0.18, 0.03) * heat * heat;
	fire *= smoothstep(-7.0, -5.0, seconds) * (1.0 - smoothstep(0.09, 0.3, seconds));
	ALBEDO = OUTPUT_IS_SRGB ? sqrt(fire) : fire;
	ALPHA = 1.0;
}
