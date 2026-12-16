// Look pass layer L2: the painted ground's value hierarchy.
//
// Included by the painted ground shaders (painted_ground*.gdshader), which
// stand in for the ground's StandardMaterial3Ds, and by the painted copy of
// the biome blend that LookGround derives from biome_blend.gdshader at run
// time. Every value arrives as a uniform that LookGround sets from
// LookProfile, so the whole look is tuned in one place.
//
// It works on linear albedo, before light and tone curve, in three steps:
// a pixel is weighed as path (a walk deck, the exporter's worn-road colour in
// the terrain's vertex colour), yard (an authored ground patch) or pale ground
// (paving, sand, a gold trail); whatever is none of those is verge. Paths are
// repainted in a set value and hue with their texture's grain, darker than the
// paving where they run through it; the verge deepens and enriches; pale gold
// is richened; and everything carries a low-frequency variation in continent
// space and darkens with slope. Nothing reads the screen, so it runs in the
// compatibility renderer and in Forward+ alike.
//
// The compatibility renderer shades in sRGB: its albedo arrives gamma-encoded
// (measured: a walk deck whose linear luminance is 0.056 read above 0.2 there).
// Every threshold and target here is linear, so on that renderer the albedo
// is decoded on the way in and encoded again on the way out, and the two
// renderers paint the same colours.

// What the surface is. A walk deck is a path whatever its colour.
uniform float look_path_force = 0.0;
// Terrain only: read the exporter's worn-road colour out of the vertex colour.
uniform float look_road_detect = 0.0;
uniform vec3 look_road_colour = vec3(0.2265, 0.1746, 0.0855);
// Relative distance from the road colour that is still fully road, and where
// it stops being road at all.
uniform vec2 look_road_tolerance = vec2(0.12, 0.34);
// Authored ground patches: how much of the yard lift they take.
uniform float look_yard = 0.0;
// How much of the surface keeps its own colour whatever its hue, times this
// linear multiplier and at this chroma: a walk deck that its region paints as
// ground, not road (LookGround.deck_path_of).
uniform float look_keep = 0.0;
uniform vec3 look_keep_tint = vec3(1.0);
uniform float look_keep_chroma = 1.0;
// Painted ground keeps its chroma trim on the surface, away from actors/UI.
uniform float look_local_saturation = 1.0;
// And its texture's grain about the texture's mean, scaled by this.
uniform float look_keep_grain = 1.0;
// How much pale ground is spared the verge treatment (0 for the biome blend).
uniform float look_pale = 1.0;

uniform float look_path_luma = 0.24;
uniform float look_path_lift_max = 6.0;
// The road's hue as an sRGB colour; its own luminance is divided out.
uniform vec3 look_path_tint = vec3(1.0);
uniform float look_path_chroma = 1.0;
uniform float look_path_detail = 1.8;
uniform float look_path_fine_metres = 1.5;
uniform float look_path_fine = 0.12;
// A country road: a road field painted as a path (look_path_force), outside
// the pale paving (LookProfile.PATH_CALM to PATH_COVER_KNEE; off at these
// defaults, which every material but a road field's keeps:
// LookGround.set_country_road). Its interior keeps
// look_path_calm of the grain's power, so the texture's pebbles stop reading
// as an even field of specks; it is mottled in broad soft patches
// (look_path_mottle: value swing, warm/cool swing, metres across) with darker
// damp ones (look_path_damp: share of look_path_damp_tint they take, the noise
// level they begin at, metres across); and where its coverage runs out it has
// a rim of that damp earth with the whole grain back (look_path_edge).
uniform float look_path_calm = 1.0;
uniform vec3 look_path_mottle = vec3(0.0, 0.0, 5.0);
uniform vec3 look_path_damp = vec3(0.0, 0.6, 7.0);
// Damp earth as a multiplier on the road's linear colour.
uniform vec3 look_path_damp_tint = vec3(1.0);
// Grass creeping in over the rim: clumps look_path_tuft.y metres across take
// up to look_path_tuft.x off the coverage where it is cut, so tufts and
// patches of the ground beneath overlap the road's edge (look_path_tufts).
uniform vec2 look_path_tuft = vec2(0.0, 0.8);
// How much lighter the worn middle of the road is than its sides (the inner
// third and the half strip beside it; the coverage says no more than that).
uniform float look_path_worn = 0.0;
// The rim: its strength, how far in from the road's edge it ends as a share of
// the road's half-width (look_path_inset), how far broad lobes move that
// either way, and the lobes' size in metres.
uniform vec4 look_path_rim = vec4(0.0, 0.4, 0.16, 3.0);
// The coverage the exporter writes one lateral strip in from a road's edge
// (LookProfile.PATH_COVER_KNEE): what turns a coverage into an inset.
uniform float look_path_knee = 0.832;
// Pale paving in continent space (min x, min z, max x, max z), for roads that
// run through it and are painted darker than it.
uniform vec4 look_paving_rects[8];
uniform int look_paving_count = 0;
uniform float look_paving_inset = 3.0;
uniform float look_paving_luma = 0.1;
uniform float look_paving_chroma = 0.55;
// The hue a road through the paving is painted in: warm cobble, not the
// country road's dust.
uniform vec3 look_paving_tint = vec3(0.72, 0.52, 0.4);
// A last multiplier on the whole surface: the pale paving's warm step down.
uniform vec3 look_surface_tint = vec3(1.0);
uniform float look_compat_chroma = 1.25;
uniform float look_yard_luma = 0.12;
uniform float look_yard_lift_max = 2.0;
uniform float look_yard_saturation = 1.0;
uniform vec2 look_pale_luma = vec2(0.16, 0.3);
// Gold: hue window (sRGB degrees), minimum sRGB saturation, value, chroma.
uniform vec2 look_gold_hue = vec2(35.0, 56.0);
uniform float look_gold_saturation = 0.5;
uniform float look_gold_value = 0.8;
uniform float look_gold_chroma = 1.1;
uniform float look_gold_chroma_compat = 1.5;
uniform float look_gold_value_compat = 0.8;
uniform float look_verge_value_green = 0.6;
uniform float look_verge_value_earth = 0.8;
uniform float look_verge_saturation = 1.08;
uniform float look_verge_green_red = 0.9;
uniform float look_verge_earth_red = 1.0;
uniform float look_verge_fine_metres = 4.0;
uniform float look_verge_fine = 0.12;
// The vegetated verge's own green (LookProfile.VERGE_GRASS_*; a region's
// ground.verge_grass_tint, _pull and _value): ground that is vegetation by
// its mean colour (look_vegetation: green or yellow-olive, never sand, straw,
// earth, shingle, snow or stone) takes look_verge_grass_pull of the hue of
// look_verge_grass_tint (a display colour; its own brightness is ignored) at
// its own luminance times look_verge_grass_value. 0: none, the verge as its
// other trims leave it. A meadow patch, which keeps its own colour, takes the
// same pull on it (look_grass_keep 1) so a lawn and the ground round it are
// one green, and a forest floor's moss look_grass_yard of it, at the square
// root of the value: greener and a little lighter, still the darker floor.
// The pulled green is spared the surface's chroma trim
// (look_local_saturation): the plants it has to sit with never take one.
uniform vec3 look_verge_grass_tint = vec3(0.41, 0.52, 0.18);
uniform float look_verge_grass_pull = 0.0;
uniform float look_verge_grass_value = 1.0;
uniform float look_grass_keep = 0.0;
uniform float look_grass_yard = 0.0;
// The blue to green ratio (linear) where ground stops counting as vegetation
// (it fades out over the 0.22 below it). Landfall's base terrain carries pale
// grey-olive drifts (blue about two thirds of green) that are lawn all the
// same; at the default they kept their own colour and stood in the pulled
// grass as grey-blue blotches with 2 m squared outlines, the vertex colours'
// lattice through this threshold (west gate captures, 2026-11-29).
uniform float look_verge_grass_blue = 0.62;
// And the red to green ratio where it begins to stop (gone 0.14 above): 1
// keeps sand, straw and earth out. Landfall's lawn also has faintly
// red-leading tan drifts, which the earth's red trim turned grey-teal.
uniform float look_verge_grass_red = 1.0;
// The painted grass: three hand-painted tiles (layers of one array), each
// mapped in continent metres at its own repeat and turned its own way, mixed
// by two broad masks look_grass_paint.z metres across, so no one tile's repeat
// or slant shows over a field. What is pulled to the grass green takes
// look_grass_paint.x of their structure (clumps, drifts, clover, a few
// flowers), in their own colours brought look_grass_paint.y of the way to the
// region's tint, at the ground's own luminance. look_grass_metres.x 0: none
// (a flat tint, as the pull was before the tiles).
uniform sampler2DArray look_grass_textures : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 look_grass_metres = vec3(0.0);
uniform vec3 look_grass_paint = vec3(1.0, 0.15, 22.0);
// The paint over the rest of the verge (`ground.paint_all`): ground that is
// not vegetation (heath, lilac ash, snow, grey fell) takes look_bare_paint.x
// of a set's colours at its own luminance times look_bare_paint.y. The set is
// three layers of the same array from layer look_bare_first on (0: the
// vegetated set itself; 3: the region's `paint_bare_textures`), at the repeats
// look_bare_metres (x 0: none). It fades out towards the region's border.
uniform vec2 look_bare_paint = vec2(0.0, 1.0);
uniform vec3 look_bare_metres = vec3(0.0);
uniform float look_bare_first = 0.0;
// The bare set spares the shore (`ground.paint_all_shore`): none of it below
// the continent height x (metres above the sea), all of it from y up; y not
// above x: no shore fade. A beach in the base ground's colours is bare
// ground too, and a heath or snow set ran down it to the waterline.
uniform vec2 look_bare_shore = vec2(0.0);
// How much of the ground's own hue the bare set keeps (`ground.paint_all_keep`):
// 0 the tiles' colours, 1 only their light and dark over the region's own
// palette.
uniform float look_bare_keep = 0.0;
// How much of a paint set a steep rock face keeps (`ground.paint_steep`): 1
// the set's flat colour (look_paint_set_flat), 0 the base ground's, as
// before paint sets. A region whose painted ground is much brighter than its
// base needs 1 (dropping the set left unpainted facets); one whose banks
// should stay rock-coloured beside its set takes less.
uniform float look_paint_steep = 1.0;
// How much of its texture's grain the verge keeps around its mean colour.
uniform float look_verge_grain = 1.0;
// How much of the texture's grain a steep face keeps (1: as much as flat ground). A planar-mapped detail
// tile streaks down a cliff (sw_isle's gorge walls); a region may calm it there (ground.verge_grain_steep).
uniform float look_verge_grain_steep = 1.0;
// How much of the steep-face rock layer's grain it keeps (LookProfile.ROCK_FACE_GRAIN).
uniform float look_rock_grain = 1.0;
uniform float look_variation_metres = 16.0;
uniform float look_variation = 0.2;
uniform float look_variation_hue = 0.06;
uniform float look_path_variation_share = 0.35;
uniform vec2 look_slope_up = vec2(0.94, 0.62);
uniform float look_slope_shade = 0.72;
// Where the sun is, across the ground (a unit xz vector towards it; zero when
// unknown): a bank turned towards it is spared the slope shade, as the sun
// lights it already. Shaded regardless, a sunlit terrace bank at wh_garden
// drew a straight dark band (93 against 109) where develop drew it brighter.
uniform vec2 look_sun_heading = vec2(0.0);
// The terrain's worn-road colour is road only on ground at least this level
// (world-up normal component, fading from x to y): the exporter's road tint
// bleeds up the cliff faces beside a lane, and painted as road it drew pale
// gravel blotches up the Whitehorn crags at gm_border_wh.
uniform vec2 look_road_slope = vec2(0.72, 0.84);

