// RL hair, beards and their cards.
//
// The texture (named by the material's glTF extras: hair_clump.png for
// clumps, hair_strands.png for cards, beard.png for beards) carries neutral
// luminance in RGB and coverage in A. The actor's hair color is multiplied
// in. The vertex colors say where each point is: R a random value per lock
// (a little brightness variation), G the position along the lock (0 root, 1
// tip; the roots are darkened), B ambient occlusion and A the keep level for
// hair_detail (below). Godot's own vertex-color albedo never applies: only
// this shader reads COLOR. Clumps and cards are both alpha-tested in the
// opaque pass - no sorting, and the same in Forward+ and the compatibility
// renderer - and drawn double-sided.
//
// Fine detail (the hair author's hair_detail contract): A = 1 marks core
// geometry (shells, clumps, ribbons, bun, braid, curls, baby hairs); flyaway
// and wisp cards carry a keep level in 0.5-0.95, and messy extras (strays,
// frizz, loose locks, separated tips) one in 0.05-0.45. A fragment with
// A < 1 - hair_detail (the instance uniform, 0..1) gets ALPHA 0 and is dropped
// by the same alpha scissor as the coverage, so it never leaves the opaque
// pass or its depth prepass. 0.5 (the default) shows the authored look; lower
// drops the flyaways from the lowest keep level up, and 0 is smooth. Above 0.5
// the messy extras fade in (0.55-0.95) and the strands gain up to
// `detail_contrast` more contrast about the atlas's local mean (and the
// per-lock variation grows), so the hair's overall tone and its color
// calibration hold. Beards and older assets carry A = 1 everywhere, and beards
// keep the default.
//
// The look uses the painted color mass and individual locks: a wrapped
// Lambert for gentle form, the atlas's strand contrast mostly flattened away
// (`flatness`), and only a faint, broad sheen in the hair's own hue from a
// Kajiya-Kay pair of highlights along the strands (a primary shifted toward
// the tip, primary_whiteness mixing in white, and a hair-colored secondary
// shifted toward the root). `flatness` moves each pixel's painted luminance
// toward its lock's mean - the atlas mip whose texels average a neighborhood
// of strands (MEAN_LOD) - so the lock-scale tone stays and the fine streaks go;
// it applies after hair_detail's contrast boost.
// Cards (flyaways, beards) flatten toward `card_flat_level` instead: the
// strand atlas's uncovered texels are white fill, so its mips overstate the
// strands' own tone (up to 4x), and the fixed level, the clump atlas's covered
// mean, gives flyaways and beards the mass's tone for the same color.
// `exposure` sets how bright the painted luminance makes the hair color,
// calibrated so front-lit hair lands near the chosen color, as the skin is:
// on the RL head stage (neutral look, Forward+, the groomed hair, before and
// after its 2026-10-28 coverage rebuild) the 75th-percentile hair pixel of Rowan, Mira and Tavi, front
// view, is 1.08, 0.82 and 1.15 times the preset color's luminance at the
// defaults (geometric mean 1.00; each preset's exposure below is calibrated
// the same way). Independent of pigment, fibers retain a small highlight
// that remains visible on the darkest palette and wheel settings.
// Beards (`beard`, set on the rl_beard material) are drawn `beard_gain` times
// brighter: their thin cards hang under the jaw, turned from the key light and
// darkened at the roots, and at the flat-painterly defaults without the gain
// Tavi's full beard in his hair's own color lit to 0.59 of what his hair did
// (the 75th-percentile pixel over the front, three-quarter and profile views on
// the RL head stage; front alone 0.68 against 1.15 times the color). At 1.7
// both are 1.10 times it (front 1.16 and 1.15), so a lit beard has the hair's
// value for the same color.
// The strand direction is the surface's V direction, rebuilt per pixel from
// the UV derivatives, so the asset needs no tangents.
//
// Shading presets (the defaults are "flat painterly"; set the uniforms on the
// RL hair materials for the others). "current" is the look before 2026-10-28,
// whose diffuse fell with the square of the color (see light()): dark hair
// took almost no key light, and its highlights carried 70-90 % of its light.
//
//   uniform             current  slightly flatter  flat painterly  very flat
//   double_albedo          1.0         0.0              0.0           0.0
//   flatness               0.0         0.35             0.65          0.9
//   card_flat_level        -           0.35             0.35          0.35
//   primary_strength       0.13        0.07             0.015         0.0
//   primary_whiteness      0.3         0.15             0.0           0.0
//   card_primary           0.3         0.2              0.2           0.0
//   secondary_strength     0.22        0.14             0.08          0.03
//   secondary_gloss       22.0        18.0             12.0           8.0
//   root_darkening         0.35        0.3              0.25          0.2
//   occlusion              0.6         0.5              0.4           0.3
//   wrap                   0.35        0.4              0.45          0.5
//   lock_variation         0.12        0.12             0.12          0.08
//   exposure               2.2         2.2              2.5           2.55
//
// (primary_gloss 90, primary_shift 0.08 and secondary_shift -0.1 in all;
// beard_gain 1.0 reproduces "current", and its 1.7 was fitted at flat painterly.)
// Measured on Rowan, front view, against "current": the highlights' share of
// the hair's light 69 % -> 19 / 6 / 1 %, strand-scale streak contrast (RMS of
// log luminance about its 3 px blur) -35 / -50 / -55 %, luminance spread
// p90/p10 12.4 -> 5.1 / 4.0 / 3.6. Tavi's full beard (beard color = hair
// color, beard_gain 1) went from 0.19 to 0.53 / 0.68 / 0.80 of its color at
// the 75th percentile, against the hair's 1.09 -> 1.30 / 1.14 / 1.07; with the
// beard_gain default it is 1.16 at flat painterly.
shader_type spatial;
#ifdef RL_BEARD_FEATHER
render_mode blend_mix, depth_prepass_alpha, cull_disabled;
#elif defined(RL_SOFT_ROOTS)
render_mode blend_mix, depth_draw_opaque, cull_disabled, alpha_to_coverage;
#else
render_mode blend_mix, depth_draw_opaque, cull_disabled;
#endif

