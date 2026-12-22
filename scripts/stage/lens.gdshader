shader_type canvas_item;
render_mode unshaded, blend_disabled;

#include "res://scripts/stage/stage_orbs.gdshaderinc"

uniform sampler2D history : filter_linear, repeat_disable;
uniform bool has_history = false;
uniform vec4 echoes[2];
uniform float feedback = 0.43;
uniform float lens_scale = 1.0;
uniform float star_scale = 1.0;

vec3 cell_hash(vec2 cell) {
	vec3 p = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.xxy + p.yzz) * p.zyx);
}

#include "res://scripts/world/sky/instruments.gdshaderinc"
#include "res://scripts/stage/hyperspace.gdshaderinc"
#include "res://scripts/stage/recoil.gdshaderinc"

float stars(vec2 uv, float cells, float resolution) {
	vec2 grid = uv * cells;
	vec3 mark = cell_hash(floor(grid));
	vec2 from_star = fract(grid) - mix(vec2(0.12), vec2(0.88), mark.xy);
	float pixels = length(from_star) * resolution / cells;
	return (1.0 - smoothstep(0.26, 1.44, pixels)) * smoothstep(0.91, 1.0, mark.z);
}

void fragment() {
	vec2 stretch = vec2(aspect, 1.0);
	bool keep_notes_sharp = race_speed >= 0.0;
	vec2 displacement = vec2(0.0);
	vec2 starlens = vec2(0.0);
	vec2 split = vec2(0.0);
	vec2 smear = vec2(0.0);
	float ghost_weight = 0.0;
	float trail_weight = 0.0;
	int echo = 0;
	float count = 0.0;
	float space = 0.0;
	vec2 offset = vec2(0.0);
	for (int i = 0; i < 2; i++) {
		vec4 orb = orbs[i];
		if (orb.z <= 0.0) { continue; }
		count += 1.0;
		space += effects[i].y;
		offset += orb.xy - 0.5;
		vec2 radial = (UV - orb.xy) * stretch / orb.z;
		float r = length(radial);
		vec2 outward = radial / (max(r, 0.001) * stretch);
		float bending = orb.w * lens_scale;
		starlens += outward * bending * orb.z * (0.75 * r / (0.60 + r * r)) * (1.0 - smoothstep(2.0, 4.0, r));
		if (keep_notes_sharp) { bending *= 0.56; }
		float band = smoothstep(0.62, 0.94, r) * (1.0 - smoothstep(1.08, 1.56, r));
		vec2 orbital = vec2(-outward.y / aspect, outward.x * aspect);
		float ripple = sin(14.0 * r - clock * 4.9 + 9.0 * radial.y - 3.0 * radial.x);
		float trip = effects[i].x;
		float energy = smoothstep(0.55, 1.0, effects[i].z);
		displacement += bending * band * (outward * (0.0054 + 0.0036 * ripple) + 0.0016 * orbital);
		split += outward * bending * band * (0.0019 + 0.0030 * trip);
		if (keep_notes_sharp) { continue; }
		smear += outward * echoes[i].w * (0.0027 * band + 0.021 * energy * orb_influence(r));
		trail_weight = max(trail_weight, trip * orb_influence(r));
		float weight = echoes[i].z * smoothstep(0.50, 0.80, r) * orb_influence(r);
		if (weight > ghost_weight) {
			ghost_weight = weight;
			echo = i;
		}
	}
	if (surge > 0.002) {
		vec2 v = (UV - orbs[0].xy) * stretch;
		float radius = length(v);
		float brim = smoothstep(0.29, 0.84, radius);
		float wave = 0.6 + 0.4 * cos(18.0 * radius - 10.0 * clock);
		split += surge * brim * (0.005 + 0.01 * wave) * v / stretch;
		displacement += surge * brim * (-0.036 * v + 0.028 * vec2(-v.y, v.x) * wave) / stretch;
	}
	float exposure = 1.0;
	vec3 spark = vec3(0.0);
	if (race_speed >= 0.0 && any(lessThan(response, vec3(1.0)))) {
		spark = recoil(UV, displacement, split, exposure);
	}
	vec2 p = UV + displacement;
	vec3 light = texture(world, p).rgb;
	if (dot(split, split) > 0.000000002) {
		light.r = texture(world, p + split).r;
		light.b = texture(world, p - split).b;
	}
	if (dot(smear, smear) > 0.000000002) {
		light = mix(light, texture(world, p + smear).rgb, 0.22);
	}
	if (race_speed >= 0.0) {
		vec3 scenery = etched_course(p);
		light += scenery * (1.0 - smoothstep(0.035, 0.85, brightest(light)));
	}
	float bright = brightest(light);
	if (ghost_weight > 0.001) {
		vec3 shifted = texture(world, p - echoes[echo].xy).rgb;
		float edge = brightest(shifted) - bright;
		float silhouette = smoothstep(0.08, 0.52, edge) * (1.0 - smoothstep(0.11, 0.44, bright));
		vec3 tint = mix(shifted / max(brightest(shifted), 0.001), shifted.brg, 0.38);
		light += tint * silhouette * ghost_weight * 0.76;
	}
	if (has_history && trail_weight > 0.0) {
		vec3 older = texture(history, p).rgb;
		vec3 trace = max(older - light - vec3(0.035), vec3(0.0));
		light += trace * feedback * trail_weight * (1.0 - smoothstep(0.12, 0.62, bright));
	}
	space *= star_scale / max(count, 1.0);
	if (song_trip >= 0.0) {
		vec2 center = 0.5 + 0.44 * offset / max(count, 1.0);
		if (race_speed >= 0.0) { center = horizon; }
		light = hyperspace(UV, starlens, light, space, center);
	} else if (space > 0.0) {
		float resolution = float(textureSize(world, 0).y);
		vec2 far_side = (UV + starlens * 0.68) * stretch + clock * vec2(0.0009, 0.0004);
		vec2 near_side = (UV + starlens) * stretch + clock * vec2(0.003, -0.0015) + vec2(8.2, 3.0);
		float dust = 0.45 * stars(far_side, 23.0, resolution) + 0.90 * stars(near_side, 13.0, resolution);
		vec3 mist = vec3(0.0);
		if (orbs[1].z == 0.0) {
			vec2 d = (UV + starlens - orbs[0].xy) * stretch;
			mist = vapor(d, 0.44, 0.06 * clock);
			dust += 0.68 * stars(far_side, 64.0, resolution);
		}
		light += (mist + vec3(0.64, 0.75, 0.98) * min(space, 1.0) * dust) * (1.0 - smoothstep(0.0, 0.16, bright));
	}
	COLOR = vec4(light * exposure + spark, 1.0);
}
