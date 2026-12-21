shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

#include "res://scripts/race/gates/gate.gdshaderinc"

void fragment() {
	vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	vec3 ray = reflect(-VIEW, n);
	float glancing = 1.0 - abs(dot(n, VIEW));
	vec2 p = bank.xy + 0.38 * bank.z + 2.8 * ray.xy;
	float frost = haze(p * 1.25 + seed);
	float ice = haze(p * vec2(4.0, 7.5) + 2.6 * frost);
	float sheet = dot(p, vec2(0.43, 0.71)) + 2.6 * ray.z + 0.16 * seconds;
	float seam = abs(sin(sheet + 0.11 * frost + 0.044 * ice));
	float shine = exp(-7.0 * seam) + 1.6 * exp(-103.0 * seam);
	float fracture = abs(sin(2.1 * sheet + frost * 0.77 + ice * 0.16 + ray.x));
	float crest = exp(-278.0 * abs(UV.y - 0.40)) + 0.42 * exp(-290.0 * abs(UV.y - 0.8));
	float flare = smoothstep(0.15, 0.96, frost + ray.y * 0.46);
	vec3 tint = opal(3.14 + 0.7 * ray.y + seed + 0.16 * p.x + 0.65 * frost);
	vec3 pearl = mix(vec3(0.16, 0.93, 1.0), vec3(1.0, 0.54, 0.82), flare);
	vec3 color = vec3(0.005, 0.018, 0.048) + tint * (0.04 + 0.30 * ice * frost);
	color *= 0.26 + 0.74 * frost + 1.17 * glancing * glancing;
	color += mix(pearl, tint, 0.56) * shine * (0.12 + 0.49 * flare);
	color += pearl * crest * (0.38 + 3.3 * flare);
	color += opal(1.72 * sheet) * exp(-28.0 * fracture) * (0.12 + 0.85 * flare);
	float margin = max(0.0, UV.y);
	float lip = 0.72 * exp(-8.0 * margin) + 3.7 * exp(-57.0 * margin);
	color += lip * mix(vec3(0.48, 0.91, 1.0), tint, 0.44);
	color += glints(bank.xy) * (1.68 + 2.0 * shine);
	vec4 lit = expose(color, -VERTEX.z);
	ALBEDO = lit.rgb;
	ALPHA = lit.a;
}
