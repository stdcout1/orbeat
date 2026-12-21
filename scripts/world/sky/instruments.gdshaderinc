uniform float sky_time;
uniform float sky_travel_s;
uniform float sky_breath;
uniform float sky_pinch;
uniform vec4 sky_well[1];
uniform vec4 sky_eclipse[1];
uniform vec4 sky_copies[2];
uniform vec4 sky_silk[4];
uniform vec4 sky_orbits[10];
uniform vec4 sky_strings[6];
uniform vec4 sky_veils[4];
uniform vec4 sky_braids[2];

float sky_line(float d, float width) {
	float r = d / width;
	return 1.0 / (1.0 + r * r);
}

vec3 sky_ink(float hue) {
	vec3 wheel = abs(fract(hue + vec3(0.0, 0.66667, 0.33333)) * 6.0 - 3.0);
	return 0.157 + 0.843 * smoothstep(vec3(0.86), vec3(2.19), wheel);
}

vec3 sky_tunnel(vec2 p, float open, float dye, float trip) {
	vec2 q = vec2(p.x - p.y * 0.16, p.y + p.x * 0.16);
	q.y *= 1.54;
	q.x += 0.036 * sin(sky_time * 1.03);
	float r = length(q) / (0.72 + 0.28 * open - 0.06 * sky_pinch);
	if (r < 0.31) { return vec3(0.0); }
	float a = atan(q.y, q.x);
	float bend = sin(3.0 * a + 1.8 * sky_time - r * 9.0);
	float flute = cos(6.0 * a - 1.21 * sky_time - r * 10.0);
	r *= 1.0 + (0.028 + 0.018 * trip) * bend + 0.021 * flute + 0.01 * sin(11.0 * a + sky_time + r * 5.0);
	float depth = sqrt(max(0.0, (r - 0.376) * 1.28));
	float fade = smoothstep(0.0, 0.22, depth) * (1.0 - smoothstep(0.78, 1.065, depth));
	float step_id = depth * 28.0 - sky_time * 3.64;
	float ring = fract(step_id + 0.5) - 0.5;
	float light = 0.025 + sky_line(ring, 0.042) * (0.16 + 0.08 * cos(step_id * 1.257));
	light += 0.072 * sky_line(ring, 0.19);
	float caustic = sky_line(0.45 * bend + flute, 0.33);
	vec3 ink = sky_ink(0.59 + 0.31 * depth + dye + 0.055 * bend);
	vec3 throat = vec3(0.16, 0.36, 0.7) * sky_line(r - 0.38, 0.014);
	return open * (ink * fade * light * (0.72 + 0.75 * caustic) + throat * 0.37);
}

vec3 sky_contour(vec2 uv, vec4 orb, float side, vec4 hit, float dye) {
	if (orb.z <= 0.0) { return vec3(0.0); }
	vec2 p = (uv - orb.xy) * vec2(aspect, 1.0) - side * hit.x * vec2(0.41, 0.205);
	p.y *= 1.14;
	float r = length(p);
	float radius = max(orb.z, 0.11) * (1.05 + 0.28 * hit.x);
	if (r < radius * 0.65 || r > radius * 1.85) { return vec3(0.0); }
	float a = atan(p.y, p.x);
	float fold = sin(4.0 * a + side * 5.0 * hit.x + 14.0 * r);
	float shape = 1.0 + 0.125 * fold + 0.09 * cos(3.0 * a) + 0.052 * sin(7.0 * a + 30.0 * r);
	float d = r - radius * shape;
	float wake = smoothstep(-0.004, 0.002, d) * (1.0 - smoothstep(0.0, 0.073, d));
	float rings = sky_line(fract(d * 169.0 + 0.5) - 0.5, 0.123);
	vec3 ink = sky_ink(0.7 - side * 0.171 + dye + side * d * 2.12);
	return ink * hit.y * (0.4 * sky_line(d, 0.00125) + wake * (0.036 + 0.18 * rings));
}

