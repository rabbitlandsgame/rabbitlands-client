// The native Low and Medium faces and the optional High projection use
// different UVs. Share controls in the same eye-to-chin frame as the RL head.
#include "res://src/actors/portrait_marks.gdshaderinc"
#include "res://src/actors/portrait_light.gdshaderinc"

uniform bool portrait_body = false;
uniform bool portrait_eyes = false;
uniform float portrait_grey = 0.0;
uniform sampler2D portrait_relief : filter_linear_mipmap, repeat_disable;
uniform vec4 portrait_lips : source_color = vec4(1.0);
uniform vec4 portrait_detail = vec4(0.0); // freckles, liner, wing, age
uniform vec2 portrait_marks = vec2(0.0);
uniform sampler2D portrait_brows : filter_linear_mipmap, repeat_disable;
uniform vec3 portrait_brow = vec3(0.0); // shape, thickness, atlas available

float portrait_spots(vec2 p, float aa) {
	vec2 cell = floor(p * 0.30);
	vec3 h = fract(vec3(cell.xyx) * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yzx + 33.33);
	vec3 seed = fract((h.xxy + h.yzz) * h.zyx);
	vec2 offset = (fract(p * 0.30) - 0.20 - 0.60 * seed.xy) * 3.33;
	float spot = rl_dot(offset, vec2(0.0), 0.18 + 0.48 * seed.z, aa);
	return spot * smoothstep(0.35, 0.95, seed.z);
}

// Same four hand-painted brow masks as the animated head. Interpolate the
// quarter-step selection at the native orbital landmarks, in the rest pose.
float brow_coverage(vec2 p) {
	float x = abs(p.x);
	float u = female_hands ? 0.00347 * x + 0.000007 * x * max(x - 37.0, 0.0)
		: 0.00383 * x + 0.000015 * x * max(x - 30.0, 0.0);
	vec2 uv = vec2(0.37 + sign(p.x) * u, (female_hands ? 0.647 : 0.643) + p.y * 0.00346);
	vec4 style = clamp(1.0 - abs(vec4(portrait_brow.x) - vec4(0.0, 1.0, 2.0, 3.0)), 0.0, 1.0);
	float strength = dot(texture(portrait_brows, uv), style);
	float thick = max(0.0, portrait_brow.y);
	float thin = max(0.0, -portrait_brow.y);
	float spread = dot(texture(portrait_brows, uv, 1.65 * thick), style);
	strength = max(strength, spread * (1.0 + 0.62 * thick));
	float density = (strength - 0.035 - 0.17 * thin) / (0.50 + 0.12 * thick);
	return 0.91 * pow(clamp(density, 0.0, 1.0), 0.83 - 0.23 * thick + 0.44 * thin);
}

// The region mask encloses some forehead skin as well as the old
// painted eyebrows. Fill in just the dark roots before the fitted brows.
vec3 portrait_brow_base(vec3 skin, vec3 plain, vec2 p, float region) {
	vec3 weights = vec3(0.22, 0.68, 0.10);
	float value = dot(skin, weights) / max(0.005, dot(plain, weights));
	float dye = 1.0 - smoothstep(0.55, 1.23, value);
	float x = abs(p.x);
	float arc = -17.5 - 3.0 * sin(clamp((x - 21.0) * .102, -1.55, 2.13));
	float arch = (1.0 - smoothstep(5.3, 14.2, abs(p.y - arc))) * smoothstep(4.2, 12.1, x);
	arch *= 1.0 - smoothstep(43.0, 59.0, x);
	vec3 forehead = plain * mix(1.22, 1.04, smoothstep(-21.0, -9.0, p.y));
	float cover = max(arch, smoothstep(0.10, 0.39, region) * dye);
	return mix(skin, forehead, cover);
}

vec3 portrait_accents(vec3 paint, vec2 p, float aa, float local_light, float lips) {
	vec2 q = vec2(abs(p.x), p.y);
	paint = portrait_light(paint, p, lips, 1.0, portrait_detail.w, aa);
	float wing = rl_stroke(q, vec2(43.0, -1.7), vec2(48.0 + portrait_detail.z * 8.0, -5.6),
		vec2(1.4, 0.18), aa);
	float feather = smoothstep(42.3, 46.2, q.x);
	paint *= 1.0 - 0.72 * wing * feather * portrait_detail.z * portrait_detail.y;
	float cheeks = (1.0 - smoothstep(8.0, 21.0, abs(p.y - 20.0))) * (1.0 - smoothstep(44.0, 56.0, q.x));
	paint *= 1.0 - vec3(0.37, 0.56, 0.59) * portrait_spots(p, aa) * portrait_detail.x * cheeks;
	if (portrait_detail.w > 0.0) {
		// Let the cheek and eye creases curve with the socket and fade
		// into their surroundings at both ends.
		float t = clamp((q.y - 40.0) / 33.0, 0.0, 1.0);
		float smile = 1.0 - smoothstep(0.18, 2.6 + aa, abs(q.x - 16.0 - 14.0 * t * (2.0 - t)));
		smile *= t * (1.0 - t) * 4.0;
		vec2 eye = vec2(q.x, q.y - 0.013 * (q.x - 41.0) * (q.x - 41.0));
		float folds = rl_stroke(eye, vec2(42.0, 4.0), vec2(54.0, 6.3), vec2(0.68, 0.14), aa + 0.51);
		folds += rl_stroke(eye, vec2(43.5, 2.1), vec2(56.0, 1.5), vec2(0.59, 0.13), aa + 0.46);
		float age = portrait_detail.w * portrait_detail.w;
		float taper = smoothstep(41.0, 45.5, q.x);
		paint *= 1.0 - age * (0.165 * folds * taper + 0.152 * smile);
	}
	if (portrait_marks.x + portrait_marks.y > 0.5) {
		vec3 pigment;
		vec3 marks = rl_marks(p, portrait_marks.x, portrait_marks.y, aa, pigment);
		paint = rl_apply_marks(paint, marks, pigment, local_light);
	}
	return paint;
}
