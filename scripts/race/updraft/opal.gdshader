shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

#include "res://scripts/race/gates/gate.gdshaderinc"

uniform float intensity;
uniform float span;
uniform vec3 stations;
uniform float beat;

float fibre(float x, float width) {
	float footprint = max(width, fwidth(x) * 0.55);
	return exp(-abs(x) / footprint) * width / footprint;
}

void fragment() {
	float depth = -VERTEX.z;
	float angle = TAU * UV.x;
	float z = UV.y;
	float edge = min(z, span - z);
	float pulse = exp(-4.8 * fract(beat));
	vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	n = faceforward(n, -VIEW, n);
	vec3 mirror = reflect(-VIEW, n);
	vec3 ray = refract(-VIEW, n, 0.69);
	vec2 p = vec2(4.0 * cos(angle) + 0.096 * z, 5.0 * sin(angle) - 0.11 * z);
	p += 2.1 * ray.xy + 0.74 * mirror.xy;
	float frost = haze(p);
	float grain = haze(3.7 * p + frost * 1.7);
	float seam = sin(dot(p, vec2(0.95, -0.46)) + 1.4 * frost + 0.28 * grain + 0.48 * seconds);
	float flare = smoothstep(0.18, 0.96, frost + mirror.y * 0.38);
	float dawn = smoothstep(0.74, 1.0, z / span);
	vec3 ice = mix(vec3(0.052, 0.83, 1.0), vec3(0.68, 0.29, 1.0), flare);
	ice = mix(ice, vec3(1.0, 0.59, 0.23), dawn * flare * intensity);
	vec3 dye = opal(3.6 + 0.86 * ray.x + 0.61 * mirror.y + 0.64 * frost + 0.55 * intensity);
	vec3 color = vec3(0.003, 0.008, 0.032) + dye * (0.017 + 0.29 * frost * grain);
	color += ice * (0.12 + flare) * (0.14 * exp(-5.0 * abs(seam)) + 0.72 * fibre(seam, 0.025));

	float sweep = 3.0 * angle + 0.075 * z + 0.27 * seconds;
	float light = 0.5 + 0.5 * cos(2.0 * angle - 0.21 * z + 0.64 * seconds);
	float arc = 2.0 * angle + 0.14 * z + 0.9 * sin(sweep) - 0.39 * seconds;
	float turn = sin(arc);
	float split = sin(arc + 0.11 + 0.48 * light);
	vec3 spectrum = opal(4.14 + 1.46 * cos(sweep + 0.06 * z) + 0.85 * split);
	float bow = 0.26 * exp(-4.5 * abs(turn)) + 1.45 * fibre(turn, 0.022);
	float ribbon = smoothstep(-0.01, 0.04, -turn * split);
	color += (0.08 + light) * mix(ice, spectrum, 0.75) * (bow + ribbon * (0.055 + 0.17 * grain));
	color += light * spectrum.brg * 0.94 * fibre(split, 0.012);

	float joint = sin(PI * UV2.y);
	float vein = sin(7.0 * angle + 0.46 * sin(sweep) + 0.041 * z);
	float flow = sin(4.0 * angle + 0.7 * cos(0.12 * z - angle) - 0.03 * z);
	color += ice * (0.17 * exp(-12.0 * abs(joint)) + 2.8 * fibre(joint, 0.012));
	color += spectrum * flare * (0.10 * exp(-7.0 * abs(vein)) + 0.69 * fibre(vein, 0.015));
	color += dye * (0.14 + light) * (0.18 * exp(-8.0 * abs(flow)) + 0.81 * fibre(flow, 0.019));

	float rib = sin(0.5 * PI * UV2.x);
	float step_light = 0.33 + 0.46 * pulse + 0.9 * light;
	color += mix(ice, dye, 0.56) * step_light * (0.16 * exp(-12.0 * abs(rib)) + 1.72 * fibre(rib, 0.009));
	color += glints(vec2(angle * 6.0, z)) * 1.3;
	float rim = 5.8 * fibre(edge, 0.078) + 0.74 * exp(-2.8 * edge);
	rim += 1.86 * fibre(edge - 0.6, 0.043) + 0.64 * fibre(edge - 1.8, 0.026);
	vec3 border = mix(vec3(0.7, 0.98, 1.0), ice, 0.56);
	color += rim * mix(border, vec3(1.0, 0.6, 0.22), dawn * intensity);

	vec3 spacing = abs(stations - z);
	float dz = min(min(spacing.x, spacing.y), spacing.z);
	float wake = 1.0 - smoothstep(0.0, 7.4, dz);
	float halo = fibre(dz - 2.16, 0.084) + 0.36 * fibre(dz - 2.61, 0.041);
	float caustic = (0.12 + grain) * (0.14 + 0.75 * flare) * wake;
	vec3 reflected = mix(vec3(0.86, 0.012, 0.076), vec3(1.0, 0.37, 0.083), grain);
	color += reflected * (caustic + 2.8 * halo) * (0.68 + 0.31 * pulse) * smoothstep(2.5, 12.0, depth);
	float fade = smoothstep(2.4, 7.0, depth) * (1.0 - smoothstep(42.0, 118.0, depth));
	color *= 0.87 + 0.23 * pulse;
	ALBEDO = color;
	ALPHA = fade * (0.68 + 0.32 * smoothstep(0.18, 0.78, rim + bow * light + frost * grain));
}
