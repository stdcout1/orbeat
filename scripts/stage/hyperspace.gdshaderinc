uniform float surge = 0.0;
uniform float song_trip = -1.0;
uniform float race_speed = -1.0;
uniform float tone = 0.0;
uniform vec2 horizon = vec2(0.5);
uniform vec2 flyby_center_uv;
uniform float flyby_radius_heights;
uniform float flyby_visibility;
uniform float flyby_proximity;
uniform vec3 companion;

vec3 prism(float h) {
	vec3 c = 0.5 + 0.5 * cos(TAU * (h + vec3(0.0, 0.66, 0.33)));
	return c * c;
}

vec3 star_stream(float angle, float r, float resolution, float sectors, float depth, vec2 tangent) {
	float speed = sky_travel_s * (0.14 + 0.33 * depth);
	float rows = 6.0 - depth * 2.5;
	vec2 grid = vec2(fract(angle / TAU + 0.5) * sectors, (log(r) - speed) * rows);
	vec3 mark = cell_hash(floor(grid));
	vec2 delta = fract(grid) - mix(vec2(0.17, 0.32), vec2(0.83, 0.68), mark.xy);
	float span = r * resolution;
	float x = delta.x * span * TAU / sectors;
	float y = delta.y * span / rows;
	float size = 0.55 + 0.35 * depth + 0.7 * mark.z * mark.z;
	float len = span * (0.004 + 0.138 * surge + depth * (0.018 + 0.058 * sky_pinch + 0.046 * max(race_speed, 0.0)));
	vec2 trail = vec2(x, y - clamp(y, -len, 0.0));
	vec2 blur = tangent * min(9.0, 0.24 * span * TAU / sectors);
	float along = dot(blur, trail);
	float width = 1.0 + dot(blur, blur);
	float d2 = dot(trail, trail) - along * along / width;
	float star = exp(-1.8 * d2 / (size * size)) * inversesqrt(width);
	float fade = exp(-abs(y) / max(1.0, 0.61 * len));
	vec3 color = mix(vec3(0.69, 0.84, 1.0), prism(mark.x + tone), 0.21 + 0.23 * song_trip);
	float halo = exp(-0.38 * abs(y) - 0.56 * abs(x)) * smoothstep(0.87, 0.99, mark.z);
	return (star * fade + halo) * color * smoothstep(0.41, 1.0, mark.z) * (0.68 + depth);
}

vec3 liquid(float angle, float r, float trip, float time) {
	float depth = log(r) * 3.27 - 0.88 * time;
	float az = angle + 0.22 * sin(depth + time * 0.65) + 0.18 * log(r);
	float petal = cos(az * 5.0 + time * 0.4) + 0.54 * sin(az * 9.0 - depth);
	float pool = sin(depth * 2.0 - 1.6 * petal) + 0.74 * cos(6.0 * az - depth);
	float oil = depth + 1.48 * petal + 1.34 * sin(pool + depth);
	float ripple = oil + 0.58 * sin(2.3 * oil + 4.0 * az + time);
	float vein = 0.5 + 0.5 * cos(ripple * 5.0);
	float band = smoothstep(-0.33, 0.70, pool);
	float edge = smoothstep(0.23, 0.81, r);
	float h = tone + time * 0.06 + 0.06 * oil + 0.27 * pool;
	vec3 pigment = prism(h) + 0.45 * prism(h + 0.17);
	float thread = pow(0.5 + 0.5 * sin(10.0 * ripple + 0.72 * vein), 7.0);
	vec3 acid = pigment * (0.045 + 0.15 * pow(vein, 3.0) + 0.43 * pow(vein, 24.0));
	acid += prism(h + 0.21) * 0.32 * thread;
	return acid * band * (0.13 + 0.87 * edge) * trip * trip;
}

