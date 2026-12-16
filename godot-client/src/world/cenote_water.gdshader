shader_type spatial;
render_mode cull_disabled;
// The underground's standing water (underground_scenery.gd puts it on Water_*).
// Dissolved limestone makes a sinkhole pool the clearest green in the jungle:
// translucent over its mossy bed, rippled, faintly lit from within. Colours are
// linear albedo, as Forward+ lights them (lantern_water.gdshader's note). The
// defaults are the Cenote Deeps'; another cave's theme tints its water through
// these uniforms (underground-scenery.json `surfaces`, build_underground.THEMES).
uniform vec3 deep_colour = vec3(.03, .19, .17);
uniform vec3 clear_colour = vec3(.08, .40, .34);
uniform vec3 ripple_colour = vec3(.012, .03, .026);
uniform vec3 glow_colour = vec3(0.0, .035, .03);
// The cave's floor atlas stores distance to water's edge in alpha.
// No depth read, extra render pass or shore mesh.
uniform bool painted = false;
uniform sampler2D basin : filter_linear_mipmap, repeat_disable;
uniform vec4 basin_uv;
varying vec3 world_position;
varying vec2 basin_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	basin_position = VERTEX.xz * basin_uv.xy + basin_uv.zw;
}

void fragment() {
	vec2 p = world_position.xz;
	float a = sin(dot(p, vec2(.61, .27)) + TIME * .7);
	float b = sin(dot(p, vec2(-.23, .69)) - TIME * .5);
	float ripples = sin(dot(p, vec2(2.4, 1.3)) + a * 1.2 + TIME * .9) * .5 + .5;
	NORMAL_MAP = vec3(.5 + a * .07, .5 + b * .06, 1.0);
	NORMAL_MAP_DEPTH = .5;
	if (!painted) {
		ALBEDO = mix(deep_colour, clear_colour, .55 + .25 * a * b) + ripple_colour * ripples;
		ROUGHNESS = .06;
		SPECULAR = .6;
		EMISSION = glow_colour * (.6 + .4 * ripples);
		ALPHA = .82;
	} else {
		float shore = texture(basin, basin_position).a;
		float level = clamp(shore + .055 * a + .04 * b, 0.0, 1.0);
		// A thin broken reflection, then a darker return wave.
		float edge = smoothstep(.77, .96, level) * (.45 + .55 * ripples);
		float line = 1.0 - smoothstep(.035, .105, abs(level - .7 - .04 * ripples));
		float drift = sin(p.x * 1.81 + p.y * .37 + a + TIME * .27);
		float wind = sin(p.x * 3.16 + p.y * .75 + b - TIME * .19);
		float wave = sin(p.y * 5.3 - p.x * .74 + 2.1 * b + .86 * a
			+ .89 * drift + .48 * wind + TIME * .58);
		float glaze = smoothstep(.41, .98, wave) * smoothstep(.35, .91, ripples + .38 * a + .29 * drift);
		float glint = pow(max(0.0, wave), 22.0) * smoothstep(.77, .99, ripples + .23 * wind) * (.56 + .44 * b);
		vec3 reflection = mix(clear_colour, vec3(1.0, .99, .88), .53);
		// The dry floor ends here. Further in, refract the bed's shoals,
		// caustics and shadows (RGB), keeping the shoreline fixed.
		vec2 bend = vec2(a + .33 * wind, b + .31 * drift) * .21;
		vec3 lake = texture(basin, basin_position + bend * basin_uv.xy).rgb;
		float clarity = 1.0 - smoothstep(.36, .62, shore);
		float depth = clamp(.11 + .66 * level + .16 * a * b + .14 * ripples
			+ .56 * clarity * (lake.r - .5), .02, 1.0);
		float caustics = lake.g * clarity * (.09 + .31 * ripples);
		float shade = mix(1.0, .42 + .58 * lake.b, clarity);
		ALBEDO = mix(deep_colour, clear_colour, depth) * (1.0 - .09 * line) * shade
			+ reflection * (.22 * edge + .047 * glaze + .10 * glint + .24 * caustics);
		ROUGHNESS = .22;
		SPECULAR = .175;
		EMISSION = glow_colour * (.66 + .33 * ripples) + reflection * (.038 * edge + .025 * glint + .067 * caustics);
		ALPHA = .85 + .11 * edge;
		// Compatibility lights and blends the water directly in sRGB.
		if (OUTPUT_IS_SRGB) {
			ALBEDO = sqrt(max(vec3(0.0), ALBEDO)) * 1.09;
			EMISSION *= 1.74;
		}
	}
}
