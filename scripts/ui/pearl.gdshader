shader_type canvas_item;
render_mode unshaded;

void fragment() {
	vec2 uv = UV;
	uv.y += 0.014 * sin(6.0 * uv.x + TIME) + 0.008 * cos(11.0 * uv.x - TIME);
	float mask = texture(TEXTURE, uv).a;
	vec2 slope = vec2(texture(TEXTURE, uv - vec2(0.003, 0)).a, texture(TEXTURE, uv - vec2(0, 0.013)).a);
	float shine = cos(5.2 * uv.y + 0.68 * sin(8.0 * uv.x + TIME));
	vec3 glass = mix(vec3(0.46, 0.89, 0.89), vec3(0.93, 0.87, 1), 0.5 + 0.5 * sin(9.0 * uv.x - TIME * 0.38));
	vec3 ink = mix(glass, vec3(1, 0.98, 0.87), 0.55 + 0.44 * shine);
	COLOR = vec4(ink + vec3(0.16, 0.09, 0.10) * (2.0 - slope.x - slope.y), mask);
}
