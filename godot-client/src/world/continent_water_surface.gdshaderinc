// The same moving sea at the pier and beyond the last detailed water cell.
// Callers supply the point at sea level in continent metres. Only the shore
// pass needs to read the scene depth or evaluate foam against the ground.
uniform sampler2D wave_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_wave_texture = false;
// Quest channels use the same water appearance with an authoritative flow.
// Defaults preserve the continent sea's animation.
uniform float flow_strength = 1.0;
uniform bool reduced_motion = false;
// Full painted in Forward+ and Mobile decodes albedo on a material copy.
// The colours below were picked in the compatibility
// renderer, which lights display-encoded albedo. Forward+ lights the same
// numbers as linear albedo, which drew the sea a milky pale turquoise as
// bright as the roads; decoded, it is the deep sea they were picked as, and
// look_sea_value sets its brightness and look_sea_chroma its chroma (the
// decode crushes the small red channel, which drove the sea teal);
// look_sea_tint multiplies the decoded colour (a region's water.sea_tint).
uniform bool look_decode_albedo = false;
uniform float look_sea_value = 1.0;
uniform float look_sea_chroma = 1.0;
uniform vec3 look_sea_tint = vec3(1.0);
// The painted islands carry a filtered bathymetry field in continent
// metres. Use the actual depth of the seabed, independent of pier geometry,
// screen depth or camera position. Elevated rivers keep their own colour.
uniform sampler2D look_sea_bed : filter_linear, repeat_disable;
uniform vec4 look_bed_bounds = vec4(0.0);

// A lattice corner's value in [0, 1), from its integer cell alone: integer
// arithmetic, so every fragment that reaches a corner (from either side of a
// cell's edge) gets the same bits at any coordinate. The float hash it
// replaces (fract(p * 0.1031)...) was chaotic at continent-scale cells
// (1,000-8,500): one rounding of `cell + offset` moved it by up to 0.5, and
// the noise stepped along cell lines.
float continent_water_hash(ivec2 cell) {
	uint h = (uint(cell.x) * 1597334677u) ^ (uint(cell.y) * 3812015801u);
	h ^= h >> 16u;
	h *= 2246822519u;
	h ^= h >> 13u;
	h *= 3266489917u;
	h ^= h >> 16u;
	return float(h >> 8u) / 16777216.0;
}

float continent_water_noise(vec2 p) {
	vec2 corner = floor(p);
	vec2 f = p - corner;
	ivec2 cell = ivec2(corner);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(continent_water_hash(cell), continent_water_hash(cell + ivec2(1, 0)), u.x),
		mix(continent_water_hash(cell + ivec2(0, 1)), continent_water_hash(cell + ivec2(1, 1)), u.x),
		u.y);
}

vec3 continent_water_colour(vec2 p, float surface_level, float water_time, out vec3 ripple_normal) {
	float broad = sin(dot(p, vec2(.019, -.013))) * .5 + .5;
	float ripple = sin(dot(p, vec2(.43, .19)) + water_time * .45);
	float crossing = sin(dot(p, vec2(-.16, .37)) - water_time * .31);
	// Broad, low-contrast variation belongs to the water body, not a map tile.
	float curl = sin(dot(p, vec2(.13, -.29))) * 3.0 + sin(dot(p, vec2(.15, .37))) * 2.0;
	float crest = sin(dot(p, vec2(1.8, .92)) + curl + water_time * .3);
	float broken = smoothstep(.05, .75, sin(dot(p, vec2(-.6, .44)) + crossing));
	vec3 albedo = mix(vec3(.045, .14, .17), vec3(.058, .18, .19), broad);
	albedo += vec3(.006, .014, .016) * (ripple * crossing);
	if (has_wave_texture) {
		vec3 first = texture(wave_texture, p * .075 + vec2(water_time * .002, 0.0)).rgb;
		vec3 second = texture(wave_texture, p.yx * .043 + vec2(0.0, water_time * .0015)).rgb;
		float detail = dot(mix(first, second, .35), vec3(.2126, .7152, .0722));
		albedo *= .7 + detail * 1.6;
	} else {
		albedo += vec3(.012, .022, .025) * smoothstep(.82, .98, crest) * broken;
	}
	if (look_decode_albedo) {
		albedo = pow(max(albedo, vec3(0.0)), vec3(2.2)) * look_sea_value;
		albedo = mix(vec3(dot(albedo, vec3(.2126, .7152, .0722))), albedo, look_sea_chroma);
		albedo = max(albedo * look_sea_tint, vec3(0.0));
	}
	if (look_bed_bounds.z > 0.0) {
		// Tidal colour gives way to the river's own tint at an estuary.
		float tide = 1.0 - smoothstep(0.05, 1.0, abs(surface_level));
		vec2 drift = vec2(ripple, crossing) * mix(0.22, 0.42, tide);
		vec2 bed_uv = (p + drift - look_bed_bounds.xy) * look_bed_bounds.zw;
		float depth = 12.75 * textureLod(look_sea_bed, bed_uv, 0.0).r;
		float shoal = 1.0 - smoothstep(0.2, 5.8, depth);
		float deep = smoothstep(2.8, 11.5, depth);
		vec3 colour = mix(vec3(0.53, 1.04, 1.32), vec3(0.46, 0.55, 1.06), deep);
		colour = mix(colour, vec3(0.92, 1.96, 1.65), shoal);
		// The lake bed is shallower. Leave a warmer green fringe under
		// the reeds and cool the deeper pools between them.
		float bank = 1.0 - smoothstep(0.1, 2.35, depth);
		vec3 pool = mix(vec3(0.48, 0.77, 1.07), vec3(1.24, 1.68, 1.21), bank);
		albedo *= mix(vec3(1.0), mix(pool, colour, tide), look_decode_albedo ? 0.52 : 1.0);
		// Short foam strokes gather in irregular groups at a wave's crest.
		// The highlights stay in the albedo so weather and shadows tint them.
		float spume = continent_water_noise(p * 1.35 - vec2(water_time * 0.12, 1.75));
		float glint = smoothstep(0.79, 1.0, crest + spume * 0.23 - 0.12);
		float flash = glint * smoothstep(0.55, 0.81, spume) * broken * (crossing * 0.4 + 0.6);
		float swash = (1.0 - smoothstep(0.02, 0.19, abs(depth - 0.36 - ripple * 0.11 - spume * 0.15)))
			* smoothstep(0.28, 0.76, spume + crossing * 0.2 + crest * 0.16);
		albedo = mix(albedo, vec3(0.45, 0.74, 0.77), flash * mix(0.13, 0.19, tide) + swash * 0.22 * tide);
	}
	// All exterior frames are translation-only, so these continent-space
	// ripple normals also agree across differently authored water primitives.
	ripple_normal = normalize(vec3(-.055 * ripple, 1.0, -.045 * crossing));
	return albedo;
}