// The region's border, where its trims above fade into its neighbours'
// (LookBorders, LookProfile.BORDER_*): up to 32 segments in continent space
// (a.x, a.z, b.x, b.z), each oriented with this region on its left, and the
// neighbour (0-3) each belongs to; and each neighbour's own trims. None away
// from a border and off the continent.
uniform vec4 look_border_segments[32];
uniform float look_border_neighbour[32];
uniform int look_border_count = 0;
uniform float look_border_feather = 24.0;
uniform float look_border_path_luma[4];
uniform vec3 look_border_path_tint[4];
uniform float look_border_path_chroma[4];
// verge_value_green, verge_value_earth, verge_saturation, verge_green_red
uniform vec4 look_border_verge[4];
uniform float look_border_verge_earth_red[4];
// rgb: verge_grass_tint, a: verge_grass_pull; and verge_grass_value.
uniform vec4 look_border_verge_grass[4];
uniform float look_border_verge_grass_value[4];
// x: verge_grass_red, y: verge_grass_blue, which decide what counts as
// vegetation: unblended, the grass green stopped on the border line wherever
// one side's ground passed for grass and the other's did not.
uniform vec2 look_border_verge_grass_trim[4];
// Where the neighbour's ground is painted differently, 1 (x: its vegetated
// tiles or their share of the tint; y: the paint over the rest of its verge):
// the paint's structure fades out towards that border and leaves the flat
// tint the two regions blend, on both sides of the line. A region on the
// default grass tiles kept them at full strength up to the line, in their own
// green over the blended tint, against a neighbour whose own tiles had faded
// (hearthcroft's barley at reedfall, 2026-12-10). A neighbour painted the
// same keeps the paint: the tiles run on across the line.
uniform vec2 look_border_paint[4];

// 0 paints; 1-4 are the debug views (see look_debug_colour).
uniform int look_debug = 0;
// 0 terrain, 1 biome blend, 2 authored patch, 3 walk deck. Only for debug.
uniform int look_class = 0;

// Two fields for the entire territory, in continent coordinates. The road
// composite includes this file twice and shares the base's texture unit.
#ifndef LOOK_GROUND_SHADE_DECLARED
#define LOOK_GROUND_SHADE_DECLARED
uniform sampler2D look_ground_shade : filter_linear, repeat_disable;
uniform vec4 look_shade_bounds = vec4(0.0);
uniform sampler2D look_tide_map : filter_linear, repeat_disable;
uniform vec4 look_tide_bounds = vec4(0.0);
#endif

uniform bool look_isles = false;

float look_contact(vec2 xz) {
	if (look_shade_bounds.z <= 0.0) {
		return 0.0;
	}
	vec2 uv = (xz - look_shade_bounds.xy) * look_shade_bounds.zw;
	// Kit inlays with their own local mesh coordinates sit outside this frame.
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
		return 0.0;
	}
	return textureLod(look_ground_shade, uv, 0.0).r;
}

float look_luma(vec3 colour) {
	return dot(colour, vec3(0.2126, 0.7152, 0.0722));
}

// A lattice corner's value in [0, 1), from its integer cell alone: integer
// arithmetic, so every fragment that reaches a corner (from either side of a
// cell's edge) gets the same bits at any coordinate, as continent_water_hash.
// The float hash it replaces (fract(p * 0.1031)...) was chaotic at continent-
// scale cells: one rounding of `cell + offset` moved it by up to 0.5, so the
// noise stepped along cell lines, and a forest floor, whose coverage the
// noise decides, drew 8-15 m blocks with ruled edges (Pinebrow, Boarsend,
// Brambleshaw; map audit 2026-12-12).
float look_hash(ivec2 cell) {
	uint h = (uint(cell.x) * 1597334677u) ^ (uint(cell.y) * 3812015801u);
	h ^= h >> 16u;
	h *= 2246822519u;
	h ^= h >> 13u;
	h *= 3266489917u;
	h ^= h >> 16u;
	return float(h >> 8u) / 16777216.0;
}

