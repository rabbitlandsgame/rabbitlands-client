shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
#include "res://src/actors/appearance_pigment.gdshaderinc"
#include "res://src/actors/stubble_pigment.gdshaderinc"

uniform sampler2D base_texture : source_color, filter_linear_mipmap, repeat_enable;
// Linear data: R protects the whole eye from skin dye, G selects the iris,
// B selects source brow pigment or authored fine hair strokes on bare brows.
// All use the original head UV atlas.
uniform sampler2D region_texture : filter_linear_mipmap, repeat_enable;
uniform vec2 mask_uv_scale = vec2(1.0);
uniform vec2 mask_uv_offset = vec2(0.0);
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool use_normal = false;
uniform float normal_scale = 1.0;
uniform vec4 base_color : source_color = vec4(1.0);
uniform vec4 skin_tint : source_color = vec4(1.0);
uniform vec4 skin_reference : source_color = vec4(1.0);
uniform vec4 skin_color : source_color = vec4(1.0);
uniform bool recolor_skin = false;
uniform bool use_regions = true;
uniform vec4 eye_tint : source_color = vec4(1.0);
uniform bool natural_iris = false;
uniform vec4 hair_tint : source_color = vec4(1.0);
uniform float roughness = 0.85;
#include "res://src/actors/shirt_neckline.gdshaderinc"
#include "res://src/actors/hand_pigment.gdshaderinc"

void vertex() {
	neck_rest_position = CUSTOM0.xyz;
}

void fragment() {
	if (smooth_shirt_neckline && below_shirt_neckline(neck_rest_position)) { discard; }
	// A few very narrow triangles can turn over as the fingers close.
	// Keep the outward shading of the continuous hand surface.
	if (!FRONT_FACING && abs(neck_rest_position.x) > 0.723) {
		NORMAL = -NORMAL;
	}
	vec3 base = pigment_linear(base_color.rgb);
	vec3 reference = pigment_linear(skin_reference.rgb);
	vec3 eye_dye = pigment_linear(eye_tint.rgb);
	vec3 original = pigment_linear(texture(base_texture, UV).rgb) * base;
	original = hand_pigment(original, reference, neck_rest_position);
	vec3 mask = use_regions ? texture(region_texture, UV * mask_uv_scale + mask_uv_offset).rgb : vec3(0.0);
	vec3 skin = original * pigment_linear(skin_tint.rgb);
	if (recolor_skin) {
		// Divide in linear space, then apply the selected color. Retain a
		// little local pigment variation without letting the source race hue
		// overwhelm a blue, gray or brown selection.
		vec3 detail = original / max(reference, vec3(0.005));
		float value = dot(original, vec3(0.2126, 0.7152, 0.0722)) /
			max(dot(reference, vec3(0.2126, 0.7152, 0.0722)), 0.005);
		skin = pigment_skin(skin_color.rgb) * mix(vec3(value), detail, 0.2);
	}
	vec3 eye = original;
	float peak = max(original.r, max(original.g, original.b));
	// Neutralize the authored iris hue, retaining its pupil and highlights.
	// Preserve the selected pigment without boosting bright iris texels into
	// a luminous disc. The original pupil and catchlight stay in the texture.
	vec3 iris = eye_dye * min(peak * 1.6, 1.0);
	if (natural_iris) {
		float eye_value = dot(eye_dye, vec3(0.2126, 0.7152, 0.0722));
		vec3 iris_pigment = mix(eye_dye, vec3(eye_value), 0.12);
		iris = iris_pigment * min(peak, 0.85);
	}
	float highlight = smoothstep(0.55, 0.9, min(original.r, min(original.g, original.b)));
	eye = mix(eye, mix(iris, original, highlight), mask.g);
	ALBEDO = mix(skin, eye, mask.r);
	ALBEDO = apply_stubble(ALBEDO, UV * mask_uv_scale + mask_uv_offset);
	ALBEDO = mix(ALBEDO, vec3(peak) * pigment_linear(hair_tint.rgb), mask.b);
	ROUGHNESS = roughness;
	finish_hands(neck_rest_position, UV, ALBEDO, ROUGHNESS);
	ALBEDO = pigment_albedo(ALBEDO);
	if (use_normal) {
		NORMAL_MAP = texture(normal_texture, UV).rgb;
		NORMAL_MAP_DEPTH = normal_scale;
	}
}
