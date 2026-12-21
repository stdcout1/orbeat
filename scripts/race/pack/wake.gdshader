shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec3 tint : source_color;
uniform float light;
uniform float seconds;
uniform float pass;

void vertex() {
	float angle = UV.x * TAU;
	vec2 axis = vec2(cos(angle), sin(angle));
	float t = 2.0 * UV.y;
	if (t <= 1.0) {
		vec3 normal = vec3(axis * sin(t * PI), -cos(t * PI));
		float ripple = 0.014 * sin(3.0 * angle + 4.0 * seconds + 11.0 * t);
		VERTEX = normal * (0.315 + ripple * sin(t * PI));
		NORMAL = normal;
	} else {
		t -= 1.0;
		float radius = (0.38 + 0.27 * pass) * sin(PI * pow(t, 0.65));
		VERTEX = vec3(radius * axis, 0.315 + t * (2.1 + 2.7 * pass));
	}
}

void fragment() {
	float angle = UV.x * TAU;
	float t = 2.0 * UV.y;
	vec3 glow;
	if (t <= 1.0) {
		float face = abs(dot(normalize(NORMAL), VIEW));
		float edge = exp(-4.8 * face);
		float heart = pow(face, 12.0);
		float wave = sin(4.0 * angle + 8.0 * t - 3.0 * seconds);
		glow = tint * (0.13 + 0.06 * wave + 2.1 * edge + heart) + vec3(0.48 * heart * heart);
	} else {
		t -= 1.0;
		float thread = sin(1.5 * angle + 8.0 * t - 2.6 * seconds);
		float spark = 0.5 + 0.5 * sin(48.0 * t - 16.0 * seconds + 4.0 * angle);
		float ray = exp(-22.0 * abs(thread));
		glow = tint * (0.004 + ray * (0.38 + 1.2 * spark)) * (1.0 - t) * (0.55 + pass);
	}
	glow *= light;
	ALBEDO = glow;
	ALPHA = 1.0;
}
