shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled;

#include "res://scripts/orb/cloud.gdshaderinc"

// Star flares: soft veils of the cloud's own colour. UV.x runs root to tip, UV.y across.
// UV2 carries the flare's phase and fan width. Kept dim: they enhance the cloud, not compete.
uniform float strength = 0.32;

void fragment() {
	float u = UV.x;
	float across = UV.y * 2.0 - 1.0;
	float body = exp(-across * across * 3.2);
	float ripple = 0.65 + 0.35 * sin(TAU * (u * 1.6 - flow_time * 0.35) + UV2.x + across * 1.5);
	if (race_hue >= 0.0) {
		float wave = u * 8.0 - flow_time * 2.8 + UV2.x;
		float fold = across + 0.30 * sin(wave + across) + 0.14 * sin(1.7 * wave);
		float strand = exp(-fold * fold * 88.0);
		float silk = body * (0.18 + strand * 0.58 + 0.11 * sin(17.0 * fold + wave));
		float fade = smoothstep(0.0, 0.25, u) * (1.0 - smoothstep(0.66, 1.0, u));
		vec3 ink = pow(orb_palette(0.06 - 0.39 * u + 0.1 * sin(wave)), vec3(1.6)) * 2.1;
		ALBEDO = ink * silk * (0.52 + ripple) * fade * strength * radiant();
	} else {
		float spine = exp(-across * across * 28.0) * (1.0 - u) * 0.6;
		float fade = smoothstep(0.04, 0.3, u) * (1.0 - smoothstep(0.55, 1.0, u));
		vec3 ink = pow(orb_palette(cloud_hue(0.2 + u * 0.9)), vec3(2.0)) * 2.0;
		float veil = mix(1.0, 0.45, smoothstep(0.1, 0.4, UV2.y));
		ALBEDO = (ink * body * ripple + ink * spine) * fade * veil * strength * radiant();
	}
}
