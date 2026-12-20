// Browser surface shared by the ordinary terrain and the streamed road blend.
// Keep the same parameter names as LookGround so chunk and season updates
// still apply. Avoid the desktop border search, layered rock/noise and debug
// branches in every fragment. The Original variant needs no paint samplers.
#ifndef RG_ORIGINAL_BASE
#include "res://src/world/look/painted_ground_paint.gdshaderinc"
uniform sampler2D look_class_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float look_class_metres = 0.0;
uniform float look_class_hue = 0.5;
uniform float look_depth_push = 0.001;
uniform float look_opacity = 1.0;
uniform vec3 look_rim = vec3(0.5, 0.06, 0.1);
#endif
varying vec2 look_ground_xz;
uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform bool use_vertex_albedo = false;
uniform bool vertex_albedo_srgb = false;
uniform bool use_vertex_alpha = false;
uniform bool has_normal_texture = false;
uniform float normal_scale = 1.0;
uniform float roughness_value = 1.0;
uniform float metallic_value = 0.0;
uniform float specular_value = 0.5;
uniform vec3 uv1_scale = vec3(1.0);
uniform vec3 uv1_offset = vec3(0.0);
#ifdef LOOK_GROUND_ALPHA
#include "res://src/world/look/look_fade_hole.gdshaderinc"
#endif
void vertex() {
	look_ground_xz = VERTEX.xz;
	UV = UV * uv1_scale.xy + uv1_offset.xy;
#ifndef RG_ORIGINAL_BASE
	vec4 view_position = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	float push = PROJECTION_MATRIX[3][3] < 0.5 ? look_depth_push : 0.0;
	POSITION = PROJECTION_MATRIX * vec4(view_position.xyz * (1.0 + push), 1.0);
#endif
}
void fragment() {
	vec4 texel = texture(albedo_texture, UV) * albedo_color;
#ifndef RG_ORIGINAL_BASE
	vec3 mean_texel = textureLod(albedo_texture, UV, 16.0).rgb * albedo_color.rgb;
	if (look_class_metres > 0.0) {
		vec2 class_uv = look_ground_xz / look_class_metres;
		vec4 detail = texture(look_class_texture, class_uv);
		vec3 mean_detail = max(textureLod(look_class_texture, class_uv, 16.0).rgb, vec3(0.02));
		vec3 coloured = detail.rgb * mean_texel / mean_detail;
		vec3 own = detail.rgb * look_luma(mean_texel) / look_luma(mean_detail);
		texel = vec4(mix(coloured, own, look_class_hue), detail.a * albedo_color.a);
	}
#endif
	ALBEDO = texel.rgb;
	if (use_vertex_albedo) {
		vec3 tint = COLOR.rgb;
		if (vertex_albedo_srgb) {
			tint = mix(pow((tint + vec3(0.055)) / 1.055, vec3(2.4)),
				tint / 12.92, lessThan(tint, vec3(0.04045)));
		}
#ifndef RG_ORIGINAL_BASE
		if (look_isles) { tint = look_from_linear(tint); }
		mean_texel *= tint;
#endif
		ALBEDO *= tint;
	}
	ROUGHNESS = roughness_value;
	METALLIC = metallic_value;
	SPECULAR = specular_value;
#ifdef RG_ORIGINAL_BASE
	if (rg_base_has_orm) {
		vec3 orm = texture(rg_base_orm, UV).rgb;
		ROUGHNESS *= orm.g;
		METALLIC *= orm.b;
		AO = orm.r;
	}
#else
	vec3 colour = look_to_linear(ALBEDO);
	vec3 reference = look_to_linear(mean_texel);
	float value = max(look_luma(reference), 0.0001);
	float up = abs((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y);
	vec3 weights = look_weights(reference, COLOR.rgb, up);
	float green = look_green(reference);
	vec3 verge = look_saturate(mix(reference, colour, look_verge_grain)
		* mix(look_verge_value_earth, look_verge_value_green, green), look_verge_saturation);
	if (look_grass_metres.x > 0.0 && green > 0.0) {
		vec2 grass_uv = look_ground_xz / look_grass_metres.x;
		vec3 grass = look_layer_colour(texture(look_grass_textures, vec3(grass_uv, 0.0)).rgb);
		vec3 hue = look_tint(look_verge_grass_tint, 1.0);
		vec3 painted = mix(grass, hue * look_luma(grass), look_grass_paint.y);
		verge = mix(verge, painted * look_luma(verge) * look_verge_grass_value,
			green * look_verge_grass_pull * look_grass_paint.x);
	}
	vec3 ground = mix(verge, colour, weights.z);
	vec3 yard = colour * clamp(look_yard_luma / value, 1.0, look_yard_lift_max);
	ground = mix(ground, look_saturate(yard, look_yard_saturation), weights.y);
	vec3 kept = max(reference + (colour - reference) * look_keep_grain, vec3(0.0));
	ground = mix(ground, look_saturate(kept * look_keep_tint, look_keep_chroma), look_keep);
	float grain = pow(max(look_luma(colour) / value, 0.001), look_path_detail * look_path_calm);
	vec3 path = look_tint(look_path_tint, look_path_chroma) * min(look_path_luma, value * look_path_lift_max);
	ground = mix(ground, path * grain, weights.x);
	if (look_isles) { ground *= vec3(1.0) - vec3(0.78, 0.69, 0.55) * look_contact(look_ground_xz); }
	ALBEDO = look_from_linear(look_saturate(ground * look_surface_tint, look_local_saturation));
#endif
	if (has_normal_texture) {
		NORMAL_MAP = texture(normal_texture, UV).rgb;
		NORMAL_MAP_DEPTH = normal_scale;
	}
#ifdef LOOK_GROUND_ALPHA
	if (look_fade_cut(VERTEX, VIEW_MATRIX, PROJECTION_MATRIX, FRAGCOORD.xy)) { discard; }
	float covered = texel.a * (use_vertex_alpha ? COLOR.a : 1.0);
#ifndef RG_ORIGINAL_BASE
	if (use_vertex_alpha) {
		float width = max(look_rim.y, 0.001);
		covered = texel.a * smoothstep(look_rim.x - width, look_rim.x + width, COLOR.a);
	}
	covered *= look_opacity;
#endif
#ifdef LOOK_GROUND_CUTOUT
	vec2 cell = floor(UV * 80.0);
	if (covered <= fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453)) { discard; }
#else
	ALPHA = covered;
#endif
#endif
}