vec2 pixel_glass(vec2 p, float peak) {
	vec2 tile = (floor(p * 90.0) + 0.5) / 90.0;
	float r = length(tile);
	float a = atan(tile.y, tile.x);
	float wave = 6.0 * a + 1.8 * cos(7.0 * r - 1.3 * clock) + 0.55 * clock;
	float weight = peak * smoothstep(0.25, 0.63, r) * smoothstep(-0.15, 0.83, cos(wave));
	vec2 drift = 0.054 * vec2(-tile.y, tile.x) + 0.029 * tile * sin(3.0 * a + 0.95 * clock);
	return weight * (tile - p + drift);
}

#include "res://scripts/stage/accretion.gdshaderinc"
#include "res://scripts/stage/landfall.gdshaderinc"

vec3 vapor(vec2 d, float trip, float drift) {
	float r = length(d);
	vec2 p = vec2(log(max(r, 0.03)) - 0.19 * drift, d.y - d.x * 0.39);
	float angle = atan(d.y, d.x + 0.00001);
	float arc = 2.0 * angle + 0.54 * p.x + 0.28 * sin(drift);
	p.y += 0.4 * sin(arc);
	vec2 eddy = p * vec2(1.7, 3.8) + vec2(sin(angle), cos(angle));
	float mist = sky_cloud(eddy);
	float veil = sky_cloud(eddy * 2.7 + vec2(mist, -mist) * 3.6);
	float line = p.y + 0.64 * (mist - 0.5) + 0.22 * (veil - 0.5);
	float filaments = sky_line(line, 0.12 + 0.18 * trip) * (0.10 + 0.96 * mist * veil);
	float shade = 0.34 + 0.42 * trip;
	vec3 nebula = mix(vec3(0.086, 0.38, 0.76), vec3(0.74, 0.19, 0.46), smoothstep(0.1, 0.9, veil + line));
	vec3 dust = vec3(0.45, 0.38, 0.87) * mist * mist * 0.27;
	return smoothstep(0.024, 0.36, r) * (dust + nebula * filaments) * shade;
}

vec2 deflection(vec2 hole, float force, out float gravity, out float pull) {
	float reach = mix(4.4, 8.0, force);
	gravity = force * (1.0 - smoothstep(1.7, reach, length(hole)));
	pull = 8.0 * gravity / (1.0 + dot(hole, hole));
	return 0.30 * gravity * vec2(-hole.y, hole.x) - pull * hole;
}

