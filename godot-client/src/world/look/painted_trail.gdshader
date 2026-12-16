shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#include "res://src/world/look/look_standard_surface.gdshaderinc"

#include "res://src/world/look/trail_horizon.gdshaderinc"

uniform sampler2D trail_field : filter_linear, repeat_disable;
uniform sampler2D turf_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D slab_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D road_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 field_bounds;
uniform vec4 base_tint : source_color;
uniform vec4 track_tint : source_color;
uniform vec4 cut_tint : source_color;
uniform vec4 inlay_tint : source_color;
uniform float masonry;
uniform vec4 carving[12];
uniform float strength[12];
uniform bool on_road;
uniform bool deck;
varying vec3 plan_position;
varying float slope;

void vertex() {
	plan_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	slope = 1.0 - smoothstep(0.48, 0.85, abs(NORMAL.y));
	UV = UV * uv1_scale.xy + uv1_offset.xy;
}

#include "res://src/world/look/ground_brush.gdshaderinc"

void fragment() {
	vec2 p = plan_position.xz;
	vec2 plan = (p - field_bounds.xy) * field_bounds.zw * vec2(1., 0.5);
	plan.y = clamp(plan.y, 0.0004, 0.4996);
	vec4 mask = texture(trail_field, plan);
	vec3 source = texture(albedo_texture, UV).rgb * albedo_color.rgb;
	float wide = brush(p * 0.059);
	float medium = brush(p * 0.31 + wide * 1.4);
	float broken = brush(p * 1.26 + medium * 1.5);
	float wash = 0.46 * wide + 0.37 * medium + 0.17 * broken;
	vec2 stone = vec2(p.x + p.y, p.y - p.x) * 0.7071;
	vec2 lifted = p + plan_position.y * vec2(0.74, 0.59) * slope;
	vec2 turf_uv = mix(lifted / 8.5, stone / 6.8, masonry);
	vec2 road_uv = mix(vec2(0.8 * p.x + 0.6 * p.y, -0.6 * p.x + 0.8 * p.y) / 8.5,
		p / 7.5, masonry);
	vec3 turf = texture(turf_texture, turf_uv).rgb;
	vec3 paving = texture(road_texture, road_uv).rgb;
	float noise = (wash - 0.5) * 0.86 + (broken - 0.5) * 0.27;
	float bank = smoothstep(-0.08, 1.06, mask.r + noise * 0.51);
	float apron = smoothstep(0.27, 0.98, mask.g + noise * (1.0 - 0.68 * masonry));
	float trail = clamp(apron * 0.91 + (mask.g * 0.34 + wash * 0.09) * (1.0 - apron), 0.0, 1.0);
	trail *= smoothstep(0.19, 0.81, mask.r);
	float sun = OUTPUT_IS_SRGB ? 0.251 : 0.181;
	vec3 base = tone(base_tint.rgb, sun);
	vec3 wheel = tone(track_tint.rgb, sun * 1.26);
	float grain_a = clamp(lightness(turf) / (0.14 + lightness(turf)), 0.12, 0.92);
	float grain_b = clamp(lightness(paving) / (0.19 + lightness(paving)), 0.16, 0.92);
	vec3 carpet = mix(base, tone(turf, sun), 0.42) * (0.37 + 1.18 * grain_a);
	vec3 grit = mix(wheel, tone(paving, sun * 1.26), 0.52) * (0.36 + 1.26 * grain_b);
	// Cool moss around exposed paving and a sunburnt fringe on the
	// outside of warm clearings. Shift the hue in patches, not per tile.
	vec3 dye_color = tone(cut_tint.rgb, sun * 0.73);
	float pockets = smoothstep(0.31, 0.72, 0.55 * brush(p * 0.0903 + 4.5) + 0.45 * medium);
	carpet = mix(carpet, dye_color, pockets * (0.20 + 0.17 * masonry));
	float leaf = smoothstep(0.43, 0.68, 0.39 * broken + 0.29 * wide + 0.32 * medium);
	// Retain the small brush marks on footpaths and bring out the
	// occasional pale chip in the gravel. Keep the marble joints quieter.
	float fleck = brush_detail(turf, texture(turf_texture, turf_uv, 3.48).rgb);
	float stone_chip = brush_detail(paving, texture(road_texture, road_uv, 3.7).rgb);
	float stipple = brush(vec2(1.14, 2.48) * stone + .83 * broken);
	float scatter = mix(.14, .04, masonry) * (stipple - .5);
	float verge = 1. - smoothstep(.05, .42, abs(trail - .46));
	carpet *= 1.0 + mix(.84, .31, masonry) * fleck + .20 * (leaf - .5) + scatter;
	grit *= 1.0 + mix(1.11, .27, masonry) * stone_chip + scatter;
	float tread = clamp(trail + verge * (.22 * stone_chip - .24 * fleck + .83 * scatter), 0., 1.);
	vec3 ground = mix(carpet, grit, tread);
	ground *= 1. - .16 * verge * (1. - masonry);
	// Preserve the grid's readable light/dark step at the true boundary,
	// feather its shoulders and pick up the warm side of exposed paths.
	ground *= mix(0.32, 1.0, bank) * (on_road ? 1.0 : 0.94);
	ground *= mix(vec3(0.53, 0.57, 0.82), vec3(1.49, 1.46, 1.1), wash);
	float original = mix(0.09 + 0.16 * masonry, 0.51, slope);
	original += (1.0 - bank) * 0.12;
	ground = mix(ground, source, deck ? 0.88 : original);
	// Pigment and recessed lines wear through differently. Neither emits
	// light or follows combat state. At distance let fine chisel marks go.
	float distance_fade = 1.0 - smoothstep(0.21, 0.82, length(fwidth(p)));
	float gilt = 0.0;
	vec3 block = texture(slab_texture, stone / 8.9).rgb;
	float relief = smoothstep(0.05, 0.54, lightness(block));
	int slot = int(round(mask.b * 255.0)) - 1;
	if (slot >= 0 && slot < 12) {
		vec4 k = carving[slot];
		vec2 q = mat2(vec2(k.z, -k.w), k.wz) * (p - k.xy) + vec2(0.5);
		if (max(abs(q.x - 0.5), abs(q.y - 0.5)) < 0.497) {
			vec2 ink = textureLod(trail_field, vec2(q.x, q.y * 0.5 + 0.5), 0.).rg;
			float patina = broken * 0.47 + medium * 0.40 + 0.13 * wide + 0.06 * fleck;
			float wear = smoothstep(0.26, 0.56, patina);
			float clarity = strength[slot];
			float polish = distance_fade * clarity * (0.25 + wear * 0.71);
			float skirt = 1.0 - smoothstep(0.42, 0.495, length(q - 0.5) - 0.086 * (patina - 0.5));
			vec3 slab = mix(tone(block, sun), ground, 0.41) * (0.55 + relief * 0.83);
			ground = mix(ground, slab, skirt * (0.25 + 0.52 * wear) * clarity);
			polish *= 0.67 + 0.33 * relief;
			vec3 cut = tone(cut_tint.rgb, sun * 0.26);
			float rim = ink.r * min(1.0, polish * 1.14);
			gilt = ink.g * polish;
			ground = mix(ground, cut * (0.78 + grain_a * 0.42), rim);
			ground = mix(ground, tone(inlay_tint.rgb, sun * 1.42) * (0.68 + relief * 0.55), gilt);
		}
	}
	float below = texture(trail_field, plan + vec2(0.0, 0.5)).b * 5.3125 - 1.0;
	ground *= mix(vec3(1.0), vec3(0.55, 0.72, 0.77), smoothstep(-0.3, 0.11, below));
	ground *= vec3(1.0) - mask.a * vec3(0.58, 0.56, 0.49);
	vec4 mist = trail_mist(p, field_bounds, medium, on_road ? 1.0 : mask.r);
	// A nearby ridge can be right at the edge of the plan. Only the
	// distant silhouette should disappear into the sky.
	mist.a *= smoothstep(10., 41., -VERTEX.z);
	ALBEDO = ground * (1.0 - mist.a);
	vec4 surface_values = look_standard_surface(UV);
	ROUGHNESS = max(0.66, surface_values.x) - gilt * 0.23;
	METALLIC = surface_values.y;
	SPECULAR = surface_values.z * (1.0 - mist.a);
	AO = surface_values.w;
	AO_LIGHT_AFFECT = ao_light_affect;
	vec3 light = has_emission ? look_standard_emission(UV) : vec3(0.0);
	EMISSION = mix(light, mist.rgb, mist.a);
	if (has_normal_texture) {
		NORMAL_MAP = texture(normal_texture, UV).rgb;
		NORMAL_MAP_DEPTH = normal_scale * (deck ? 1.0 : 0.42);
	}
}