float look_value_noise(vec2 p) {
	vec2 corner = floor(p);
	vec2 f = p - corner;
	ivec2 cell = ivec2(corner);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = look_hash(cell);
	float b = look_hash(cell + ivec2(1, 0));
	float c = look_hash(cell + ivec2(0, 1));
	float d = look_hash(cell + ivec2(1, 1));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// A low-frequency displacement in metres shared by the base paint and
// the separate drift, chalk, leaf and needle textures laid over it.
vec2 look_brush_flow(vec2 xz) {
	vec2 p = vec2(xz.x * 0.8 - xz.y * 0.6, xz.x * 0.6 + xz.y * 0.8);
	return 2.4 * (vec2(look_value_noise(p / 5.2 + vec2(17.8, 39.2)),
		look_value_noise(p / 5.9 + vec2(61.7, 16.1))) - 0.5);
}

// Two octaves centred on zero, roughly -0.5..0.5.
float look_variation_at(vec2 xz) {
	vec2 p = xz / look_variation_metres;
	return 0.65 * look_value_noise(p)
		+ 0.35 * look_value_noise(p * 2.7 + vec2(13.1, 7.7)) - 0.5;
}

// Noise for a country road's patches and rim, roughly 0..1 with its mean at
// 0.5: two octaves of value noise, turned off the axes and warped by a third.
// Value noise cut at a level shows its lattice: plain, the damp patches and
// the rim's tongues came out with straight axis-aligned sides, rectangles of
// paler road between them (road captures, 2026-11-29).
float look_path_noise(vec2 p) {
	vec2 q = vec2(p.x * 0.8 - p.y * 0.6, p.x * 0.6 + p.y * 0.8);
	q += (vec2(look_value_noise(p * 0.57 + vec2(19.1, 7.3)),
		look_value_noise(p * 0.57 + vec2(3.3, 41.7))) - 0.5) * 1.6;
	return 0.6 * look_value_noise(q)
		+ 0.4 * look_value_noise(vec2(q.x * 0.6 + q.y * 0.8, q.y * 0.6 - q.x * 0.8) * 2.3
			+ vec2(31.7, 5.3));
}

// The steep-face rock layer (LookProfile.ROCK_FACE_*; look_rock_metres 0:
// none, which every surface but opaque terrain and base ground keeps). The
// ground textures are mapped from above, so on a face steeper than about 50
// degrees one texel stretches down the slope into a long vertical streak
// (Landfall's bailey cliff, Spindle Hill, Boarsend's sea cliffs; map quality
// sweeps 2026-11-15). There the surface gives way to a rock face mapped from
// the side: projected along x and along z, each weighed by how far the face
// normal points that way, in continent metres. How it is coloured depends on
// whether it is part of a cliff. On a cliff it is stone at the ground's own
// luminance (times look_rock_value), keeping look_rock_hue of its own grey hue
// and taking the rest from the ground's mean colour with any grass green taken
// out (look_rock_tone), and the paint gives it none of the verge's grass
// trims: recoloured to the ground's whole mean colour and then deepened and
// stripped of red as grass, Coilmere's Spindle Hill read dark olive (map
// polish 2026-11-16). On a bank it is the mossy rock it always was: the rock
// face recoloured to the surface texture's mean colour keeping
// look_rock_moss_hue of its own hue, under the tint and vertex colour that
// green it, with the verge's trims. The ground is faceted on a 2 m lattice and
// every facet carries one flat normal, so anything taken from a facet's own
// normal changes at the facet's edges: stone on every partly steep facet drew
// hard-edged tan triangles and bands over Landfall's grassy slopes and teeth
// along Spindle Hill's foot, and stone from a steeper threshold a moss and
// stone patchwork over Spindle Hill's face, whose 53-65 degree facets are as
// steep as those of a grassy escarpment (map polish round 4, 2026-11-16). So
// what is a cliff is read from the ground's smoothed normal instead
// (look_rock_stone): the exporter carries its world-up component in the base
// ground's vertex alpha (terrain_export.py base_smooth_up), one value per
// lattice vertex, so it is the same on both sides of every facet edge and a
// steep facet among level ones reads as the bank it is. The stone is that
// smoothed value alone, never capped by the facet's own rock weight: capped,
// the stone stopped on the lattice edge wherever a ledge or lip facet inside
// a cliff (ny 0.69-0.78) met a whole-rock neighbour, a moss or grass triangle
// with ruled edges against grey stone at Spindle Hill's lip and a straight
// stone-against-grass line and a pale stone triangle on Coilmere's knob (map
// polish review of round 4, 2026-11-17). The rock is at least the stone
// there, so such a facet fades into stone with its neighbours along the
// smoothed contour; only the mossy rock below the stone (the rock weight
// beyond it, which develop already drew) still follows the facets. Level
// ground keeps none (look_rock_stone_flat, a wide band on the facet's own
// normal, so neighbouring facets of like slope take like shares): a cliff's
// level brink and foot stay the grass they were, and the face texture, mapped
// from the side, never streaks across a flat facet.
// look_rock_up: the world-up normal component where the rock begins (x) and
// where it is whole (y). look_rock_wobble: how far noise moves that threshold
// (x) and the noise's size in metres (y), so the rock's edge wanders across a
// bank instead of following one contour; the stone's threshold
// (look_rock_stone_up, on the smoothed normal: begins at x, whole at y)
// wanders the same way in its own noise.
// look_rock_metres is the material's repeat (0 off: the surface's kind, its
// region's ground.rock_face 0 or a texture that did not load). rl_rock_face,
// a global (project.godot [shader_globals]), is the graphics quality's switch:
// 0 at LOW, 1 otherwise, set by LookGround.apply_quality. Every material reads
// it as it draws, so a root painted on a worker before a quality change, a
// parked or prewarmed root and a road composite all follow the change at once.
// The guard keeps road_ground's composed shader, which copies this include
// into its road half, to one declaration.
#ifndef RL_ROCK_FACE_GLOBAL
#define RL_ROCK_FACE_GLOBAL
global uniform float rl_rock_face;
#endif
uniform sampler2D look_rock_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float look_rock_metres = 0.0;
uniform vec2 look_rock_up = vec2(0.72, 0.6);
uniform vec2 look_rock_wobble = vec2(0.05, 7.0);
uniform float look_rock_hue = 0.5;
uniform float look_rock_value = 1.0;
uniform vec2 look_rock_stone_up = vec2(0.55, 0.4);
// The facet's own world-up normal component where level ground begins to
// refuse the stone (y) and refuses it wholly (x).
uniform vec2 look_rock_stone_flat = vec2(0.97, 0.85);
// The facet's own up component under which it is stone whatever the smoothed
// slope (look_rock_stone_share): whole below x, none from y.
uniform vec2 look_rock_stone_sheer = vec2(0.2, 0.35);
uniform float look_rock_moss_hue = 0.5;
// How much of the stone is drawn in a colour of its own instead of the
// ground's (LookProfile.ROCK_FACE_OWN; a region's ground.rock_face_own): the
// rock face recoloured to look_rock_own_colour (linear; all zero: the
// texture's own mean colour), whatever the ground beside it is, spared the
// verge's trims and the slope shade and lit like any model. 0: the stone
// follows the ground, as look_rock_tone has it.
uniform float look_rock_own = 0.0;
uniform vec3 look_rock_own_colour = vec3(0.0);
// The face at a second scale (LookProfile.ROCK_FACE_BROAD): x times the
// repeat (0: none) over patches y metres across, at strength z.
uniform vec3 look_rock_broad = vec3(0.0, 26.0, 0.0);
// A slow drift of the face's value (ROCK_FACE_DRIFT): up to x either way,
// over y metres.
uniform vec2 look_rock_drift = vec2(0.0, 40.0);
// The face's dark texels, its cracks and shaded planes (ROCK_FACE_CRACK): x
// of their own hue is given up for the stone's, and their luminance against
// the face's mean is raised to the power y (1: as painted).
uniform vec2 look_rock_crack = vec2(0.0, 1.0);
// The face's planes, every texel that is not a crack (ROCK_FACE_PLANE): they
// keep x of their light and dark against the face's mean and y of their own
// hue; a texel is wholly a crack at the relative luminance z and not one
// from 0.2 above it.
uniform vec3 look_rock_plane = vec3(1.0, 1.0, 0.6);
// How much of the face's contrast rock that is not stone keeps
// (ROCK_FACE_BANK): a grassy bank is not fluted like a cliff.
uniform float look_rock_bank = 1.0;
// The stone's share cut at a wandering threshold instead of faded
// (ROCK_FACE_STONE_CUT): x the step's half-width, y the lobes' reach, z their
// size in metres, w the grain's reach. x 0: faded.
uniform vec4 look_rock_stone_cut = vec4(0.0);

// The rock face's repeat in metres as drawn: the material's, or 0 where the
// layer is off for it or at this quality.
float look_rock_repeat() {
	return look_rock_metres * rl_rock_face;
}

// How steep a pixel is on the rock layer's scale, whether or not the layer
// draws: 0 on anything less steep than look_rock_up.x, 1 from look_rock_up.y,
// the threshold wobbled as the rock's edge is. A forest floor gives way over
// it (painted_ground_surface.gdshaderinc look_rim_steep).
float look_rock_steep(vec3 world_normal, vec2 xz) {
	float up = abs(world_normal.y) + (look_value_noise(xz / look_rock_wobble.y
		+ vec2(23.1, 4.7)) - 0.5) * 2.0 * look_rock_wobble.x;
	return 1.0 - smoothstep(look_rock_up.y, look_rock_up.x, up);
}

// How much of the rock face at a pixel is stone rather than mossy rock, from
// the ground's smoothed world-up normal component `smooth_up` (the base
// ground's vertex alpha): 0 on a bank less steep than look_rock_stone_up.x, 1
// on a cliff steeper than .y, the threshold wobbled in its own noise. The
// exporter writes at most 254/255 (terrain_export.py BASE_SMOOTH_UP_MAX), so a
// smooth_up over 0.998 (a byte alpha of 255) says the mesh carries none
// (published before it, procedural terrain, any surface without vertex
// colours): mossy rock, as the rock was drawn before the stone.
float look_rock_stone(float smooth_up, vec2 xz) {
	// None carried, or too level for the wobble to reach the band: no noise
	// to evaluate on the level ground that is most of every map.
	if (smooth_up > 0.998 || smooth_up >= look_rock_stone_up.x + look_rock_wobble.x) {
		return 0.0;
	}
	float up = smooth_up + (look_value_noise(xz / look_rock_wobble.y
		+ vec2(7.3, 31.9)) - 0.5) * 2.0 * look_rock_wobble.x;
	return 1.0 - smoothstep(look_rock_stone_up.y, look_rock_stone_up.x, up);
}

// How much of a pixel is rock face: 0 on anything less steep than the
// threshold, and wherever the layer is off.
// How much of the ground's planar normal map a slope keeps on ground that
// has the rock layer: all of it up to about 23 degrees, none from where the
// rock face begins (look_rock_up.x). Smeared down a slope it tips texels
// into and out of a grazing sun; cut off only where the rock is drawn, the
// dapple stopped along facet edges just below it (Warrenmead).
float look_rock_relief(vec3 world_normal) {
	if (look_rock_repeat() <= 0.0) {
		return 1.0;
	}
	return smoothstep(look_rock_up.x, min(look_rock_up.x + 0.2, 1.0), abs(world_normal.y));
}

// On ground that carries its smoothed up component (`smooth_up`, the base
// ground's vertex alpha; over 0.998: none) the rock is read from that, not
// from the facet: the same band (look_rock_up) and the same wobble on a value
// that is one per lattice vertex, so the mossy rock of a bank fades across
// facet edges as the stone does. Read per facet it drew every facet steeper
// than its neighbours as a ruled triangle of mossy rock in the grass: a
// patchwork over Brambleshaw's rough hillsides (facets of 0.62-0.95 side by
// side) and a dark parallelogram along a 2 m step in Hearthcroft's field
// (cohesion round, 2026-12-09). Level facets refuse it as they refuse the
// stone (look_rock_stone_flat), and a facet steeper than look_rock_sheer.y
// (whole from .x) is rock whatever lies around it: the surface texture, laid
// from above, streaks down a face that steep.
uniform vec2 look_rock_sheer = vec2(0.3, 0.45);
float look_rock_weight(vec3 world_normal, float smooth_up, vec2 xz) {
	if (look_rock_repeat() <= 0.0) {
		return 0.0;
	}
	if (smooth_up > 0.998) {
		return look_rock_steep(world_normal, xz);
	}
	float facet_up = abs(world_normal.y);
	float sheer = 1.0 - smoothstep(look_rock_sheer.x, look_rock_sheer.y, facet_up);
	if (smooth_up >= look_rock_up.x + look_rock_wobble.x) {
		return sheer;
	}
	float up = smooth_up + (look_value_noise(xz / look_rock_wobble.y
		+ vec2(23.1, 4.7)) - 0.5) * 2.0 * look_rock_wobble.x;
	float slope = (1.0 - smoothstep(look_rock_up.y, look_rock_up.x, up))
		* (1.0 - smoothstep(look_rock_stone_flat.y, look_rock_stone_flat.x, facet_up));
	return max(slope, sheer);
}

// What a blended patch keeps of its coverage on a steep face: 1 where
// `amount` is 0 (every surface but the forest floor) and on level ground, down
// to 1 - amount where the rock layer is whole.
float look_steep_keep(float amount, vec3 world_normal, vec2 xz) {
	return amount > 0.0 ? 1.0 - amount * look_rock_steep(world_normal, xz) : 1.0;
}

// What a blended surface keeps of its coverage on a sheer facet: none where
// the facet is steeper than look_rock_sheer.x, all from .y. A lawn or a paving
// patch that runs over a drop one cell wide drew its texture, laid from above,
// down the whole face: lawn on the 8-10 m drop under Landfall's bailey at the
// curtain revetment's west end (landfall (-140, 108); cohesion round,
// 2026-12-09). The base ground shows there instead, as stone
// (look_rock_stone_sheer in look_rock_stone_share: without that the base drew
// the same face as mossy rock, as green as the lawn). Only a facet that steep:
// cut by the rock layer's whole band, a floor lost one facet at a time on
// gentle banks (look_rim_steep).
float look_sheer_keep(vec3 world_normal) {
	return smoothstep(look_rock_sheer.x, look_rock_sheer.y, abs(world_normal.y));
}

// The slope a facet of ground is painted by (the worn road's levelness, the
// texture's grain, the slope shade): its own world-up component `up`, or on
// ground that carries its smoothed one (`smooth_up`, the base ground's vertex
// alpha; over 0.998: none) the larger of the two. A facet is then painted no
// steeper than the ground around it: rough ground whose facets tilt 20-50
// degrees side by side (Brambleshaw (-190, -60): facets of 0.62-0.95, smoothed
// 0.72-0.92) drew its worn earth on the leveller facets only, and its steeper
// ones as flat, darker triangles with ruled edges (cohesion round,
// 2026-12-09). A riser keeps its own slope (look_riser: facets steeper than
// .x, fading to .y): no vertex value sees a step one facet wide, and the road's
// paint must not run down it. A level facet inside a cliff keeps its own too,
// being the larger.
uniform vec2 look_riser = vec2(0.5, 0.62);
float look_ground_up(float up, float smooth_up) {
	return smooth_up > 0.998 ? up
		: mix(up, max(up, smooth_up), smoothstep(look_riser.x, look_riser.y, up));
}

// How much of a terrain pixel is the exporter's worn road. The terrain mixes
// its biome colour towards the road colour and divides by 0.92, so a road
// vertex is the road colour over 0.92 and its verge fades into the biome.
float look_road_weight(vec3 vertex_colour) {
	vec3 road = look_road_colour / 0.92;
	float distance_from_road = length(vertex_colour - road) / length(road);
	return 1.0 - smoothstep(look_road_tolerance.x, look_road_tolerance.y,
		distance_from_road);
}

vec3 look_saturate(vec3 colour, float amount) {
	return max(mix(vec3(look_luma(colour)), colour, amount), vec3(0.0));
}

// The renderer's albedo encoding to linear, and back.
vec3 look_to_linear(vec3 colour) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	colour = max(colour, vec3(0.0));
	return mix(pow((colour + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)),
		colour * (1.0 / 12.92), lessThan(colour, vec3(0.04045)));
#else
	return colour;
#endif
}

vec3 look_from_linear(vec3 colour) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	colour = clamp(colour, vec3(0.0), vec3(1.0));
	return mix(vec3(1.055) * pow(colour, vec3(1.0 / 2.4)) - vec3(0.055),
		colour * 12.92, lessThan(colour, vec3(0.0031308)));
#else
	return clamp(colour, vec3(0.0), vec3(1.0));
#endif
}