vec3 hyperspace(vec2 uv, vec2 lens, vec3 light, float space, vec2 center) {
	vec2 stretch = vec2(aspect, 1.0);
	float trip = song_trip;
	vec2 hole = (uv - flyby_center_uv) * stretch / max(0.001, flyby_radius_heights);
	float distance_to_hole = length(hole);
	float gravity;
	float pull;
	vec2 bent_uv;
	if (race_speed >= 0.0) {
		vec2 bend = deflection(hole, flyby_visibility * flyby_proximity, gravity, pull);
		if (companion.z > 0.0) {
			vec2 moon = (uv - companion.xy) * stretch / max(0.001, flyby_radius_heights);
			float tide;
			float shear;
			bend += deflection(moon, companion.z, tide, shear);
			gravity = max(gravity, tide);
			pull = max(pull, shear);
			if (length(moon) < distance_to_hole) {
				hole = moon;
				distance_to_hole = length(moon);
			}
		}
		bent_uv = uv + bend * flyby_radius_heights / stretch;
	} else {
		gravity = flyby_visibility * (1.0 - smoothstep(1.7, 4.4, distance_to_hole));
		pull = 1.92 * gravity / max(1.0, dot(hole, hole) + 0.21);
		bent_uv = uv - pull * flyby_radius_heights * hole / stretch;
	}
	vec2 d = (bent_uv + 0.21 * lens - center) * stretch;
	float r = max(0.012, length(d));
	float theta = atan(d.y, d.x + 0.000001);
	float twist = trip * (0.16 * r + 0.06 * sin(r * 6.0 - clock * 1.1));
	float height = float(textureSize(world, 0).y);
	vec2 tangent = vec2(dot(hole, d), dot(vec2(-hole.y, hole.x), d)) * pull / max(0.001, distance_to_hole * r);
	twist += surge * 0.24 * r;
	vec3 points = star_stream(theta + twist, r, height, 251.0, 0.0, tangent);
	points += star_stream(theta + twist, r, height, 107.0, 1.0, tangent);
	points *= smoothstep(0.12, 0.45, r + 0.15 * gravity) * min(1.4, space * 8.0);

	float peak = smoothstep(0.64, 0.91, trip);
	if (peak > 0.0) {
		d += pixel_glass((uv - 0.5) * stretch, peak);
		r = max(0.012, length(d));
		theta = atan(d.y, d.x + 0.000001);
	}
	vec3 wash = liquid(theta, r, trip, mix(clock, sky_travel_s, 0.15));
	wash *= 1.0 + 0.10 * max(0.0, race_speed);
	if (surge > 0.002) {
		vec2 curl = (uv - orbs[0].xy) * stretch;
		float reach = max(0.01, length(curl));
		float outside = smoothstep(0.095, 0.43, reach);
		float twist_a = atan(curl.y, curl.x + 0.00001);
		float flow = 0.73 * clock - 0.76 * log(reach);
		float arc = twist_a + 0.65 * reach + 0.13 * cos(flow * 3.0 + 6.0 * twist_a) + 0.26 * surge;
		float fan = abs(cos(4.0 * arc + flow));
		float oil = sin(16.0 * arc - flow) * 0.11 + fan;
		float edge = exp(-32.0 * abs(oil - 0.83));
		float lace = pow(0.5 + 0.5 * cos(32.0 * arc + 10.0 * fan + 6.0 * flow), 9.0);
		vec3 dye = prism(tone + fan * 0.5 + 0.31 * reach + 0.27 * flow);
		vec3 thread = prism(tone + 0.4 + 0.34 * reach - 0.15 * flow);
		wash += liquid(arc, reach, 1.0, 0.6 * clock) * 0.96 * surge * outside;
		wash += outside * surge * (dye * (0.19 * fan + 0.43 * edge) + thread * (0.15 + 0.36 * fan) * lace);
		wash *= 1.0 + 0.35 * surge * outside;
	}
	float fold = smoothstep(0.45, 1.0, trip) * smoothstep(0.34, 0.86, r);
	if (fold > 0.0 && race_speed < 0.0) {
		float petals = cos((theta + twist) * 8.0 - clock * 0.68 + r * 5.3);
		vec2 glass = vec2(petals * (0.20 + 0.15 * r), 0.34 * sin(r * 7.0 + 0.9 * petals - 0.58 * clock));
		vec3 echo = texture(world, vec2(0.5) + glass).gbr;
		wash += fold * 0.36 * pow(echo, vec3(1.5)) * (0.07 + prism(0.42 * r + tone + 0.33 * petals));
	}
	vec3 score = instrument_sky(bent_uv, trip, tone);
	float eclipse = smoothstep(0.0, 0.92, sky_eclipse[0].y);
	float shade = race_speed < 0.0 ? transit_shadow() : 0.0;
	vec3 sky = wash * (1.0 - 0.78 * eclipse) * (1.0 - 0.72 * shade) + points;
	sky += score * (0.63 + 0.10 * eclipse) * (1.0 - 0.54 * shade);
	if (race_speed >= 0.0) {
		sky = sky * sky_breath + vapor(d, trip, sky_travel_s * 0.39);
		sky *= 1.0 + 1.4 * gravity * sky_line(pull - 1.0, 0.42);
		sky = landfall(uv, sky);
		sky *= 1.0 - flyby_visibility * (1.0 - smoothstep(0.93, 1.18, distance_to_hole));
	} else {
		sky = event_horizon(sky, hole, distance_to_hole, height) * sky_breath;
	}
	float contrast = race_speed >= 0.0 ? 0.39 : 0.39 + 0.25 * gravity;
	float back = 1.0 - smoothstep(0.01, contrast, brightest(light));
	vec3 foreground = pow(max(light, vec3(0.0)), vec3(1.76)) * 0.94;
	if (race_speed >= 0.0) {
		foreground = mix(foreground, light, 0.29);
	}
	return foreground + max(sky - 0.009, vec3(0.0)) * back;
}
