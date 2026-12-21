shader_type canvas_item;
render_mode unshaded, blend_disabled;

#include "res://scripts/stage/stage_orbs.gdshaderinc"

uniform sampler2D previous : filter_linear, repeat_disable;
uniform bool has_history = false;
uniform float frame_dt = 0.016667;
uniform float persistence = 0.17;
uniform float fold = 0.0;

void fragment() {
	vec2 stretch = vec2(aspect, 1.0);
	vec2 drift = vec2(0.0);
	vec2 reflected = UV;
	float weight = 0.0;
	for (int i = 0; i < 2; i++) {
		vec2 d = (UV - orbs[i].xy) * stretch;
		float radius = length(d);
		float r = radius / max(orbs[i].z, 0.001);
		float local_trip = orb_influence(r) * effects[i].x;
		if (local_trip > weight) {
			weight = local_trip;
			vec2 twist = vec2(-d.y, d.x);
			drift = (d * (0.65 + 0.75 * effects[i].z) + twist * (0.5 + 0.25 * sin(clock))) / stretch;
			if (fold > 0.0) {
				float theta = atan(d.y, d.x);
				float width = TAU / 5.0;
				float angle = theta - 2.0 * (mod(theta + 0.16 * sin(clock), width) - 0.5 * width);
				reflected = orbs[i].xy + radius * vec2(cos(angle), sin(angle)) / stretch;
			}
		}
	}
	vec3 light = vec3(0.0);
	if (weight > 0.0) {
		vec3 source = max(texture(world, UV).rgb - vec3(0.045), vec3(0.0));
		vec3 older = vec3(0.0);
		if (has_history) {
			older = texture(previous, UV - frame_dt * weight * drift).rgb;
			if (fold > 0.0) {
				older = mix(older, texture(previous, reflected).rgb, min(0.35, 5.5 * frame_dt * fold * weight));
			}
			older = mix(older, older.gbr, min(0.3, frame_dt * (0.75 + 2.0 * fold) * weight));
			older *= exp(-frame_dt / mix(0.038, persistence, weight));
		}
		light = max(source * smoothstep(0.0, 0.11, weight), older);
	}
	COLOR = vec4(light, 1.0);
}
