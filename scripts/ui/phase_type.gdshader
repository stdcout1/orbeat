shader_type canvas_item;
render_mode unshaded;

uniform float seconds;
uniform float rush;
uniform float pulse;
uniform vec2 focus;

varying vec4 ink;
varying vec2 at;

void vertex() {
	ink = COLOR;
	at = VERTEX;
}

void fragment() {
	vec2 cell = fract(UV * vec2(10.0, 3.0));
	float height = cell.y * 1.4 - 0.2;
	float tide = seconds * 2.4 + 0.013 * at.x;
	float bend = 0.015 * sin(tide + height * 4.0);
	float radial = (at.x - focus.x) * sign(focus.y - at.y);
	float pull = clamp(radial * 0.0013, -0.14, 0.14) * (height - 0.5);
	float arc = clamp((at.x - 640.0) / 90.0, -1.0, 1.0);
	float bow = (arc * arc * 0.12 - 0.036) * step(at.y, focus.y);
	vec2 uv = UV + rush * vec2((bend + pull) / 10.0, bow / 4.2);
	float d = (texture(TEXTURE, uv).a - 0.5) * 32.0;
	float aa = max(0.55, fwidth(d) * 0.55);
	float body = smoothstep(-aa, aa, d);
	float wave = 0.8 * sin(tide + 5.0 * height) + 0.32 * cos(3.0 * tide - 12.0 * height);
	float film = 9.0 * height + 1.1 * wave + 0.38 * d + 0.017 * at.x;
	vec3 opal = 0.73 + 0.27 * cos(film + vec3(0.3, 2.4, 4.6));
	float edge = 1.0 - smoothstep(0.0, 3.4, abs(d - 2.2));
	float shine = 0.5 + 0.5 * cos(2.0 * film + tide);
	vec3 pearl = mix(vec3(1.0, 0.98, 0.92), opal, (0.08 + 0.41 * rush) * (0.7 + 0.3 * wave));
	pearl = mix(pearl, opal * (0.62 + 0.52 * shine), edge * (0.25 + 0.5 * rush));
	pearl += vec3(0.36 * exp(-abs(d)) + 0.10 * pulse + 0.1 * shine);
	float halo = pow(max(0.0, 1.0 + min(d, 0.0) / 15.0), 2.0);
	vec3 glow = opal * (0.07 + 0.12 * rush + pulse * 0.21);
	float border = smoothstep(-3.6 - aa, -3.6 + aa, d);
	vec3 shade = mix(glow, vec3(0.025, 0.015, 0.060), 0.84 * border);
	COLOR = vec4(mix(shade, pearl, body) * ink.rgb, ink.a * mix(max(halo * 0.8, border * 0.83), 1.0, body));
}
