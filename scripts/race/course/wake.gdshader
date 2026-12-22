shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, shadows_disabled, depth_draw_never;

uniform float tone;
uniform float drift;

float filament(float offset, float width) {
	float footprint = width + fwidth(offset);
	return exp(-abs(offset) / footprint) * width / footprint;
}

float spray(vec2 p) {
	vec3 cell = fract(floor(p).xyx * vec3(0.1031, 0.1030, 0.0973));
	cell += dot(cell, cell.yzx + 33.33);
	vec3 seed = fract((cell.xxy + cell.yzz) * cell.zyx);
	vec2 d = fract(p) - (0.30 + 0.4 * seed.xy);
	d.y += d.x * (1.2 * seed.y - 0.6 + 0.8 * d.x);
	float stroke = exp(-d.x * d.x * (64.0 + 100.0 * seed.z));
	return stroke * filament(d.y, 0.041) * seed.z * seed.z;
}

void fragment() {
	float along = UV.x + drift;
	float swell = sin(2.6 * along + 0.74 * sin(along * 4.1));
	float v = UV.y + 0.32 * swell + 0.13 * cos(5.4 * along);
	float eddy = sin(7.6 * along + 4.7 * v) + 0.45 * cos(15.2 * along + 8.0 * v);
	float crest = v + 0.063 * eddy;
	float light = 0.5 + 0.5 * sin(4.6 * along + 1.3 * eddy);
	float wash = exp(-abs(crest) * 4.4) * (0.025 + 0.16 * light * light);
	float foam = filament(crest, 0.015) * (0.05 + 0.60 * light * light);
	foam += filament(crest - 0.15 + 0.11 * swell, 0.009) * (1.0 - light) * 0.30;
	foam += spray(vec2(6.2 * along, 4.5 * crest)) * (0.42 + 1.4 * light);
	float color = 0.5 + 0.5 * cos(2.1 * along + 1.7 * v + TAU * tone);
	vec3 dye = mix(vec3(0.14, 0.51, 0.65), vec3(0.54, 0.15, 0.46), color);
	float depth = -VERTEX.z;
	float fade = smoothstep(4.0, 14.0, depth) * (1.0 - smoothstep(120.0, 182.0, depth));
	fade *= 1.0 - smoothstep(0.61, 1.0, abs(UV.y));
	vec3 glow = (dye * wash + (dye + 0.22) * foam) * fade;
	ALBEDO = OUTPUT_IS_SRGB ? sqrt(glow) : glow;
	ALPHA = 1.0;
}