// How much chroma a painted tint needs on this renderer to land where it
// lands in Forward+ (see LookProfile.COMPAT_CHROMA).
float look_renderer_chroma() {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return look_compat_chroma;
#else
	return 1.0;
#endif
}

// Hue in degrees and saturation of a linear colour as it would display, so a
// window like the gold one reads the same as a colour picker.
vec2 look_display_hue(vec3 linear_colour) {
	vec3 c = pow(clamp(linear_colour, vec3(0.0), vec3(1.0)), vec3(1.0 / 2.2));
	float high = max(c.r, max(c.g, c.b));
	float low = min(c.r, min(c.g, c.b));
	float range = high - low;
	float hue = 0.0;
	if (range > 0.00001) {
		if (high == c.r) {
			hue = mod((c.g - c.b) / range, 6.0);
		} else if (high == c.g) {
			hue = (c.b - c.r) / range + 2.0;
		} else {
			hue = (c.r - c.g) / range + 4.0;
		}
	}
	return vec2(hue * 60.0, high > 0.0 ? range / high : 0.0);
}

// A painted tint as linear albedo of luminance 1: `display_tint` (sRGB) with
// its chroma scaled by `chroma` as a colour picker would, around its own grey.
// Scaled in linear light instead, a tint that is already strong there lost
// its blue channel at 1.25 and went orange.
vec3 look_tint(vec3 display_tint, float chroma) {
	vec3 display = max(mix(vec3(look_luma(display_tint)), display_tint, chroma), vec3(0.0));
	vec3 linear_tint = pow(display, vec3(2.2));
	return linear_tint / max(look_luma(linear_tint), 0.0001);
}

// How green-dominant a colour is: grass however pale, not olive or earth, and
// not snow. Green has to lead blue as well as red: led by red alone, the
// bluish-white snow crust (linear 0.47, 0.57, 0.76 under Whitehorn's tint)
// counted as grass and was deepened and stripped of red like it, pale
// cyan-grey snow at luminance 174-176 against develop's 236-242.
float look_green(vec3 colour) {
	return smoothstep(0.02, 0.12, (colour.g - max(colour.r, colour.b)) / max(colour.g, 0.0001));
}

// How much a colour (linear) is vegetation: grass green or the yellow-olive of
// the isles' base terrain. Green has to be at least about level with red and
// well clear of blue: sand, straw and bare earth lead red, shingle, snow and
// stone are too grey, sea bed too blue. look_green alone misses the olive
// (Landfall's ground, red within a tenth of its green) and that is where the
// isles' grass is.
// `trims` is (verge_grass_red, verge_grass_blue), the region's blended with its
// neighbours' near a border.
float look_vegetation(vec3 colour, vec2 trims) {
	float green = max(colour.g, 0.0001);
	return (1.0 - smoothstep(trims.x, trims.x + 0.14, colour.r / green))
		* (1.0 - smoothstep(trims.y - 0.22, trims.y, colour.b / green));
}

// Colour tiles and their mean must both be in linear light when we
// divide by luminance. The compatibility renderer samples sRGB.
vec3 look_layer_colour(vec3 texel) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	if (look_isles) {
		return look_to_linear(texel);
	}
#endif
	return texel;
}

// One layer of the painted grass at a tile position, over its own mean
// luminance (so about 1 on average). The gradients are the caller's: the
// samples are made only where grass is drawn.
vec3 look_grass_layer(vec2 uv, vec2 uv_dx, vec2 uv_dy, float layer) {
	vec3 mean = look_layer_colour(textureLod(look_grass_textures, vec3(0.5, 0.5, layer), 16.0).rgb);
	return look_layer_colour(textureGrad(look_grass_textures, vec3(uv, layer), uv_dx, uv_dy).rgb)
		/ max(look_luma(mean), 0.02);
}

// A paint set at a continent position: three layers of the array from layer
// `first` on, at the repeats `metres`, mixed by two broad masks, each at its
// own repeat and turned its own way (the second a quarter turn, the third
// about 37 degrees), as a colour of luminance about 1.
vec3 look_paint_set(vec2 xz, vec2 xz_dx, vec2 xz_dy, vec3 metres, float first) {
	vec2 mask_p = xz / look_grass_paint.z;
	float second = smoothstep(0.44, 0.6, look_path_noise(mask_p + vec2(8.3, 71.9)));
	float third = smoothstep(0.5, 0.66, look_path_noise(mask_p * 1.37 + vec2(55.7, 12.1)));
	vec3 painted = look_grass_layer(xz / metres.x, xz_dx / metres.x, xz_dy / metres.x, first);
	if (second > 0.0) {
		float scale = 1.0 / metres.y;
		painted = mix(painted, look_grass_layer(vec2(xz.y, -xz.x) * scale + vec2(0.31, 0.67),
			vec2(xz_dx.y, -xz_dx.x) * scale, vec2(xz_dy.y, -xz_dy.x) * scale, first + 1.0), second);
	}
	if (third > 0.0) {
		float scale = 1.0 / metres.z;
		painted = mix(painted, look_grass_layer(
			vec2(xz.x * 0.8 - xz.y * 0.6, xz.x * 0.6 + xz.y * 0.8) * scale + vec2(0.73, 0.19),
			vec2(xz_dx.x * 0.8 - xz_dx.y * 0.6, xz_dx.x * 0.6 + xz_dx.y * 0.8) * scale,
			vec2(xz_dy.x * 0.8 - xz_dy.y * 0.6, xz_dy.x * 0.6 + xz_dy.y * 0.8) * scale, first + 2.0), third);
	}
	return painted;
}

// The same set without its tiles' pattern: each layer's mean colour (at
// luminance 1), mixed by the same masks. The tiles are laid from above and
// each tuft was smeared metres down a steep bank; where the rock face is
// drawn the set keeps its colour and gives up its pattern. Dropping the set
// there instead left a sawtooth of unpainted facets between painted ground
// (Ravenhead, 2026-11-30): the rock's weight follows the facets.
vec3 look_paint_set_flat(vec2 xz, float first) {
	vec2 mask_p = xz / look_grass_paint.z;
	float second = smoothstep(0.44, 0.6, look_path_noise(mask_p + vec2(8.3, 71.9)));
	float third = smoothstep(0.5, 0.66, look_path_noise(mask_p * 1.37 + vec2(55.7, 12.1)));
	vec3 flat_colour = look_layer_colour(textureLod(look_grass_textures, vec3(0.5, 0.5, first), 16.0).rgb);
	flat_colour /= max(look_luma(flat_colour), 0.02);
	if (second > 0.0) {
		vec3 layer = look_layer_colour(textureLod(look_grass_textures, vec3(0.5, 0.5, first + 1.0), 16.0).rgb);
		flat_colour = mix(flat_colour, layer / max(look_luma(layer), 0.02), second);
	}
	if (third > 0.0) {
		vec3 layer = look_layer_colour(textureLod(look_grass_textures, vec3(0.5, 0.5, first + 2.0), 16.0).rgb);
		flat_colour = mix(flat_colour, layer / max(look_luma(layer), 0.02), third);
	}
	return flat_colour;
}

// The steep-face rock's mean colour as drawn on ground whose mean colour is
// `ground` (linear, after tint and vertex colour): stone at the ground's
// luminance times look_rock_value, keeping look_rock_hue of the rock
// texture's own hue (`face_mean`) and taking the rest from the ground's hue
// with its grass green turned to grey (look_green), so Landfall's tan cliffs
// stay a warm stone and Coilmere's green hills grow grey ones.
vec3 look_rock_tone(vec3 ground, vec3 face_mean) {
	float luma = max(look_luma(ground), 0.0001);
	vec3 ground_hue = mix(ground / luma, vec3(1.0), look_green(ground));
	vec3 own_hue = face_mean / max(look_luma(face_mean), 0.0001);
	return mix(ground_hue, own_hue, look_rock_hue) * luma * look_rock_value;
}

// How much of a base ground pixel is cliff stone: look_rock_stone on the
// smoothed up `smooth_up`, refused by level facets (look_rock_stone_flat on
// the facet normal). It never reads the facet's rock weight. A sheer facet is
// stone whatever the smoothed slope says (look_rock_stone_sheer: all of it on
// a facet steeper than .x, none from .y, about 78 and 70 degrees): a drop one
// cell wide between two level grounds smooths to a bank (0.5-0.8), so its
// face was mossy rock in the grass's green, a green wall 8-10 m high under
// Landfall's bailey at the curtain revetment's west end (cohesion round,
// 2026-12-09). Steeper than any grassy escarpment's facets (53-65 degrees),
// so it draws none of the tan triangles the stone per facet once did there.
float look_rock_stone_share(vec3 world_normal, float smooth_up, vec2 xz) {
	float facet_up = abs(world_normal.y);
	float stone = look_rock_stone(smooth_up, xz);
	stone = stone > 0.0 ? stone * (1.0 - smoothstep(look_rock_stone_flat.y, look_rock_stone_flat.x,
		facet_up)) : 0.0;
	if (smooth_up <= 0.998) {
		stone = max(stone, 1.0 - smoothstep(look_rock_stone_sheer.x, look_rock_stone_sheer.y, facet_up));
		// The island skins now share interpolated normals. Rain cuts the
		// exposed banks a little below the full cliffs, with a broken edge
		// so their grass gives way to the side-projected crag painting.
		if (look_isles && facet_up < 0.84) {
			float cut = facet_up + 0.12 * (look_path_noise(xz * 0.65) - 0.5);
			stone = max(stone, 0.74 * (1.0 - smoothstep(0.50, 0.78, cut)));
		}
	}
	return stone;
}

// The ground's own texture on a steep facet (LookProfile.GROUND_STEEP_SIDE):
// from look_steep_side.x of the facet's up component, whole at .y, it is
// mapped from the side as well as from above. Mapped from above alone, a
// facet steeper than the ground around it (a mesa's rim, a terrace's riser:
// steep facets whose smoothed slope stays under the rock band) drew it
// streaked down the slope (map audit 2026-12-12: Landfall's mesa,
// Hearthcroft's terraces). Only on ground that carries its smoothed slope
// (the base ground, mapped from above at a scale the derivatives give), and
// only where the rock layer runs. The gradients are taken before any test.
uniform vec2 look_steep_side = vec2(0.0);
vec4 look_steep_texel(sampler2D source, vec4 texel, vec2 uv, vec3 position, vec3 world_normal,
		float smooth_up) {
	vec2 uv_dx = dFdx(uv);
	vec2 uv_dy = dFdy(uv);
	vec3 p_dx = dFdx(position);
	vec3 p_dy = dFdy(position);
	if (look_steep_side.x <= 0.0 || smooth_up > 0.998 || look_rock_repeat() <= 0.0) {
		return texel;
	}
	float side = 1.0 - smoothstep(look_steep_side.y, look_steep_side.x, abs(world_normal.y));
	if (side <= 0.0) {
		return texel;
	}
	// The texture's repeat as laid (uv = k * xz + offset), from the same
	// pixel's steps in uv and in metres.
	float k = sqrt((dot(uv_dx, uv_dx) + dot(uv_dy, uv_dy))
		/ max(dot(p_dx.xz, p_dx.xz) + dot(p_dy.xz, p_dy.xz), 0.0000000001));
	vec2 sides = pow(abs(world_normal.xz), vec2(4.0));
	sides /= max(sides.x + sides.y, 0.0001);
	vec4 face = vec4(0.0);
	float taken = 0.0;
	if (sides.x > 0.01) {
		face += sides.x * textureGrad(source, k * vec2(position.z, -position.y),
			k * vec2(p_dx.z, -p_dx.y), k * vec2(p_dy.z, -p_dy.y));
		taken += sides.x;
	}
	if (sides.y > 0.01) {
		face += sides.y * textureGrad(source, k * vec2(position.x, -position.y) + vec2(0.37, 0.61),
			k * vec2(p_dx.x, -p_dx.y), k * vec2(p_dy.x, -p_dy.y));
		taken += sides.y;
	}
	return mix(texel, face / max(taken, 0.0001), side);
}

