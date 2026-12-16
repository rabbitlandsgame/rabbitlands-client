shader_type spatial;
render_mode depth_prepass_alpha, diffuse_lambert, specular_disabled;

// See bake_island_relief.py. This field is data, including the colour
// multipliers, already linear. No sRGB texture decoding.
uniform sampler2D relief : filter_nearest, repeat_disable;
uniform vec2 centre;
varying vec3 hue;
varying float shelf;
varying vec2 continent;
varying float range_m;
uniform float reach;

float swell_seed(vec2 p) {
	vec3 q = fract(p.xyx * vec3(.1031, .1030, .0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float swell_noise(vec2 p) {
	vec2 site = floor(p);
	vec2 f = smoothstep(vec2(0.), vec2(1.), fract(p));
	return mix(mix(swell_seed(site), swell_seed(site + vec2(1., 0.)), f.x),
		mix(swell_seed(site + vec2(0., 1.)), swell_seed(site + vec2(1.)), f.x), f.y);
}

void vertex() {
	vec2 chart = centre + VERTEX.xz;
	continent = chart;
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
	range_m = range_xz;
	VERTEX.y = shelf - .9 - 35. * (1. - smoothstep(62., 163., range_xz));
}

void fragment() {
	if (PROJECTION_MATRIX[3][3] > .5) {
		discard;
	}
	// Feather the last fogged cells into the mist below the sky. Otherwise
	// even a fully fogged sea cuts a hard square into the low cloud bank.
	ALPHA = 1. - smoothstep(reach * .67, reach * .99, range_m);
	float shore = smoothstep(.0, 2.3, shelf);
	// Broad wind lanes follow the same bearing as the near water.
	vec2 p = mat2(vec2(.91, -.41), vec2(.41, .91)) * continent;
	float swell = swell_noise(p * vec2(.010, .029));
	float waves = swell_noise(p * vec2(.087, .388) + 4.3 * swell);
	vec3 sea = mix(vec3(.019, .117, .202), vec3(.032, .273, .355), .8 * swell + .26 * waves);
	sea += vec3(.135, .21, .213) * smoothstep(.71, .97, waves) * smoothstep(.24, .84, swell);
	// Distant slopes keep the same island colours, broken up by the
	// ledges that catch the light. Avoid resolving individual pebbles.
	float ledge = sin(shelf * .38 + dot(continent, vec2(.066, -.021)) + swell * .55);
	vec3 land = hue * vec3(.82, 1.14, 1.16) * (1. + .09 * ledge + .15 * (swell - .5))
		+ vec3(.018, .022, .045);
	vec3 colour = mix(sea, land, shore);
	ALBEDO = OUTPUT_IS_SRGB ? sqrt(colour) : colour;
	ROUGHNESS = 1.;
	SPECULAR = 0.;
}
