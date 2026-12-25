shader_type spatial;
// All nine imported animals have two-sided surfaces (ears, fins, feathers).
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://src/actors/appearance_pigment.gdshaderinc"

uniform sampler2D coat_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D coat_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool has_normal = false;
uniform bool use_vertex_colour = false;
uniform bool use_metallic_map = false;
uniform bool use_roughness_map = false;
uniform sampler2D metallic_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_map : filter_linear_mipmap, repeat_enable;
uniform vec4 metallic_channel = vec4(0.0,0.0,1.0,0.0);
uniform vec4 roughness_channel = vec4(0.0,1.0,0.0,0.0);
uniform float normal_strength = 1.0;
uniform vec4 base_colour : source_color = vec4(1.0);
uniform vec4 coat_colour : source_color = vec4(1.0);
uniform vec4 accent_colour : source_color = vec4(0.2,0.2,0.2,1.0);
uniform float coat_strength = 0.8;
uniform float pattern_strength = 0.7;
uniform float pattern_scale = 1.0;
uniform int pattern = 0;
uniform float roughness = 0.8;
uniform float metallic = 0.0;
uniform float specular = 0.35;
uniform vec3 frame_origin = vec3(0.0);
uniform float value_mid = 0.18;
uniform float marking_size = 0.14;
uniform float pale_points = 0.60;
uniform float face_blend = 0.0;
uniform bool is_shell = false;
uniform bool is_stag = false;
uniform bool is_rat = false;

varying vec3 hide_position;
varying float coat_mask;

void vertex() {
	// The same space on both sides of a UV seam, even during a gallop.
	// Ground is 0, the back is about 1 and the shoulder is at z = 0.
	hide_position = (CUSTOM0.xyz - frame_origin) * pattern_scale;
	coat_mask = COLOR.a;
}

// Cell seeds use only small arithmetic. Trigonometric hashes varied visibly
// across graphics drivers, especially on the smaller browser cards.
vec3 seed(vec2 cell) {
	vec3 h = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yzx + 33.33);
	return fract((h.xxy + h.yzz) * h.zyx);
}

// Stagger two scales of softly rimmed dapples. Keep each mark inside its
// cell, and fade the whole layer before the smallest marks become specks.
vec2 dapple(vec2 field) {
	vec2 q = field + 0.11 * sin(field.yx * vec2(1.67, 1.14));
	q.x += 0.47 * mod(floor(q.y), 2.0);
	vec3 jitter = seed(floor(q));
	vec2 offset = fract(q) - 0.5 - (jitter.xy - 0.5) * 0.21;
	float radius = length(offset * vec2(1.05, 1.0)) / (0.18 + jitter.z * 0.192);
	float spot = 1.0 - smoothstep(0.50, 1.0, radius);
	float middle = spot * smoothstep(0.28, 0.76, jitter.x) * (1.0 - smoothstep(0.12, 0.92, radius));
	return vec2(spot, middle) * (0.42 + 0.58 * jitter.z);
}

vec2 brindle(vec2 field, float height) {
	// Bent, tapering strokes. A second, shorter tine branches off the
	// longer guards at the spine. Mip-like coverage is handled below.
	float sweep = 0.31 * sin(field.y * 1.34 + 0.65 * sin(field.x)) + 0.52 * height;
	float phase = field.x + sweep + 0.113 * sin(field.x * 2.3 + field.y * 0.8);
	float width = 0.042 + 0.132 * smoothstep(0.31, 0.97, height + 0.21 * sin(2.6 * phase));
	float guard = 1.0 - smoothstep(width * 0.48, width + 0.041, abs(fract(phase) - 0.5));
	float fork = 1.0 - smoothstep(0.025, 0.126, abs(fract(phase + 0.39 - height * 0.19) - 0.5));
	return vec2(max(guard, fork * smoothstep(0.61, 0.93, height) * 0.83), 0.0);
}