// One sample of the rock face in its side projections: each by how far the
// face points along its axis (`sides`, summing to 1), with the gradients
// its caller took where the whole quad runs.
vec3 look_rock_face(vec3 p, vec3 p_dx, vec3 p_dy, vec2 sides) {
	vec3 face = vec3(0.0);
	float taken = 0.0;
	if (sides.x > 0.01) {
		face += sides.x * textureGrad(look_rock_texture, vec2(p.z, -p.y),
			vec2(p_dx.z, -p_dx.y), vec2(p_dy.z, -p_dy.y)).rgb;
		taken += sides.x;
	}
	if (sides.y > 0.01) {
		face += sides.y * textureGrad(look_rock_texture, vec2(p.x, -p.y) + vec2(0.37, 0.61),
			vec2(p_dx.x, -p_dx.y), vec2(p_dy.x, -p_dy.y)).rgb;
		taken += sides.y;
	}
	return face / max(taken, 0.0001);
}

// A broad 0..1 pattern on the face, `metres` across, in the planes the
// face is projected in (so it does not stretch down a cliff).
float look_rock_patch(vec3 position, vec2 sides, float metres, vec2 offset) {
	return sides.x * look_path_noise(vec2(position.z, position.y) / metres + offset)
		+ sides.y * look_path_noise(vec2(position.x, position.y) / metres + offset.yx);
}

// The albedo with the rock face laid over it where the face is steep, and in
// .a how much of it is rock; `stone` says how much of the pixel is stone
// (look_rock_stone_share; the rock is at least the stone). `albedo` and `reference` are the
// surface's own albedo and mean colour after its tint and vertex colour,
// `mean` its texture's mean colour before them and `tint` what they multiply
// it by, `smooth_up` the ground's smoothed world-up normal component (its
// vertex alpha; 1: none), `position` the continent position in metres. The
// mossy rock is the face recoloured to `mean` and then tinted, as it was drawn
// before the stone; on stone the reference becomes the stone's
// (look_rock_tone), so the paint classes and trims it as stone, not grass.
// Level ground returns `albedo` and `reference` untouched and samples nothing.
// The gradients are taken before the steepness test, where the whole quad
// runs, and handed to textureGrad: the samples are made only on steep pixels.
vec4 look_rock_layer(vec3 albedo, inout vec3 reference, vec3 mean, vec3 tint, vec3 world_normal,
		float smooth_up, vec3 position, out float stone) {
	stone = 0.0;
	float metres = look_rock_repeat();
	if (metres <= 0.0) {
		return vec4(albedo, 0.0);
	}
	vec3 p = position / metres;
	vec3 p_dx = dFdx(p);
	vec3 p_dy = dFdy(p);
	// The stone from the smoothed slope alone, and the rock at least that: a
	// ledge facet inside a cliff fades into its stone along the smoothed
	// contour instead of stopping it on the facet's edge.
	float cliff = look_rock_stone_share(world_normal, smooth_up, position.xz);
	float rock = max(look_rock_weight(world_normal, smooth_up, position.xz), cliff);
	if (rock <= 0.0) {
		return vec4(albedo, 0.0);
	}
	// Each side projection by how far the face points along its axis,
	// sharpened so a corner turns over a narrow band.
	vec2 sides = pow(abs(world_normal.xz), vec2(4.0));
	sides /= max(sides.x + sides.y, 0.0001);
	vec3 face = look_rock_face(p, p_dx, p_dy, sides);
	// The same face at a larger scale over broad patches: one repeat over a
	// whole sea cliff read as an even dapple from afar (Warrenmead).
	if (look_rock_broad.x > 0.0 && look_rock_broad.z > 0.0) {
		float broad = look_rock_broad.z * smoothstep(0.42, 0.58,
			look_rock_patch(position, sides, look_rock_broad.y, vec2(3.7, 11.3)));
		if (broad > 0.0) {
			float wide = 1.0 / look_rock_broad.x;
			face = mix(face, look_rock_face(p * wide + vec3(0.31, 0.17, 0.53), p_dx * wide, p_dy * wide,
				sides), broad);
		}
	}
	vec3 face_mean = max(textureLod(look_rock_texture, vec2(0.5), 16.0).rgb, vec3(0.02));
	// What the face does to the stone's colour: its texel over its mean. A
	// texel darker than the mean (a crack, a shaded plane) gives up
	// look_rock_crack.x of its own hue for the stone's, so a crack is the
	// stone darker, not a blue line, and is deepened by the exponent .y.
	vec3 detail = face / face_mean;
	float detail_luma = max(look_luma(face) / look_luma(face_mean), 0.0001);
	// Its planes are painted cream in the light and blue-grey in the shade:
	// recoloured and saturated they drew an even cream-and-blue dapple over
	// a whole cliff, so a plane keeps only part of its own hue and contrast.
	float crack = 1.0 - smoothstep(look_rock_plane.z, look_rock_plane.z + 0.2, detail_luma);
	float drawn_luma = mix(1.0 + (detail_luma - 1.0) * look_rock_plane.x,
		pow(detail_luma, look_rock_crack.y), crack);
	detail = mix(vec3(1.0), detail / detail_luma, mix(look_rock_plane.y, 1.0 - look_rock_crack.x, crack))
		* drawn_luma;
	// A slow drift of value across the face.
	if (look_rock_drift.x > 0.0) {
		detail *= 1.0 + (look_rock_patch(position, sides, look_rock_drift.y, vec2(17.9, 5.3)) - 0.5)
			* 2.0 * look_rock_drift.x;
	}
	// The stone's share is cut, not faded (ROCK_FACE_STONE_CUT): between 0
	// and 1 it becomes ground or stone at a threshold that wanders in broad
	// lobes and with the face's grain, so a brink turns from grass to stone
	// along a broken edge instead of through a see-through mix. The mossy
	// rock beside it keeps its fade.
	if (look_rock_stone_cut.x > 0.0 && cliff > 0.0 && cliff < 1.0) {
		vec2 lobe_p = position.xz / look_rock_stone_cut.z;
		float lobe = 0.65 * look_value_noise(lobe_p + vec2(13.7, 5.1))
			+ 0.35 * look_value_noise(lobe_p * 2.7 + vec2(3.3, 19.9)) - 0.5;
		// Kept a step's width clear of 0 and 1, so a trace of stone never
		// becomes a stone spot and a whole cliff never opens a grass hole.
		float threshold = clamp(0.5 + lobe * look_rock_stone_cut.y
			- clamp(detail_luma - 1.0, -1.0, 1.0) * look_rock_stone_cut.w,
			0.1 + look_rock_stone_cut.x, 0.9 - look_rock_stone_cut.x);
		// The warm limestone on the islands meets a thin turf shelf.
		// Let moss through its edge, and keep the deep fissures legible.
		float sharp = smoothstep(threshold - look_rock_stone_cut.x, threshold + look_rock_stone_cut.x, cliff);
		cliff = look_isles ? mix(cliff, sharp, 0.29) : sharp;
		rock = max(look_rock_weight(world_normal, smooth_up, position.xz), cliff);
		if (rock <= 0.0) {
			return vec4(albedo, 0.0);
		}
	}
	stone = cliff;
	vec3 own_hue = face_mean / look_luma(face_mean);
	vec3 moss = mix(mean, own_hue * look_luma(mean), look_rock_moss_hue) * look_rock_value * tint;
	vec3 tone = look_rock_tone(reference, face_mean);
	if (look_rock_own > 0.0) {
		vec3 own_colour = dot(look_rock_own_colour, vec3(1.0)) > 0.0 ? look_rock_own_colour : face_mean;
		tone = mix(tone, own_colour, look_rock_own);
		if (look_isles) {
			tone *= mix(vec3(0.53, 0.62, 0.50), vec3(1.0), smoothstep(0.33, 0.98, stone));
		}
	}
	reference = mix(reference, tone, stone);
	float stone_share = stone / rock;
	detail = mix(vec3(1.0), detail, mix(look_rock_bank, 1.0, stone_share));
	return vec4(mix(albedo, detail * mix(moss, tone, stone_share), rock), rock);
}

// How far inside the pale paving a continent position is, 0..1 over
// look_paving_inset metres in from the paving's edge.
float look_paving_at(vec2 xz) {
	float paving = 0.0;
	for (int index = 0; index < 8; index++) {
		if (index >= look_paving_count) {
			break;
		}
		vec4 rect = look_paving_rects[index];
		vec2 inside = min(xz - rect.xy, rect.zw - xz);
		paving = max(paving, smoothstep(0.0, look_paving_inset, min(inside.x, inside.y)));
	}
	return paving;
}

