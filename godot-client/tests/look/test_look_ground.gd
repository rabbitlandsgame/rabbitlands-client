extends SceneTree
## Guards the look pass's painted ground (layer L2).
##
## With ELORIA_LOOK=0 the ground must be exactly what the loader built.
## With it on, only ground is painted, one painted material is shared by every
## mesh that used a source material, the source materials and meshes are never
## edited (a map cache is packed from them), and painting twice is harmless:
## a chunk can be finished by the loader and then seen again.
##
## The renderer decides the defaults and what water is decoded: Forward+ and
## Mobile both light in linear space and take the same (`_forward`) trims and
## decodes, the compatibility renderer its own. The main checks follow the
## engine's renderer; `_renderer_family_checks` repeats the renderer-dependent
## ones under each method (RendererFamily.override_for_tests).

const RendererFamily := preload("res://src/runtime/renderer_family.gd")

var failures := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	LookProfile.set_player_mode(LookProfile.Mode.FULL_PAINTED)
	var previous := OS.get_environment(LookProfile.ENABLE_VARIABLE)
	var continent := WorldManifest.new()
	continent.data = {"continentGeography": {"geometryMode": "continent-chunks-v1"},
		"environment": {"sun": {"enabled": true}}}
	var island := WorldManifest.new()
	island.data = {"environment": {"sun": {"enabled": true}}}
	var interior := WorldManifest.new()
	interior.data = {"environment": {"sun": {"enabled": false}}}

	var terrain_material := StandardMaterial3D.new()
	terrain_material.vertex_color_use_as_albedo = true
	var patch_material := StandardMaterial3D.new()
	patch_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	patch_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	patch_material.albedo_color = Color("ffa85c")
	var deck_material := StandardMaterial3D.new()
	deck_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	deck_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	deck_material.albedo_color = Color("997a4f")
	var threshold_material := deck_material.duplicate() as StandardMaterial3D
	threshold_material.albedo_color = Color(0, 0, 0, 0)
	var bridge_material := StandardMaterial3D.new()
	var water_material := StandardMaterial3D.new()
	var tree_material := StandardMaterial3D.new()
	var biome_material := ShaderMaterial.new()
	biome_material.shader = load(LookGround.BIOME_SHADER_PATH) as Shader
	biome_material.set_shader_parameter(&"mask_size", 66.0)
	biome_material.set_shader_parameter(&"base_tint_0", Color("b3eb80"))
	biome_material.set_shader_parameter(&"mask_metres_per_pixel", 1.5)

	var world := Node3D.new()
	world.name = "ImportedWorld_test"
	root.add_child(world)
	var terrain_a := _mesh(world, "Terrain_test_4_5", terrain_material)
	var terrain_b := _mesh(world, "Terrain_test_4_6", terrain_material)
	var biome := _mesh(world, "AuthoredGround_testBase_4_5", null)
	biome.set_surface_override_material(0, biome_material)
	var patch := _mesh(world, "AuthoredGround_test_ground-03_test_4_5", patch_material)
	var deck := _mesh(world, "Walk_test_highway-test-south_test_4_5", deck_material)
	var threshold := _mesh(world, "Walk__StreamThreshold_test--other", threshold_material)
	var bridge := _mesh(world, "Walk_ContinentalBridgeUnion_002_test", bridge_material, false)
	var water := _mesh(world, "Water_test_4_5", water_material)
	var tree := _mesh(world, "Tree_0361_pale_birch_Canopy", tree_material)
	var batched := _mesh(world, "Terrain_test_batched", terrain_material)
	batched.set_meta(LookGround.BATCH_META, NodePath("StaticBatch_0_Terrain"))
	var sources := {}
	for node: MeshInstance3D in [terrain_a, terrain_b, biome, patch, deck, threshold,
			bridge, water, tree, batched]:
		sources[node] = node.mesh.surface_get_material(0)
	var terrain_before := _properties(terrain_material)

	# Off: nothing changes.
	OS.set_environment(LookProfile.ENABLE_VARIABLE, "0")
	_expect(LookGround.paint_loaded(world, continent) == 0
		and LookGround.paint_bound(world, island) == 0 and LookGround.paint(world) == 0,
		"with ELORIA_LOOK=0 every entry point paints nothing")
	_expect(terrain_a.get_surface_override_material(0) == null
		and biome.get_surface_override_material(0) == biome_material,
		"with ELORIA_LOOK=0 the ground keeps the loader's materials")

	# On: the entry points keep to their own maps.
	OS.unset_environment(LookProfile.ENABLE_VARIABLE)
	_expect(LookGround.paint_loaded(world, island) == 0,
		"the loader leaves a map outside the continent to the bind")
	_expect(LookGround.paint_bound(world, continent) == 0,
		"the bind leaves continent maps to the loader")
	_expect(LookGround.paint_bound(world, interior) == 0,
		"an interior is never painted")
	var painted := LookGround.paint_loaded(world, continent)
	_expect(painted == 5, "five ground surfaces are painted (got %d)" % painted)

	var terrain_paint := terrain_a.get_surface_override_material(0) as ShaderMaterial
	_expect(terrain_paint != null and terrain_paint.shader == LookGround.SHADER_OPAQUE,
		"the terrain is painted with the opaque culled shader")
	_expect(terrain_b.get_surface_override_material(0) == terrain_paint,
		"meshes that shared a source material share one painted material")
	_expect(terrain_paint != null
		and bool(terrain_paint.get_shader_parameter(&"use_vertex_albedo"))
		and float(terrain_paint.get_shader_parameter(&"look_road_detect")) == 1.0,
		"the terrain keeps its vertex colour and looks in it for worn roads")
	var patch_paint := patch.get_surface_override_material(0) as ShaderMaterial
	_expect(patch_paint != null and patch_paint.shader == LookGround.SHADER_OVERLAY
		and bool(patch_paint.get_shader_parameter(&"use_vertex_alpha"))
		and float(patch_paint.get_shader_parameter(&"look_yard")) == 1.0
		and patch_paint.get_shader_parameter(&"albedo_color") == Color("ffa85c"),
		"a patch keeps its tint, is feathered by vertex alpha and lifted as a yard")
	var deck_paint := deck.get_surface_override_material(0) as ShaderMaterial
	_expect(deck_paint != null
		and float(deck_paint.get_shader_parameter(&"look_path_force")) == 1.0,
		"a walk deck is painted as a path")
	# The country road (LookProfile.PATH_CALM) is a road field's alone:
	# RoadGround turns it on with set_country_road, and a walk deck, a patch
	# and the terrain keep the shader's defaults, which are off.
	_expect(deck_paint != null and deck_paint.get_shader_parameter(&"look_path_rim") == null
		and deck_paint.get_shader_parameter(&"look_path_calm") == null
		and patch_paint.get_shader_parameter(&"look_path_rim") == null
		and terrain_paint.get_shader_parameter(&"look_path_rim") == null,
		"a walk deck, a patch and the terrain are not country roads")
	var field_road := LookGround.painted_source_for(deck_material, LookGround.Kind.DECK, true) as ShaderMaterial
	if field_road != null:
		LookGround.set_country_road(field_road)
	_expect(field_road != null
		and float(field_road.get_shader_parameter(&"look_path_force")) == 1.0
		and is_equal_approx(float(field_road.get_shader_parameter(&"look_path_calm")), LookProfile.PATH_CALM)
		and field_road.get_shader_parameter(&"look_path_mottle") == LookProfile.PATH_MOTTLE
		and field_road.get_shader_parameter(&"look_path_damp") == LookProfile.PATH_DAMP
		and field_road.get_shader_parameter(&"look_path_rim") == LookProfile.PATH_RIM
		and is_equal_approx(float(field_road.get_shader_parameter(&"look_path_knee")),
			LookProfile.PATH_COVER_KNEE),
		"a road field's material carries the country road's grain, mottle and rim")
	var road_ground_code := FileAccess.get_file_as_string("res://src/world/road_ground/road_ground.gd")
	_expect(road_ground_code.count("LookGround.set_country_road(road)") == 1,
		"RoadGround paints its road field as a country road")
	var surface_code := FileAccess.get_file_as_string("res://src/world/look/painted_ground_surface.gdshaderinc")
	var paint_code := FileAccess.get_file_as_string("res://src/world/look/painted_ground_paint.gdshaderinc")
	_expect(surface_code.count("ALBEDO = look_path_edge(ALBEDO, COLOR.a, clamp(grain, -1.0, 1.0), look_ground_xz, path_pixel);") == 1
		and surface_code.contains("float path_pixel = max(length(dFdx(look_ground_xz)), length(dFdy(look_ground_xz)));")
		and paint_code.contains("look_path_scuff(xz, inset, grain, footprint), country)")
		and surface_code.find("look_path_edge(") > surface_code.find("float coverage = 1.0;")
		and surface_code.find("look_path_edge(") < surface_code.find("#ifdef LOOK_GROUND_CUTOUT")
		and paint_code.contains("float country = look_path_force * (1.0 - paving);")
		and paint_code.contains("float country = look_path_force * (1.0 - look_paving_at(xz));"),
		"the road's rim is painted where the coverage is cut (the part a road field copies), "
			+ "and the country road stops at pale paving")
	# The region's grass green (`ground.verge_grass_pull`) is off unless a region
	# asks for it; ground that is vegetation takes it, and so does what a meadow
	# keeps and part of a forest floor's moss, but never stone, sand or earth.
	_expect(float(terrain_paint.get_shader_parameter(&"look_verge_grass_pull")) == LookProfile.VERGE_GRASS_PULL
		and LookProfile.VERGE_GRASS_PULL == 0.0
		and terrain_paint.get_shader_parameter(&"look_grass_keep") == null
		and paint_code.contains("float look_vegetation(vec3 colour, vec2 trims) {")
		and paint_code.contains("float vegetated = look_vegetation(reference, grass_trims) * (1.0 - stone) * min(grass_sum.a, 1.0);")
		and paint_code.contains("painted_raw = look_paint_set(brush, grass_dx, grass_dy, look_grass_metres, 0.0);")
		and paint_code.contains("bare_painted = look_paint_set(brush, grass_dx, grass_dy, look_bare_metres, look_bare_first);")
		and surface_code.count("weight -= look_path_tufts(COLOR.a, look_ground_xz);") == 1
		and paint_code.contains("look_vegetation(kept, grass_trims) * look_grass_keep * min(grass_sum.a, 1.0));")
		and paint_code.contains("look_grass_yard * min(grass_sum.a, 1.0));"),
		"the grass green is a region's choice and reaches only vegetation, meadows and forest floor")
	var duff := patch_material.duplicate() as StandardMaterial3D
	duff.resource_name = "authored_pinebrow_painted-duff-01"
	var needles := LookGround.painted_source_for(duff, LookGround.Kind.PATCH, true, "pinebrow") as ShaderMaterial
	duff = duff.duplicate() as StandardMaterial3D
	duff.resource_name = "authored_landfall_plaza-rosette"
	var plaza := LookGround.painted_source_for(duff, LookGround.Kind.PATCH, true, "landfall") as ShaderMaterial
	_expect(needles.get_shader_parameter(&"look_natural_cover") == true
		and plaza.get_shader_parameter(&"look_natural_cover") != true
		and paint_code.contains("brush += look_brush_flow(xz);")
		and paint_code.contains("vec2 grass_dx = dFdx(brush);"),
		"natural paint follows a continuous drift and the mosaic keeps its alignment")
	var meadow_material := patch_material.duplicate() as StandardMaterial3D
	meadow_material.albedo_color = Color("70b54b")
	var meadow_only := LookGround.painted_source_for(meadow_material, LookGround.Kind.PATCH, true) as ShaderMaterial
	_expect(LookGround.is_meadow(meadow_material) and meadow_only != null
		and float(meadow_only.get_shader_parameter(&"look_grass_keep")) == 1.0
		and patch_paint.get_shader_parameter(&"look_grass_keep") == null,
		"a meadow takes its region's grass green on the colour it keeps; a yard patch does not")
	# A kit lawn laid over the terrain in the region's base material
	# (Walk_Terrain*, authored_<region>Base) is painted as the base beside it:
	# no pale ground spared, no road looked for in its colours.
	var base_lawn_material := terrain_material.duplicate() as StandardMaterial3D
	base_lawn_material.resource_name = "authored_landfallBase"
	var base_lawn_paint := LookGround.painted_source_for(base_lawn_material,
		LookGround.kind_of("Walk_Terrain_lf_cliff_lawn_wg"), true, "landfall") as ShaderMaterial
	var base_ground_paint := LookGround.painted_source_for(base_lawn_material.duplicate() as StandardMaterial3D,
		LookGround.kind_of("AuthoredGround_landfallBase_landfall_07_11"), true, "landfall") as ShaderMaterial
	var plain_ground_paint := LookGround.painted_source_for(terrain_material,
		LookGround.Kind.TERRAIN, true, "landfall") as ShaderMaterial
	var fallback := terrain_material.duplicate() as StandardMaterial3D
	fallback.resource_name = "continental_ground"
	var fallback_paint := LookGround.painted_source_for(fallback,
		LookGround.Kind.TERRAIN, true, "ringholm") as ShaderMaterial
	_expect(fallback_paint != null and fallback_paint.get_shader_parameter(&"look_depth_push") > 0.001
		and base_ground_paint.get_shader_parameter(&"look_depth_push") == base_lawn_paint.get_shader_parameter(&"look_depth_push")
		and base_ground_paint.get_shader_parameter(&"look_depth_push") == plain_ground_paint.get_shader_parameter(&"look_depth_push"),
		"the continent underlayer stays behind steep authored ground without sinking lawns or the ordinary terrain")
	var base_lawn_matches := base_lawn_paint != null and base_ground_paint != null and base_lawn_paint.shader == base_ground_paint.shader
	if base_lawn_matches:
		# What an opaque surface's paint reads (the cut's rim and opacity are a
		# blended surface's alone).
		for uniform_name: StringName in [&"look_pale", &"look_road_detect", &"look_yard", &"look_keep",
				&"look_path_force", &"look_class", &"look_verge_value_green", &"look_verge_value_earth",
				&"look_verge_saturation", &"look_verge_green_red", &"look_verge_earth_red",
				&"look_verge_grass_pull", &"look_verge_grass_value", &"look_verge_grass_blue",
				&"look_verge_grass_red", &"look_grass_textures", &"look_grass_metres", &"look_rock_metres",
				&"look_rock_own", &"look_rock_own_colour", &"look_rock_stone_up", &"use_vertex_albedo",
				&"use_vertex_alpha", &"look_local_saturation", &"look_variation"]:
			if base_lawn_paint.get_shader_parameter(uniform_name) != base_ground_paint.get_shader_parameter(uniform_name):
				base_lawn_matches = false
				print("lawn differs from base at ", uniform_name)
	_expect(LookGround.is_base_lawn(base_lawn_material) and not LookGround.is_base_lawn(terrain_material)
		and base_lawn_matches and float(base_lawn_paint.get_shader_parameter(&"look_pale")) == 0.0
		and float(base_lawn_paint.get_shader_parameter(&"look_road_detect")) == 0.0
		and plain_ground_paint != null
		and float(plain_ground_paint.get_shader_parameter(&"look_pale")) == 1.0
		and float(plain_ground_paint.get_shader_parameter(&"look_road_detect")) == 1.0,
		"a Walk_Terrain lawn in the region's base material is painted exactly as the base")
	var biome_paint := biome.get_surface_override_material(0) as ShaderMaterial
	_expect(biome_paint != null and biome_paint != biome_material
		and biome_paint.shader != biome_material.shader
		and biome_paint.shader.code.contains("look_paint(")
		and is_equal_approx(float(biome_paint.get_shader_parameter(&"mask_size")), 66.0)
		and biome_paint.get_shader_parameter(&"base_tint_0") == Color("b3eb80"),
		"the biome blend is painted through its own spliced copy, parameters intact")
	_expect(threshold.get_surface_override_material(0) == null
		and bridge.get_surface_override_material(0) == null
		and tree.get_surface_override_material(0) == null
		and batched.get_surface_override_material(0) == null,
		"thresholds, bridge timber, trees and batched meshes are left alone")
	# Inland water is not ground: in Forward+ and Mobile it only takes its
	# decoded tint.
	var water_paint := water.get_surface_override_material(0) as BaseMaterial3D
	if LookProfile.linear_renderer():
		var tint := LookProfile.INLAND_WATER_TINT
		_expect(water_paint != null and water_paint != water_material
			and water_paint.albedo_color == Color(tint.r, tint.g, tint.b, 1.0)
			and water_material.albedo_color == Color.WHITE,
			"inland water takes a decoded copy in the linear renderers, its source untouched")
	else:
		_expect(water_paint == null, "inland water is left alone in the compatibility renderer")
	var untouched := true
	for node: MeshInstance3D in sources:
		untouched = untouched and node.mesh.surface_get_material(0) == sources[node]
	_expect(untouched and _properties(terrain_material) == terrain_before,
		"source materials and meshes are never edited, only overridden")

	var overrides: Array = []
	for node: MeshInstance3D in [terrain_a, terrain_b, biome, patch, deck]:
		overrides.append(node.get_surface_override_material(0))
	_expect(LookGround.paint(world) == 0, "painting a painted root again paints nothing")
	var same := true
	for index: int in overrides.size():
		var node: MeshInstance3D = [terrain_a, terrain_b, biome, patch, deck][index]
		same = same and node.get_surface_override_material(0) == overrides[index]
	_expect(same, "and leaves the painted materials in place")

	# Roads are edged and cut crisply; patches are glazes cut to their footprint.
	_expect(deck_paint != null and deck_paint.shader == LookGround.SHADER_DECK
		and float(deck_paint.get_shader_parameter(&"look_edge_band")) == LookProfile.EDGE_BAND
		and deck_paint.get_shader_parameter(&"look_rim") == LookProfile.DECK_RIM,
		"a walk deck is drawn with the deck shader, a crisp rim and an edging band")
	_expect(patch_paint != null
		and float(patch_paint.get_shader_parameter(&"look_edge_band")) == 0.0
		and patch_paint.get_shader_parameter(&"look_rim") == LookProfile.PATCH_RIM
		and is_equal_approx(float(patch_paint.get_shader_parameter(&"look_opacity")),
			LookProfile.PATCH_OPACITY),
		"a patch has no edging band, keeps its footprint and is a glaze")
	# The cut wanders in broad lobes and follows the texture's grain, so a
	# rectangle's side does not read as a ruled line.
	_expect(deck_paint.get_shader_parameter(&"look_rim_lobe")
			== Vector2(LookProfile.DECK_RIM_LOBE.x, LookProfile.RIM_LOBE_METRES)
		and is_equal_approx(float(deck_paint.get_shader_parameter(&"look_rim_grain")),
			LookProfile.DECK_RIM_LOBE.y)
		and patch_paint.get_shader_parameter(&"look_rim_lobe")
			== Vector2(LookProfile.PATCH_RIM_LOBE.x, LookProfile.RIM_LOBE_METRES),
		"decks and patches take their class's edge lobes and grain")
	# An unset shader parameter reads back as null; the shader's default is 0.
	_expect(deck_paint.get_shader_parameter(&"look_class_metres") == null,
		"a region that names no class textures keeps its own")

	# A continent chunk is painted with its own region's trims, and the roads
	# of a root with pale paving learn where it lies.
	var chunk := Node3D.new()
	root.add_child(chunk)
	var paving_material := patch_material.duplicate() as StandardMaterial3D
	paving_material.albedo_color = Color("ccba9c")
	var chunk_deck_material := deck_material.duplicate() as StandardMaterial3D
	var chunk_soil_material := patch_material.duplicate() as StandardMaterial3D
	var paving := _mesh(chunk, "AuthoredGround_test_crystal_test_4_5", paving_material)
	var chunk_deck := _mesh(chunk, "Walk_test_avenue_test_4_5", chunk_deck_material)
	var chunk_soil := _mesh(chunk, "AuthoredGround_test_ground-03_test_4_5", chunk_soil_material)
	var amberwood := WorldManifest.new()
	amberwood.data = {"asset": {"id": "amberwood__chunk_4_5"},
		"continentGeography": {"geometryMode": "continent-chunks-v1"}}
	_expect(LookGround.region_of(amberwood) == "amberwood",
		"a chunk paints as its region")
	_expect(LookGround.paint_loaded(chunk, amberwood) == 3, "the chunk's ground is painted")
	var paving_paint := paving.get_surface_override_material(0) as ShaderMaterial
	_expect(LookGround.is_paving(paving_material) and not LookGround.is_paving(patch_material)
		and paving_paint.get_shader_parameter(&"look_rim") == LookProfile.PAVING_RIM
		and float(paving_paint.get_shader_parameter(&"look_opacity")) == 1.0
		and int(paving_paint.get_shader_parameter(&"look_paving_count")) == 0,
		"pale paving keeps its geometry, stays opaque and is not darkened as a road")
	var avenue_paint := chunk_deck.get_surface_override_material(0) as ShaderMaterial
	var box := paving.get_aabb()
	var rects: PackedVector4Array = avenue_paint.get_shader_parameter(&"look_paving_rects")
	_expect(int(avenue_paint.get_shader_parameter(&"look_paving_count")) == 1
		and rects.size() == LookProfile.PAVING_RECTS_MAX
		and rects[0] == Vector4(box.position.x, box.position.z, box.end.x, box.end.z)
		and int((chunk_soil.get_surface_override_material(0) as ShaderMaterial)
			.get_shader_parameter(&"look_paving_count")) == 1,
		"its road and its soil learn the paving's bounds")
	# A region that names class textures lays them over its roads and paving
	# (Greenlight's file names all four), with mipmaps, and keeps a kept patch's.
	var isle := Node3D.new()
	root.add_child(isle)
	var isle_deck := _mesh(isle, "Walk_greenlight_road_greenlight_9_9",
		deck_material.duplicate() as StandardMaterial3D)
	var isle_paving := _mesh(isle, "AuthoredGround_greenlight_quay_greenlight_9_9",
		paving_material.duplicate() as StandardMaterial3D)
	# The isles' authored presets as their patches arrive: coastal gravel
	# (rock), a ploughed field (Soil) and forest floor (the moss pack's tint).
	var isle_patches := {}
	for preset: Array in [["scree", Color(0.8, 0.81, 0.85)], ["field", Color(0.66, 0.55, 0.42)],
			["forest", Color(0.52, 0.5, 0.4)]]:
		var material := patch_material.duplicate() as StandardMaterial3D
		material.albedo_color = preset[1]
		isle_patches[preset[0]] = _mesh(isle,
			"AuthoredGround_greenlight_%s-01_greenlight_9_9" % preset[0], material)
	var greenlight := WorldManifest.new()
	greenlight.data = {"asset": {"id": "greenlight__chunk_9_9"},
		"continentGeography": {"geometryMode": "continent-chunks-v1"}}
	LookGround.paint_loaded(isle, greenlight)
	var isle_deck_paint := isle_deck.get_surface_override_material(0) as ShaderMaterial
	var isle_paving_paint := isle_paving.get_surface_override_material(0) as ShaderMaterial
	var earth := isle_deck_paint.get_shader_parameter(&"look_class_texture") as Texture2D
	_expect(earth != null and earth.get_image().has_mipmaps()
		and float(isle_deck_paint.get_shader_parameter(&"look_class_metres"))
			== float(LookProfile.CLASS_TEXTURES["painted_road"]["metres"])
		and isle_paving_paint.get_shader_parameter(&"look_class_texture")
			== LookGround.class_texture("flagstone"),
		"Greenlight's roads take the painted road tile and its paving flagstone, mipmapped")
	_expect(LookGround.class_texture("painted_road") == earth,
		"each class texture is built once")
	# The painted grass: three tiles in one array, built once, with mipmaps, and
	# handed only to a region that takes a grass green.
	var grass_array := LookGround.grass_textures()
	_expect(grass_array != null and grass_array == LookGround.grass_textures()
		and grass_array.get_layers() == LookProfile.GRASS_PAINT_TEXTURES.size()
		and grass_array.get_width() == LookProfile.GRASS_PAINT_SIZE and grass_array.has_mipmaps()
		and LookGround.grass_metres() == Vector3(8.0, 9.5, 7.0),
		"the painted grass tiles are one mipmapped array, built once")
	var green_isle := LookGround.painted_source_for(terrain_material, LookGround.Kind.TERRAIN, true, "landfall") as ShaderMaterial
	var themed_isle := LookGround.painted_source_for(terrain_material, LookGround.Kind.TERRAIN, true, "four_gates") as ShaderMaterial
	var takes_green := float(LookProfile.ground_value("landfall", "verge_grass_pull", 0.0)) > 0.0
	# Full painted (this test's mode) takes VERGE_GRASS_FULL of the trims;
	# Painted ground, where they were measured, takes them whole.
	var whole_pull := clampf(float(LookProfile.ground_value("landfall", "verge_grass_pull", 0.0)), 0.0, 1.0)
	var whole_value := float(LookProfile.ground_value("landfall", "verge_grass_value", 1.0))
	var full_pull := LookGround.grass_pull_of("landfall")
	var full_value := LookGround.grass_value_of("landfall")
	LookProfile.set_player_mode(LookProfile.Mode.PAINTED_GROUND)
	var ground_pull := LookGround.grass_pull_of("landfall")
	var ground_value := LookGround.grass_value_of("landfall")
	LookProfile.set_player_mode(LookProfile.Mode.FULL_PAINTED)
	_expect(is_equal_approx(full_pull, whole_pull * LookProfile.VERGE_GRASS_FULL.x)
		and is_equal_approx(full_value, 1.0 + (whole_value - 1.0) * LookProfile.VERGE_GRASS_FULL.y)
		and is_equal_approx(ground_pull, whole_pull) and is_equal_approx(ground_value, whole_value)
		and is_equal_approx(float(green_isle.get_shader_parameter(&"look_verge_grass_pull")), full_pull),
		"Full painted takes part of the grass green, Painted ground all of it")
	var island_grass := LookGround.paint_array(["painted_grass_tussock", "painted_flower_meadow", "painted_grass_clover"])
	_expect(green_isle != null and themed_isle != null and island_grass != null
		and (green_isle.get_shader_parameter(&"look_grass_textures") == island_grass) == takes_green
		and ((green_isle.get_shader_parameter(&"look_grass_metres") as Vector3).x > 0.0) == takes_green
		and themed_isle.get_shader_parameter(&"look_grass_textures") == null
		and themed_isle.get_shader_parameter(&"look_grass_metres") == Vector3.ZERO,
		"only a region with a grass green is handed the painted grass tiles")
	# A region's own paint set and the paint over the rest of its verge
	# (`ground.paint_textures`, `paint_all`, `paint_bare_textures`): off unless
	# its trims ask, one array whatever it names, the bare set in layers 3-5.
	_expect(themed_isle != null and themed_isle.get_shader_parameter(&"look_bare_paint") == Vector2(0.0, 1.0)
		and themed_isle.get_shader_parameter(&"look_bare_metres") == Vector3.ZERO
		and LookGround.paint_set_of("four_gates").is_empty() and LookGround.paint_set_of("no_such_region").is_empty()
		and LookGround.grass_paint_of("four_gates").is_empty() and LookGround.bare_paint_of("four_gates").is_empty()
		and green_isle != null,
		"a region that names no paint set and no paint_all draws none")
	var one_set_problems := LookProfile.define_region("paint_one_test", {"id": "paint_one_test", "schema": 1,
		"ground": {"verge_grass_pull": 0.8, "verge_grass_tint": [0.5, 0.4, 0.45], "paint_tint": 0.0,
			"paint_textures": ["painted_heather", "painted_moorgrass"], "paint_all": 0.8, "paint_all_value": 1.5}})
	var one_set := LookGround.painted_source_for(terrain_material, LookGround.Kind.TERRAIN, true, "paint_one_test") as ShaderMaterial
	var one_array: Texture2DArray = one_set.get_shader_parameter(&"look_grass_textures") as Texture2DArray if one_set != null else null
	var full_share := LookProfile.VERGE_GRASS_FULL
	_expect(one_set_problems.is_empty() and one_array != null and one_array.get_layers() == 3
		and one_array == LookGround.paint_array(["painted_heather", "painted_moorgrass", "painted_heather"])
		and one_array != LookGround.grass_textures()
		and one_set.get_shader_parameter(&"look_grass_metres") == Vector3(8.0, 7.0, 8.0)
		and one_set.get_shader_parameter(&"look_bare_metres") == Vector3(8.0, 7.0, 8.0)
		and float(one_set.get_shader_parameter(&"look_bare_first")) == 0.0
		and LookGround.grass_paint_of("paint_one_test") == [["painted_heather", "painted_moorgrass", "painted_heather"], 0.0]
		and LookGround.bare_paint_of("paint_one_test")[0] == ["painted_heather", "painted_moorgrass", "painted_heather"]
		and is_equal_approx((one_set.get_shader_parameter(&"look_grass_paint") as Vector3).y, 0.0)
		and (one_set.get_shader_parameter(&"look_bare_paint") as Vector2).is_equal_approx(
			Vector2(0.8 * full_share.x, 1.0 + 0.5 * full_share.y)),
		"a region's own set of two tiles fills three layers and, with paint_all, covers the rest of its verge too")
	LookProfile.define_region("paint_two_test", {"id": "paint_two_test", "schema": 1,
		"ground": {"verge_grass_pull": 0.9, "paint_all": 0.7, "paint_bare_textures": ["painted_fell_scree"],
			"paint_all_shore": 3.5, "paint_all_shore_from": 2.0, "paint_all_keep": 0.75, "paint_steep": 0.3}})
	var two_set := LookGround.painted_source_for(terrain_material, LookGround.Kind.TERRAIN, true, "paint_two_test") as ShaderMaterial
	var two_array: Texture2DArray = two_set.get_shader_parameter(&"look_grass_textures") as Texture2DArray if two_set != null else null
	_expect(two_array != null and two_array.get_layers() == 6 and two_array.has_mipmaps()
		and two_set.get_shader_parameter(&"look_grass_metres") == LookGround.grass_metres()
		and two_set.get_shader_parameter(&"look_bare_metres") == Vector3(7.0, 7.0, 7.0)
		and float(two_set.get_shader_parameter(&"look_bare_first")) == 3.0
		and LookGround.grass_paint_of("paint_two_test")[1] == LookProfile.GRASS_PAINT.y
		and LookGround.bare_paint_of("paint_two_test")[0] == ["painted_fell_scree", "painted_fell_scree", "painted_fell_scree"],
		"a bare set of its own rides in layers 3-5 of the same array, the grass tiles in 0-2")
	# At a border the paint gives way only where the neighbour's differs, and
	# then on both sides: a region on the default tiles kept them up to the
	# line against a neighbour whose own tiles had faded (hearthcroft at
	# reedfall). The vegetation trims blend like the other verge trims.
	LookProfile.define_region("paint_same_test", {"id": "paint_same_test", "schema": 1,
		"ground": {"verge_grass_pull": 0.8, "verge_grass_tint": [0.2, 0.4, 0.1], "paint_tint": 0.0,
			"paint_textures": ["painted_heather", "painted_moorgrass"], "paint_all": 0.8, "paint_all_value": 1.5,
			"verge_grass_red": 1.1, "verge_grass_blue": 0.8}})
	LookProfile.define_region("paint_plain_test", {"id": "paint_plain_test", "schema": 1,
		"ground": {"verge_grass_pull": 0.9}})
	LookBorders.define({"paint_one_test": [[0, 0], [100, 0], [100, 100], [0, 100]],
		"paint_two_test": [[100, 0], [200, 0], [200, 100], [100, 100]],
		"paint_same_test": [[0, 100], [100, 100], [100, 200], [0, 200]],
		"paint_plain_test": [[200, 0], [300, 0], [300, 100], [200, 100]]})
	var feather := LookProfile.BORDER_FEATHER_METRES
	var corner := LookBorders.near("paint_one_test", Rect2(60.0, 60.0, 40.0, 40.0), feather)
	var corner_paint := ShaderMaterial.new()
	LookGround._set_border(corner_paint, corner, "paint_one_test")
	var corner_differs := corner_paint.get_shader_parameter(&"look_border_paint") as PackedVector2Array
	var corner_trims := corner_paint.get_shader_parameter(&"look_border_verge_grass_trim") as PackedVector2Array
	var other_slot := (corner.neighbours as PackedStringArray).find("paint_two_test")
	var same_slot := (corner.neighbours as PackedStringArray).find("paint_same_test")
	var plain := LookBorders.near("paint_plain_test", Rect2(200.0, 20.0, 40.0, 40.0), feather)
	var plain_paint := ShaderMaterial.new()
	LookGround._set_border(plain_paint, plain, "paint_plain_test")
	var plain_differs := plain_paint.get_shader_parameter(&"look_border_paint") as PackedVector2Array
	var plain_slot := (plain.neighbours as PackedStringArray).find("paint_two_test")
	_expect(other_slot >= 0 and same_slot >= 0 and corner_differs.size() == LookProfile.BORDER_NEIGHBOURS_MAX
		and corner_differs[other_slot] == Vector2.ONE and corner_differs[same_slot] == Vector2.ZERO
		and corner_trims[same_slot].is_equal_approx(Vector2(1.1, 0.8))
		and corner_trims[other_slot].is_equal_approx(Vector2(LookProfile.VERGE_GRASS_RED, LookProfile.VERGE_GRASS_BLUE))
		and plain_slot >= 0 and plain_differs[plain_slot] == Vector2(0.0, 1.0)
		and paint_code.contains("look_grass_paint.x * inside.x") and paint_code.contains("look_bare_paint.x * inside.y")
		and not paint_code.contains("look_paint_own"),
		"paint fades towards a border only where the neighbour is painted differently, from both sides")
	LookBorders.reload()
	LookProfile.define_region("paint_bare_only_test", {"id": "paint_bare_only_test", "schema": 1,
		"ground": {"paint_all": 1.0, "paint_textures": ["painted_snow"], "paint_all_shore": 3.0}})
	var bare_only := LookGround.painted_source_for(terrain_material, LookGround.Kind.TERRAIN, true, "paint_bare_only_test") as ShaderMaterial
	_expect(bare_only != null and bare_only.get_shader_parameter(&"look_grass_textures") is Texture2DArray
		and float(bare_only.get_shader_parameter(&"look_verge_grass_pull")) == 0.0
		and (bare_only.get_shader_parameter(&"look_bare_metres") as Vector3).x == 8.0
		and (bare_only.get_shader_parameter(&"look_bare_paint") as Vector2).x > 0.0,
		"paint_all alone, without a grass pull, still hands the region its set")
	# `ground.paint_all_shore`: the bare set spares the shore, off unless asked.
	_expect(one_set.get_shader_parameter(&"look_bare_shore") == Vector2.ZERO
		and themed_isle.get_shader_parameter(&"look_bare_shore") == Vector2.ZERO
		and (two_set.get_shader_parameter(&"look_bare_shore") as Vector2).is_equal_approx(Vector2(2.0, 3.5))
		and (bare_only.get_shader_parameter(&"look_bare_shore") as Vector2).is_equal_approx(
			Vector2(3.0 - LookProfile.PAINT_ALL_SHORE_BAND, 3.0))
		and paint_code.contains("bare *= smoothstep(look_bare_shore.x, look_bare_shore.y, height);"),
		"the bare paint set fades out below a region's shore height, and only where its trims ask")
	_expect(float(one_set.get_shader_parameter(&"look_bare_keep")) == 0.0
		and is_equal_approx(float(two_set.get_shader_parameter(&"look_bare_keep")), 0.75),
		"the bare set keeps the ground's own hue only as far as a region's trims ask")
	_expect(float(one_set.get_shader_parameter(&"look_paint_steep")) == 1.0
		and is_equal_approx(float(two_set.get_shader_parameter(&"look_paint_steep")), 0.3)
		and paint_code.count("* mix(1.0, look_paint_steep, rock)") == 2,
		"a steep rock face keeps a paint set's flat colour unless a region's trims ask for less")
	_expect(paint_code.count("look_paint_set_flat(brush, ") == 2
		and paint_code.count("look_paint_set(brush, ") == 2 and not paint_code.contains("* (1.0 - rock)"),
		"the paint sets, laid from above, keep their colour and give up their pattern where the steep rock face is drawn")
	var bad_sets := LookProfile.define_region("paint_bad_test", {"id": "paint_bad_test", "schema": 1,
		"ground": {"paint_textures": ["no_such_tile"], "paint_bare_textures": ["painted_snow", "painted_snow",
			"painted_snow", "painted_snow"], "paint_textures_forward": ["painted_snow"]}})
	_expect(bad_sets.size() == 3 and LookGround.paint_set_of("paint_bad_test").is_empty(),
		"an unknown tile, a fourth tile and a renderer suffix on a paint set are refused (%s)" % [bad_sets])
	LookProfile.reload_regions()
	var patch_detail := func(id: String) -> Variant:
		return ((isle_patches[id] as MeshInstance3D).get_surface_override_material(0)
			as ShaderMaterial).get_shader_parameter(&"look_class_texture")
	var scree_paint := (isle_patches["scree"] as MeshInstance3D).get_surface_override_material(0)
	_expect(LookGround.is_rock((isle_patches["scree"] as MeshInstance3D).mesh.surface_get_material(0))
		and patch_detail.call("scree") == LookGround.class_texture("painted_scree_plain")
		and float((scree_paint as ShaderMaterial).get_shader_parameter(&"look_class_metres"))
			== float(LookProfile.CLASS_TEXTURES["painted_scree_plain"]["metres"]),
		"the isles' coastal gravel is rock and takes the isle's rock class tile, the hand-painted scree")
	_expect(patch_detail.call("field") == LookGround.class_texture("tilled_soil")
		and patch_detail.call("forest") == null,
		"a ploughed field takes tilled soil; forest floor keeps its own moss")
	isle.queue_free()

	# The trims are the region files' (src/world/look/regions/<id>.json).
	var trims := LookProfile.region_section("amberwood", "ground")
	_expect(trims.has("path_luma") and trims.path_tint is Color,
		"Amberwood's ground trims are read from its region file, its tint as a colour")
	# The default is the renderer's: GROUND_FORWARD's in Forward+ (which a
	# headless run reports when the project names it) and Mobile, PATH_LUMA
	# otherwise.
	var default_luma := float(LookProfile.GROUND_FORWARD.get("path_luma",
		LookProfile.PATH_LUMA)) if LookProfile.linear_renderer() else LookProfile.PATH_LUMA
	_expect(is_equal_approx(float(avenue_paint.get_shader_parameter(&"look_path_luma")),
			float(trims.get("path_luma", -1.0)))
		and is_equal_approx(float(deck_paint.get_shader_parameter(&"look_path_luma")),
			default_luma),
		"a region's road value is its own trim; other regions keep the renderer's default")
	var reach_trims := LookProfile.region_section("lantern_reach", "ground")
	_expect(LookProfile.ground_value("lantern_reach", "verge_value_green", -1.0)
			== (reach_trims.get("verge_value_green_forward") if LookProfile.linear_renderer()
				else reach_trims.get("verge_value_green"))
		and LookProfile.ground_value("no_such_region", "verge_value_green", -1.0)
			== (LookProfile.GROUND_FORWARD["verge_value_green"] if LookProfile.linear_renderer() else -1.0),
		"a region's `_forward` trim wins in the linear renderers, and a region without one takes the renderer's default")

	# An island map is painted at bind, with its scene's vertex colour.
	var island_root := Node3D.new()
	root.add_child(island_root)
	var island_material := StandardMaterial3D.new()
	island_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	island_material.vertex_color_use_as_albedo = true
	var island_ground := _mesh(island_root, "Walk_Terrain_0", island_material)
	_expect(LookGround.paint_bound(island_root, island) == 1
		and (island_ground.get_surface_override_material(0) as ShaderMaterial).shader
			== LookGround.SHADER_TWO_SIDED,
		"an island's two-sided ground is painted at bind with the two-sided shader")

	# Paving and cobble are warm or neutral stone: not grass, granite or sand.
	var tinted := func(hex: String) -> StandardMaterial3D:
		var material := patch_material.duplicate() as StandardMaterial3D
		material.albedo_color = Color(hex)
		return material
	_expect(LookGround.is_paving(tinted.call("ccba9c")) and LookGround.is_paving(tinted.call("e6e0d1"))
		and LookGround.is_paving(tinted.call("d1c7ab")),
		"the Four Gates plaza and the civic courts are paving")
	_expect(not LookGround.is_paving(tinted.call("c7dbb8")) and LookGround.is_meadow(tinted.call("c7dbb8"))
		and LookGround.is_meadow(tinted.call("9cad66")) and LookGround.is_meadow(tinted.call("b3eb80"))
		and not LookGround.is_meadow(tinted.call("9ea169")) and not LookGround.is_meadow(tinted.call("ffa85c")),
		"green patches are meadows, whatever their value (Sunmane's grain and pasture, a Grass preset), not paving")
	_expect(LookGround.is_rock(tinted.call("b3b5bf")) and LookGround.is_rock(tinted.call("8a858f"))
		and not LookGround.is_rock(tinted.call("ccba9c")) and not LookGround.is_rock(tinted.call("fff5d1"))
		and not LookGround.is_rock(tinted.call("b8eba8")) and not LookGround.is_rock(tinted.call("666e59")),
		"granite and lilac scree are rock; paving, sand, meadow and dark heather are not")
	_expect(not LookGround.is_paving(tinted.call("b8eba8"))
		and not LookGround.is_paving(tinted.call("b3b5bf"))
		and not LookGround.is_paving(tinted.call("adc4db"))
		and not LookGround.is_paving(tinted.call("fff5d1")),
		"a pale moor-grass patch, granite, a cave's snow and beach sand are not paving")
	_expect(LookGround.is_cobble(tinted.call("ad9e82")) and not LookGround.is_cobble(tinted.call("b8eba8"))
		and not LookGround.is_cobble(tinted.call("fff5d1")),
		"worn cobble is still cobble; pale grass and sand are glazes")

	# A region whose decks are its ground (the tutorial courts) keeps their
	# own colour; a deck elsewhere is a road.
	LookProfile.define_region("deck_ground_test", {"id": "deck_ground_test", "schema": 1,
		"ground": {"deck_path": 0, "deck_road_colour": [1.0, 0.922, 0.792]}})
	var court_material := deck_material.duplicate() as StandardMaterial3D
	court_material.vertex_color_use_as_albedo = true
	var court := LookGround.painted_for(court_material, LookGround.Kind.DECK,
		(deck.mesh as Mesh), 0, "deck_ground_test") as ShaderMaterial
	_expect(court != null and float(court.get_shader_parameter(&"look_path_force")) == 0.0
		and float(court.get_shader_parameter(&"look_keep")) == 1.0
		and float(court.get_shader_parameter(&"look_edge_band")) == 0.0,
		"a deck its region calls ground keeps its own colour and no road edging")
	_expect(court != null and float(court.get_shader_parameter(&"look_road_detect")) == 1.0
		and court.get_shader_parameter(&"look_road_tolerance") == LookProfile.DECK_ROAD_TOLERANCE,
		"and finds its tracks by the vertex colour its region names")
	_expect(float(deck_paint.get_shader_parameter(&"look_path_force")) == 1.0
		and float(deck_paint.get_shader_parameter(&"look_keep")) == 0.0
		and float(deck_paint.get_shader_parameter(&"look_road_detect")) == 0.0,
		"any other deck is a road")
	LookProfile.reload_regions()

	# A region may name decorative inlays (`ground.keep_patches`, words in the
	# patch material's name) that keep their own colour instead of their tint
	# class: a blue ring inside paving is otherwise a yard worn into cobble.
	LookProfile.define_region("inlay_test", {"id": "inlay_test", "schema": 1,
		"ground": {"keep_patches": ["Rosette"]}})
	var inlay_material := patch_material.duplicate() as StandardMaterial3D
	inlay_material.albedo_color = Color(0.62, 0.68, 0.84)
	inlay_material.resource_name = "authored_inlay_test_plaza-rosette"
	var yard_material := inlay_material.duplicate() as StandardMaterial3D
	yard_material.resource_name = "authored_inlay_test_yard-3"
	var some_paving := PackedVector4Array([Vector4(-50, -50, 50, 50)])
	var inlay := LookGround.painted_for(inlay_material, LookGround.Kind.PATCH,
		(patch.mesh as Mesh), 0, "inlay_test", some_paving) as ShaderMaterial
	var yard := LookGround.painted_for(yard_material, LookGround.Kind.PATCH,
		(patch.mesh as Mesh), 0, "inlay_test", some_paving) as ShaderMaterial
	var elsewhere := LookGround.painted_for(inlay_material, LookGround.Kind.PATCH,
		(patch.mesh as Mesh), 0, "no_such_region", some_paving) as ShaderMaterial
	_expect(LookGround.is_kept_patch(inlay_material, "inlay_test")
		and not LookGround.is_kept_patch(yard_material, "inlay_test")
		and not LookGround.is_kept_patch(inlay_material, "no_such_region"),
		"a patch is an inlay only where its region names it, by a word of its material's name")
	_expect(inlay != null and float(inlay.get_shader_parameter(&"look_keep")) == 1.0
		and float(inlay.get_shader_parameter(&"look_yard")) == 0.0
		and float(inlay.get_shader_parameter(&"look_opacity")) == 1.0
		and int(inlay.get_shader_parameter(&"look_paving_count")) == 0,
		"a named inlay is drawn solid in its own colour and never worn into the paving's cobble")
	_expect(yard != null and float(yard.get_shader_parameter(&"look_keep")) == 0.0
		and float(yard.get_shader_parameter(&"look_opacity")) == LookProfile.PATCH_OPACITY
		and int(yard.get_shader_parameter(&"look_paving_count")) == 1
		and elsewhere != null and float(elsewhere.get_shader_parameter(&"look_keep")) == 0.0,
		"an unnamed patch, or the same patch in another region, is still a yard glaze")
	LookProfile.define_region("meadow_tint_test", {"id": "meadow_tint_test", "schema": 1,
		"ground": {"meadow_value": 0.5, "meadow_tint": [0.8, 1.0, 0.6]}})
	var lawn_material := patch_material.duplicate() as StandardMaterial3D
	lawn_material.albedo_color = Color(0.7, 0.86, 0.58)
	var tinted_lawn := LookGround.painted_for(lawn_material, LookGround.Kind.PATCH,
		(patch.mesh as Mesh), 0, "meadow_tint_test") as ShaderMaterial
	var plain_lawn := LookGround.painted_for(lawn_material, LookGround.Kind.PATCH,
		(patch.mesh as Mesh), 0, "no_such_region") as ShaderMaterial
	_expect(tinted_lawn != null and (tinted_lawn.get_shader_parameter(&"look_keep_tint") as Vector3)
			.is_equal_approx(Vector3(0.4, 0.5, 0.3))
		and plain_lawn != null and (plain_lawn.get_shader_parameter(&"look_keep_tint") as Vector3)
			.is_equal_approx(Vector3.ONE * LookProfile.MEADOW_VALUE),
		"a meadow keeps its colour times its region's meadow value and tint; white elsewhere")
	LookProfile.define_region("paving_tint_test", {"id": "paving_tint_test", "schema": 1,
		"ground": {"paving_tint": [0.7, 0.6, 0.5]}})
	var own_paving := LookGround.painted_for(paving_material, LookGround.Kind.PATCH,
		(patch.mesh as Mesh), 0, "paving_tint_test") as ShaderMaterial
	var shared_paving := LookGround.painted_for(paving_material, LookGround.Kind.PATCH,
		(patch.mesh as Mesh), 0, "no_such_region") as ShaderMaterial
	var shared_tint := LookProfile.PAVING_SURFACE_TINT
	_expect(own_paving != null and (own_paving.get_shader_parameter(&"look_surface_tint") as Vector3)
			.is_equal_approx(Vector3(0.7, 0.6, 0.5))
		and shared_paving != null and (shared_paving.get_shader_parameter(&"look_surface_tint") as Vector3)
			.is_equal_approx(Vector3(shared_tint.r, shared_tint.g, shared_tint.b)),
		"pale paving takes its region's paving tint; the shared one elsewhere")
	LookProfile.define_region("verge_grain_test", {"id": "verge_grain_test", "schema": 1,
		"ground": {"verge_grain": 1.0, "verge_grain_steep": 0.3}})
	var grained := LookGround.painted_for(patch_material, LookGround.Kind.PATCH,
		(patch.mesh as Mesh), 0, "verge_grain_test") as ShaderMaterial
	var default_grain := LookGround.painted_for(patch_material, LookGround.Kind.PATCH,
		(patch.mesh as Mesh), 0, "no_such_region") as ShaderMaterial
	_expect(grained != null and float(grained.get_shader_parameter(&"look_verge_grain")) == 1.0
		and default_grain != null
		and is_equal_approx(float(default_grain.get_shader_parameter(&"look_verge_grain")), LookProfile.VERGE_GRAIN)
		and is_equal_approx(float(grained.get_shader_parameter(&"look_verge_grain_steep")), 0.3)
		and float(default_grain.get_shader_parameter(&"look_verge_grain_steep")) == 1.0,
		"a region may keep all of its verge's texture grain; VERGE_GRAIN elsewhere")
	LookProfile.reload_regions()

	# Opaque kit paving a region names (`ground.kit_paving`) takes a coverage,
	# 0 along its outer edge, and is painted as pale paving cut along it.
	LookProfile.define_region("kit_paving_test", {"id": "kit_paving_test", "schema": 1,
		"ground": {"kit_paving": ["Garden_Paving"]}})
	var kit_root := Node3D.new()
	root.add_child(kit_root)
	var walk_material := StandardMaterial3D.new()
	walk_material.resource_name = "kit-sw-garden-paving"
	walk_material.albedo_color = Color(0.95, 0.93, 0.89)
	var walk := MeshInstance3D.new()
	walk.name = "Walk_test_garden_paving_1_1"
	walk.mesh = _walk_piece(walk_material)
	kit_root.add_child(walk)
	var walk_mesh := walk.mesh
	var kit_bridge := _mesh(kit_root, "Walk_test_bridge", walk_material, false)
	LookGround.paint(kit_root, "kit_paving_test")
	var walk_paint := walk.get_surface_override_material(0) as ShaderMaterial
	var feathered := walk.mesh
	var alpha := {}
	var feathered_arrays := feathered.surface_get_arrays(0)
	var feathered_vertices: PackedVector3Array = feathered_arrays[Mesh.ARRAY_VERTEX]
	var feathered_colours: PackedColorArray = feathered_arrays[Mesh.ARRAY_COLOR]
	for index: int in feathered_vertices.size():
		var place := Vector2i(roundi(feathered_vertices[index].x * 10.0), roundi(feathered_vertices[index].z * 10.0))
		alpha[place] = minf(float(alpha.get(place, 1.0)), feathered_colours[index].a)
	var sides := true
	var cap := true
	for place: Vector2i in alpha:
		if absi(place.y) == 20 or place.x < 299:
			sides = sides and float(alpha[place]) == 0.0
			cap = cap and (place.x >= 299 or float(alpha[place]) == 0.0)
	_expect(feathered != walk_mesh and feathered.has_meta(LookGround.KIT_MESH_META)
		and (walk_mesh.surface_get_format(0) & Mesh.ARRAY_FORMAT_COLOR) == 0
		and sides and cap,
		"a kit walk's copy has no coverage along its sides and round end; its own mesh is untouched")
	_expect(float(alpha.get(Vector2i(360, 0), 0.0)) == 1.0
		and float(alpha.get(Vector2i(300, 10), 0.0)) == 1.0 and float(alpha.get(Vector2i(300, 0), 0.0)) == 1.0
		and float(alpha.get(Vector2i(480, 10), 0.0)) == 1.0 and float(alpha.get(Vector2i(480, -10), 0.0)) == 1.0,
		"inside, where its round end meets the strip, and where it was cut from the next chunk's piece it is whole")
	_expect(walk_paint != null and walk_paint.get_meta(LookProfile.SOURCE_META) == walk_material
		and bool(walk_paint.get_shader_parameter(&"use_vertex_alpha"))
		and walk_paint.get_shader_parameter(&"look_rim") == LookProfile.KIT_PAVING_RIM
		and float(walk_paint.get_shader_parameter(&"look_opacity")) == 1.0
		and float(walk_paint.get_shader_parameter(&"look_keep")) == 1.0
		and float(walk_paint.get_shader_parameter(&"look_keep_chroma")) == 1.0
		and walk_paint.get_shader_parameter(&"look_surface_tint") == Vector3.ONE
		and float(walk_paint.get_shader_parameter(&"look_class_metres")) == 0.0
		and kit_bridge.get_surface_override_material(0) == null,
		"it is cut along that coverage in its own texture and colour; an unnamed opaque deck stays a bridge")
	LookGround.paint(kit_root, "kit_paving_test")
	var plain_root := Node3D.new()
	root.add_child(plain_root)
	var plain_walk := MeshInstance3D.new()
	plain_walk.name = "Walk_test_garden_paving_2_1"
	plain_walk.mesh = walk_mesh
	plain_root.add_child(plain_walk)
	LookGround.paint(plain_root, "no_such_region")
	_expect(walk.mesh == feathered and plain_walk.mesh == walk_mesh
		and plain_walk.get_surface_override_material(0) == null,
		"painting again keeps the one copy; a region that names no kit paving leaves it alone")
	LookProfile.reload_regions()

	# The continent's sea is decoded in Forward+ and Mobile as a copy, never in
	# place.
	var sea_root := Node3D.new()
	root.add_child(sea_root)
	var sea := ShaderMaterial.new()
	sea.shader = load(LookGround.CONTINENT_WATER_PATH) as Shader
	var sea_mesh := _mesh(sea_root, "Water_test_1_2", null)
	sea_mesh.set_surface_override_material(0, sea)
	var decoded := LookGround.decode_continent_sea(sea_root)
	var decoded_sea := sea_mesh.get_surface_override_material(0) as ShaderMaterial
	if LookProfile.linear_renderer():
		_expect(decoded == 1 and decoded_sea != sea
			and decoded_sea.get_shader_parameter(&"look_decode_albedo") == true
			and sea.get_shader_parameter(&"look_decode_albedo") != true,
			"the continent sea is decoded on a copy in the linear renderers")
		_expect(float(decoded_sea.get_shader_parameter(&"look_sea_value")) == LookProfile.CONTINENT_SEA_VALUE
			and (decoded_sea.get_shader_parameter(&"look_sea_tint") as Vector3).is_equal_approx(Vector3.ONE),
			"a region that names no sea of its own is decoded at the shared value")
		LookProfile.define_region("sea_test", {"id": "sea_test", "schema": 1,
			"water": {"sea_value": 9.0, "sea_chroma": 1.2, "sea_tint": [0.5, 1.0, 1.1]}})
		var own_sea_root := Node3D.new()
		root.add_child(own_sea_root)
		var own_sea_mesh := _mesh(own_sea_root, "Water_test_1_3", null)
		own_sea_mesh.set_surface_override_material(0, sea)
		LookGround.decode_continent_sea(own_sea_root, "sea_test")
		var own_sea := own_sea_mesh.get_surface_override_material(0) as ShaderMaterial
		_expect(own_sea != sea and float(own_sea.get_shader_parameter(&"look_sea_value")) == 9.0
			and float(own_sea.get_shader_parameter(&"look_sea_chroma")) == 1.2
			and (own_sea.get_shader_parameter(&"look_sea_tint") as Vector3)
				.is_equal_approx(Vector3(0.5, 1.0, 1.1)),
			"a region's own sea value, chroma and tint reach its decoded sea")
		LookProfile.reload_regions()
	else:
		_expect(decoded == 0 and decoded_sea == sea,
			"the continent sea is left alone in the compatibility renderer")

	_renderer_family_checks()

	OS.set_environment(LookProfile.ENABLE_VARIABLE, previous)
	print("test_look_ground: %s (%d failures)" % [
		"PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)

## The renderer-dependent painting under each rendering method: Mobile paints,
## decodes and defaults exactly as Forward+ does (the linear renderers), the
## compatibility renderer takes PATH_LUMA, MEADOW_CHROMA and leaves water alone.
func _renderer_family_checks() -> void:
	LookProfile.set_player_mode(LookProfile.Mode.FULL_PAINTED)
	LookProfile.reload_regions()
	var painted := {}
	for method: String in [RendererFamily.FORWARD_PLUS, RendererFamily.MOBILE,
			RendererFamily.COMPATIBILITY]:
		RendererFamily.override_for_tests(method)
		var linear := method != RendererFamily.COMPATIBILITY
		_expect(LookProfile.linear_renderer() == linear
			and LookProfile.forward_plus() == linear
			and LookProfile.screen_space_effects() == (method == RendererFamily.FORWARD_PLUS),
			"%s: linear lighting %s, screen-space effects only in Forward+" % [method, linear])
		var world := Node3D.new()
		root.add_child(world)
		var deck_material := StandardMaterial3D.new()
		deck_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
		deck_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		deck_material.albedo_color = Color("997a4f")
		var meadow_material := deck_material.duplicate() as StandardMaterial3D
		meadow_material.albedo_color = Color("6f9a3c")
		var water_material := StandardMaterial3D.new()
		var deck := _mesh(world, "Walk_family_highway-family-south_family_4_5", deck_material)
		var meadow := _mesh(world, "AuthoredGround_family_ground-02_family_4_5", meadow_material)
		var water := _mesh(world, "Water_family_4_5", water_material)
		var sea := ShaderMaterial.new()
		sea.shader = load(LookGround.CONTINENT_WATER_PATH) as Shader
		var sea_mesh := _mesh(world, "Water_family_4_6", null)
		sea_mesh.set_surface_override_material(0, sea)
		LookGround.paint(world)
		var seas := LookGround.decode_continent_sea(world)
		var waters := LookGround.decode_inland_water(world)
		var deck_paint := deck.get_surface_override_material(0) as ShaderMaterial
		var meadow_paint := meadow.get_surface_override_material(0) as ShaderMaterial
		var water_paint := water.get_surface_override_material(0) as BaseMaterial3D
		var luma := float(LookProfile.GROUND_FORWARD.path_luma) if linear else LookProfile.PATH_LUMA
		_expect(deck_paint != null
			and is_equal_approx(float(deck_paint.get_shader_parameter(&"look_path_luma")), luma),
			"%s: a region without trims paints roads at %s" % [method,
				"GROUND_FORWARD's path luma" if linear else "PATH_LUMA"])
		if linear:
			var tint := LookProfile.INLAND_WATER_TINT
			_expect(seas == 1 and waters == 1
				and (sea_mesh.get_surface_override_material(0) as ShaderMaterial)
					.get_shader_parameter(&"look_decode_albedo") == true
				and water_paint != null
				and water_paint.albedo_color == Color(tint.r, tint.g, tint.b, 1.0),
				"%s: the continent sea and inland water are decoded" % method)
		else:
			_expect(seas == 0 and waters == 0 and water_paint == null
				and sea_mesh.get_surface_override_material(0) == sea,
				"%s: the continent sea and inland water are left alone" % method)
		painted[method] = [deck_paint, meadow_paint]
		root.remove_child(world)
		world.free()
	# Mobile's painted ground is Forward+'s, parameter for parameter; the
	# compatibility renderer's differs.
	var names := ["look_path_luma", "look_path_tint", "look_path_chroma", "look_keep_chroma",
		"look_verge_value_green", "look_verge_value_earth", "look_verge_saturation",
		"look_verge_green_red", "look_verge_earth_red", "look_border_path_luma",
		"look_border_verge", "look_border_verge_earth_red", "look_verge_grass_tint",
		"look_verge_grass_pull", "look_verge_grass_value", "look_border_verge_grass",
		"look_border_verge_grass_value", "look_border_verge_grass_trim", "look_border_paint"]
	var same := true
	var differs := false
	for index: int in 2:
		var forward_paint := painted[RendererFamily.FORWARD_PLUS][index] as ShaderMaterial
		var mobile_paint := painted[RendererFamily.MOBILE][index] as ShaderMaterial
		var compat_paint := painted[RendererFamily.COMPATIBILITY][index] as ShaderMaterial
		if forward_paint == null or mobile_paint == null or compat_paint == null:
			same = false
			continue
		for name: String in names:
			same = same and forward_paint.get_shader_parameter(name) \
				== mobile_paint.get_shader_parameter(name)
			differs = differs or forward_paint.get_shader_parameter(name) \
				!= compat_paint.get_shader_parameter(name)
	_expect(same and differs,
		"Mobile paints the ground exactly as Forward+; the compatibility renderer differs")
	RendererFamily.override_for_tests("")
	LookProfile.reload_regions()

func _mesh(parent: Node, node_name: String, material: Material,
		coloured := true) -> MeshInstance3D:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for corner: Vector3 in [Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)]:
		if coloured:
			tool.set_color(Color(1, 1, 1, 0.5))
		tool.set_normal(Vector3.UP)
		tool.set_uv(Vector2(corner.x, corner.z))
		tool.add_vertex(corner)
	var mesh := tool.commit()
	if material != null:
		mesh.surface_set_material(0, material)
	var node := MeshInstance3D.new()
	node.name = node_name
	node.mesh = mesh
	parent.add_child(node)
	return node

## A kit walk piece as garden_paving.py draws one: a 4 m strip along x from
## 30 m, its rows a metre apart and its columns two, a round end fanned about
## (30, 0) on vertices of its own, and only the triangles whose centroid lies
## inside the publish chunk (x under 48 m, its side about the piece's origin).
func _walk_piece(material: Material) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners: Array[Vector3] = []
	for column: int in 10:
		for row: int in 4:
			var x := 30.0 + column * 2.0
			var z := -2.0 + row
			var quad: Array[Vector3] = [Vector3(x, 0, z), Vector3(x + 2.0, 0, z),
				Vector3(x, 0, z + 1.0), Vector3(x + 2.0, 0, z + 1.0)]
			for triangle: Array in [[quad[0], quad[2], quad[1]], [quad[1], quad[2], quad[3]]]:
				if ((triangle[0] as Vector3) + triangle[1] + triangle[2]).x / 3.0 < 48.0:
					corners.append_array(triangle)
	var centre := Vector3(30.0, 0.0, 0.0)
	for segment: int in 8:
		var a := PI * segment / 8.0
		var b := PI * (segment + 1) / 8.0
		corners.append_array([centre, centre + Vector3(-sin(b), 0, cos(b)) * 2.0,
			centre + Vector3(-sin(a), 0, cos(a)) * 2.0])
	for corner: Vector3 in corners:
		tool.set_normal(Vector3.UP)
		tool.set_uv(Vector2(corner.x, corner.z) / 7.35)
		tool.add_vertex(corner)
	var mesh := tool.commit()
	mesh.surface_set_material(0, material)
	return mesh

func _properties(material: StandardMaterial3D) -> Array:
	return [material.albedo_color, material.vertex_color_use_as_albedo,
		material.transparency, material.cull_mode, material.roughness,
		material.get_meta_list()]

func _expect(condition: bool, message: String) -> void:
	if condition:
		print("PASS " + message)
	else:
		failures += 1
		print("FAIL " + message)