vec3 sky_meteors(vec2 p, vec4 hit, float dye) {
	float drift = p.x + p.y * (0.79 + 0.17 * sin(hit.w * 2.41) - 0.39 * p.y);
	float lane = drift * 26.0 + 7.13 * hit.w;
	vec3 seed = fract((floor(lane) + hit.w * 53.0) * vec3(0.1031, 0.1030, 0.0973));
	seed += dot(seed, seed.yzx + 33.33);
	seed = fract((seed.xxy + seed.yzz) * seed.zyx);
	float tail = hit.x * 1.025 - 0.735 + 0.4 * seed.y - p.y;
	float d = fract(lane) - 0.22 - 0.56 * seed.x + 0.13 * sin(26.0 * tail + TAU * seed.y);
	float streak = smoothstep(-0.003, 0.001, tail) * (1.0 - smoothstep(0.0, 0.14 + 0.225 * seed.z, tail));
	float spark = sky_line(tail, 0.003) * sky_line(d, 0.059);
	vec3 ink = sky_ink(0.465 + 0.295 * seed.x + dye);
	float thread = sky_line(d, 0.026) + 0.115 * sky_line(d, 0.12);
	return ink * (spark + thread * streak * (0.19 + 0.39 * seed.z)) * hit.y;
}

vec3 sky_orrery(vec2 p, vec4 hit, float dye) {
	vec2 radii = vec2(0.53, 0.18) + vec2(0.031, 0.026) * mod(vec2(hit.w), vec2(10.0, 6.0));
	vec2 q = p / radii;
	float r = length(q);
	if (abs(r - 1.0) > 0.14) { return vec3(0.0); }
	float angle = hit.w * 2.4 + 0.94 * hit.x;
	float arc = mod(angle - atan(q.y, q.x), TAU);
	float d = (r - 1.0) / length(q / radii);
	float trace = 1.0 - smoothstep(0.0, 1.55, arc);
	float track = smoothstep(arc - 0.3, arc, TAU * smoothstep(0.0, 0.92, hit.x));
	float line = sky_line(d, 0.00092) * (0.27 * track + 0.56 * trace) + 0.14 * trace * sky_line(d, 0.004);
	vec2 head = p - radii * vec2(cos(angle), sin(angle));
	float star = sky_line(length(head * vec2(0.65, 1.45)), 0.004);
	vec3 gold = sky_ink(0.096 + 0.043 * sin(hit.w * 1.8) + 0.22 * dye);
	return hit.y * (gold * (line + 0.3 * sky_line(length(head), 0.016)) + vec3(1.0, 0.9, 0.55) * star);
}

vec3 sky_string(vec2 uv, vec4 note, float dye, float trip) {
	float base = clamp(0.645 - (note.z - 57.0) * 0.018, 0.12, 0.91);
	if (abs(uv.y - base) > 0.23) { return vec3(0.0); }
	float x = uv.x;
	float wave = 14.0 * x - note.x * (7.7 + note.z * 0.046);
	float harmonic = 25.0 * x + note.x * 8.0 + note.z;
	float bow = sin(PI * x);
	float motion = (0.093 + trip * 0.036) * note.y * sin(wave) + 0.028 * cos(harmonic);
	float d = uv.y - base - 0.032 * sin(6.0 * x + sky_time * 2.3) - bow * motion;
	float split = 0.002 + bow * (0.006 * cos(wave) - 0.009 * sin(harmonic));
	float threads = sky_line(abs(d) - abs(split), 0.00085);
	float pluck = sky_line(x - 1.4 * note.x, 0.053);
	vec3 ink = sky_ink(0.505 + 0.38 * fract(note.z * 0.0956) + dye + d * 3.3);
	vec3 core = mix(ink, vec3(1.0), 0.19 + 0.18 * pluck);
	return note.y * (core * (0.74 + 0.29 * pluck) * sky_line(d, 0.0012) + ink * (0.21 * threads + 0.14 * sky_line(d, 0.007)));
}

