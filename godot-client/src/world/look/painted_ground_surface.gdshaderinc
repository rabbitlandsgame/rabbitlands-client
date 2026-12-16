// Look pass layer L2: the body of a painted ground material.
//
// Stands in for the StandardMaterial3D a ground mesh imported with, keeping
// what those materials use - the albedo texture and tint, UV scale and
// offset, the vertex colour where the source took its albedo from it, the
// normal map, roughness and specular - and passing the result through
// look_paint. The painted_ground*.gdshader files include this after choosing
// the render mode the source material had (culling, and whether it blends).
//
// A shader that defines LOOK_GROUND_ALPHA writes alpha as the source did, and
// when use_vertex_alpha is set cuts it by the vertex alpha. The continent
// exporter writes every authored ground patch's and walk deck's coverage into
// vertex alpha (the patch's region weight, the road's edge), but the imported
// StandardMaterial3D never reads vertex colour on a blended surface, so on
// develop those edges are hard steps along the terrain cells. Here the
// coverage is cut at look_rim.x with a narrow step and a noise wobble: a
// broken brush edge, not an airbrushed ramp (see LookProfile.DECK_RIM). The
// cut also wanders in broad lobes a few metres across (look_rim_lobe), so a
// rectangle's side or an ellipse's arc does not read as a ruled line, and
// follows the texture's own grain (look_rim_grain): paving ends stone by
// stone and gravel grain by grain, the light stones outlasting the dark
// joints, as worn ground does.
//
// A region may lay a class texture over its decks and patches
// (LookProfile.CLASS_TEXTURES): its detail, mapped in continent metres, is
// rescaled to the source texture's own mean colour, so the paint classes,
// the palette and every look trim see the colour they always did and only
// the surface's structure changes. Its alpha replaces the source's too: the
// coastal limestone gravel pack came out of the generator with a vignette in
// its alpha (about 0.3 in the corners, 0.58 along the edges, 0.94 inside), and
// multiplied into coverage it opened every 4 m tile edge to the grass beneath,
// a grid of green grout lines over the isles' scree (map audit 2026-10-17).
//
// On opaque terrain and base ground steeper than about 50 degrees, the
// texel is a rock face mapped from the side instead (look_rock_layer in
// painted_ground_paint.gdshaderinc, LookProfile.ROCK_FACE_*): mapped from
// above, the ground texture streaked down every cliff. It lives in the paint
// include, and this body names nothing but look_* words, the texel and the
// normal, because road_ground/material.gd copies this fragment body into its
// road evaluation with every look_* name prefixed "road_".
//
// A shader that also defines LOOK_GROUND_EDGE_BAND (the walk decks) darkens
// the ground beyond that edge by look_edge_band, where the deck's geometry
// runs on but its coverage has stopped: the dark verge edging that frames a
// road, a curb where it meets paving. The band has to darken what lies under
// it, so it is black with alpha look_edge_band, and it is drawn a few
// centimetres behind the deck's own plane: road decks overlap and are
// coplanar, and without that one road's band drew a dark line across the
// other road's middle wherever two met.
//
// A shader that defines LOOK_GROUND_PREPASS as well (painted_ground_*_prepass)
// is the depth pre-pass Forward+ runs for these blended surfaces, which the
// Mobile renderer has not got (LookGround.mobile_prepass chains it in as the
// surface's next pass there). Forward+ writes the depth of a fragment whose
// alpha reaches its pre-pass threshold (0.99) before anything blends, so a
// deck hides the patches below it and one deck's band, drawn behind its plane,
// fails against another deck's road. Mobile draws these surfaces in its
// transparent pass alone, sorted by distance and writing no depth: a nearer
// patch below a deck painted over it, and every band crossing another deck
// drew a black seam. The pre-pass shader is opaque and unshaded: it keeps only
// what Forward+'s pre-pass keeps, writes that depth (a hair farther than the
// blended pass computes, so the blended pass always passes over it), and its
// colour is the plain texture under the blended pass that covers it.