#include "res://src/actors/appearance_pigment.gdshaderinc"
#include "res://src/actors/groom_grain.gdshaderinc"
#include "res://src/actors/rl_head/rl_head_instance.gdshaderinc"
#include "res://src/actors/rl_head/rl_age.gdshaderinc"

uniform sampler2D strand_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_texture = false;
uniform bool card = false;
// Tight braids intentionally expose the actor's scalp between their rows.
uniform bool scalp_channels = false;
uniform bool swept_quiff = false;
// Measured from the bind surface above the brow. Metres in head space.
uniform float forehead_z = 0.0876;
// Settle the buzz cut against the skin, including its short cards.
uniform bool close_crop = false;
// High fade assets carry scalp coverage in blue instead of ambient occlusion.
// The dense top and detail cards keep the ordinary hair response.
uniform bool shaved_scalp_blend = false;
uniform bool soft_hairline = false;
// Reference clumps can use card shading while carrying root coverage in R.
uniform bool soft_root_coverage = false;
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.5;
uniform float root_darkening : hint_range(0.0, 1.0) = 0.25;
uniform float lock_variation : hint_range(0.0, 0.5) = 0.12;
uniform float occlusion : hint_range(0.0, 1.0) = 0.4;
uniform float wrap : hint_range(0.0, 1.0) = 0.45;
uniform bool anisotropic = true;
uniform float primary_shift = 0.08;
uniform float secondary_shift = -0.1;
uniform float primary_gloss = 90.0;
uniform float secondary_gloss = 12.0;
uniform float primary_strength : hint_range(0.0, 2.0) = 0.015;
uniform float primary_whiteness : hint_range(0.0, 1.0) = 0.0;
// Thin cards (beards, flyaways) turn a strand highlight into light speckles.
uniform float card_primary : hint_range(0.0, 1.0) = 0.2;
uniform float exposure : hint_range(0.5, 4.0) = 2.5;
uniform float secondary_strength : hint_range(0.0, 2.0) = 0.08;
// Extra strand contrast at hair_detail 1 (none at 0.5 and below).
uniform float detail_contrast : hint_range(0.0, 1.0) = 0.35;
// How far each pixel's painted luminance moves toward its lock's mean: 0
// keeps the atlas's strand contrast, 1 leaves only the lock-scale tone.
uniform float flatness : hint_range(0.0, 1.0) = 0.65;
// What cards (flyaways, beards) flatten toward (see above).
uniform float card_flat_level : hint_range(0.0, 1.0) = 0.35;
// 1 multiplies ALBEDO into the diffuse light a second time, as the hair was
// first calibrated; only for comparison renders of that look.
uniform float double_albedo : hint_range(0.0, 1.0) = 0.0;
// Beards: how much brighter than the hair the same color is drawn (see above).
uniform bool beard = false;
uniform float beard_gain : hint_range(0.5, 3.0) = 1.7;