vec3 sky_curtain(vec2 p, vec4 note, float dye) {
	float x = p.x + 0.16 * p.y;
	float phase = (note.z - 60.0) * 0.58 + note.x * 0.86;
	float hem = -0.36 + 0.106 * note.y + 0.082 * sin(4.3 * x + 2.0 * phase);
	hem += 0.067 * cos(8.1 * x - phase) + 0.051 * sin(11.9 * x + phase) + 0.022 * sin(19.7 * x - 2.0 * phase);
	float d = hem - p.y;
	float warp = phase + 1.8 * sin(9.9 * x - phase) + 0.43 * sin(33.3 * x + phase);
	float fold = 0.52 + 0.31 * cos(47.0 * x + warp) + 0.17 * sin(119.0 * x - warp);
	float rays = 0.8 + 0.105 * sin(376.0 * x + 5.5 * warp) + 0.095 * sin(717.0 * x + 6.8 * fold);
	float height = 0.09 + note.y * 0.26 + 0.066 * sin(6.7 * x);
	float mist = smoothstep(-0.016, 0.024, d) * (1.0 - smoothstep(0.01, height, d));
	vec3 ink = sky_ink(0.477 + dye + 0.06 * sin(x * 5.7 + phase) + x * 0.104 + d * 0.55);
	ink = mix(ink, vec3(0.76, 1.0, 0.91), 0.34 * fold);
	return ink * note.y * (0.145 + 0.45 * fold) * rays * (mist + 0.53 * sky_line(d, 0.008));
}

vec3 sky_braid(vec2 uv, vec4 note, float dye, float trip) {
	float phase = note.z * 0.83 + sky_time * 1.8;
	float twist = uv.x * 14.1 - phase;
	float center = 0.5 + 0.261 * sin(uv.x * 5.6 + 0.55 + phase * 0.09);
	float spread = (0.09 + 0.045 * trip) * sin(twist);
	float width = 0.012 + 0.008 * cos(2.0 * twist + note.x * 4.0);
	vec3 light = vec3(0.0);
	for (int i = 0; i < 2; i++) {
		float side = float(i) * 2.0 - 1.0;
		float d = uv.y - center - side * spread;
		float depth = 0.78 + 0.25 * side * cos(twist);
		float fiber = sky_line(fract(d / width * 2.2 + 0.5) - 0.5, 0.108);
		float ribbon = sky_line(d, 0.00126) + sky_line(d, width) * (0.184 + 0.26 * fiber);
		vec3 ink = sky_ink(0.685 + side * 0.187 + dye + 1.8 * d);
		light += ink * depth * ribbon;
	}
	return note.y * light;
}

float sky_noise(vec2 p) {
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec4 cells = dot(floor(p), vec2(1.0, 157.0)) + vec4(0.0, 1.0, 157.0, 158.0);
	vec4 n = fract(sin(cells) * 43758.55);
	return mix(mix(n.x, n.y, f.x), mix(n.z, n.w, f.x), f.y);
}

float sky_cloud(vec2 p) {
	mat2 bend = mat2(vec2(1.64, 1.23), vec2(-1.23, 1.64));
	float mist = 0.0;
	float weight = 0.5;
	for (int i = 0; i < 5; i++) {
		mist += weight * sky_noise(p);
		weight *= 0.54;
		p = bend * p + 8.42;
	}
	return mist;
}

vec3 sky_corona(vec2 p, float reveal, float dye) {
	vec2 q = p - vec2(-0.408, 0.833 + 0.023 * sin(1.73 * sky_time)) * reveal;
	float limb = length(q) - 1.16;
	vec3 light = vec3(0.0);
	if (limb > 0.0) {
		vec2 g = p * 4.65 + vec2(0.045, 0.021) * sky_time;
		float field = sky_cloud(g);
		float wisps = sky_cloud(g * 3.55 + field * 5.5);
		float dust = sky_noise(g * 96.0);
		float rift = p.y + 0.115 + 0.245 * p.x + 0.38 * (field - 0.51) + 0.12 * (wisps - 0.5) + 0.009 * (dust - 0.5);
		vec3 gas = sky_ink(0.61 + dye + 0.26 * (field - wisps) + 0.24 * rift);
		float river = sky_line(rift, 0.11) * (0.05 + 0.57 * field * wisps);
		light = gas * (river + 0.139 * field * field);
		light += vec3(0.84, 0.63, 0.98) * sky_line(rift, 0.009) * wisps * wisps * (0.76 + 0.96 * dust);
	}
	float rim = sky_line(limb, 0.0018) + 0.31 * sky_line(limb, 0.008);
	light += vec3(0.33, 0.69, 1.0) * rim;
	vec2 sun = q - vec2(0.5568, -1.01764);
	light += vec3(0.35, 0.75, 1.0) * sky_line(length(sun * vec2(0.21, 1.2)), 0.019);
	light += vec3(1.0, 0.72, 0.31) * sky_line(length(sun), 0.027);
	return light * reveal;
}

