// Shared clock and colour law for every part of one orb: cloud, flares, and dust read the
// same uniforms, so the hue cycle and breath stay locked together across them.
uniform float flow_time = 0.0;
uniform float hue_time = 0.0;
uniform float swell = 0.5;
// Breaths taken so far (fractional), including the per-orb seed offset.
uniform float breath_cycles = 0.0;
uniform float glow = 1.0;
uniform float energy = 0.5;
uniform float hue0 = 0.9;
uniform float race_hue = -1.0;
uniform float seed = 31.0;

// Clamped: cos rounding can dip below zero, and pow() of a negative is NaN (a black hole
// in the frame, or a bloom blowout).
vec3 palette(float h) {
	return max(0.5 + 0.5 * cos(TAU * (h + vec3(0.0, 0.33, 0.67))), vec3(0.0));
}

vec3 orb_palette(float h) {
	if (race_hue < 0.0) { return palette(h); }
	float hue = race_hue + 0.071 * sin(TAU * h);
	vec3 wheel = abs(fract(hue + vec3(0.0, 0.66667, 0.33333)) * 6.0 - 3.0);
	return 0.12 + 0.88 * clamp(wheel - 1.0, 0.0, 1.0);
}

// Hue by radius and time, swinging with the breath: the psychedelic shift is colour, not grain.
float cloud_hue(float radius) {
	return hue0 + hue_time + 0.55 * radius - 0.35 * swell;
}

float radiant() {
	return glow * mix(0.62, 1.40, energy);
}