const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);
// Half a step of the 8-bit keep level: a core triangle's interpolated A = 1
// can land a hair under 1.0, and a 0.5 card must survive the default.
const float KEEP_TOLERANCE = 0.5 / 255.0;
// The atlas mip whose texels average a neighborhood of strands.
const float MEAN_LOD = 6.0;

varying vec3 strand;
varying float fiber_sheen;
varying vec3 rest_position;

// Both fitted caps use the same forehead, temple and nape landmarks.
// Measure upward from the local edge before the rig turns the head.
float crop_edge(vec3 p) {
	float temple = smoothstep(-0.067, -0.020, p.z);
	float forehead = smoothstep(0.012, 0.077, p.z);
	return p.y - (1.618 + 0.044 * temple + 0.045 * forehead);
}

void vertex() {
	rest_position = VERTEX;
	// Single-root ties use a bounded displacement from RLHairMotion. The
	// root stays rigid, the outermost tip does the travelling. Front braids
	// swing away from the chest and rear ones away from the shoulder blades.
	if (dot(eye_look, eye_look) > 0.0) {
		float free = 1.0 - smoothstep(1.302, 1.606, VERTEX.y);
		float tip = free * smoothstep(0.060, 0.130, abs(VERTEX.z));
		vec2 drift = eye_look * tip;
		VERTEX.x += drift.x;
		VERTEX.z -= sign(VERTEX.z) * drift.y;
		VERTEX.y += dot(drift, drift) / 0.56;
	}
	// The high fade's single low curl used to enter the left eyelid when
	// the eye was widened. Sweep it back above the brow on all three LODs.
	if (shaved_scalp_blend && !card) {
		float curl = smoothstep(0.049, 0.072, VERTEX.z) * (1.0 - smoothstep(1.639, 1.707, VERTEX.y));
		VERTEX.y += 0.033 * curl;
		VERTEX.z += 0.004 * curl;
		VERTEX.x -= 0.007 * curl;
	}
	// Only on a hair instance, lid_closure carries the open band seat.
	// Compress the outer locks against the skull, with a soft transition
	// through the edge. Never move the root of a ponytail or the braids.
	if (lid_closure.x > 0.0 && !beard && !close_crop) {
		// The large swept forelock is folded back as a whole first.
		// Pressing only its base would leave the crest overhanging.
		if (swept_quiff) {
			float sweep = smoothstep(1.630, 1.685, VERTEX.y) * smoothstep(0.012, 0.081, VERTEX.z);
			VERTEX.y -= sweep * max(0.0, VERTEX.y - 1.679) * 0.19;
			VERTEX.z -= sweep * max(0.0, VERTEX.z - 0.065) * 0.66;
		}
		vec2 axis = VERTEX.xz + vec2(0.0, 0.028);
		float radius = max(length(axis), 0.00001);
		float front = max(axis.y / radius, 0.0);
		float dy = VERTEX.y - lid_closure.z;
		float span = lid_closure.w + front * 0.011;
		float pressure = 1.0 - smoothstep(span, span + 0.027, abs(dy));
		pressure *= smoothstep(-0.052, -0.011, VERTEX.z);
		float seat = mix(lid_closure.x, lid_closure.y, front * front * front);
		seat -= clamp(dy, -0.020, 0.050) * (0.07 + 0.20 * front);
		float outside = max(0.0, radius - seat);
		VERTEX.xz -= axis * (pressure * outside * 0.965 / radius);
	}
	if (close_crop) {
		float taper = 1.0 - smoothstep(0.004, 0.041, crop_edge(VERTEX));
		float depth = 0.00332 + 0.00095 * smoothstep(0.042, 0.077, VERTEX.z);
		if (OUTPUT_IS_SRGB) {
			depth -= 0.00175 * smoothstep(0.042, 0.075, VERTEX.z);
		}
		vec3 inward = vec3(0.0, 1.664, -0.011) - VERTEX;
		VERTEX += normalize(inward * vec3(1.35, 0.84, 1.0)) * depth * taper;
	}
}


