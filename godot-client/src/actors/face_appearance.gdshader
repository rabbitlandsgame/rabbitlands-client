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
#include "res://src/actors/portrait_features.gdshaderinc"
#include "res://src/actors/ancestry_finish.gdshaderinc"

void vertex() {
	neck_rest_position = CUSTOM0.xyz;
}

// The native irises are further apart on the female base. Match the two
// canthi, mouth and chin to the common relief map in the undecorated pose.
// No expression or camera transform can slide the paint over the surface.
vec2 portrait_landmarks(vec3 position, bool female) {
	vec2 p = vec2(position.x, (female ? 1.6359 : 1.6396) - position.y) * 1000.0;
	float orbit = 1.0 - smoothstep(4.0, 49.0, abs(p.y));
	p.x *= mix(1.0, female ? 0.82 : 0.96, 1.0 - smoothstep(21.0, 59.0, abs(p.y)));
	p.y *= mix(female ? 0.93 : 1.02, female ? 0.77 : 0.73, orbit);
	return p;
}

void portrait_finish(inout vec3 skin, inout float matte, vec3 source, vec3 base_skin, vec2 p, float aa, float coverage) {
	vec4 response = texture(portrait_relief, (p + vec2(80.0, 44.0)) / 160.0);
	response -= vec4(159.0, 128.0, 0.0, 128.0) / 255.0;
	vec2 q = vec2(abs(p.x), p.y);
	// The older atlas has its own dark wings, nostrils and mouth corners.
	// Restore some local complexion under the registered detail, restricted
	// to skin pixels. The protected globe and the selected liner stay clear.
	float eye = (1.0 - smoothstep(7.0, 19.0, abs(q.y))) * smoothstep(13.0, 23.0, q.x);
	float orbit = eye * (1.0 - smoothstep(44.0, 56.0, q.x));
	float nostrils = (1.0 - smoothstep(12.0, 21.0, q.x)) * (1.0 - smoothstep(4.0, 10.0, abs(q.y - (female_hands ? 40.0 : 46.0))));
	float sockets = (female_hands ? 0.54 : 0.40) * orbit;
	skin = mix(skin, base_skin * vec3(0.88, 0.80, 0.76), max(sockets, nostrils * 0.44));
	float mouth = 1.0 - smoothstep(21.0, 26.0, q.x);
	float arc = 65.1 - q.x * 0.060;
	float bow = 2.1 * exp(-p.x * p.x * 0.066) * (1.0 - smoothstep(-3.0, 0.0, p.y - arc));
	float lip_height = (female_hands ? 10.8 : 9.2) * (1.0 - pow(min(q.x / 25.0, 1.0), 2.0)) - bow;
	float lips = mouth * (1.0 - smoothstep(lip_height - aa - 0.48, lip_height + aa + 0.78, abs(p.y - arc)));
	float local_light = clamp(dot(source, vec3(0.22, 0.68, 0.10)) * 3.4, 0.43, 1.2);
	float lightness = clamp(dot(base_skin, vec3(0.22, 0.68, 0.10)) * 2.55, 0.24, 1.2);
	float lip_light = mix(0.61, 0.91, local_light) * mix(0.75, 1.08, smoothstep(-1.4, 2.4, p.y - arc));
	vec3 lip_colour = pigment_linear(portrait_lips.rgb) * lightness * lip_light;
	vec3 paint = mix(skin, lip_colour, lips * 0.86);
	// Soften the two dark corners left by the original mouth texture.
	vec2 edge = (q - vec2(25.0, 66.0)) / vec2(5.9, 4.9);
	float corner = exp(-dot(edge, edge));
	paint = mix(paint, base_skin * vec3(0.87, 0.76, 0.73), corner * (1.0 - lips) * 0.78);
	float reflection = exp(-q.x*q.x*0.007 - pow(abs(q.y - arc - 4.6) * 0.63, 2.0));
	paint += vec3(0.061, 0.041, 0.029) * reflection * lips;
	float seam = rl_stroke(q, vec2(0.0, 65.0), vec2(23.7, 63.8), vec2(0.68, 0.58), aa);
	paint *= 1.0 - 0.76 * seam;
	paint *= max(0.26, 1.0 + response.r * (1.41 - 0.24 * nostrils + (0.62 * portrait_detail.y - 0.38) * eye));
	paint *= vec3(1.0) + vec3(0.25, -0.53, -0.66) * response.g;
	paint = portrait_accents(paint, p, aa, local_light, lips);
	skin = mix(skin, paint, coverage);
	matte = max(0.34, matte - coverage * (0.22 * response.b + 0.12 * lips));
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
	// Three narrow triangles beneath the native male eye share the
	// outside column of the atlas. At that width a filtered texel also
	// samples the opposite edge. Continue the adjacent cheek island
	// between the same endpoints, without moving any mesh UVs.
	vec2 paint_uv = UV;
	if (portrait_body && !female_hands && UV.x > .997 && UV.y > .354 && UV.y < .378
			&& neck_rest_position.x < -.015 && neck_rest_position.z > .055
			&& abs(neck_rest_position.y - 1.628) < .010) {
		paint_uv = vec2(.0208, .5681 + (UV.y - .3551) * 1.037);
	}
	vec3 original = pigment_linear(texture(base_texture, paint_uv).rgb) * base;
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
	float brow_region = mask.b;
	float peak = max(original.r, max(original.g, original.b));
	// Neutralize the authored iris hue, retaining its pupil and highlights.
	// Preserve the selected pigment without boosting bright iris texels into
	// a luminous disc. The original pupil and catchlight stay in the texture.
	vec3 iris = eye_dye * min(peak * 1.6, 1.0);
	float matte = roughness;
	if (natural_iris) {
		float eye_value = dot(eye_dye, vec3(0.2126, 0.7152, 0.0722));
		vec3 iris_pigment = mix(eye_dye, vec3(eye_value), 0.12);
		iris = iris_pigment * min(peak, 0.85);
	}
	float highlight = smoothstep(0.55, 0.9, min(original.r, min(original.g, original.b)));
	eye = mix(eye, mix(iris, original, highlight), mask.g);
	bool facial = neck_rest_position.z > 0.018 && abs(neck_rest_position.x) < 0.081;
	if (portrait_eyes && facial && abs(neck_rest_position.y - 1.638) < 0.026) {
		vec2 here = neck_rest_position.xy * 1000.0;
		// Anchor to the painted pupil inside each UV island. The authored
		// region mask extends beyond it, especially on the outer left lid.
		vec2 centre = female_hands ? vec2(36.3, 1636.3) : vec2(31.1, 1641.1);
		if (here.x < 0.0) {
			centre = female_hands ? vec2(-35.6, 1636.5) : vec2(-32.0, 1641.2);
		}
		vec2 radial = (here - centre) / (female_hands ? 8.2 : 6.75);
		float pixel = max(0.04, 0.42 * length(fwidth(radial)));
		float r = length(radial);
		float rim = smoothstep(0.68 - pixel, 0.98 + pixel, r);
		float pupil = 1.0 - smoothstep(0.35 - pixel, 0.47 + pixel, r);
		float arc = smoothstep(0.06, 0.65, -radial.y);
		// The old protection mask includes some lid skin. Keep the neutral
		// whites and iris while letting this fringe take the complexion.
		float warmth = (original.r - original.b) / max(original.r, 0.002);
		float sclera = (1.0 - smoothstep(0.21, 0.50, warmth)) * smoothstep(0.21, 0.47, peak);
		float globe = 1.0 - smoothstep(1.42, 1.94, length(radial * vec2(1.0, 2.0)));
		float cornea = 1.0 - smoothstep(0.86 - pixel, 1.0 + pixel, r);
		mask.g *= cornea * (1.0 - 0.90 * sclera);
		mask.r = max(mask.r * max(mask.g, sclera), globe * sclera);
		eye = mix(original, mix(iris, original, highlight), mask.g);
		float disc = mask.r * mask.g;
		float lid = smoothstep(-0.15, 0.80, radial.y);
		float margin = smoothstep(0.78 - pixel, 1.03 + pixel, r);
		float lower_lid = smoothstep(0.75 - pixel, 1.0 + pixel, -radial.y);
		float limbus = disc * (1.0 - margin);
		// The source mask includes the pink corners. Restrict the cool
		// sclera to the opening so a dark complexion still frames the eye.
		float white = mask.r * (1.0 - mask.g) * (1.0 - smoothstep(0.46, 0.99, abs(radial.y)));
		eye = mix(eye, vec3(0.68, 0.62, 0.57), white * (0.76 - 0.40 * lid));
		eye *= 1.0 - disc * (0.62 * rim + 0.73 * pupil);
		eye *= 1.0 - mask.r * (0.12 + 0.37 * lid);
		eye += (eye_dye * 0.13 + vec3(0.053, 0.041, 0.021)) * arc * limbus * (1.0 - rim);
		mask.r *= 1.0 - disc * lower_lid * 0.86;
		float glint = rl_dot(radial, vec2(-0.27, 0.31), 0.145, pixel);
		glint += 0.36 * rl_dot(radial, vec2(0.33, -0.49), 0.088, pixel);
		EMISSION = vec3(1.0, 0.94, 0.88) * glint * disc * min(1.0, 0.052 / (pixel * pixel));
		matte = mix(matte, 0.32, limbus);
		eye = mix(eye, vec3(dot(eye, vec3(0.23, 0.68, 0.09))), 0.18 * disc);
		eye = portrait_iris(eye, radial, pixel, disc);
	}
	vec2 p = portrait_landmarks(neck_rest_position, female_hands);
	float aa = max(0.17, length(fwidth(p)) * 0.37);
	if (portrait_body && facial && abs(neck_rest_position.y - 1.604) < 0.099) {
		float cover = smoothstep(0.025, 0.051, neck_rest_position.z);
		vec3 plain = recolor_skin ? pigment_skin(skin_color.rgb) : reference * pigment_linear(skin_tint.rgb);
		if (portrait_brow.z > 0.5) {
			float band = smoothstep(0.012, 0.038, neck_rest_position.z);
			float fade = band * smoothstep(-43.0, -35.0, p.y) * (1.0 - smoothstep(-11.0, -5.0, p.y));
			skin = portrait_brow_base(skin, plain, p, mask.b);
			brow_region = fade > 0.0 ? brow_coverage(p) * fade : 0.0;
		}
		cover *= (1.0 - smoothstep(53.0, 71.0, abs(p.x))) * smoothstep(-44.0, -27.0, p.y);
		cover *= (1.0 - smoothstep(81.0, 110.0, p.y)) * (1.0 - mask.r);
		if (cover > 0.0) {
			portrait_finish(skin, matte, original, plain, p, aa, cover);
		}
	}
	if (orbit_negative.w > .0) {
		vec3 gleam = vec3(.0);
		ancestry_finish(skin, eye, matte, gleam, original, mask, eye_dye, neck_rest_position);
		EMISSION = gleam;
	}
	ALBEDO = mix(skin, eye, mask.r);
	ALBEDO = apply_stubble(ALBEDO, UV * mask_uv_scale + mask_uv_offset, neck_rest_position);
	vec3 brow = pigment_linear(hair_tint.rgb) * mix(peak, 0.54 + 0.32 * peak, portrait_grey);
	if (portrait_body && portrait_brow.z > 0.5) {
		brow = pigment_linear(hair_tint.rgb) * mix(0.34, 0.86, portrait_grey) + skin * 0.043;
		brow = portrait_brow_ink(brow, p, portrait_grey, aa);
	}
	ALBEDO = mix(ALBEDO, brow, brow_region);
	ROUGHNESS = matte;
	finish_hands(neck_rest_position, UV, ALBEDO, ROUGHNESS);
	ALBEDO = pigment_albedo(ALBEDO);
	if (use_normal) {
		NORMAL_MAP = texture(normal_texture, UV).rgb;
		NORMAL_MAP_DEPTH = normal_scale;
	}
}
