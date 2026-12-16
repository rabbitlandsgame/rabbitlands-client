shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

// See bake_island_relief.py. This field is data, including the colour
// multipliers, already linear. No sRGB texture decoding.
uniform sampler2D relief : filter_nearest, repeat_disable;
uniform vec2 centre;
varying vec3 hue;
varying float shelf;

void vertex() {
	vec2 chart = centre + VERTEX.xz;
	vec2 texel = 1. / vec2(textureSize(relief, 0));
	vec2 uv = ((chart - vec2(1., 4801.)) / 10. + .5) * texel;
	vec4 sample_at = textureLod(relief, uv, 0.);
	vec2 dx = vec2(texel.x, 0.);
	vec2 dz = vec2(0., texel.y);
	float left = textureLod(relief, uv - dx, 0.).a;
	float right = textureLod(relief, uv + dx, 0.).a;
	float near_z = textureLod(relief, uv - dz, 0.).a;
	float far_z = textureLod(relief, uv + dz, 0.).a;
	NORMAL = normalize(vec3(left - right, 20. / 255., near_z - far_z));
	hue = sample_at.rgb;
	shelf = sample_at.a * 255.;
	// Sink the middle of the grid under the detailed cells. Even at the
	// top of a cliff this view should only contribute behind the far bank.
	vec2 eye = CAMERA_POSITION_WORLD.xz - MODEL_MATRIX[3].xz;
	float range_xz = length(VERTEX.xz - eye);
	VERTEX.y = shelf - .9 - 35. * (1. - smoothstep(62., 163., range_xz));
}

void fragment() {
	if (PROJECTION_MATRIX[3][3] > .5) {
		discard;
	}
	float shore = smoothstep(.0, 2.5, shelf);
	vec3 sea = vec3(.038, .225, .287);
	vec3 land = hue * vec3(.88, 1.14, 1.19) + vec3(.018, .022, .045);
	vec3 colour = mix(sea, land, shore);
	ALBEDO = OUTPUT_IS_SRGB ? sqrt(colour) : colour;
	ROUGHNESS = 1.;
	SPECULAR = 0.;
}
