extends SceneTree

const Surfaces = preload("res://src/world/season_surfaces.gd")
var failures := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var manifest := WorldManifest.new()
	manifest.data = {"asset": {"id": "amberwood__chunk_01_02"},
		"continentGeography": {}, "environment": {"sun": {"enabled": true}}}
	var warm := WorldManifest.new()
	warm.data = {"asset": {"id": "verdant_stair"}, "environment": {"sun": {"enabled": true}}}
	var inside := WorldManifest.new()
	inside.data = {"environment": {"sun": {"enabled": false}}}
	_expect(Surfaces.snow_cover(manifest) == 1.0 and Surfaces.snow_cover(warm) == 0.0
		and Surfaces.snow_cover(inside) == 0.0, "snow respects outdoor and warm climates")
	var green := StandardMaterial3D.new()
	green.resource_name = "leaf_atlas"
	green.albedo_color = Color(0.2, 0.5, 0.1)
	green.roughness = 0.72
	_expect(Surfaces.kind_of("kit-oak-tree", green) == Surfaces.Kind.LEAVES, "oak is deciduous")
	_expect(Surfaces.kind_of("kit-pine-tree", green) == Surfaces.Kind.EVERGREEN, "pine keeps its needles")
	_expect(Surfaces.kind_of("Tree_oak_Wood", green) == Surfaces.Kind.NONE, "bark is excluded")
	_expect(Surfaces.kind_of("kit-flower-shrub", green) == Surfaces.Kind.NONE, "flowers retain their colours")
	_expect(Surfaces.kind_of("Water_lake", green) == Surfaces.Kind.NONE, "water is excluded")
	_expect(Surfaces.island_kind("kit-lichen-mat-1 authored_lf_biomes_pinebrow_027", green) == Surfaces.Kind.NONE
		and Surfaces.island_kind("kit-firewood-shelter-1", green) == Surfaces.Kind.NONE,
		"pine in a region name and fir in firewood are not tree species")
	_expect(Surfaces.island_kind("kit-golden-larch-1", green) == Surfaces.Kind.LEAVES
		and Surfaces.island_kind("kit-sweet-chestnut-1", green) == Surfaces.Kind.LEAVES,
		"deciduous kits without a tree suffix change with the season")
	_expect(Surfaces.island_kind("kit-sw-gatehouse", green) == Surfaces.Kind.BUILDING
		and Surfaces.island_kind("kit-sw-lighthouse-red", green) == Surfaces.Kind.BUILDING
		and Surfaces.island_kind("Walk_sw-gatehouse-passage", green) == Surfaces.Kind.PAVING
		and Surfaces.island_kind("kit-fallen-leaves-1", green) == Surfaces.Kind.LITTER,
		"rooftops, walked surfaces and leaves on the ground collect different snow")
	_expect(Surfaces.island_kind("kit-reed-raft", green) == Surfaces.Kind.NONE
		and Surfaces.island_kind("kit-sw-blossom-tree", green) == Surfaces.Kind.NONE,
		"boats and ornamental blossoms keep their colours")
	var plane := PlaneMesh.new()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, plane.get_mesh_arrays())
	mesh.surface_set_material(0, green)
	Surfaces.set_season({"index": 3})
	var autumn := Surfaces.material_for(green, Surfaces.Kind.LEAVES, mesh, 1.0)
	_expect(autumn != null, "original material gets a seasonal copy")
	if autumn == null:
		quit(1)
		return
	_expect(autumn.get_shader_parameter("rl_season") == 3.0, "autumn arrives from server state")
	_expect(autumn.get_shader_parameter("roughness_value") == green.roughness,
		"roughness remains authored beneath the season")
	_expect(green.albedo_color == Color(0.2, 0.5, 0.1) and green.next_pass == null,
		"original imported material is unchanged")
	_expect(Surfaces.material_for(green, Surfaces.Kind.LEAVES, mesh, 1.0) == autumn,
		"identical sources share one seasonal material")
	Surfaces.set_season({"index": 0})
	_expect(autumn.get_shader_parameter("rl_season") == 0.0, "existing trees update at the month boundary")
	_check_island_winter(manifest, green, mesh)
	Surfaces.set_season({})
	_expect(autumn.get_shader_parameter("rl_season") == -1.0, "missing season restores the source appearance")
	var scene := Node3D.new()
	root.add_child(scene)
	var tree := MeshInstance3D.new()
	tree.name = "kit-oak-tree"
	tree.mesh = mesh
	scene.add_child(tree)
	var batch := MultiMeshInstance3D.new()
	batch.multimesh = MultiMesh.new()
	batch.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	batch.multimesh.mesh = mesh
	batch.multimesh.instance_count = 1
	batch.multimesh.set_instance_transform(0, Transform3D.IDENTITY)
	scene.add_child(batch)
	tree.set_meta(LookFoliage.BATCH_META, batch)
	Surfaces.set_season({"index": 0})
	_expect(Surfaces.apply(scene, manifest) == 1, "streamed tree gets the current season")
	_expect(tree.get_active_material(0) == batch.material_override,
		"a batch and its lifted member share the seasonal surface")
	_expect(Surfaces.apply(scene, manifest) == 0, "an unchanged root is not rescanned")
	_expect(Surfaces.apply(scene, inside, true) == 0, "interior materials are untouched")
	for mode: int in [LookProfile.Mode.FULL_PAINTED, LookProfile.Mode.PAINTED_GROUND, LookProfile.Mode.ORIGINAL]:
		LookProfile.set_player_mode(mode)
		LookSwitch.sync(scene, manifest)
		Surfaces.apply(scene, manifest, true)
		await process_frame
		_expect(tree.get_active_material(0).has_meta(Surfaces.META),
			"changing appearance retains seasons in mode %d" % mode)
	var unbatched := MeshInstance3D.new()
	unbatched.name = "Terrain_amberwood"
	unbatched.mesh = mesh
	scene.add_child(unbatched)
	Surfaces.apply(scene, manifest, true)
	_expect(unbatched.get_active_material(0).has_meta(Surfaces.META), "unbatched terrain also receives snow")
	_expect(LookGrassBeds._material_facts(unbatched).tint == green.albedo_color,
		"grass placement still reads the underlying ground material")
	var faded := LookFade.dither_copy(tree.get_active_material(0), tree)
	_expect(faded != null and faded.get_shader_parameter("rl_season") == 0.0,
		"camera fade retains seasonal colour")
	if faded != null:
		LookFade.write(faded, 0.35, 1.0)
		_expect(faded.get_shader_parameter(LookFade.OPEN_PARAMETER) == 1.0, "the player can be revealed behind foliage")
	var occluder := OccluderFade.Occluder.new()
	occluder.node = tree
	occluder.apply()
	var active_fade := tree.get_active_material(0) as ShaderMaterial
	Surfaces.set_season({"index": 3})
	occluder.fade = 1.0
	occluder.write_alpha()
	_expect(active_fade != null and active_fade.get_shader_parameter("rl_season") == 3.0,
		"Original mode updates even a tree already faded at the month boundary")
	occluder.restore()
	Surfaces.set_season({"index": 0})
	# The biome blend is a shader, not a StandardMaterial3D.
	var biome := ShaderMaterial.new()
	biome.shader = load("res://src/world/biome_blend.gdshader") as Shader
	biome.set_shader_parameter("base_roughness", Vector4(0.6, 0.7, 0.8, 0.9))
	var snow := Surfaces.material_for(biome, Surfaces.Kind.GROUND, mesh, 1.0)
	_expect(snow != null and snow.get_shader_parameter("base_roughness") == Vector4(0.6, 0.7, 0.8, 0.9),
		"biome textures and layer settings survive seasonal wrapping")
	# Full painted's includes and faded variant must both remain usable.
	var painted := LookFoliage.painted_for(green, LookFoliage.Kind.KIT_TREE, mesh)
	var seasonal_paint := Surfaces.material_for(painted, Surfaces.Kind.LEAVES, mesh, 1.0)
	_expect(seasonal_paint != null and seasonal_paint.has_meta(LookFade.FADED_SHADER_META),
		"Full painted keeps its own foliage and camera fade")
	Surfaces.set_season({})
	await process_frame
	# Drop batch draw dependencies before disposing this artificial fixture.
	batch.material_override = null
	batch.multimesh = null
	tree.set_surface_override_material(0, null)
	unbatched.set_surface_override_material(0, null)
	tree.mesh = null
	unbatched.mesh = null
	await process_frame
	scene.queue_free()
	await process_frame
	if DisplayServer.get_name() != "headless":
		await _check_rendered_snow()
	print("season surface tests: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(failures)

func _check_island_winter(legacy: WorldManifest, green: StandardMaterial3D, mesh: Mesh) -> void:
	var island := WorldManifest.new()
	island.data = legacy.data.duplicate(true)
	for id: String in ["ringholm", "coilmere", "suncoil"]:
		island.data.asset.id = id + "__chunk_01_01"
		_expect(Surfaces.snow_cover(island) == 0.0 and Surfaces.grass_season(island) == -1
			and not LookGrassBeds._buried(island, 190.0), id + " keeps its warm-weather vegetation")
	island.data.asset.id = "hornmere__chunk_06_08"
	var line := Surfaces.snow_line(island)
	_expect(line.x > 0.0 and line.y > line.x and Surfaces.snow_line(legacy) == Vector2.ZERO,
		"sea-level thaw is limited to the island elevation frame")
	_expect(not LookGrassBeds._buried(island, 3.0) and LookGrassBeds._buried(island, line.y + 1.0)
		and LookGrassBeds._buried(legacy, 3.0), "low winter grass survives on the islands")
	_expect(not LookGrassBeds._buried(island, 65.0) and LookGrassBeds._buried(island, 121.5),
		"the heath keeps short tufts while snowbound town skips the grass survey")
	island.data.erase("continentGeography")
	_expect(Surfaces.snow_line(island) == Vector2.ZERO, "a similar map name cannot opt a local frame into island heights")
	island.data.asset.id = "suncoil"
	_expect(Surfaces.grass_season(island) == 0 and Surfaces.snow_cover(island) == 1.0,
		"a name alone cannot switch to Landfall's tropical rules")
	island.data.asset.id = "hornmere__chunk_06_08"
	island.data.continentGeography = {}
	island.data.environment.seasons = {"snowCover": 0.25}
	_expect(Surfaces.snow_cover(island) == 0.25 and Surfaces.snow_line(island) == Vector2.ZERO,
		"an authored snow amount is not scaled by height a second time")
	island.data.environment.erase("seasons")
	var field := ImageTexture.create_from_image(Image.create(8, 8, false, Image.FORMAT_RG8))
	var bed := {"channels": 2, "bounds": Vector4(-4.0, -4.0, 0.125, 0.125), "texture": field}
	var terrain := MeshInstance3D.new()
	terrain.name = "Terrain_hornmere_06_08"
	terrain.mesh = mesh
	terrain.set_meta(LookGround.GroundShade.SEA_META, bed)
	Surfaces.apply(terrain, island)
	var snow := terrain.get_active_material(0) as ShaderMaterial
	_expect(snow != null and snow.get_shader_parameter("rl_snow_line") == line
		and snow.get_shader_parameter("look_tide_map") == field and snow.get_shader_parameter("look_tide_bounds") == bed.bounds,
		"original terrain shares the river and lake field with the tide paint")
	var away := Surfaces.material_for(green, Surfaces.Kind.GROUND, mesh, 1.0)
	_expect(away != snow and not away.shader.code.contains("rl_snow_line")
		and away.shader.code.contains(FileAccess.get_file_as_string(Surfaces.INCLUDE)),
		"the same mesh outside Landfall uses its original seasonal shader")
	_expect(Surfaces._island_climate(terrain, legacy) == null
		and Surfaces.kind_of("Walk_sw-gatehouse-passage", green) == Surfaces.Kind.GROUND,
		"Landfall's water field and paving rules stay in its own continent")
	var absolute := Surfaces.IslandClimate.new(Vector2.ZERO)
	var override_snow := Surfaces.material_for(green, Surfaces.Kind.GROUND, mesh, 1.0, 1.0, absolute)
	_expect(override_snow != away and override_snow != snow
		and override_snow.get_shader_parameter("rl_snow_line") == Vector2.ZERO,
		"authored Landfall snow retains its own island shader with no elevation adjustment")
	island.data.asset.id = "twinbrook__chunk_09_09"
	var grove := Surfaces._island_climate(terrain, island)
	var floor_paint := Surfaces.material_for(green, Surfaces.Kind.GROUND, mesh, 1.0, 1.0, grove)
	_expect(floor_paint != snow and floor_paint.get_shader_parameter("rl_amber")
		and not snow.get_shader_parameter("rl_amber"), "amber grass regrows only on its own woodland floor")
	var crown := Surfaces.material_for(green, Surfaces.Kind.LEAVES, mesh, 1.0, 1.0, grove, true)
	var faded := LookFade.dither_copy(crown, terrain)
	_expect(faded != null and faded.get_shader_parameter("rl_snow_line") == line
		and faded.get_shader_parameter("rl_amber"), "island crowns keep their palette during camera fade")
	var other := bed.duplicate()
	other.bounds.x += 100.0
	_expect(Surfaces.material_for(green, Surfaces.Kind.GROUND, mesh, 1.0, 1.0, Surfaces.IslandClimate.new(line, other)) != snow,
		"the same field in another coordinate frame gets its own copy")
	terrain.set_surface_override_material(0, null)
	terrain.mesh = null
	terrain.free()

## Hold lighting, geometry, texture and camera still relative to one another.
## Only their altitude changes. A brown tile makes blue a reliable measure
## of settled snow without relying on exact pixels from any one renderer.
func _check_rendered_snow() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(192, 192)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 96.0
	camera.environment = Environment.new()
	camera.environment.background_mode = Environment.BG_COLOR
	camera.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	camera.environment.ambient_light_color = Color.WHITE
	camera.environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	viewport.add_child(camera)
	camera.look_at_from_position(Vector3(0, 24, 0), Vector3.ZERO, Vector3.FORWARD)
	var tile := MeshInstance3D.new()
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(96, 96)
	mesh.subdivide_width = 95
	mesh.subdivide_depth = 95
	var soil := StandardMaterial3D.new()
	soil.albedo_color = Color(0.32, 0.24, 0.12)
	mesh.material = soil
	tile.mesh = mesh
	viewport.add_child(tile)
	Surfaces.set_season({"index": 0})
	var line := Surfaces.ISLAND_SNOW_LINE
	tile.material_override = Surfaces.material_for(soil, Surfaces.Kind.GROUND, mesh, 1.0, 1.0, Surfaces.IslandClimate.new(line))
	for height: float in [4.0, line.x, 80.0, 150.0]:
		tile.position.y = height
		camera.position.y = height + 24.0
		var picture := await _frame(viewport)
		var fraction := _snow_fraction(picture, 0, 192)
		if height <= line.x:
			_expect(fraction < 0.01, "coastal ground stays clear")
		elif height < line.y:
			_expect(fraction > 0.18 and fraction < 0.85, "broken snow forms on the middle slopes")
		else:
			_expect(fraction > 0.90, "snow joins up in the highlands")
	# The water occupies x < 0. Only count land in both sample strips.
	var depth := Image.create(96, 96, false, Image.FORMAT_RG8)
	depth.fill(Color.BLACK)
	depth.fill_rect(Rect2i(0, 0, 48, 96), Color.RED)
	var bed := {"texture": ImageTexture.create_from_image(depth), "channels": 2,
		"bounds": Vector4(-48.0, -48.0, 1.0 / 96.0, 1.0 / 96.0)}
	tile.material_override = Surfaces.material_for(soil, Surfaces.Kind.GROUND, mesh, 1.0, 1.0, Surfaces.IslandClimate.new(line, bed))
	var bank := await _frame(viewport)
	_expect(_snow_fraction(bank, 98, 104) < 0.15 and _snow_fraction(bank, 124, 192) > 0.90,
		"a high lake thaws its bank without thawing the whole hillside")
	Surfaces.set_season({"index": 2})
	var summer := await _frame(viewport)
	_expect(_snow_fraction(summer, 0, 192) < 0.01, "the same hillside clears by summer")
	Surfaces.set_season({"index": 0})
	# A minimal compositor with a path on the left half. The real road
	# programs and their sampler limits are checked in test_web_road_shader.
	var road := ShaderMaterial.new()
	road.shader = Shader.new()
	road.shader.code = """
shader_type spatial;
render_mode cull_back;
#define RL_ROAD_COVERAGE trial_alpha
void fragment() {
	float trial_alpha = 1.0 - step(0.5, UV.x);
	ALBEDO = vec3(0.085, 0.047, 0.013);
}
"""
	var climate := Surfaces.IslandClimate.new(line)
	tile.material_override = Surfaces.material_for(road, Surfaces.Kind.GROUND, mesh, 1.0, 1.0, climate)
	var path := await _frame(viewport)
	_expect(_snow_fraction(path, 0, 92) < 0.05 and _snow_fraction(path, 100, 192) > 0.90,
		"a path remains readable through deep snow")
	# Exaggerate a lighthouse's height so even a tower at sea level has
	# a roof above the snow line. Only the elevation of its foot counts.
	var tower := BoxMesh.new()
	tower.size = Vector3(96.0, 160.0, 96.0)
	tower.material = soil
	tile.mesh = tower
	tile.material_override = Surfaces.material_for(soil, Surfaces.Kind.BUILDING, tower, 1.0, 1.0, climate)
	tile.position.y = 4.0 + tower.size.y * 0.5
	camera.position.y = 4.0 + tower.size.y + 24.0
	var coastal := await _frame(viewport)
	tile.position.y += 150.0
	camera.position.y += 150.0
	var high := await _frame(viewport)
	_expect(_snow_fraction(coastal, 0, 192) < 0.01
		and high.get_pixel(80, 80).b > coastal.get_pixel(80, 80).b + 0.20,
		"the same roof stays clear by the sea and catches snow on the hill")
	Surfaces.set_season({})
	viewport.queue_free()
	await process_frame

func _frame(viewport: SubViewport) -> Image:
	for _i: int in 3:
		await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()

func _snow_fraction(picture: Image, left: int, right: int) -> float:
	var count := 0
	for y: int in picture.get_height():
		for x: int in range(left, right):
			if picture.get_pixel(x, y).b > 0.52:
				count += 1
	return float(count) / (picture.get_height() * (right - left))

func _expect(ok: bool, description: String) -> void:
	if not ok:
		failures += 1
		push_error(description)