void fragment() {
	float detail = clamp(hair_detail, 0.0, 1.0);
	bool kept = COLOR.a >= 1.0 - detail - KEEP_TOLERANCE;
	float boost = clamp(detail * 2.0 - 1.0, 0.0, 1.0);
	vec4 atlas;
	if (has_texture) {
		// Thin flyaways should resolve into a strand before the alpha test.
		// A little positive bias keeps single bright flecks from dancing
		// along the outside of a lock, including when MSAA is off.
		atlas = texture(strand_texture, UV, card && !beard ? .62 : 0.0);
		atlas.rgb = pigment_linear(atlas.rgb);
	} else {
		// No atlas yet: streaks along the strands, and thin tips on cards.
		float streak = 0.5 + 0.5 * sin(UV.x * 180.0 + sin(UV.y * 9.0) * 2.0);
		float coverage = card ? mix(0.35, 1.2, streak) * (1.0 - smoothstep(0.75, 1.0, COLOR.g)) : 1.0;
		atlas = vec4(vec3(mix(0.78, 1.08, streak)), coverage);
	}
	float root = mix(1.0 - root_darkening, 1.0, smoothstep(0.0, 0.55, COLOR.g));
	float lock_random = soft_hairline && (!card || beard || soft_root_coverage) ? 0.5 : COLOR.r;
	float lock = 1.0 + (lock_random - 0.5) * 2.0 * lock_variation * (1.0 + boost);
	float shade = mix(1.0, shaved_scalp_blend ? 0.92 : COLOR.b, occlusion);
	float painted = has_texture ? dot(atlas.rgb, LUMA) : atlas.r / 1.5;
	if (has_texture && (boost > 0.0 || flatness > 0.0)) {
		vec3 blurred = textureLod(strand_texture, UV, MEAN_LOD).rgb;
		float mean = dot(pigment_linear(blurred), LUMA);
		painted = max(mean + (painted - mean) * (1.0 + detail_contrast * boost), 0.0);
		painted = mix(painted, card ? card_flat_level : mean, flatness);
	}
	// Keep a little reflected light along the outer fibers so dark hair
	// reads as separate locks. The additive term stays independent of dye
	// so adjacent swatches track the calibrated response, even near black.
	// Beard and high fade use their own response.
	vec3 dye = pigment_linear(hair_color.rgb);
	vec3 pigment = rl_grey_colour(dye, UV, rl_age_amounts().y);
	// Shaved sides and longer locks can share a surface. Only the
	// COLOR.b scalp patch should lose its reflection.
	float shaved = shaved_scalp_blend ? clamp(COLOR.b, 0.0, 1.0) : 0.0;
	// On the scalp the atlas can run an entire lock across one short
	// triangle. Compare the UV footprint to the surface footprint so a
	// distant lock doesn't get mistaken for that stretched root.
	float density = length(fwidth(UV)) / max(0.000001, length(fwidth(VERTEX)));
	// On swept locks with baked AO the dark roots are intentional.
	float shell = smoothstep(.61, .86, COLOR.b);
	float bed = (1.0 - smoothstep(.09, .17, COLOR.g)) * smoothstep(4.0, 11.0, density) * shell;
	float fiber_weight = beard ? 0.0 : 1.0 - shaved;
	float luminance = painted * exposure;
	float fiber = has_texture ? dot(atlas.rgb, LUMA) : painted;
	luminance += fiber_weight * clamp((fiber - painted) * 0.7, -0.14, 0.30);
	if (card && !beard) {
		// The flyaway atlas has a white matte outside the strand. Cap the
		// influence of this matte in the partly covered border texels.
		float fringe = smoothstep(.33, .76, fiber);
		luminance = mix(luminance, .51 + .12 * lock_random, fringe);
		fiber = mix(fiber, .34, fringe);
	}
	ALBEDO = pigment * clamp(luminance, 0.0, 2.0) * root * lock * shade * (beard ? beard_gain : 1.0);
	float bright_fiber = smoothstep(0.08, 0.52, fiber);
	// Narrow strokes run along the authored UVs. Filter them to their
	// average as the camera pulls away to avoid travelling highlights.
	float phase = UV.x * 516.0 + 1.6 * sin(17.0 * UV.y + 5.0 * lock_random);
	float fine = 1.0 - smoothstep(0.8, 3.1, fwidth(phase));
	float filament = 0.62 * sin(phase) + 0.38 * cos(phase * 1.7 + UV.y * 7.0);
	float ribbon = (fiber - painted) * 0.35 + (bright_fiber - 0.5) * 0.12;
	ALBEDO *= 1.0 + (fine * filament * 0.105 + clamp(ribbon, -0.14, 0.14)) * (beard ? 0.72 : 1.0);
	if (!beard && !shaved_scalp_blend) {
		float lift = smoothstep(0.08, 0.55, COLOR.g) * (1.0 - smoothstep(0.76, 1.02, COLOR.g));
		ALBEDO *= 1.0 + vec3(0.125, 0.107, 0.094) * lift * bright_fiber * (0.68 + 0.32 * fine * filament);
	}
	ALBEDO += vec3(0.00345, 0.0037, 0.0041) * 0.256 * fiber_weight * bright_fiber * root * lock * shade;
	// Break up broad, flat values without a fixed comb of lines down the
	// temples. G is root distance on locks. Feathered beard atlases instead
	// carry coverage in R and use independent islands, so follow the jaw.
	float tone = rl_age_amounts().y;
	float bulb = 1.0 - smoothstep(.025, .27, COLOR.g);
	float temple = bulb * shell * smoothstep(.022, .071, abs(rest_position.x))
		* (1.0 - smoothstep(1.637, 1.721, rest_position.y));
	float contact_shade = (beard ? 0.0 : 1.0 - shaved) * bulb;
	float under = 1.0 - smoothstep(1.54, 1.70, rest_position.y);
	if (beard) {
		// Whiskers are skinned. Follow their atlas islands instead of a
		// posed vertex so highlights never slide during a nod or smile.
		float group = groom_grain(UV * vec2(104.0, 37.0));
		float whisker = groom_grain(UV * vec2(340.0, 70.0));
		float root_shade = 1.0 - smoothstep(.18, .8, COLOR.r);
		ALBEDO *= (.875 - .14 * root_shade)
			* (1.0 + .21 * group + .15 * whisker + .27 * clamp(fiber - painted, -.38, .35));
	} else {
		// Painted grooves roll across each lock. Compress high-frequency
		// bands on planar caps where one atlas row spans the whole temple.
		float groove = clamp(fiber - painted, -.26, .30);
		float relief = 1.0 + .34 * groove + .089 * fine * filament;
		ALBEDO *= mix(1.0, relief, 1.0 - shaved);
		float cap = max(.76 * temple, .99 * bed) * (1.0 - shaved);
		vec2 side = vec2(rest_position.z + .32 * abs(rest_position.x), rest_position.y - 1.65);
		side.x -= .55 * side.y + .003 * sin(69.0 * side.y);
		float clump = groom_grain(side * vec2(192.0, 44.0));
		float wisp = groom_grain(side * vec2(626.0, 82.0));
		vec3 base = rl_grey_colour(dye, side, tone);
		ALBEDO = mix(ALBEDO, base * (.68 + .15 * clump + .085 * wisp), cap);
		ALBEDO *= 1.0 - .29 * contact_shade - .13 * under * fiber_weight;
	}
	ALBEDO *= mix(vec3(1.0), vec3(.84, .85, .88), tone);
	vec3 skin_dye = pigment_skin(skin_color.rgb);
	float edge_alpha = 1.0;
	if (!beard && !close_crop && !shaved_scalp_blend) {
		// Use the cut's scalp boundary to break up the helmet-like edge
		// of close-fitting hair. Free locks away from the cap keep their dye.
		float h = rest_position.y - 1.664;
		float x2 = rest_position.x * rest_position.x;
		float surface = forehead_z - 6.0 * h * h - x2 * (6.0 + x2 * 1000.0);
		float contact = rest_position.z - surface;
		float cap = smoothstep(0.030, 0.057, rest_position.z);
		float edge = cap * smoothstep(-0.017, 0.011, h) * (1.0 - smoothstep(0.041, 0.064, h));
		edge *= 1.0 - smoothstep(0.001, 0.012, contact);
		// Follow the actual strand direction. A screen of regular strokes
		// across the forehead would run sideways on swept locks.
		vec3 root_hue = skin_dye / max(max(skin_dye.r, skin_dye.g), max(0.02, skin_dye.b));
		ALBEDO *= 1.0 + (root_hue * 0.26 - 0.21 + 0.067 * fine * filament) * edge;
		float blur = edge * (1.0 - smoothstep(0.0005, 0.0055, contact));
		ALBEDO = mix(ALBEDO, skin_dye * 0.66, blur * (0.11 + 0.05 * fine * filament));
	}
	if (close_crop && !card) {
		// Only the shell has stubble. The fine strands stay dense.
		float h = rest_position.y;
		float forehead = smoothstep(0.012, 0.077, rest_position.z);
		float rise = smoothstep(-0.003, mix(0.030, 0.011, forehead), crop_edge(rest_position));
		edge_alpha = smoothstep(-0.04, 0.24, rise + (bright_fiber - 0.5) * 0.18);
		float trim = 1.0 - smoothstep(1.632, 1.740, h);
		float flecks = smoothstep(0.245, 0.473, fiber);
		float crown = (0.009 + 0.133 * trim) * (0.13 + 1.36 * flecks);
		float reveal = mix(0.78 + 0.08 * flecks, crown, rise * (0.52 + 0.48 * rise));
		ALBEDO = mix(ALBEDO, skin_dye, min(reveal, 0.86));
	}
	if (shaved_scalp_blend) {
		// Keep the short painted stubble relief while exposing the actor's own
		// skin dye. Hair pigment and graying still affect the remaining stubble.
		float coverage = shaved;
		// The short undercut has no lock direction. Use tiny flecks in
		// the stationary hair-root frame and omit the clump atlas stripes.
		vec2 strip = vec2(rest_position.z + .81 * abs(rest_position.x), rest_position.y - 1.64);
		float bristle = groom_grain(strip * vec2(870.0, 625.0));
		vec3 scalp = skin_dye * (.97 + .115 * bristle);
		// Break up the skin-coloured band between the close sides and curls.
		float level = smoothstep(-0.020, 0.055, crop_edge(rest_position));
		float short_hairs = .11 + .32 * level + .09 * bristle;
		ALBEDO = mix(ALBEDO, mix(scalp, pigment, short_hairs), smoothstep(0.0, .89, coverage));
	}
	ALBEDO = pigment_albedo(ALBEDO);
	// A dropped detail fragment fails the scissor below like uncovered atlas
	// (alpha_scissor is above 0 on every RL hair material).
	ALPHA = kept ? atlas.a * edge_alpha : 0.0;
	if (scalp_channels && rest_position.y > 1.715 && rest_position.z > -0.075) {
		float row = rest_position.x / 0.027;
		float gap = abs(fract(row) - 0.5);
		if (gap < 0.055 && abs(rest_position.x) < 0.078) {
			ALPHA = 0.0;
		}
	}
	if (soft_hairline && ((!card && !beard) || beard || soft_root_coverage)) {
		ALPHA *= smoothstep(0.0, 0.5, COLOR.r);
	}
#ifndef RL_BEARD_FEATHER
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor;
#endif
#ifdef RL_SOFT_ROOTS
	ALPHA_ANTIALIASING_EDGE = alpha_scissor * 0.5;
	ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(strand_texture, 0));