vec3 sky_sweep(vec2 p, vec4 bass, float dye) {
	float sign_x = 1.0 - 2.0 * mod(bass.w, 2.0);
	float u = p.x * sign_x / 1.18 + 0.5;
	float v = p.y * (1.0 - 2.0 * mod(floor(bass.w / 2.0), 2.0));
	if (u < 0.0 || u > 1.0 || v < 0.18) { return vec3(0.0); }
	float bow = bass.z < 2.0 ? 0.087 : (bass.z < 4.0 ? 0.118 : 0.135);
	float along = smoothstep(0.0, 1.0, bass.x);
	float arc = 4.0 * u * (1.0 - u);
	float center = 0.232 + 1.18 * bow * arc;
	float d = v - center;
	float split = 0.022 * arc * sin(8.8 * u - 4.0 * along + 0.6 * bass.w);
	float shine = exp(-48.0 * (along - u) * (along - u));
	float revealed = 1.0 - smoothstep(along - 0.06, along + 0.17, u);
	float strength = (0.23 + 0.55 * revealed + 1.15 * shine) * smoothstep(0.0, 0.22, arc);
	vec3 ink = sky_ink(0.52 + 0.34 * u - 0.14 * along + dye);
	vec3 fire = sky_ink(0.92 + 0.24 * u - 0.10 * along);
	float halo = 0.14 * sky_line(d, 0.032) + 0.16 * sky_line(d - split, 0.009);
	float waves = 0.33 * sky_line(abs(d) - abs(split), 0.0019);
	return strength * (ink * (1.1 * sky_line(d - split, 0.0025) + halo)
		+ fire * (waves + 0.74 * sky_line(d + split, 0.0023)));
}

vec3 instrument_sky(vec2 uv, float trip, float tone) {
	vec2 p = (uv - 0.5) * vec2(aspect, 1.0);
	float dye = 0.064 * sin(tone * TAU);
	float well = min(1.0, sky_well[0].y * 1.14);
	float eclipse = min(1.0, sky_eclipse[0].y * 1.21);
	float braid = max(sky_braids[0].y, sky_braids[1].y);
	vec3 light = vec3(0.0);
	for (int i = 0; i < sky_copies.length(); i++) {
		if (sky_copies[i].y <= 0.0) { continue; }
		light += sky_contour(uv, orbs[0], -1.0, sky_copies[i], dye);
		light += sky_contour(uv, orbs[1], 1.0, sky_copies[i], dye);
	}
	for (int i = 0; i < sky_silk.length(); i++) {
		if (sky_silk[i].y > 0.0) { light += sky_meteors(p, sky_silk[i], dye); }
	}
	for (int i = 0; i < sky_strings.length(); i++) {
		if (sky_strings[i].y > 0.0) { light += sky_string(uv, sky_strings[i], dye, trip); }
	}
	light *= 1.0 - 0.77 * max(well, braid);
	if (well > 0.0) {
		light += sky_tunnel(p, well, dye, trip);
		light += well * sky_sweep(p, sky_well[0], dye);
	}
	for (int i = 0; i < sky_braids.length(); i++) {
		if (sky_braids[i].y > 0.0) { light += sky_braid(uv, sky_braids[i], dye, trip); }
	}
	if (p.y < 0.0) {
		for (int i = 0; i < sky_veils.length(); i++) {
			if (sky_veils[i].y > 0.0) { light += sky_curtain(p, sky_veils[i], dye); }
		}
	}
	float tilt = 0.32 - 0.04 * sin(0.6 * sky_time);
	vec2 orbit = mat2(vec2(cos(tilt), sin(tilt)), vec2(-sin(tilt), cos(tilt))) * p;
	for (int i = 0; i < sky_orbits.length(); i++) {
		if (sky_orbits[i].y > 0.0) { light += sky_orrery(orbit, sky_orbits[i], dye); }
	}
	if (eclipse > 0.0) { light = light * (1.0 - 0.95 * eclipse) + sky_corona(p, eclipse, dye); }
	light *= 0.86 + 0.39 * trip;
	return light / (1.0 + max(0.0, brightest(light) - 0.58));
}
