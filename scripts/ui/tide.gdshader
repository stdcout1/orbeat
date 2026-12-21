shader_type canvas_item;
render_mode unshaded;

uniform sampler2D sky : hint_screen_texture, repeat_disable, filter_linear;

void fragment() {
	vec2 p = UV * vec2(1280.0, 720.0);
	float yr = (p.y - 305.0) / 400.0;
	float tilt = 1.1 * yr + sin(TIME * 0.47);
	float edge = 632.0 + 146.0 * yr * yr + 10.0 * sin(4.6 * yr + TIME * 0.32);
	float d = edge - p.x;
	float side = smoothstep(-1.0, 1.0, d);
	float glint = pow(0.5 + 0.5 * sin(9.0 * yr + 2.5 * tilt), 3.0);
	float fade = exp(-abs(d) * 0.024);
	vec2 normal = vec2(1.0, -0.85 * yr);
	vec3 reflected = texture(sky, SCREEN_UV + normal * (0.034 + 0.16 * fade)).rgb;
	vec3 pearl = mix(vec3(0.52, 1.0, 0.84), vec3(0.88, 0.54, 1), 0.5 + 0.5 * cos(5.0 * tilt));
	float film = exp(-abs(d) * 0.85) + exp(-abs(d - 7.0 - 5.0 * sin(tilt * 4.0)) * 1.6) * 0.44;
	vec3 body = vec3(0.018, 0.026, 0.069) + vec3(0.084, 0.085, 0.18) * clamp(p.x / 920.0, 0., 1.);
	body += reflected * (0.16 + 0.52 * fade);
	body += pearl * (0.024 * cos(tilt) + 0.07 * fade);
	vec3 light = mix(texture(sky, SCREEN_UV).rgb, body, side * 0.78);
	light += pearl * (0.19 + 0.78 * glint) * (film + 0.21 * fade);
	COLOR = vec4(light, 1.0);
}
