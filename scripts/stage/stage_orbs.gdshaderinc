uniform sampler2D world : filter_linear, repeat_disable;
uniform float aspect = 1.777778;
uniform float clock = 0.0;
// Screen center, projected radius, lens strength.
uniform vec4 orbs[2];
// Trip, space, energy.
uniform vec4 effects[2];

float brightest(vec3 light) {
	return max(light.r, max(light.g, light.b));
}

float orb_influence(float r) {
	return 1.0 - smoothstep(1.36, 1.95, r);
}
