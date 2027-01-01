// Applied to the original or painted surface, after road composition and
// before lighting. Kind values follow SeasonSurfaces.Kind.
uniform float rl_season = -1.0;
uniform int rl_kind = 0;
uniform float rl_snow = 1.0;
uniform vec2 rl_snow_line = vec2(0.0);
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
// Reuse the island palette's painted snow. WebGL road compositions have
// a tighter sampler budget, so retain procedural colour there.
uniform sampler2D rl_snow_paint : source_color, filter_linear_mipmap, repeat_enable;
#endif
uniform float rl_foliage = 1.0;
uniform bool rl_mixed_crown = false;
uniform bool rl_amber = false;
uniform vec2 rl_height = vec2(0.0, 1.0);
uniform float rl_seed = 0.5;
varying vec3 rl_position;
varying float rl_up;
varying vec2 rl_climate;

const int RL_GROUND = 0;
const int RL_LEAVES = 1;
const int RL_EVERGREEN = 2;
const int RL_SHRUB = 3;
const int RL_ROOF = 4;
const int RL_PAVING = 5;
const int RL_BUILDING = 6;
const int RL_LITTER = 7;
const vec3 RL_LUMA = vec3(0.2126, 0.7152, 0.0722);

// Red stores water depth in 5 cm steps, including lakes and high streams.
// Sample a ring once per terrain vertex. The interpolated result keeps thaw
// smooth across triangles without a shoreline search at every fragment.
float rl_bank(sampler2D bed, vec4 bounds, vec2 p) {
	vec2 uv = (p - bounds.xy) * bounds.zw;
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) { return 0.0; }
	vec2 d = bounds.zw * 6.0;
	vec4 near_depth = vec4(textureLod(bed, uv + vec2(d.x, 0.0), 0.0).r,
		textureLod(bed, uv - vec2(d.x, 0.0), 0.0).r,
		textureLod(bed, uv + vec2(0.0, d.y), 0.0).r,
		textureLod(bed, uv - vec2(0.0, d.y), 0.0).r);
	vec4 far_depth = vec4(textureLod(bed, uv + d, 0.0).r, textureLod(bed, uv - d, 0.0).r,
		textureLod(bed, uv + vec2(-d.x, d.y), 0.0).r, textureLod(bed, uv + vec2(d.x, -d.y), 0.0).r);
	float wet = dot(smoothstep(0.001, 0.025, near_depth), vec4(0.46))
		+ dot(smoothstep(0.001, 0.025, far_depth), vec4(0.28));
	return min(1.0, wet + smoothstep(0.001, 0.025, textureLod(bed, uv, 0.0).r));
}

// Integer lattice corners, like the ground paint. At continent coordinates
// a sine hash can give adjacent fragments different values for one corner.
float rl_hash(ivec2 cell) {
	uint h = (uint(cell.x) * 1597334677u) ^ (uint(cell.y) * 3812015801u);
	h ^= h >> 16u;
	h *= 2246822519u;
	h ^= h >> 13u;
	h *= 3266489917u;
	h ^= h >> 16u;
	return float(h >> 8u) / 16777216.0;
}

float rl_noise(vec2 p) {
	// Smooth radial weights on a triangular lattice. Thin strips of melting
	// snow otherwise expose rows of squares along the edge of each patch.
	const float skew = 0.3660254;
	const float unskew = 0.2113249;
	vec2 grid = p + (p.x + p.y) * skew;
	ivec2 cell = ivec2(floor(grid));
	vec2 f = fract(grid);
	ivec2 neighbour = f.x > f.y ? ivec2(1, 0) : ivec2(0, 1);
	vec2 a = f - (f.x + f.y) * unskew;
	vec2 b = a - vec2(neighbour) + unskew;
	vec2 c = a - 1.0 + 2.0 * unskew;
	vec3 weights = max(vec3(0.5) - vec3(dot(a, a), dot(b, b), dot(c, c)), vec3(0.0));
	weights *= weights;
	vec3 corners = vec3(rl_hash(cell), rl_hash(cell + neighbour), rl_hash(cell + ivec2(1)));
	return dot(corners, weights) / dot(weights, vec3(1.0));
}

// Work in linear light on every renderer. Use relative chroma so shaded
// leaves are still leaves, but the bark on the same atlas stays brown.
float rl_green(vec3 c) {
	return smoothstep(0.01, 0.24, min(c.g - c.r * 0.96, c.g - c.b));
}

