shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, shadows_disabled, depth_draw_never;

uniform float rush;
uniform float tone;
uniform float drift;

vec2 speck(vec2 cell) {
	vec3 p = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.xx + p.yz) * p.zy);
}

void fragment() {
	float along = UV.x + drift;
	float v = UV.y + 0.25*sin(2.6*along) + 0.105*sin(5.4*along);
	float crosswind = v + 0.054*sin(3.1*along + 6.0*v);
	float stratum = crosswind * 9.0;
	float fw = max(0.01, fwidth(stratum));
	float x = abs(fract(stratum + 0.5) - 0.5);
	float wave = (0.54 + 0.46 * sin(along*2.3+stratum)) * exp(-abs(crosswind)*4.9);
	float vein = exp(-x / fw) / (1.0 + 6.0*fw);
	float glimmer = pow(0.5 + 0.5*sin(34.0*crosswind + along*2.0), 3.0);
	float light = wave*(0.035+0.30*vein+0.18*glimmer);
	vec2 dust = vec2(19.0*along, 29.0*crosswind);
	vec2 seed = speck(floor(dust));
	vec2 d = fract(dust) - (0.22 + 0.56*seed);
	d.x *= 1.0 - 0.70*rush;
	float width = max(0.026, 0.55*fwidth(dust.y));
	float spark = exp(-dot(d,d)/(width*width)) * 0.04/width * seed.x*seed.x;
	vec3 color = mix(vec3(0.12,0.38,0.85),vec3(0.68,0.13,0.38),0.5+0.5*sin(3.8*crosswind+tone*7.0+along));
	float depth = -VERTEX.z;
	float alpha = smoothstep(3.0,14.0,depth)*(1.0-smoothstep(32.0,120.0,depth));
	alpha *= 1.0 - smoothstep(0.48,1.0,abs(UV.y));
	color = (color * light + (color + 0.45)*spark) * alpha * (0.55+0.65*rush);
	ALBEDO = OUTPUT_IS_SRGB ? sqrt(color) : color;
	ALPHA = 1.0;
}
