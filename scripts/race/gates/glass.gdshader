shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

#include "res://scripts/race/gates/gate.gdshaderinc"

float filament(float d, float width) {
	float blur = max(width, fwidth(d) * 0.52);
	return exp(-abs(d) / blur) * width / blur;
}

void fragment() {
	float z = bank.z;
	float angle = mod(atan(-bank.x, bank.y), TAU);
	vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	n = faceforward(n, -VIEW, n);
	vec3 ray = refract(-VIEW, n, 0.69);
	vec3 mirror = reflect(-VIEW, n);
	vec2 p = bank.xy * 0.52 + ray.xy * 5.0 + mirror.xy + z * vec2(0.14, 0.32);
	float frost = haze(p + seed);
	float grain = haze(p * 3.1 + frost);
	float seam = abs(sin(dot(p, vec2(0.73, -0.51)) + 1.1 * frost + 0.24 * grain + 0.42 * seconds));
	float flare = smoothstep(0.21, 0.95, frost + mirror.y * 0.38);
	vec3 dye = opal(3.6 + 0.82 * ray.x + 0.61 * mirror.y + 0.62 * frost + seed * 0.6);
	vec3 ice = mix(vec3(0.055, 0.84, 1.0), vec3(0.85, 0.40, 1.0), flare);
	vec3 color = vec3(0.004, 0.009, 0.036) + dye * (0.009 + 0.27 * frost * grain);
	color += ice * (0.16 + flare) * (0.18 * exp(-5.0 * seam) + 0.82 * exp(-42.0 * seam));

	float sweep = 3.0 * angle + 0.12 * z - seed;
	float fan = 0.5 + 0.5 * cos(2.0 * angle - 0.49 * z + seed);
	float curl = 0.59 * z + angle + 0.84 * sin(sweep) + 0.96 * seconds;
	float arc = sin(curl);
	float split = sin(curl + 0.13 + 0.43 * fan);
	float ribbon = 0.36 * exp(-3.9 * abs(arc)) + 1.54 * filament(arc, 0.028);
	float light = (0.045 + 0.91 * fan) * smoothstep(0.25, 2.25, z);
	vec3 spectrum = opal(4.14 + 1.05 * sin(sweep + 0.18 * z) + 0.96 * split);
	float band = smoothstep(-0.03, 0.04, -arc * split);
	color += light * mix(ice, spectrum, 0.66) * (ribbon + band * (0.08 + 0.28 * grain));
	color += light * spectrum.brg * 0.87 * filament(split, 0.017);

	float spine = sin(PI * UV.x * 3.0);
	float ridge = sin(1.5 * angle + 0.45 * sin(0.17 * z + angle));
	float stream = sin(4.5 * angle + 0.48 * sin(sweep) + 0.057 * z);
	color += ice * (0.14 * exp(-10.0 * abs(ridge)) + 0.59 * filament(ridge, 0.013));
	color += dye * (0.36 * exp(-12.0 * abs(spine)) + 2.7 * filament(spine, 0.011));
	color += spectrum * (0.105 * exp(-6.0 * abs(stream)) + 0.64 * filament(stream, 0.014)) * (0.17 + flare);
	color *= 0.46 + 0.54 * smoothstep(0.6, 5.8, z);

	float rim = 3.0 * exp(-42.0 * abs(z)) + 0.42 * exp(-5.0 * abs(z));
	rim += 1.7 * exp(-730.0 * abs(UV.y));
	color += rim * mix(vec3(0.66, 0.98, 1.0), ice, 0.4);
	color += glints(bank.xy) * 1.5;
	vec4 lit = expose(color, -VERTEX.z);
	ALBEDO = lit.rgb;
	ALPHA = lit.a * (0.66 + 0.34 * smoothstep(0.24, 1.0, rim + ribbon * light + frost * grain));
}
