shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://src/actors/appearance_pigment.gdshaderinc"
#include "res://src/actors/stubble_pigment.gdshaderinc"
#include "res://src/actors/shirt_neckline.gdshaderinc"
#include "res://src/actors/hand_pigment.gdshaderinc"
#include "res://src/actors/portrait_features.gdshaderinc"

uniform sampler2D base_texture : source_color, filter_linear_mipmap, repeat_enable;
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
uniform vec4 hair_tint : source_color = vec4(1.0);
uniform float roughness = 0.85;
uniform sampler2D portrait_paint : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D portrait_regions : filter_linear_mipmap, repeat_disable;
uniform sampler2D portrait_normal : hint_normal, filter_linear_mipmap, repeat_disable;
// The High geometry now owns broad planes; this map carries only pore/paint
// microrelief instead of reapplying the coarse source's geometric residual.
uniform float portrait_normal_strength = 0.30;
// Only the retained eye patch receives the corneal response. Skin/lid paint
// around it keeps the ordinary head roughness and microrelief strength.
uniform bool portrait_eye_surface = false;
uniform vec4 portrait_eye_centers = vec4(-0.035, 0.079, 0.032, 0.079);
uniform vec2 portrait_iris_radii = vec2(0.007, 0.007);
uniform vec2 portrait_landmarks = vec2(0.075, 1000.0);
uniform vec4 portrait_bounds = vec4(-0.105, 0.105, -0.075, 0.205);

void vertex() {
	neck_rest_position = CUSTOM0.xyz;
}