float rl_leaf_mask(vec3 chroma, float height) {
	if (!rl_mixed_crown) { return 1.0; }
	float mask = rl_green(chroma);
	if (rl_amber) {
		// The autumn atlas families have red, copper and yellow crowns.
		// Their bark is either cool grey or a much less saturated brown.
		mask = max(mask, smoothstep(0.50, 0.80, chroma.r - chroma.b));
	}
	float crown = rl_kind == RL_SHRUB ? smoothstep(0.0, 0.18, height)
		: smoothstep(0.10, 0.30, height);
	return crown * mask;
}

vec3 rl_leaf_colour(vec3 colour, float height, float variation) {
	float light = dot(colour, RL_LUMA);
	float tip = clamp(0.62 * variation + 0.55 * height - 0.09, 0.0, 1.0);
	vec3 palette;
	float amount;
	if (rl_season < 0.5) {
		palette = mix(vec3(0.12, 0.13, 0.14), vec3(0.36, 0.25, 0.15), tip);
		amount = 0.82;
	} else if (rl_season < 1.5) {
		palette = mix(vec3(0.09, 0.36, 0.085), vec3(0.45, 0.66, 0.075), tip);
		light *= 1.10 + 0.24 * tip;
		amount = rl_amber ? 0.92 : 0.56;
	} else if (rl_season < 2.5) {
		palette = mix(vec3(0.03, 0.20, 0.065), vec3(0.16, 0.43, 0.055), tip);
		amount = rl_amber ? 0.94 : 0.40;
	} else {
		// Keep the authored differences between maples, birches and oaks.
		palette = mix(vec3(0.47, 0.045, 0.018), vec3(0.96, 0.53, 0.042), tip);
		amount = rl_amber ? 0.24 : 0.92;
	}
	return mix(colour, palette * (light / dot(palette, RL_LUMA)), amount);
}