void fragment() {
	vec3 paint = pigment_linear(texture(coat_texture, UV).rgb);
	vec3 bind_point = hide_position / pattern_scale + frame_origin;
	vec3 original = paint * pigment_linear(base_colour.rgb);
	if (use_vertex_colour) { original *= COLOR.rgb; }
	float light = dot(original, vec3(0.2126, 0.7152, 0.0722));
	float value = light / max(0.015, value_mid);
	vec3 p = hide_position;
	// Retain the actual painted light, dark spots and cream socks. A
	// salamander's indigo and a cheetah's gold have different midtones.
	float dark = smoothstep(0.022, 0.38, value);
	float cream = pale_points * smoothstep(0.42, 0.72, light);
	float cheek = smoothstep(-0.065, 0.14, p.z);
	float face = face_blend * cheek * (1.0 - smoothstep(0.99, 1.30, p.y));
	float mask = mix(coat_mask, 1.0, face) * dark * (1.0 - cream) * smoothstep(0.049, 0.16, p.y);
	// Keep eyes and nose leather, even when the coat runs under the jaw.
	float glisten = smoothstep(0.32, 0.84, light);
	mask *= 1.0 - cheek * max(glisten, 1.0 - smoothstep(0.008, 0.075, value));
	if (is_shell) {
		// Blue crystal faces keep the colour at their tips.
		mask *= 1.0 - 0.91 * smoothstep(0.07, 0.34, original.b - original.r);
	}
	if (is_stag) {
		// Antlers, pendants and flames, including the rear pair.
		mask *= 1.0 - smoothstep(0.97, 1.105, p.y);
	}
	if (is_rat) {
		// The ear cups, pads and tail have their own bones. Carry the
		// warm chestnut up the brow, keeping both eyes and muzzle bare.
		float face_band = smoothstep(1.37, 1.57, bind_point.z);
		vec3 eye = bind_point.x < 0.0 ? vec3(-.154, 1.486, 1.381) : vec3(.180, 1.447, 1.412);
		float eyelid = 1.0 - smoothstep(.099, .16, length(bind_point - eye));
		mask *= (1.0 - max(eyelid, face_band)) * smoothstep(-1.392, -1.119, bind_point.z);
	}
	vec3 coat = pigment_linear(coat_colour.rgb);
	vec3 accent = pigment_linear(accent_colour.rgb);
	// A cool dark spine, warm guard hairs on the flanks and pale belly.
	float ridge = smoothstep(0.79, 1.03, p.y);
	float points = (1.0 - smoothstep(0.17, 0.40, p.y)) * 0.48;
	float bib = (1.0 - smoothstep(0.34, 0.69, p.y)) * smoothstep(-0.53, 0.15, p.z);
	vec3 base = mix(coat, accent, 0.32 * ridge + points);
	base = mix(base, vec3(0.75, 0.61, 0.43), 0.19 * bib);
	float relief = clamp(0.19 + 0.81 * sqrt(value), 0.14, 1.52);
	vec3 colour = mix(original, base * relief, coat_strength * mask);
	if (pattern != 0) {
		// Wrap down the flanks and over the spine, sweeping towards the
		// rump. Left and right meet without a seam on the centre line.
		vec2 field = vec2(p.z - 0.21 * p.y, p.y - 0.58 * abs(p.x)) / max(marking_size, 0.03);
		field += 0.07 * sin(6.0 * field.yx + 1.79 * field) + 0.044 * sin(10.2 * field);
		float filter_width = max(length(dFdx(field)), length(dFdy(field)));
		float flank = smoothstep(0.29, 0.61, p.y) * (1.0 - smoothstep(0.07, 0.37, p.z));
		vec2 marks;
		if (pattern == 1) {
			marks = dapple(field) + 0.56 * dapple(field * 1.58 + 4.05);
		} else {
			marks = brindle(field * 1.03, p.y);
		}
		float amount = mask * coat_mask * flank * pattern_strength * (1.0 - smoothstep(0.19, 0.85, filter_width));
		colour = mix(colour, accent * relief, min(1.0, marks.x) * amount);
		colour += (coat + vec3(0.18, 0.15, 0.09)) * marks.y * amount * 0.325;
	}
	ALBEDO = pigment_albedo(colour);
	ROUGHNESS = roughness;
	METALLIC = metallic;
	SPECULAR = specular;
	if (use_metallic_map) { METALLIC *= dot(texture(metallic_map,UV),metallic_channel); }
	if (use_roughness_map) { ROUGHNESS *= dot(texture(roughness_map,UV),roughness_channel); }
	if (has_normal) {
		NORMAL_MAP = texture(coat_normal, UV).rgb;
		NORMAL_MAP_DEPTH = normal_strength;
	}
}