void fragment() {
	if (smooth_shirt_neckline && below_shirt_neckline(neck_rest_position)) { discard; }
	// COLOR.g marks vertices whose High sculpt supplies an outward normal.
	// A few near-degenerate source cuts can reverse in screen space; undo
	// Godot's back-face normal flip only for that authored normal field.
	if (!FRONT_FACING && (COLOR.g > 0.5 || abs(neck_rest_position.x) > 0.723)) {
		NORMAL = -NORMAL;
	}
	vec2 atlas_uv = UV * mask_uv_scale + mask_uv_offset;
	vec3 base = pigment_linear(base_color.rgb);
	vec3 reference = pigment_linear(skin_reference.rgb);
	vec3 eye_dye = pigment_linear(eye_tint.rgb);
	vec3 original = pigment_linear(texture(base_texture, UV).rgb) * base;
	original = hand_pigment(original, reference, neck_rest_position);
	vec3 mask = use_regions ? texture(region_texture, atlas_uv).rgb : vec3(0.0);
	vec4 paint = texture(portrait_paint, UV2);
	vec4 detail = texture(portrait_regions, UV2);
	float coverage = COLOR.r * paint.a;
	original = mix(original, pigment_linear(paint.rgb) * base, coverage);
	mask = mix(mask, detail.rgb, coverage);
	vec3 skin = original * pigment_linear(skin_tint.rgb);
	// The authored lip roughness band doubles as a compact pigment selector.
	// eyes/brows are excluded, and the nose stays above this range. This keeps
	// warm vermilion detail through skin selection without another texture.
	float lip_pigment = coverage * (1.0 - mask.r) * (1.0 - mask.b) *
		(1.0 - smoothstep(0.59, 0.71, detail.a));
	if (recolor_skin) {
		vec3 pigment = original / max(reference, vec3(0.005));
		float value = dot(original, vec3(0.2126, 0.7152, 0.0722)) /
			max(dot(reference, vec3(0.2126, 0.7152, 0.0722)), 0.005);
		// Retain the authored local warm/cool paint while the selected skin
		// color continues to own the broad pigment of the head and body.
		skin = pigment_skin(skin_color.rgb) * mix(vec3(value), pigment, mix(mix(0.20, 0.50, coverage), 0.85, lip_pigment));
	}
	vec2 head_xy = vec2(mix(portrait_bounds.x, portrait_bounds.y, UV2.x), mix(portrait_bounds.w, portrait_bounds.z, UV2.y));
	vec2 p = vec2(1000.0 * head_xy.x, (portrait_landmarks.x - head_xy.y) * portrait_landmarks.y);
	float orbit = 1.0 - smoothstep(7.0, 19.0, abs(p.y));
	p.x *= mix(1.0, female_hands ? 0.83 : 0.96, 1.0 - smoothstep(21.0, 67.0, abs(p.y)));
	p.y *= mix(1.0, 0.85, 1.0 - smoothstep(5.0, 59.0, abs(p.y)));
	float aa = max(0.17, length(fwidth(p)) * 0.37);
	float brow = mask.b;
	if (!portrait_eye_surface) {
		vec3 lip_base = mix(original, vec3(0.344, 0.123, 0.110), 0.34);
		skin = mix(skin, lip_base, lip_pigment * 0.40);
	}
	// Eye partitions include strips of cheek and eyelid. Only the actual
	// eye pixels are excluded from the painted detail, on both sides.
	if (portrait_body && coverage > 0.0) {
		// The projection supplies its own lip boundary and lid texture.
		// Fit the actual swatch and markings to that artwork.
		vec3 plain = recolor_skin ? pigment_skin(skin_color.rgb) : reference * pigment_linear(skin_tint.rgb);
		float local_light = clamp(dot(original, vec3(0.22, 0.68, 0.10)) * 3.4, 0.43, 1.2);
		float tone = clamp(dot(plain, vec3(0.22, 0.68, 0.10)) * 2.55, 0.24, 1.2);
		vec3 tint = pigment_linear(portrait_lips.rgb) * tone * mix(0.50, 1.0, local_light);
		skin = mix(skin, tint, lip_pigment * 0.45);
		if (portrait_brow.z > 0.5) {
			float band = smoothstep(-43.0, -35.0, p.y) * (1.0 - smoothstep(-11.0, -5.0, p.y));
			skin = portrait_brow_base(skin, plain, p, mask.b * coverage);
			brow = band > 0.0 ? brow_coverage(p) * band : 0.0;
		}
		vec4 relief = texture(portrait_relief, (p + vec2(80.0, 44.0)) / 160.0);
		float lids = orbit * smoothstep(13.0, 22.0, abs(p.x)) * (1.0 - smoothstep(41.0, 52.0, abs(p.x)));
		skin *= 1.0 + (relief.r - 159.0 / 255.0) * lids * (0.35 + 0.97 * portrait_detail.y);
		skin = mix(skin, portrait_accents(skin, p, aa, local_light, lip_pigment), coverage * (1.0 - mask.r));
	}
	skin = apply_stubble(skin, atlas_uv, neck_rest_position);
	float peak = max(original.r, max(original.g, original.b));
	float eye_value = dot(eye_dye, vec3(0.2126, 0.7152, 0.0722));
	vec3 natural_eye = mix(eye_dye, vec3(eye_value), 0.16);
	vec3 iris = natural_eye * min(peak * 2.85, 0.88);
	float catchlight = 0.0;
	float white_lid = 1.0;
	if (portrait_eye_surface) {
		// Canonical atlas coordinates follow the selected face and animation.
		// Warm crypts around the pupil vary the selected hue locally, instead
		// of multiplying the entire iris into one uniform green/blue disc.
		vec2 center = head_xy.x < 0.0 ? portrait_eye_centers.xy : portrait_eye_centers.zw;
		float radius = head_xy.x < 0.0 ? portrait_iris_radii.x : portrait_iris_radii.y;
		vec2 plane = (head_xy - center) / max(radius, 0.001);
		plane.y += 0.11;
		float radial = length(plane);
		float inner_radius = (radial - 0.48) / 0.16;
		float collarette = exp(-inner_radius * inner_radius);
		vec3 warm_crypt = vec3(0.26, 0.16, 0.055) * clamp(eye_value / 0.17, 0.45, 1.4);
		natural_eye = mix(natural_eye, warm_crypt, collarette * 0.43);
		// The limbal edge keeps the selected hue in a darker, less saturated
		// ring. Warm inner crypts and a cooler outer iris remain one dye.
		float outer_iris = smoothstep(0.68, 0.98, radial);
		natural_eye = mix(natural_eye, natural_eye * vec3(0.78, 0.82, 0.86), outer_iris * 0.45);
		// Keep the painted fibers and center the pupil on the actual iris.
		// The top lid shades the iris and the outer edge darkens the rim.
		float fiber = clamp(0.69 + 2.85 * peak, 0.69, 1.28);
		float lid = 1.0 - 0.34 * smoothstep(-0.05, 0.67, plane.y);
		white_lid = 1.0 - 0.39 * smoothstep(-0.25, 0.60, plane.y)
			- 0.24 * smoothstep(0.80, 2.1, abs(plane.x));
		float rim = 1.0 - 0.62 * smoothstep(0.77, 0.95, radial);
		vec3 pigment = natural_eye * fiber * rim * lid + vec3(0.017);
		iris = mix(vec3(0.010), pigment, smoothstep(0.22, 0.347, radial));
		// Keep the small highlight attached to the painted iris through
		// blinks and face edits. Fade it as it falls below a pixel.
		float distance_uv = distance(plane, vec2(-0.245, 0.295));
		float pixel = max(0.035, 0.5 * fwidth(distance_uv));
		iris = portrait_iris(iris, plane, pixel, coverage * mask.g);
		iris *= 0.88 - 0.22 * smoothstep(-0.23, 0.66, plane.y);
		float disc = 1.0 - smoothstep(0.18 - pixel, 0.18 + pixel, distance_uv);
		catchlight = coverage * mask.g * disc * min(1.0, 0.044 / (pixel * pixel));
	}
	float highlight = smoothstep(0.38, 0.72, min(original.r, min(original.g, original.b)));
	vec3 white = original * mix(1.0, 0.74 * white_lid, coverage);
	vec3 eye = mix(white, mix(iris, original, highlight), mask.g);
	ALBEDO = mix(skin, eye, mask.r);
	// The brow mask and the dark painted hairs overlap. Rebuild the
	// underlying skin before dyeing them so the art cannot show through
	// as a black outline around a light brow.
	if (portrait_body && portrait_brow.z > 0.5) {
		vec3 dye = pigment_linear(hair_tint.rgb) * mix(0.34, 0.86, portrait_grey) + skin * 0.043;
		ALBEDO = mix(ALBEDO, portrait_brow_ink(dye, p, portrait_grey, aa), brow * coverage);
	} else if (mask.b > 0.0) {
		vec3 under = recolor_skin ? pigment_skin(skin_color.rgb) : reference * pigment_linear(skin_tint.rgb);
		float grain = smoothstep(0.023, 0.14, peak);
		float amount = mask.b * (1.0 - smoothstep(0.06, 0.43, peak));
		vec3 fibers = pigment_linear(hair_tint.rgb) * mix(0.46, 0.76, grain);
		fibers = mix(fibers, vec3(dot(fibers, vec3(0.2126, 0.7152, 0.0722))), 0.49);
		vec3 dyed = mix(under * 0.86, fibers + vec3(0.004), amount * (0.885 - 0.065 * grain));
		ALBEDO = mix(ALBEDO, dyed, smoothstep(0.02, 0.67, mask.b) * coverage);
	}
	ROUGHNESS = mix(roughness, detail.a, coverage);
	finish_hands(neck_rest_position, UV, ALBEDO, ROUGHNESS);
	ALBEDO = pigment_albedo(ALBEDO);
	EMISSION = vec3(0.83 * catchlight);
	float cornea = portrait_eye_surface ? coverage * mask.r : 0.0;
	SPECULAR = mix(0.50, mix(mix(0.24, 0.32, lip_pigment), 0.48, cornea), coverage);
	CLEARCOAT = cornea * 0.12;
	CLEARCOAT_ROUGHNESS = 0.10;
	// UV2 was baked once into this High-only mesh from the canonical head.
	// Derivative tangents follow the animated surface, so texture details stay
	// attached through head turns, skeletal animation and facial proportions.
	vec3 dpdx = dFdx(VERTEX);
	vec3 dpdy = dFdy(VERTEX);
	vec2 duvdx = dFdx(UV2);
	vec2 duvdy = dFdy(UV2);
	float determinant = duvdx.x * duvdy.y - duvdx.y * duvdy.x;
	if (coverage > 0.001 && abs(determinant) > 0.00000001) {
		vec3 n = normalize(NORMAL);
		vec3 t = normalize((dpdx * duvdy.y - dpdy * duvdx.y) * sign(determinant));
		t = normalize(t - n * dot(t, n));
		vec3 b = normalize((-dpdx * duvdy.x + dpdy * duvdx.x) * sign(determinant));
		b = normalize(b - n * dot(b, n) - t * dot(b, t));
		vec2 xy = texture(portrait_normal, UV2).rg * 2.0 - 1.0;
		float strength = coverage * mix(portrait_normal_strength, 0.90, cornea);
		xy *= strength;
		vec3 mapped = vec3(xy, sqrt(max(1.0 - dot(xy, xy), 0.01)));
		NORMAL = normalize(t * mapped.x + b * mapped.y + n * mapped.z);
	}
}