// How much of each neighbour's trims (0-3) the paint takes at a continent
// position: per neighbour, 1 - smoothstep(-feather, feather, the signed
// distance to its border, positive on this region's side), scaled down
// together where they add up to more than 1. The neighbour's own material
// sees the same segments reversed, so the two meet exactly (LookBorders).
// look_border_neighbour carries the neighbour's index in its low two bits
// and 4 on an exact border, where a point nearest a segment's end is on this
// region's side and a neighbour a feather or more away takes nothing
// (LookBorders.weights: past an open end, in a corner turning away, or from
// a cut-off piece of the border, a chunk's pixels otherwise took the whole
// neighbour out to the chunk's edge, a step at its seam).
vec4 look_border_weights(vec2 xz) {
	float best[4] = float[4](1e9, 1e9, 1e9, 1e9);
	float side[4] = float[4](1.0, 1.0, 1.0, 1.0);
	float exact[4] = float[4](0.0, 0.0, 0.0, 0.0);
	for (int index = 0; index < 32; index++) {
		if (index >= look_border_count) {
			break;
		}
		vec4 segment = look_border_segments[index];
		vec2 a = segment.xy;
		vec2 ab = segment.zw - a;
		vec2 ap = xz - a;
		float t = clamp(dot(ap, ab) / max(dot(ab, ab), 0.000001), 0.0, 1.0);
		float gap = length(ap - ab * t);
		int code = int(look_border_neighbour[index] + 0.5);
		int slot = clamp(code & 3, 0, 3);
		bool exact_border = (code & 4) != 0;
		if (exact_border) {
			exact[slot] = 1.0;
		}
		if (gap < best[slot]) {
			best[slot] = gap;
			bool own_end = exact_border && (t <= 0.0 || t >= 1.0);
			side[slot] = (own_end || (ab.x * ap.y - ab.y * ap.x) >= 0.0) ? 1.0 : -1.0;
		}
	}
	float taken[4] = float[4](0.0, 0.0, 0.0, 0.0);
	for (int slot = 0; slot < 4; slot++) {
		if (best[slot] < 1e8 && (exact[slot] < 0.5 || best[slot] < look_border_feather)) {
			taken[slot] = 1.0 - smoothstep(-look_border_feather, look_border_feather,
				side[slot] * best[slot]);
		}
	}
	vec4 weights = vec4(taken[0], taken[1], taken[2], taken[3]);
	float total = weights.x + weights.y + weights.z + weights.w;
	return total > 1.0 ? weights / total : weights;
}

// The weights look_paint uses (path, yard, pale), for the debug views too.
// `reference` is the surface's mean albedo, linear: classing and lifting by
// the mean rather than by each texel keeps the texture's own grain.
vec3 look_weights(vec3 reference, vec3 vertex_colour, float up) {
	float luma = look_luma(reference);
	float road = look_road_detect > 0.0 ? look_road_weight(vertex_colour)
		* smoothstep(look_road_slope.x, look_road_slope.y, up) : 0.0;
	float path = max(look_path_force, road);
	float green = look_green(reference);
	float pale = smoothstep(look_pale_luma.x, look_pale_luma.y, luma) * (1.0 - green)
		* look_pale;
	float yard = look_yard * (1.0 - green);
	return vec3(path, yard, pale);
}

// The sea plane crosses 2 m triangles. Follow the low-pass coastline
// on both sides of that cut with damp sand, fingers of wash and broken
// froth. Height keeps the water off decks, quays and high cliff faces.
vec3 look_strand(vec3 colour, vec2 xz, float height, float up) {
	if (look_tide_bounds.z <= 0.0 || height > 0.95 || height < -0.5 || look_class == 3) {
		return colour;
	}
	vec2 uv = (xz - look_tide_bounds.xy) * look_tide_bounds.zw;
	float water = textureLod(look_tide_map, uv, 0.0).g;
	if (water <= 0.02) {
		return colour;
	}
	float edge = look_path_noise(xz / 1.58) - 0.5;
	float sparkle = look_value_noise(xz * 3.8);
	float lap = water + 0.10 * edge + 0.036 * (sparkle - 0.5);
	float reach = (1.0 - smoothstep(0.54, 0.94, height)) * smoothstep(0.5, 0.82, up);
	float wet = smoothstep(0.04, 0.21, lap) * reach;
	colour *= mix(vec3(1.0), vec3(0.54, 0.68, 0.82), wet);
	float wash = smoothstep(0.18, 0.44, lap) * reach;
	vec3 lagoon = mix(vec3(0.027, 0.26, 0.25), vec3(0.058, 0.36, 0.36), sparkle);
	colour = mix(colour, lagoon, wash * 0.90);
	float foam = 1.0 - smoothstep(0.007, 0.047, abs(lap - 0.286));
	return mix(colour, vec3(0.79, 0.94, 0.88), foam * wet * smoothstep(0.24, 0.76, sparkle + 0.55 * edge) * 0.63);
}

// A few hooked, two-tone strokes in the near grass. Their roots sit
// in a dark patch, with a narrow warm tip on each of the three leaves.
// Positions live in the same metre grid on both sides of a stream cut.
// Fade the strokes before their widths shrink to less than a pixel.
vec3 look_short_grass(vec3 colour, vec2 xz, float grass, float footprint, float clearing) {
	float weight = grass * (1.0 - smoothstep(0.016, 0.052, footprint));
	if (weight < 0.01) {
		return colour;
	}
	vec2 grid = vec2(xz.x + 0.36 * xz.y, xz.y - 0.36 * xz.x) * 1.74;
	float seed = look_hash(ivec2(floor(grid)));
	vec3 roll = fract(seed * vec3(132.7, 598.3, 992.1));
	float patch = smoothstep(0.42, 0.68, seed + 0.22 * clearing);
	vec2 p = fract(grid) - 0.5 - 0.33 * (roll.xy - 0.5);
	float angle = 6.283185 * roll.z;
	vec2 axis = vec2(cos(angle), sin(angle));
	p = vec2(dot(p, axis), dot(p, vec2(-axis.y, axis.x)));
	p *= 1.66 - 0.69 * roll.y;
	float shade = 1.0 - smoothstep(0.0, 0.046, dot(p, p));
	vec3 v = (p.y + 0.124) * vec3(4.86 - 1.35 * roll.x, 2.93 + 1.05 * roll.z, 3.50);
	vec3 u = vec3(p.x) - v * (vec3(-0.16, -0.065, 0.124) + 0.082 * v);
	vec3 width = max(vec3(0.0), v * (1.0 - v)) * vec3(0.215, 0.153, 0.206);
	float aa = max(0.002, footprint * 1.55);
	vec3 ink = 1.0 - smoothstep(width - aa, width + aa, abs(u));
	ink *= smoothstep(vec3(0.0), vec3(0.14), min(v, 1.0 - v));
	vec3 tips = ink * smoothstep(vec3(0.0), vec3(0.90), v);
	tips *= vec3(0.75) + 0.46 * smoothstep(vec3(-aa), vec3(aa), u);
	float blade = max(max(ink.x, ink.y), ink.z);
	float light = max(max(tips.x, tips.y), tips.z);
	vec3 marks = vec3(1.0) - vec3(0.32, 0.22, 0.10) * shade - blade * 0.26;
	marks += vec3(1.03, 0.84, 0.47) * light;
	return colour * mix(vec3(1.0), marks, weight * patch);
}

// Small groups of broken stone share the light direction even though
// the chipped outline of each one turns independently. Coordinates are
// fractions of a cell. Leave room for the bevel before the next cell.
vec3 look_pebble(vec3 base, vec2 p, float radius, vec2 axis, float seed, float aa) {
	float light = dot(p, vec2(-0.52, -0.85));
	vec2 q = vec2(dot(p, axis), dot(p, vec2(-axis.y, axis.x)));
	q.y *= 1.15 + seed * 0.49;
	float outline = max(max(abs(q.x), abs(q.y)), dot(abs(q), vec2(0.63, 0.72)));
	float rim = 1.0 - smoothstep(radius - aa, radius + aa, outline);
	float top = smoothstep(-0.23 * radius - aa, 0.18 * radius + aa, light);
	float edge = 1.0 - smoothstep(0.0, aa + 0.22 * radius, abs(light - radius * 0.42));
	float shade = 1.0 - smoothstep(radius - aa, radius * 1.34 + aa, outline + light * 0.27);
	vec3 face = mix(vec3(0.55, 0.54, 0.53), vec3(1.42, 1.47, 1.69), top) + edge * 0.56;
	face *= mix(vec3(0.78, 0.90, 1.07), vec3(1.18, 1.10, 0.94), seed);
	return mix(base * (1.0 - shade * 0.56), face, rim);
}

// Anchor the gravel to the continent, not the road UVs. Those can jump
// from one path to another at a fork. Fade out before the chips shimmer.
vec3 look_gravel(vec2 xz, float verge, float patch, float footprint) {
	float nearby = 1.0 - smoothstep(0.020, 0.082, footprint);
	if (nearby < 0.01) {
		return vec3(1.0);
	}
	vec2 grid = vec2(xz.x - 0.54 * xz.y, xz.y + 0.54 * xz.x) * 1.73;
	float seed = look_hash(ivec2(floor(grid)));
	float density = smoothstep(0.77, 0.92, seed + 0.37 * verge + (patch - 0.5) * 0.55);
	if (density < 0.01) {
		return vec3(1.0);
	}
	vec4 roll = fract(seed * vec4(127.3, 539.1, 947.4, 65.74));
	vec2 p = fract(grid) - 0.5 - (roll.xy - 0.5) * 0.35;
	float angle = roll.z * 6.283185;
	vec2 axis = vec2(cos(angle), sin(angle));
	float aa = max(footprint * 1.52, 0.004);
	float r = (0.045 + 0.109 * roll.w) * (0.85 + 0.22 * verge);
	vec3 stones = look_pebble(vec3(1.0), p, r, axis, roll.z, aa);
	stones = look_pebble(stones, p - (0.039 + r) * axis, r * 0.52, axis.yx, roll.y, aa);
	return mix(vec3(1.0), stones, nearby * density);
}

// Sandy tracks compress to each side of the worn crown. Leave gaps in
// the highlights so even narrow paths avoid a continuous painted stripe.
vec3 look_path_scuff(vec2 xz, float inset, float grain, float footprint) {
	float close = 1.0 - smoothstep(0.053, 0.19, footprint);
	if (close < 0.01) {
		return vec3(1.0);
	}
	float broken = look_value_noise(xz * 0.48 + vec2(3.43, 28.51));
	float dirt = look_value_noise(xz * 2.45 + vec2(9.44, 16.34)) - 0.5;
	float groove = inset - 0.531 + dirt * 0.065 + grain * 0.036 + (broken - 0.5) * 0.102;
	float track = 1.0 - smoothstep(0.014, 0.054, abs(groove));
	float ridge = 1.0 - smoothstep(0.006, 0.035, abs(groove - 0.045));
	float run = smoothstep(0.27, 0.72, broken + 0.54 * dirt);
	vec3 marks = vec3(1.0) + run * (vec3(0.15, 0.13, 0.09) * ridge - vec3(0.21, 0.24, 0.25) * track);
	float verge = 1.0 - smoothstep(0.48, 0.665, inset);
	return mix(vec3(1.0), marks, close) * look_gravel(xz, verge, broken, footprint);
}

