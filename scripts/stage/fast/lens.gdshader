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

varying vec3 sky_ray;
varying float tail;
varying float glow;

void vertex() {
	vec2 screen = (UV - 0.5) * vec2(aspect, -1.0);
	sky_ray = sky_basis * vec3(screen * (2.0 * slope), -1.0);
	tail = 0.015 + 0.049 * max(race_speed, 0.0) + 0.047 * sky_pinch + 0.12 * surge;
	tail *= coarse ? 1.0 : 0.54;
	glow = 0.18 + 0.65 * song_trip * song_trip + 0.96 * surge;
	glow += 0.12 * sky_well[0].y + 0.10 * max(sky_strings[0].y, sky_braids[0].y);
	glow += 0.08 * max(sky_copies[0].y, sky_silk[0].y) + 0.08 * sky_orbits[0].y;
	glow *= 1.0 - 0.75 * sky_eclipse[0].y;
}

vec3 skyline(vec3 sky) {
	vec2 p = sky_ray.xy / max(0.02, -sky_ray.z);
	float ground = p.y + 0.196 + 0.22 * p.x * p.x - 0.065 * p.x;
	float dawn = sky_line(p.x - 0.16, 0.085);
	vec3 tint = mix(vec3(0.12, 0.46, 0.93), vec3(1.0, 0.52, 0.32), dawn);
	float rim = sky_line(ground, 0.0022) + 0.27 * sky_line(ground, 0.031);
	if (ground < 0.0) {
		sky *= 0.42;
		if (passage >= 0.0) {
			float depth = sqrt(0.04 - ground);
			vec2 grid = vec2(p.x / (0.9 + depth), depth - 0.00113 * passage) * vec2(154.0, 86.0);
			vec3 seed = cell_hash(floor(grid));
			vec2 wick = fract(grid) - (0.22 + 0.56 * seed.xy);
			float fire = max(0.0, 1.0 - 12.0 * dot(wick, wick)) * smoothstep(0.76, 1.0, seed.z);
			sky += vec3(1.0, 0.53, 0.29) * fire * smoothstep(0.01, 0.13, -ground);
		}
	}
	vec2 sun = p - vec2(-0.207, 0.142);
	float beacon = sky_line(sun.x, 0.003) * sky_line(sun.y, 0.015) + sky_line(sun.y, 0.003) * sky_line(sun.x, 0.023);
	sky += vec3(0.031, 0.058, 0.16) * sky_line(ground, 0.115);
	return sky + tint * rim + vec3(1.0, 0.83, 0.61) * (beacon + dawn * sky_line(ground, 0.006));
}

vec3 tunnel(vec2 d, float height, float space) {
	float r = max(0.012, length(d));
	float depth = log2(r);
	float angle = atan(d.y, d.x + 0.000001) + (0.17 * song_trip + 0.24 * surge) * r;
	float sector = fract(angle / TAU) * 137.0;
	vec2 grid = vec2(sector, depth * 3.5 - 1.66 * sky_travel_s + fract(floor(sector) * 0.618));
	vec3 seed = cell_hash(floor(grid));
	vec2 delta = fract(grid) - vec2(0.17, 0.48) - seed.xy * vec2(0.66, 0.26);
	float span = r * min(720.0, height);
	vec2 star = delta * span * vec2(TAU / 137.0, 0.198);
	star.y = max(star.y, star.y / (1.0 + span * tail * seed.z * seed.z));
	float point = smoothstep(0.20, 1.0, seed.z) * min(1.0, 4.0 * fract(grid.y)) / (1.0 + 1.8 * dot(star, star));
	vec3 stars = mix(vec3(0.66, 0.83, 1.0), sky_ink(seed.x + tone), 0.33) * point;
	float wave = sin(5.0 * angle + 1.37 * depth + 0.56 * sky_time);
	float pool = sin(8.0 * angle - depth + 1.8 * wave - 0.32 * sky_time);
	float band = fract(2.7 * depth + 0.49 * wave + 0.36 * pool - 1.1 * sky_travel_s) - 0.5;
	vec3 ink = sky_ink(tone + 0.22 * wave + 0.18 * pool + 0.037 * sky_time);
	float silk = 0.09 + 0.075 * pool + 0.43 * sky_line(band, 0.055);
	vec3 wash = ink * silk * glow * (0.72 + 0.28 * wave);
	wash += vec3(0.043, 0.067, 0.16) * (0.38 + 0.09 * wave + 0.21 * pool + 0.32 * sky_veils[0].y);
	return smoothstep(0.13, 0.49, r) * (wash + stars * min(1.65, space * 12.0));
}

