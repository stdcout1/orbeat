uniform sampler3D noise_grid : repeat_enable, filter_linear;

float value_noise(vec3 p) {
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec3 uvw = (floor(p) + f + 0.5) / vec3(textureSize(noise_grid, 0));
	return textureLod(noise_grid, uvw, 0.0).r;
}