// Break long stretches of green into cool copses and warm clearings.
vec3 look_isle_paint(vec3 colour, vec2 xz, float path, float stone, float variation, float up) {
	float broad = look_path_noise(xz * vec2(0.085, 0.118) + vec2(38.7, 24.5));
	float clearing = smoothstep(0.25, 0.75, broad + variation * 0.35);
	float green = smoothstep(0.93, 1.16, colour.g / max(max(colour.r, colour.b), 0.01));
	float leaves = green * (1.0 - stone) * (1.0 - path);
	vec3 grass = mix(vec3(0.36, 0.67, 1.03), vec3(1.10, 1.12, 0.85), clearing);
	vec3 soil = mix(vec3(0.77, 0.83, 0.98), vec3(1.13, 1.06, 0.96), clearing);
	float exposed = 1.0 - smoothstep(0.37, 0.85, look_luma(colour));
	vec3 tint = mix(soil, grass, leaves);
	colour *= mix(vec3(1.0), tint, mix(0.35, 1.0, exposed));
	if (look_path_force > 0.0) {
		return colour;
	}
	float footprint = max(length(dFdx(xz)), length(dFdy(xz)));
	if (look_class < 2 && footprint < 0.082) {
		// Scree at the foot of bare slopes and occasional clusters where
		// the turf thins. Avoid the town, open water and fresh snow.
		float bare = (1.0 - leaves) * smoothstep(0.40, 0.80, up);
		float reach = exposed * (1.0 - path) * (0.3 + 0.7 * bare);
		if (reach > 0.01) {
			float drift = look_value_noise(xz * 0.55 + vec2(24.3, 9.74));
			vec3 stones = look_gravel(xz, 0.5 * bare, drift, footprint);
			colour *= mix(vec3(1.0), stones, reach);
		}
	}
	return look_short_grass(colour, xz, leaves * smoothstep(0.69, 0.88, up), footprint, clearing);
}

// albedo: the renderer's albedo after texture, tint and vertex colour.
// reference: the same from the texture's smallest mip (its mean colour), or
// the albedo itself where there is no single texture to average.
// vertex_colour: the raw vertex colour (only the terrain reads it).
// xz: continent-space position in metres. world_normal: the surface normal
// in world space (its up component, and which way a bank faces).
// rock: how much of the pixel is the steep-face rock layer
// (painted_ground_surface.gdshaderinc), which keeps look_rock_grain of its
// grain where the planar texture's streaks keep only look_verge_grain_steep.
// stone: how much of it is that rock drawn as stone (look_rock_layer), which
// takes none of the verge's grass trims; the mossy rock of a bank takes them.
// height: the pixel's continent height in metres (look_bare_shore).
// smooth_up: the ground's smoothed up component where it carries one (1: none;
// look_ground_up).
vec3 look_paint_rock(vec3 albedo, vec3 reference, vec3 vertex_colour, vec2 xz,
		vec3 world_normal, float rock, float stone, float height, float smooth_up) {
	float up = look_ground_up(abs(world_normal.y), smooth_up);
	// Vary the spacing of clumps in continent space, away from the axes of
	// the source tiles. The paint masks and sample gradients follow the same
	// drift on both sides of a chunk. Keep roads and other geometry surveyed.
	vec2 brush = xz;
	if (look_isles && (look_grass_metres.x > 0.0 || look_bare_metres.x > 0.0)) {
		brush += look_brush_flow(xz);
	}
	vec2 grass_dx = dFdx(brush);
	vec2 grass_dy = dFdy(brush);
	albedo = look_to_linear(albedo);
	reference = look_to_linear(reference);
	vec3 weights = look_weights(reference, vertex_colour, up);
	float path = weights.x;
	float yard = weights.y;
	float pale = weights.z;
	float luma = max(look_luma(reference), 0.0001);

	// This region's trims, faded into its neighbours' near a border.
	vec4 border = look_border_count > 0 ? look_border_weights(xz) : vec4(0.0);
	float own = 1.0 - (border.x + border.y + border.z + border.w);
	float path_luma = look_path_luma * own + dot(border, vec4(look_border_path_luma[0],
		look_border_path_luma[1], look_border_path_luma[2], look_border_path_luma[3]));
	vec3 path_tint = look_path_tint * own + look_border_path_tint[0] * border.x
		+ look_border_path_tint[1] * border.y + look_border_path_tint[2] * border.z
		+ look_border_path_tint[3] * border.w;
	float path_chroma = look_path_chroma * own + dot(border, vec4(look_border_path_chroma[0],
		look_border_path_chroma[1], look_border_path_chroma[2], look_border_path_chroma[3]));
	vec4 verge_trims = vec4(look_verge_value_green, look_verge_value_earth,
			look_verge_saturation, look_verge_green_red) * own
		+ look_border_verge[0] * border.x + look_border_verge[1] * border.y
		+ look_border_verge[2] * border.z + look_border_verge[3] * border.w;

	// A steep face keeps look_verge_grain_steep of its texture's grain, and
	// look_rock_grain of the rock face's that replaces it there.
	float steep_grain = rock > 0.0 ? mix(look_verge_grain_steep, look_rock_grain, rock)
		: look_verge_grain_steep;
	vec3 grained = mix(reference, albedo, mix(steep_grain, 1.0, smoothstep(0.55, 0.8, up)));

	// Verge: deeper and a little richer by hue, with a painted mottle. Stone
	// takes the earth's value and none of the grass's deepening or lost red,
	// even where it is only part of the pixel.
	float verge_green = look_green(reference) * (1.0 - stone);
	float verge_scale = mix(verge_trims.y, verge_trims.x, verge_green);
	vec3 verge = look_saturate(mix(reference, grained, look_verge_grain) * verge_scale,
		verge_trims.z);
	// Earthy verge (neither green nor stone) may lose red too: an isle whose base
	// terrain is yellow-olive reads mustard once it is lit and saturated, and
	// less red turns it to grass green. 1 leaves it as it is.
	float earth_red = look_verge_earth_red * own + dot(border, vec4(
		look_border_verge_earth_red[0], look_border_verge_earth_red[1],
		look_border_verge_earth_red[2], look_border_verge_earth_red[3]));
	verge.r *= mix(mix(earth_red, 1.0, stone), verge_trims.w, verge_green);
	verge *= 1.0 + (look_value_noise(xz / look_verge_fine_metres + vec2(5.3, 2.1))
		- 0.5) * 2.0 * look_verge_fine;
	// The vegetated verge's own green, faded into the neighbours' like the
	// trims above: each side's tint counts by its pull, so a neighbour with none
	// only weakens the pull and never drags the hue.
	vec4 grass_own = vec4(look_verge_grass_tint, 1.0) * look_verge_grass_pull * own;
	vec4 grass_sum = grass_own + vec4(look_border_verge_grass[0].rgb, 1.0) * look_border_verge_grass[0].a * border.x
		+ vec4(look_border_verge_grass[1].rgb, 1.0) * look_border_verge_grass[1].a * border.y
		+ vec4(look_border_verge_grass[2].rgb, 1.0) * look_border_verge_grass[2].a * border.z
		+ vec4(look_border_verge_grass[3].rgb, 1.0) * look_border_verge_grass[3].a * border.w;
	vec3 grass_hue = vec3(0.0);
	float grass_value = 1.0;
	// How far the pixel is from a border whose other side is painted
	// differently: 1, down to 0 on the border line and beyond it (where the
	// paint gives way to the blended tint). x: the vegetated tiles, y: the
	// paint over the rest of the verge.
	vec2 inside = 1.0 - clamp(2.0 * (look_border_paint[0] * border.x + look_border_paint[1] * border.y
		+ look_border_paint[2] * border.z + look_border_paint[3] * border.w), vec2(0.0), vec2(1.0));
	vec2 grass_trims = vec2(look_verge_grass_red, look_verge_grass_blue) * own
		+ look_border_verge_grass_trim[0] * border.x + look_border_verge_grass_trim[1] * border.y
		+ look_border_verge_grass_trim[2] * border.z + look_border_verge_grass_trim[3] * border.w;
	vec3 painted_raw = vec3(1.0);
	bool painted_taken = false;
	float grass_chroma = 1.0 / max(look_local_saturation, 0.5);
	if (grass_sum.a > 0.0) {
		grass_value = look_verge_grass_value * own + dot(border, vec4(
			look_border_verge_grass_value[0], look_border_verge_grass_value[1],
			look_border_verge_grass_value[2], look_border_verge_grass_value[3]));
		grass_hue = look_tint(grass_sum.rgb / grass_sum.a, 1.0);
		float vegetated = look_vegetation(reference, grass_trims) * (1.0 - stone) * min(grass_sum.a, 1.0);
		// The painted tiles, where anything here takes the grass green: the
		// verge, a meadow's kept colour, a forest floor's moss.
		if (look_grass_metres.x > 0.0 && (vegetated > 0.0 || look_grass_keep > 0.0 || look_grass_yard > 0.0)) {
			painted_raw = look_paint_set(brush, grass_dx, grass_dy, look_grass_metres, 0.0);
			if (rock > 0.0) {
				painted_raw = mix(painted_raw, look_paint_set_flat(brush, 0.0), rock);
			}
			painted_taken = true;
			vec3 painted = mix(painted_raw, grass_hue * look_luma(painted_raw), look_grass_paint.y);
			grass_hue = mix(grass_hue, painted, look_grass_paint.x * inside.x
				* mix(1.0, look_paint_steep, rock));
		}
		verge = mix(verge, look_saturate(grass_hue * look_luma(verge) * grass_value, grass_chroma),
			vegetated);
	}
	// The rest of the verge in a paint set of its own (`ground.paint_all`).
	if (look_bare_paint.x > 0.0 && look_bare_metres.x > 0.0) {
		float bare = look_bare_paint.x * inside.y * (1.0 - look_vegetation(reference, grass_trims)) * (1.0 - stone)
			* mix(1.0, look_paint_steep, rock);
		if (look_bare_shore.y > look_bare_shore.x) {
			bare *= smoothstep(look_bare_shore.x, look_bare_shore.y, height);
		}
		if (bare > 0.0) {
			vec3 bare_painted = painted_raw;
			if (look_bare_first > 0.5 || !painted_taken) {
				bare_painted = look_paint_set(brush, grass_dx, grass_dy, look_bare_metres, look_bare_first);
				if (rock > 0.0) {
					bare_painted = mix(bare_painted, look_paint_set_flat(brush, look_bare_first), rock);
				}
			}
			bare_painted = mix(bare_painted, verge / max(look_luma(verge), 0.0001) * look_luma(bare_painted),
				look_bare_keep);
			verge = mix(verge, look_saturate(bare_painted * look_luma(verge) * look_bare_paint.y,
				grass_chroma), bare);
		}
	}
	// Stone in its own colour is spared the verge's trims, as pale ground is,
	// and the surface's chroma trim, as the kit's stone beside it is.
	float own_stone = stone * look_rock_own;
	vec3 colour = mix(mix(verge, grained, pale), look_saturate(grained, grass_chroma), own_stone);

	// Gold, a little darker and richer so the tone curve keeps it gold. Told
	// by hue and chroma, not by the pale weight: Lantern Reach's trail sits
	// between the pale luminances and was only half pale.
	vec2 hue = look_display_hue(reference);
	float gold = look_pale * smoothstep(0.06, 0.12, luma)
		* smoothstep(look_gold_hue.x - 4.0, look_gold_hue.x, hue.x)
		* (1.0 - smoothstep(look_gold_hue.y, look_gold_hue.y + 4.0, hue.x))
		* smoothstep(look_gold_saturation - 0.06, look_gold_saturation, hue.y);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	float gold_chroma = look_gold_chroma_compat;
	float gold_value = look_gold_value_compat;
#else
	float gold_chroma = look_gold_chroma;
	float gold_value = look_gold_value;
#endif
	colour = mix(colour, look_saturate(albedo * gold_value, gold_chroma), gold);

	// Yards keep their own colour and lift a little.
	float yard_lift = clamp(look_yard_luma / luma, 1.0, look_yard_lift_max);
	vec3 yard_colour = look_saturate(albedo * yard_lift, look_yard_saturation);
	if (look_grass_yard > 0.0 && grass_sum.a > 0.0) {
		yard_colour = mix(yard_colour, look_saturate(grass_hue * look_luma(yard_colour)
			* sqrt(max(grass_value, 0.0)), grass_chroma), look_grass_yard * min(grass_sum.a, 1.0));
	}
	colour = mix(colour, yard_colour, yard);
	vec3 kept = max(reference + (albedo - reference) * look_keep_grain, vec3(0.0));
	kept = look_saturate(kept * look_keep_tint, look_keep_chroma);
	if (look_grass_keep > 0.0 && grass_sum.a > 0.0) {
		kept = mix(kept, look_saturate(grass_hue * look_luma(kept), grass_chroma),
			look_vegetation(kept, grass_trims) * look_grass_keep * min(grass_sum.a, 1.0));
	}
	colour = mix(colour, kept, look_keep);

	// Paths: a set value and hue, the texture's grain, a fine mottle; darker
	// than the paving where they run through it. A yard inside the paving (a
	// patch of bare soil in the square) is worn into the same cobble, where
	// on its own it read as a stain.
	float paving = look_paving_at(xz);
	float target = min(mix(path_luma, look_paving_luma, paving),
		luma * look_path_lift_max);
	// A country road (a road field painted as a path, outside the paving) calms
	// its grain and is mottled in broad patches instead; see look_path_calm.
	float country = look_path_force * (1.0 - paving);
	float grain = pow(max(look_luma(albedo) / luma, 0.0),
		look_path_detail * mix(1.0, look_path_calm, country));
	float fine = 1.0 + (look_value_noise(xz / look_path_fine_metres + vec2(3.7, 1.9))
		- 0.5) * 2.0 * look_path_fine;
	vec3 tint = mix(look_tint(path_tint, path_chroma * look_renderer_chroma()),
		look_tint(look_paving_tint, look_paving_chroma * look_renderer_chroma()), paving);
	vec3 path_colour = tint * target * grain * fine;
	if (country > 0.0 && look_path_mottle.x + look_path_mottle.y + look_path_damp.x > 0.0) {
		float mottle = look_path_noise(xz / look_path_mottle.z + vec2(17.3, 9.1)) - 0.5;
		// Bright patches warmer, dark ones cooler, as the variation's are.
		vec3 worn = path_colour * (1.0 + mottle * 2.0 * look_path_mottle.x)
			* (vec3(1.0) + vec3(mottle, 0.0, -mottle) * 2.0 * look_path_mottle.y);
		float damp = smoothstep(look_path_damp.y, look_path_damp.y + 0.16,
			look_path_noise(xz / look_path_damp.z + vec2(51.7, 13.3))) * look_path_damp.x;
		worn = mix(worn, worn * look_path_damp_tint, damp);
		path_colour = mix(path_colour, worn, country);
	}
	colour = mix(colour, path_colour, max(path, yard * paving));

	float variation = look_variation_at(xz)
		* mix(1.0, look_path_variation_share, max(path, max(yard, pale) * 0.5));
	colour *= 1.0 + variation * 2.0 * look_variation;
	colour *= vec3(1.0) + vec3(variation, 0.0, -variation) * 2.0 * look_variation_hue;
	// Stone is shaded as the cliff it is part of, not by its own facet: a
	// ledge facet inside a cliff (facet ny 0.75-0.86, smoothed under 0.45)
	// drawn as stone would otherwise be spared the shade by its own normal and
	// read one 2 m facet paler than the face around it (map polish round 6; a
	// sunward facet is spared either way). Where there is no stone the slope
	// shade is exactly as before.
	float level = smoothstep(look_slope_up.y, look_slope_up.x, up) * (1.0 - stone);
	float sunward = clamp(dot(world_normal.xz, look_sun_heading)
		/ max(length(world_normal.xz), 0.0001), 0.0, 1.0);
	colour *= mix(look_slope_shade, 1.0, max(max(level, sunward), own_stone));
	if (look_isles) {
		colour = look_isle_paint(colour, xz, max(path, yard * paving), stone, variation, abs(world_normal.y));
		colour = look_strand(colour, xz, height, up);
		colour *= vec3(1.0) - vec3(0.78, 0.69, 0.55) * look_contact(xz);
	}
	return look_from_linear(look_saturate(colour * look_surface_tint, look_local_saturation));
}