#include "res://src/world/look/painted_ground_paint.gdshaderinc"

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform bool use_vertex_albedo = false;
uniform bool vertex_albedo_srgb = false;
uniform bool use_vertex_alpha = false;
// Unstructured leaf litter and ground cover only. Keep constructed inlays,
// crop rows, roads and base terrain on their exact authored UVs.
uniform bool look_natural_cover = false;
// How opaque the surface is inside its coverage (below 1, a glaze).
uniform float look_opacity = 1.0;
// Where the vertex alpha coverage is cut: threshold, half-width of the step,
// noise wobble.
uniform vec3 look_rim = vec3(0.5, 0.06, 0.1);
uniform float look_rim_noise_metres = 0.9;
// Broad lobes in the cut: amplitude (vertex alpha) and size in metres.
uniform vec2 look_rim_lobe = vec2(0.0, 5.0);
// How far the texture's grain moves the cut (vertex alpha per unit of
// relative luminance): light stones stay, dark joints go first.
uniform float look_rim_grain = 0.0;
// How much of the coverage, and the noise the cut adds to it, gives way on a
// steep face (look_steep_keep over the rock layer's steepness band,
// look_rock_up, on each 2 m facet's own normal): 0 none, which every surface
// now keeps (LookProfile.FOREST_FLOOR_STEEP): read per facet, it cut a forest
// floor out one facet at a time on gentle banks. The exporter scales a forest
// floor's coverage on a cliff or a step's riser instead, from the smoothed
// slope and the facet's own (terrain_export.py forest_floor_keep).
uniform float look_rim_steep = 0.0;
// A class texture laid over the source's (look_class_metres 0: none), and how
// much of its own hue it keeps against the source's mean colour.
uniform sampler2D look_class_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float look_class_metres = 0.0;
uniform float look_class_hue = 0.5;
// Darkening beyond a road's edge, and the vertex alpha where it begins.
uniform float look_edge_band = 0.0;
uniform float look_edge_band_from = 0.1;
// The band's strength where the road runs through pale paving: a curb.
uniform float look_edge_band_paving = 0.0;
uniform float look_edge_band_push = 0.03;
// The occluder fade (LookFade): OccluderFade drives look_fade_open on a
// faded copy, which then opens the hole round the player that every faded
// look material cuts (look_fade_hole.gdshaderinc). With the pass on the
// ground is never indexed as an occluder, so this is the safety net that
// keeps a painted ground surface from staying solid if it ever is.
uniform float look_fade = 1.0;
#ifdef LOOK_GROUND_ALPHA
#include "res://src/world/look/look_fade_hole.gdshaderinc"
#endif
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_normal_texture = false;
uniform float normal_scale = 1.0;
uniform float roughness_value : hint_range(0.0, 1.0) = 1.0;
uniform float metallic_value : hint_range(0.0, 1.0) = 0.0;
uniform float specular_value : hint_range(0.0, 1.0) = 0.5;
uniform vec3 uv1_scale = vec3(1.0);
uniform vec3 uv1_offset = vec3(0.0);

// The continent's exports store continent positions in the mesh and place
// them with translation-only wrappers, so object space is the continent frame
// the biome blend paints in: the variation runs on unbroken across chunk
// seams and from terrain onto patches, and a crossing that rebases the world
// does not slide it under the player.
varying vec2 look_ground_xz;

// The ground's depth, pushed this fraction of its distance away from the
// eye along the view ray: its silhouette, lighting and shadows stay where
// they are, but a surface laid flush on it wins the depth test instead of
// fighting it. Decks whose land end lies in ground at their own height drew
// as a sawtooth of planks and paving (Coilmere's Boat to Greenlight pier,
// Greenlight's trestle; map audit 2026-12-12), and raising them makes their
// end faces block the walk grid. A thousandth is 3 cm at the play camera's
// distance; elsewhere it shows only as a hair more of a prop's base.
uniform float look_depth_push = 0.001;

void vertex() {
	UV = UV * uv1_scale.xy + uv1_offset.xy;
	look_ground_xz = VERTEX.xz;
	if (look_natural_cover) {
		UV += look_brush_flow(look_ground_xz) * 0.105;
	}
	// Written on every path (a shader that writes POSITION anywhere draws
	// from it everywhere). Not pushed in an orthographic pass (the sun's
	// shadow), where scaling about the eye would move the ground sideways.
	vec4 view_position = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	float push = PROJECTION_MATRIX[3][3] < 0.5 ? look_depth_push : 0.0;
	POSITION = PROJECTION_MATRIX * vec4(view_position.xyz * (1.0 + push), 1.0);
}