#endif
	// Untinted reflections set a minimum apparent colour even at zero dye.
	// Keep that floor below the darkest palette entries. Let the pigment
	// carry the broad highlight so auburn and black keep their warmth.
	fiber_sheen = (OUTPUT_IS_SRGB ? .88 : .37) * (beard ? .64 : fiber_weight)
		* (.35 + 1.6 * bright_fiber) * (card ? .52 : 1.0) * (beard ? 1.0 : 1.0 - .72 * max(temple, bed));
	ROUGHNESS = 0.6;
	// light() replaces only the direct lights; the environment's reflection
	// still uses SPECULAR, and its Fresnel term mirrored the gray sky as silver
	// patches on clumps and beard cards seen edge-on. Hair gets its sheen from
	// the strand highlights below instead.
	SPECULAR = 0.0;
	vec3 dp1 = dFdx(VERTEX);
	vec3 dp2 = dFdy(VERTEX);
	vec2 duv1 = dFdx(UV);
	vec2 duv2 = dFdy(UV);
	vec3 along_v = cross(dp2, NORMAL) * duv1.y + cross(NORMAL, dp1) * duv2.y;
	strand = length(along_v) > 1e-12 ? normalize(along_v) : vec3(0.0, 1.0, 0.0);
}

void light() {
	float n_dot_l = dot(NORMAL, LIGHT);
	float diffuse = clamp((n_dot_l + wrap) / (1.0 + wrap), 0.0, 1.0);
	// Godot 4.7.2 multiplies DIFFUSE_LIGHT by ALBEDO after light(), in Forward+
	// and the compatibility renderer alike (measured 2026-10-28: with ALBEDO
	// pure green and no ALBEDO here, every lit pixel came back with red and
	// blue exactly 0). Multiplying it in here as well made the diffuse fall
	// with the square of the color (see double_albedo).
	DIFFUSE_LIGHT += diffuse * ATTENUATION * LIGHT_COLOR * mix(vec3(1.0), ALBEDO, double_albedo) / PI;
	float grazing = 1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
	float rim = .00022 + grazing * grazing * .015;
	// A broad key on the curved surface is independent of atlas direction,
	// including modules with arbitrary UVs that opt out of strand highlights.
	float slope = max(dot(NORMAL, normalize(VIEW + LIGHT)), 0.0);
	float roll = slope * slope;
	roll *= roll;
	roll *= roll;
	vec3 sheen = vec3(.96, .97, 1.0) * .0016 + ALBEDO * .198;
	SPECULAR_LIGHT += sheen * fiber_sheen * roll * smoothstep(.08, .71, n_dot_l)
		* ATTENUATION * LIGHT_COLOR / PI;
	SPECULAR_LIGHT += vec3(0.83, 0.92, 1.0) * fiber_sheen * rim * smoothstep(-0.02, 0.65, n_dot_l) * ATTENUATION * LIGHT_COLOR / PI;
	if (anisotropic) {
		vec3 halfway = normalize(LIGHT + VIEW);
		vec3 first = normalize(strand + NORMAL * primary_shift);
		vec3 second = normalize(strand + NORMAL * secondary_shift);
		float t1 = dot(first, halfway);
		float t2 = dot(second, halfway);
		float s1 = pow(sqrt(max(1.0 - t1 * t1, 0.0)), primary_gloss);
		float s2 = pow(sqrt(max(1.0 - t2 * t2, 0.0)), secondary_gloss);
		float lit = smoothstep(-0.1, 0.35, n_dot_l);
		vec3 hue = ALBEDO / max(max(ALBEDO.r, ALBEDO.g), max(ALBEDO.b, 1e-4));
		vec3 primary = mix(hue, vec3(1.0), primary_whiteness);
		float primary_gain = primary_strength * (card ? card_primary : 1.0);
		SPECULAR_LIGHT += vec3(0.75, 0.89, 1.0) * 0.0095 * fiber_sheen * s2 * lit * ATTENUATION * LIGHT_COLOR / PI;
		SPECULAR_LIGHT += (primary * s1 * primary_gain + ALBEDO * s2 * secondary_strength)
			* lit * ATTENUATION * LIGHT_COLOR / PI;
	}
}