// look_paint_rock without the rock layer: the biome blend's splice
// (LookGround.BIOME_PAINTED_LINE) and any surface without it. It hands a
// height above any shore: the splice has no bare paint set to fade.
vec3 look_paint(vec3 albedo, vec3 reference, vec3 vertex_colour, vec2 xz, vec3 world_normal) {
	return look_paint_rock(albedo, reference, vertex_colour, xz, world_normal, 0.0, 0.0, 1.0e6, 1.0);
}

// How far in from a road's edge a coverage is, as a share of the road's
// half-width: the exporter's ribbon has six lateral strips and writes 0 on the
// edge, look_path_knee one strip in (a third of the half-width) and 1 from two
// strips in, linear between; so 0 to 2/3, and 2/3 anywhere further in (the
// middle third of the road carries no more than "inside").
float look_path_inset(float cover) {
	return cover < look_path_knee ? cover / (3.0 * look_path_knee)
		: (1.0 + (cover - look_path_knee) / max(1.0 - look_path_knee, 0.0001)) / 3.0;
}

// A country road's edge, over its paint (painted_ground_surface.gdshaderinc
// calls it where it cuts the coverage; `painted` is look_paint_rock's answer,
// `cover` the raw coverage, `grain` the texel's luminance relative to its
// texture's mean, less one). Inside the cut the road ends in a rim of damp
// earth (look_path_damp_tint) whose inner outline wanders in broad lobes and
// breaks up along the grain, so it is a broken, tongued band and not an even
// stripe; and the grain the interior gave up (look_path_calm) comes back
// towards it, pebbles gathered at the road's sides. Nothing outside a country
// road is touched: paving, a deck its region paints as ground, a patch.
vec3 look_path_edge(vec3 painted, float cover, float grain, vec2 xz, float footprint) {
	if (look_path_force <= 0.0 || look_path_rim.x <= 0.0) {
		return painted;
	}
	float country = look_path_force * (1.0 - look_paving_at(xz));
	if (country <= 0.0) {
		return painted;
	}
	float inset = look_path_inset(cover);
	// The worn middle, lighter: all the coverage can say of it.
	float worn = 1.0 + smoothstep(0.42, 0.667, inset) * look_path_worn * country;
	vec3 colour = look_to_linear(painted);
	if (look_isles) {
		colour *= mix(vec3(1.0), look_path_scuff(xz, inset, grain, footprint), country);
	}
	if (cover >= 0.998) {
		return look_from_linear(colour * worn);
	}
	float lobe = look_path_noise(xz / look_path_rim.w + vec2(11.9, 47.3)) - 0.5;
	// Never past 0.62: beyond 2/3 the coverage says nothing more, and a rim
	// that reached it would flood the middle of the road.
	float inner = min(look_path_rim.y + lobe * 2.0 * look_path_rim.z, 0.62);
	float ragged = inset + grain * 0.04
		+ (look_value_noise(xz / 0.7 + vec2(9.7, 61.1)) - 0.5) * 0.05;
	float softness = look_isles ? 0.105 : 0.025;
	float rim = (1.0 - smoothstep(inner - softness, inner + softness, ragged)) * look_path_rim.x;
	float beside = (1.0 - smoothstep(inner, inner + 0.16, inset)) * min(look_path_rim.x, 1.0);
	colour *= pow(max(1.0 + grain, 0.05), look_path_detail * (1.0 - look_path_calm) * beside * country);
	colour = mix(colour, colour * look_path_damp_tint, rim * country);
	return look_from_linear(colour * worn);
}

// Grass creeping in over a country road's edge: what clumps take off the
// coverage before it is cut (painted_ground_surface.gdshaderinc), most at the
// cut and none beyond the rim's reach, so tufts and patches of the ground
// beneath stand in the rim and the road's edge is broken by grass, not only
// by its own lobes. Nothing on any other surface.
float look_path_tufts(float cover, vec2 xz) {
	if (look_path_force <= 0.0 || look_path_tuft.x <= 0.0 || cover >= look_path_knee) {
		return 0.0;
	}
	float reach = 1.0 - smoothstep(0.17, look_path_rim.y + 0.06, look_path_inset(cover));
	if (reach <= 0.0) {
		return 0.0;
	}
	float clump = smoothstep(0.5, 0.7, look_path_noise(xz / look_path_tuft.y + vec2(63.1, 21.7)));
	return clump * reach * look_path_tuft.x * look_path_force * (1.0 - look_paving_at(xz));
}

// What the debug views draw as emission (ALBEDO is black): 1, the class as
// a flat colour (terrain red, biome blend green, patch blue, walk deck
// magenta); 2, the weights, path in red, yard in green and pale in blue;
// 3, the reference luminance in steps (red above 0.08, green above 0.12,
// blue above 0.2); 4, the border blend: how much of the neighbours' trims the
// paint takes in red (a half on the border line), over a faint blue on every
// material that was handed a border.
vec3 look_debug_colour(vec3 reference, vec3 vertex_colour, vec2 xz) {
	if (look_debug == 4) {
		vec4 border = look_border_count > 0 ? look_border_weights(xz) : vec4(0.0);
		return vec3(border.x + border.y + border.z + border.w, 0.0,
			look_border_count > 0 ? 0.15 : 0.0);
	}
	reference = look_to_linear(reference);
	if (look_debug == 2) {
		return look_weights(reference, vertex_colour, 1.0) * 0.5;
	}
	if (look_debug == 3) {
		float luma = look_luma(reference);
		return vec3(luma > 0.08 ? 0.5 : 0.0, luma > 0.12 ? 0.5 : 0.0,
			luma > 0.2 ? 0.5 : 0.0);
	}
	return look_class == 0 ? vec3(0.5, 0.0, 0.0)
		: look_class == 1 ? vec3(0.0, 0.5, 0.0)
		: look_class == 2 ? vec3(0.0, 0.0, 0.5)
		: vec3(0.5, 0.0, 0.5);
}