void fragment() {
	vec4 texel = texture(albedo_texture, UV);
	// Cross two strokes on painted, flat colour. A moss patch with its own
	// normal map keeps a single frame for its colour and normal.
	if (look_natural_cover && !has_normal_texture) {
		vec2 crossed = vec2(UV.x * 0.72 + UV.y * 0.54, UV.y * 0.72 - UV.x * 0.54) + vec2(0.13, 0.73);
		float drift = look_value_noise(look_ground_xz / 3.55 + vec2(13.4, 56.1));
		texel = mix(texel, texture(albedo_texture, crossed), smoothstep(0.28, 0.72, drift));
	}
	// The texture's mean colour: the class texture is rescaled to it, and the
	// grain the cut follows is measured against it.
	vec3 texel_mean = textureLod(albedo_texture, UV, 16.0).rgb;
	if (look_class_metres > 0.0) {
		vec2 class_uv = look_ground_xz / look_class_metres;
		vec4 detail = texture(look_class_texture, class_uv);
		vec3 detail_mean = max(textureLod(look_class_texture, class_uv, 16.0).rgb, vec3(0.02));
		vec3 recoloured = detail.rgb * texel_mean / detail_mean;
		vec3 own_hue = detail.rgb * (look_luma(texel_mean) / max(look_luma(detail_mean), 0.02));
		texel = vec4(mix(recoloured, own_hue, look_class_hue), detail.a);
	}
	vec3 world_normal = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	// The ground's smoothed up component (the opaque base ground's vertex
	// alpha; 1: none) and its continent height (the world height less the
	// wrapper's translation), for the rock layer and the steep facets.
	float look_smooth_up = use_vertex_alpha ? 1.0 : COLOR.a;
	float look_ground_height = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).y - MODEL_MATRIX[3].y;
	// A steep facet's texture mapped from the side too (look_steep_texel).
	if (look_class_metres <= 0.0) {
		texel = look_steep_texel(albedo_texture, texel, UV,
			vec3(look_ground_xz.x, look_ground_height, look_ground_xz.y), world_normal, look_smooth_up);
	}
	vec3 albedo = texel.rgb * albedo_color.rgb;
	vec3 vertex_colour = COLOR.rgb;
	if (vertex_albedo_srgb) {
		vertex_colour = mix(pow((vertex_colour + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)),
			vertex_colour * (1.0 / 12.92), lessThan(vertex_colour, vec3(0.04045)));
	}
	// The smallest mip is the texture's mean colour: the reference the paint
	// classes and lifts by, so a lifted path keeps its texture's grain.
	vec3 reference = texel_mean * albedo_color.rgb;
	vec3 look_rock_tint = albedo_color.rgb;
	if (use_vertex_albedo) {
		vec3 tint = vertex_colour;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		// Island GLBs store linear vertex colours. The texture multiplier
		// here is sRGB on OpenGL. Keep vertex_colour linear for the
		// worn-road classifier, which compares it to the exporter's tint.
		if (look_isles) {
			tint = look_from_linear(vertex_colour);
		}
#endif
		albedo *= tint;
		reference *= tint;
		look_rock_tint *= tint;
	}
	// The steep-face rock layer (look_rock_layer, painted_ground_paint.gdshaderinc):
	// on a steep face the albedo becomes the rock face's, mossy rock under the
	// tint and vertex colour on a bank and stone after them on a cliff, where
	// the reference becomes the stone's; .a says how much is rock and
	// look_stone how much of that is stone (the rock is at least the stone, so
	// it never stops on a facet's edge). What is a cliff comes from the
	// ground's smoothed up component, which the exporter carries in the opaque
	// base ground's vertex alpha (1: none; a blended surface's alpha is its
	// coverage).
	float look_stone = 0.0;
	vec4 look_rock_sample = look_rock_layer(albedo, reference, texel_mean, look_rock_tint, world_normal,
		look_smooth_up, vec3(look_ground_xz.x, look_ground_height, look_ground_xz.y), look_stone);
	albedo = look_rock_sample.rgb;
	if (look_debug > 0) {
		ALBEDO = vec3(0.0);
		EMISSION = look_debug_colour(reference, vertex_colour, look_ground_xz);
		if (look_debug == 5) {
			// The rock layer (map audit 2026-12-12): red the rock's cover of
			// the ground as drawn, green the mossy rock's cover by slope
			// alone, blue the stone's share before any cut.
			EMISSION = vec3(look_rock_sample.a,
				look_rock_weight(world_normal, look_smooth_up, look_ground_xz),
				look_rock_stone_share(world_normal, look_smooth_up, look_ground_xz)) * 0.6;
		}
	} else {
		ALBEDO = look_paint_rock(albedo, reference, vertex_colour, look_ground_xz, world_normal,
			look_rock_sample.a, look_stone, look_ground_height, look_smooth_up);
	}
	ROUGHNESS = roughness_value;
	METALLIC = metallic_value;
	SPECULAR = specular_value;
	if (has_normal_texture) {
		NORMAL_MAP = texture(normal_texture, UV).rgb;
		NORMAL_MAP_DEPTH = normal_scale;
		// The ground's normal map is laid from above like its albedo: smeared
		// down a steep face it tips single texels into and out of a grazing
		// sun, a cream-and-blue dapple over a whole slope (Warrenmead's sea
		// cliffs). The rock face is drawn without it. (A second assignment, not
		// a changed first one: road_ground's compositor anchors on that line.)
		NORMAL_MAP_DEPTH = normal_scale * (1.0 - look_rock_sample.a) * look_rock_relief(world_normal);
	}
