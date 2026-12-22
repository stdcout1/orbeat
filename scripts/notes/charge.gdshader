shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, shadows_disabled;

varying vec4 charge;
varying vec2 p;

void vertex() {
	charge = INSTANCE_CUSTOM;
	p = VERTEX.xy;
	MODELVIEW_MATRIX = mat4(vec4(1, 0, 0, 0), vec4(0, 1, 0, 0),
		vec4(0, 0, 1, 0), MODELVIEW_MATRIX[3]);
}

float star(vec2 d) {
	vec2 q = abs(d);
	return exp(-dot(d, d) * 240.0) + exp(-min(q.x, q.y) * 78.0 - max(q.x, q.y) * 8.0);
}

void fragment() {
	float fill = min(1.0, charge.x);
	float release = max(0.0, charge.x - 1.0);
	float gold = sign(charge.y);
	float crest = charge.y * charge.y;
	float r = length(p);
	float orbit = 0.64;
	float rim = abs(r - orbit);
	float guide = exp(-rim * rim * 3550.0);
	float d;
	float band;
	float sparks = 0.0;
	float width = 0.021 + 0.012 * crest;
	if (charge.z < 1.5) {
		float turn = atan(abs(p.x), -p.y + 0.00001) / PI;
		float front = fill - turn;
		band = smoothstep(-0.01, 0.01, front) * smoothstep(release - 0.1, release, turn);
		band *= 0.42 + 0.58 * exp(-abs(front) * 4.4);
		d = rim;
		vec2 tip = vec2(sin(PI * fill), -cos(PI * fill)) * orbit;
		float glint = star(vec2(abs(p.x), p.y) - tip);
		vec2 lock = abs(p - vec2(0.0, orbit));
		float key = exp(-abs(lock.x + lock.y * 0.77 - 0.077) * 77.0);
		sparks = glint * (0.70 + 0.30 * fill + crest) + key * 0.48;
	} else {
		float ring = orbit + 0.77 * (1.0 - fill) - 0.19 * release;
		d = abs(r - ring);
		float arc = min(abs(p.x), abs(p.y)) / ring;
		// Perfect hits snap fill to one, but crest retains the actual timing offset.
		float closure = smoothstep(0.5, 1.0, crest);
		band = 1.0 - smoothstep(0.12, 0.49 + 0.28 * crest, arc - 0.6 * closure * closure);
		width = mix(width, 0.018, closure);
		guide *= 0.48 * (1.0 - closure);
	}
	float strand = exp(-d * d / (width * width)) * band;
	float halo = exp(-d * 14.0) * band;
	float ink = guide * (0.21 + 0.39 * crest) + strand + sparks;
	vec3 ice = mix(vec3(0.035, 0.73, 1.0), vec3(0.33, 0.17, 0.71), smoothstep(0.0, 0.5, release));
	vec3 light = mix(ice, vec3(1.0, 0.43, 0.075), gold);
	ALBEDO = light * (ink * 2.5 + halo * 0.69) + vec3(1.4, 1.6, 1.9) * (sparks + 0.37 * strand * crest);
	ALPHA = min(1.0, ink * 1.6 + 0.53 * halo) * charge.w;
}