vec3 song_sky(vec2 uv, float height, float space) {
	vec2 stretch = vec2(aspect, 1.0);
	vec2 center = race_speed >= 0.0 ? horizon : vec2(0.5);
	vec2 d = (uv - center) * stretch;
	vec2 hole = (uv - flyby_center_uv) * stretch / max(0.001, flyby_radius_heights);
	float shade = 1.0;
	if (flyby_visibility > 0.0) {
		float gravity, pull;
		float force = flyby_visibility * (race_speed >= 0.0 ? flyby_proximity : 0.25);
		d += flyby_radius_heights * deflection(hole, force, gravity, pull);
		float nearest = length(hole);
		if (companion.z > 0.0) {
			vec2 moon = (uv - companion.xy) * stretch / max(0.001, flyby_radius_heights);
			d += flyby_radius_heights * deflection(moon, companion.z, gravity, pull);
			nearest = min(nearest, length(moon));
		}
		shade -= flyby_visibility * (1.0 - smoothstep(0.93, 1.18, nearest));
	}
	vec3 sky = tunnel(d, height, space);
	if (race_speed >= 0.0) { return skyline(sky * sky_breath) * shade; }
	return event_horizon(sky, hole, length(hole), height) * sky_breath;
}

vec3 title_sky(vec2 uv, float height, float space) {
	vec2 p = (uv - orbs[0].xy) * vec2(aspect, 1.0);
	vec2 grid = (p + clock * vec2(0.003, -0.0015)) * 23.0;
	vec3 seed = cell_hash(floor(grid));
	vec2 dust = (fract(grid) - 0.15 - 0.7 * seed.xy) * height / 23.0;
	float star = max(0.0, 1.0 - dot(dust, dust)) * smoothstep(0.87, 1.0, seed.z);
	float mist = sky_noise(p * 5.0 + 0.015 * clock);
	vec3 cloud = mix(vec3(0.12, 0.39, 0.84), vec3(0.76, 0.19, 0.46), mist);
	float veil = sky_line(p.y - 0.39 * p.x + 0.5 * (mist - 0.5), 0.21);
	return cloud * veil * 0.085 * min(1.0, space * 9.0) + space * star;
}

void fragment() {
	bool race = race_speed >= 0.0;
	vec2 displacement = (orbs[0].xy - UV) * (0.036 * surge);
	vec2 split = vec2(0.0);
	float exposure = 1.0;
	vec3 spark = vec3(0.0);
	if (race && any(lessThan(response, vec3(1.0)))) {
		spark = recoil(UV, displacement, split, exposure);
	}
	vec2 p = UV + displacement;
	vec3 light = texture(world, p).rgb;
	float space = effects[0].y;
	if (race) {
		if (dot(split, split) > 0.000000002) {
			light.r = texture(world, p + split).r;
			light.b = texture(world, p - split).b;
		}
		light += texture(course_image, p).rgb * (1.0 - smoothstep(0.035, 0.85, brightest(light)));
	} else {
		if (orbs[1].z > 0.0) { space = 0.5 * (space + effects[1].y); }
		for (int i = 0; i < 2; i++) {
			if (orbs[i].z <= 0.0) { continue; }
			vec2 offset = UV - orbs[i].xy;
			float r = length(offset * vec2(aspect, 1.0)) / orbs[i].z;
			float edge = smoothstep(0.5, 0.85, r) * orb_influence(r);
			p += offset * (lens_scale * orbs[i].w * 0.23 * edge);
			if (has_history && edge > 0.0) {
				vec3 echo = texture(history, UV - echoes[i].xy * echoes[i].z).rgb;
				light += max(echo - light, vec3(0.0)) * feedback * effects[i].x * edge;
			}
		}
	}
	float height = float(textureSize(world, 0).y);
	space *= star_scale;
	vec3 sky = song_trip < 0.0 ? title_sky(p, height, space) : song_sky(p, height, space);
	float back = 1.0 - smoothstep(0.01, song_trip < 0.0 ? 0.16 : 0.39, brightest(light));
	if (song_trip >= 0.0) { light *= 0.39 + 0.57 * light; }
	COLOR = vec4((light + sky * back) * exposure + spark, 1.0);
}