#ifdef LOOK_GROUND_ALPHA
	if (look_fade_cut(VERTEX, VIEW_MATRIX, PROJECTION_MATRIX, FRAGCOORD.xy)) {
		discard;
	}
	float coverage = 1.0;
	float path_pixel = max(length(dFdx(look_ground_xz)), length(dFdy(look_ground_xz)));
	float band = 0.0;
	if (use_vertex_alpha) {
		vec2 lobe_p = look_ground_xz / look_rim_lobe.y;
		float lobe = 0.65 * look_value_noise(lobe_p + vec2(41.3, 17.9))
			+ 0.35 * look_value_noise(lobe_p * 2.7 + vec2(7.1, 29.3)) - 0.5;
		float grain = look_luma(texel.rgb) / max(look_luma(texel_mean), 0.02) - 1.0;
		float weight = (COLOR.a + (look_value_noise(look_ground_xz / look_rim_noise_metres)
			- 0.5) * 2.0 * look_rim.z + lobe * 2.0 * look_rim_lobe.x
			+ clamp(grain, -1.0, 1.0) * look_rim_grain)
			* look_steep_keep(look_rim_steep, world_normal, look_ground_xz);
		// No blended surface runs down a sheer facet (look_sheer_keep).
		weight *= look_sheer_keep(world_normal);
		// Grass creeping in over a country road's edge.
		weight -= look_path_tufts(COLOR.a, look_ground_xz);
		coverage = smoothstep(look_rim.x - look_rim.y, look_rim.x + look_rim.y, weight);
		if (look_natural_cover) {
			float bank = 1.0 - smoothstep(0.57, 0.87, abs(world_normal.y) + lobe * 0.30);
			coverage *= 1.0 - bank;
		}
		if (look_debug == 0) {
			band = mix(look_edge_band, look_edge_band_paving,
					look_paving_at(look_ground_xz)) * (1.0 - coverage)
				* smoothstep(look_edge_band_from, look_edge_band_from + 0.1, weight);
			// A country road's damp-earth rim and the pebbles gathered along it.
			ALBEDO = look_path_edge(ALBEDO, COLOR.a, clamp(grain, -1.0, 1.0), look_ground_xz, path_pixel);
		}
	}
	float covered = texel.a * albedo_color.a * coverage * look_opacity;
#ifdef LOOK_GROUND_CUTOUT
	// Coverage on MASK patches must reach the ground edge. Keep opaque depth
	// and viewport alpha while breaking the old solid rectangular boundary.
	vec2 grain = floor(UV * 80.0);
	float threshold = fract(sin(dot(grain, vec2(12.9898, 78.233))) * 43758.5453);
	if (covered <= threshold) { discard; }
#else
#ifdef LOOK_GROUND_PREPASS
	float look_prepass_alpha = 1.0 - (1.0 - covered) * (1.0 - band);
#else
	// The road over what lies beneath, and beyond it that ground darkened:
	// covered * road + (1 - covered) * (1 - band) * ground.
	ALPHA = 1.0 - (1.0 - covered) * (1.0 - band);
	ALBEDO *= covered / max(ALPHA, 0.0001);
#endif
#endif
#ifdef LOOK_GROUND_EDGE_BAND
	vec3 pushed = VERTEX + normalize(VERTEX) * (band > 0.0 ? look_edge_band_push : 0.0);
	vec4 clip = PROJECTION_MATRIX * vec4(pushed, 1.0);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	DEPTH = clip.z / clip.w * 0.5 + 0.5;
#else
	DEPTH = clip.z / clip.w;
#endif
#endif
#ifdef LOOK_GROUND_PREPASS
	// Forward+'s depth pre-pass threshold for depth_prepass_alpha.
	if (look_prepass_alpha < 0.99) {
		discard;
	}
	ALBEDO = albedo;
#ifndef LOOK_GROUND_EDGE_BAND
	// The blended patch uses the depth of POSITION (including the
	// ground push). Projecting VERTEX again would use the original
	// geometry and put the opaque pass in front of the painted road.
	DEPTH = FRAGCOORD.z;
#endif
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
#else
	// Reversed depth: smaller is farther. 0.000002 of the depth is about 16
	// float steps and 0.05 mm at 26 m: far more than the two passes'
	// rounding, far less than the millimetres between stacked ground layers.
	DEPTH *= 1.0 - 0.000002;
#endif
#endif
#endif
}