void rl_apply(inout vec3 albedo, inout float roughness, inout float metal, float road, float contact) {
	if (rl_season < -0.5) { return; }
	bool winter = rl_season < 0.5;
	bool plant = rl_kind == RL_LEAVES || rl_kind == RL_EVERGREEN || rl_kind == RL_SHRUB;
	if (winter && rl_snow <= 0.0 && (!plant || rl_kind == RL_EVERGREEN)) { return; }
	if (!winter && (rl_foliage <= 0.0 || rl_kind == RL_EVERGREEN
			|| (!plant && rl_kind != RL_GROUND && rl_kind != RL_LITTER))) {
		return;
	}

	vec3 colour = albedo;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	colour = max(colour, vec3(0.0));
	colour = mix(pow((colour + vec3(0.055)) / 1.055, vec3(2.4)), colour / 12.92,
		lessThan(colour, vec3(0.04045)));
#endif
	vec3 chroma = colour / max(0.035, max(colour.r, max(colour.g, colour.b)));
	float height = clamp((rl_position.y - rl_height.x) / rl_height.y, 0.0, 1.0);
	float leaves = 0.0;
	float variation = 0.5;
	if (plant) {
		leaves = rl_leaf_mask(chroma, height);
		if (leaves < 0.001) { return; }
		variation = rl_noise(rl_position.xz * 0.43 + vec2(rl_seed * 19.0, rl_position.y * 0.34));
		if (rl_kind != RL_EVERGREEN) {
			colour = mix(colour, rl_leaf_colour(colour, height, variation), leaves * rl_foliage);
		}
	} else if (rl_kind == RL_GROUND) {
		vec3 tint = winter ? vec3(1.11, 0.88, 1.09) : rl_season < 1.5 ? vec3(1.12, 1.14, 0.90)
			: (rl_season < 2.5 ? vec3(0.91, 1.02, 0.96) : vec3(1.35, 0.88, 0.66));
		colour *= mix(vec3(1.0), tint, rl_green(chroma) * rl_foliage);
		if (rl_amber && !winter && rl_season < 2.5) {
			// Twinbrook's amber floor has little green to tint. Fresh growth
			// comes through the leaf mulch, keeping the trail and cliffs bare.
			float growth = smoothstep(0.035, 0.20, chroma.g - chroma.b)
				* smoothstep(0.25, 0.62, chroma.g) * smoothstep(0.52, 0.93, rl_up)
				* (1.0 - smoothstep(0.08, 0.42, road));
			float patch = rl_noise(rl_position.xz * 0.14);
			vec3 moss = rl_season < 1.5 ? vec3(1.01, 1.77, 0.28) : vec3(0.56, 1.42, 0.37);
			colour = mix(colour, moss * dot(colour, RL_LUMA), growth * (0.42 + 0.53 * patch));
		}
	} else if (rl_kind == RL_LITTER && rl_season < 2.5) {
		// Last autumn's fallen leaves have weathered to muted ochre.
		colour = mix(colour, dot(colour, RL_LUMA) * vec3(1.06, 0.86, 0.48), 0.68);
	}

	if (winter && rl_snow > 0.0) {
		float elevation = rl_snow_line.y > 0.0
			? clamp((rl_climate.x - rl_snow_line.x) / (rl_snow_line.y - rl_snow_line.x), 0.0, 1.0) : 1.0;
		// Ground meshes share continent metres. Keep both layers independent
		// of material name and chunk origin so snow carries across a seam.
		vec2 p = rl_position.xz;
		vec2 turned = vec2(0.8 * p.x - 0.6 * p.y, 0.6 * p.x + 0.8 * p.y);
		float drift = plant ? variation : rl_noise(turned * 0.225);
		float grain = rl_noise(p * 1.28 + vec2(2.73, 4.15));
		vec3 brush = vec3(1.0);
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
		if (rl_kind == RL_GROUND) {
			// The paint's blue channel is almost constant. Its red strokes
			// break up the edge, including the tracks between drifts.
			vec2 warp = vec2(0.16, -0.08) * drift;
			brush = mix(texture(rl_snow_paint, turned * 0.125 + warp).rgb,
				texture(rl_snow_paint, p.yx * 0.217 - warp).rgb, 0.46);
			grain = mix(grain, smoothstep(0.54, 0.89, brush.r), 0.54);
			brush /= vec3(0.73, 0.80, 0.93);
		}
#endif
		float dust = clamp(0.57 * drift + 0.36 * grain + 0.035, 0.0, 1.0);
		float cover = smoothstep(0.36, 0.85, rl_up + (dust - 0.5) * 0.31);
		if (rl_kind == RL_GROUND && rl_snow_line.y > 0.0) {
			// Large pockets with broken edges, increasingly connected uphill.
			// Drainage leaves a strip of the original bank along open water.
			float broad = rl_noise(p * 0.049 + vec2(drift, -drift) * 0.18);
			float depth = elevation + (broad - 0.5) * 0.79 + (drift - 0.5) * 0.46
				+ (grain - 0.5) * 0.41 - rl_climate.y * 0.67;
			cover *= smoothstep(0.40, 0.51, depth) * smoothstep(0.0, 0.14, elevation)
				* (1.0 - rl_climate.y);
		}
		if (plant) {
			cover *= leaves * (0.53 + 0.37 * dust);
		} else if (rl_kind == RL_ROOF || rl_kind == RL_BUILDING) {
			// Painted domes share smoothed normals with their eaves. Use
			// the actual roof pitch to avoid vertical streaks of frost.
			vec3 face = cross(dFdx(rl_position), dFdy(rl_position));
			float pitch = abs(face.y) / max(length(face), 0.0000001);
			cover = smoothstep(0.28, 0.72, pitch) * smoothstep(-0.04, 0.22, rl_up) * (0.38 + 0.47 * dust);
			if (rl_kind == RL_BUILDING) { cover *= smoothstep(0.44, 0.71, height); }
		} else if (rl_kind == RL_LITTER) {
			// Thin, double-sided piles have arbitrary leaf-card normals.
			cover = 0.49 + 0.47 * dust;
		} else {
			// Foot traffic reveals the centre of the path. Windblown snow
			// reaches in from its shoulders and catches between paving stones.
			float traffic = smoothstep(0.48, 0.69, road + (0.5 - drift) * 0.42 + (0.5 - grain) * 0.33);
			float settled = rl_kind == RL_PAVING ? 0.10 + 0.42 * dust * dust
				: 0.68 + 0.30 * smoothstep(0.08, 0.84, dust);
			cover *= mix(settled, 0.045 + 0.23 * dust * dust, traffic);
		}
		if (rl_kind != RL_GROUND) { cover *= smoothstep(0.05, 0.87, elevation); }
		cover *= rl_snow;
		vec3 snow = mix(vec3(0.50, 0.60, 0.73), vec3(0.78, 0.82, 0.87), dust);
		snow *= mix(vec3(1.0), brush, 0.46);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		// Compatibility lights gamma-encoded albedo. Leave headroom for
		// the cool noon sky, or the blue channel clips across entire fields.
		snow *= vec3(0.82, 0.72, 0.60);
#endif
		snow *= vec3(1.0) - vec3(0.49, 0.42, 0.31) * contact;
		// Retain relief from the underlying paint even beneath deep drifts.
		snow *= 0.84 + 0.22 * smoothstep(0.0, 0.33, dot(colour, RL_LUMA));
		colour = mix(colour, snow, cover);
		roughness = mix(roughness, 0.94, cover);
		metal = mix(metal, 0.0, cover);
	}
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	colour = max(colour, vec3(0.0));
	colour = mix(1.055 * pow(colour, vec3(1.0 / 2.4)) - 0.055, colour * 12.92,
		lessThan(colour, vec3(0.0031308)));
#endif
	albedo = colour;
}
