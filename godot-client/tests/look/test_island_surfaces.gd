extends SceneTree
## Shared ground and sea fields are live look resources, never part of a
## geometry snapshot. Only outdoor islands get the additional canopy fade.

const Fields := preload("res://src/world/look/ground_shade.gd")
var failures := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var previous := OS.get_environment(LookProfile.ENABLE_VARIABLE)
	OS.set_environment(LookProfile.ENABLE_VARIABLE, "painted_ground")
	var directory := "user://ground-shade-test-%s" % Time.get_ticks_usec()
	_expect(DirAccess.make_dir_recursive_absolute(directory) == OK, "created the test package")
	var file := directory.path_join("ground-shade.bin")
	var samples := PackedByteArray([0, 32, 128, 255, 54, 3])
	var stream := FileAccess.open(file, FileAccess.WRITE)
	stream.store_buffer(samples.compress(FileAccess.COMPRESSION_DEFLATE))
	stream.close()
	var field := {"size": [3, 2], "origin": [-20, 45], "extent": [1.5, 1.0],
		"sha256": FileAccess.get_sha256(file)}
	var invalid := field.duplicate(true)
	invalid.size = [4097, 2]
	_expect(Fields.read_field(file, invalid).is_empty(), "rejects excessive dimensions")
	invalid = field.duplicate(true)
	invalid.sha256 = "0".repeat(64)
	_expect(Fields.read_field(file, invalid).is_empty(), "rejects an incorrect checksum")
	var island := WorldManifest.new()
	island.source_path = directory.path_join("world.json")
	island.data = {"asset": {"id": "boarsend"}, "groundShade": field,
		"environment": {"sun": {"enabled": true}}, "continentGeography": {}}
	var chunk := WorldManifest.new()
	chunk.source_path = directory.path_join("chunks/11_11/world.json")
	chunk.data = island.data.duplicate(true)
	chunk.data.asset.id = "boarsend__chunk_11_11"
	var a := Node3D.new()
	var b := Node3D.new()
	Fields.install(a, island)
	Fields.install(b, chunk)
	var data: Dictionary = a.get_meta(Fields.META, {})
	var other: Dictionary = b.get_meta(Fields.META, {})
	_expect(data.has("texture") and other.has("texture"), "package and chunk find the same file")
	if data.has("texture") and other.has("texture"):
		_expect(data.texture == other.texture, "neighbouring chunks share a texture")
		_expect(data.texture.get_size() == Vector2(3, 2), "R8 has the expected dimensions")
		_expect(data.bounds.is_equal_approx(Vector4(-20, 45, 2.0 / 3.0, 1.0)), "continent sampling frame")
		var material := ShaderMaterial.new()
		material.shader = preload("res://src/world/look/painted_ground.gdshader")
		Fields.bind_material(b, material)
		_expect(material.get_shader_parameter(&"look_ground_shade") == data.texture, "field bound on a copy")
	var entry := {"geometryResidentBytes": 23, "_island_fields": Fields.resident_costs(island)}
	var shared := {}
	_expect(ContinentChunkStream.incremental_cost(entry, shared) == 29, "count six R8 bytes at admission")
	_expect(ContinentChunkStream.incremental_cost(entry, shared) == 23, "no repeat cost across the island")
	OS.set_environment(LookProfile.ENABLE_VARIABLE, "original")
	var unpainted := Node3D.new()
	LookGround.paint_loaded(unpainted, chunk)
	_expect(not unpainted.has_meta(Fields.META), "Original leaves the fields unloaded")
	unpainted.free()
	_check_sea_switch(chunk, directory, PackedByteArray([0, 24, 36, 135, 91, 246, 255, 255]))
	await _check_sky(island)
	LookFade.bind(island)
	_check_sign_socket()
	_check_near_branches()
	_check_alpine_pines()
	_check_road_depth()
	OS.set_environment(LookProfile.ENABLE_VARIABLE, "painted_ground")
	var leaves := StandardMaterial3D.new()
	leaves.albedo_color = Color(0.95, 0.95, 0.95)
	leaves.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	leaves.resource_name = "authored_boarsend_painted-litter-02"
	_expect(not LookGround.is_road_paving(leaves, "boarsend"), "leaf litter keeps its earth trail")
	leaves.resource_name = "authored_boarsend_plaza"
	_expect(LookGround.is_road_paving(leaves, "boarsend"), "stone paving still darkens the path")
	var tree := MeshInstance3D.new()
	tree.mesh = BoxMesh.new()
	tree.mesh.surface_set_material(0, StandardMaterial3D.new())
	tree.name = "kit-sweet-chestnut-summer-16"
	_expect(LookFade.isle_canopy(tree), "the chestnut canopy opens for the player")
	tree.name = "kit-oak-cart-14"
	_expect(not LookFade.isle_canopy(tree), "an oak cart keeps its normal fade")
	tree.name = "kit-summer-oak-tree-04"
	_expect(LookFade.isle_canopy(tree), "oak crowns cut away too")
	var masonry := Node3D.new()
	var wall := MeshInstance3D.new()
	var stone := StandardMaterial3D.new()
	stone.resource_name = "kit-sw-gatehouse"
	wall.mesh = BoxMesh.new()
	wall.mesh.surface_set_material(0, stone)
	masonry.add_child(wall)
	var trim := LookFoliage.keep_chroma(masonry, "landfall")
	_expect(trim == (0 if LookProfile.linear_renderer() else 1),
		"Only OpenGL trims the island gatehouse in Painted Ground")
	LookSwitch.revert(masonry)
	_expect(wall.get_active_material(0) == stone, "Keep the gatehouse source material")
	masonry.free()
	var tree_root := Node3D.new()
	tree_root.add_child(tree)
	_expect(LookFoliage.paint(tree_root, "boarsend") == 1, "Boarsend's oaks take leaf detail")
	_test_canopy_cutaway(tree, &"look_leaf_clusters")
	for pair: Array in [["twinbrook", "kit-crimson-maple-1"], ["stagheath", "kit-golden-birch-1"]]:
		var autumn := MeshInstance3D.new()
		autumn.mesh = tree.mesh
		autumn.name = pair[1]
		tree_root.add_child(autumn)
		_expect(LookFoliage.paint(tree_root, "pinebrow") == 0, "Keep unlisted trees unchanged")
		_expect(LookFoliage.paint(tree_root, pair[0]) == 1, "Paint the named autumn tree")
		_test_canopy_cutaway(autumn, &"look_leaf_clusters")
	OS.set_environment(LookProfile.ENABLE_VARIABLE, "original")
	_expect(not LookFade.isle_canopy(tree), "Original keeps its normal fade")
	LookSwitch.revert(tree_root)
	for child: MeshInstance3D in tree_root.get_children():
		_expect(child.get_active_material(0) == tree.mesh.surface_get_material(0),
			"Original restores the shared broadleaf mesh")
	LookFade.bind(null)
	tree_root.free()
	a.free()
	b.free()
	DirAccess.remove_absolute(file)
	DirAccess.remove_absolute(directory)
	if previous.is_empty():
		OS.unset_environment(LookProfile.ENABLE_VARIABLE)
	else:
		OS.set_environment(LookProfile.ENABLE_VARIABLE, previous)
	print("Island surface tests, %d failures" % failures)
	quit(1 if failures else 0)


func _check_sea_switch(chunk: WorldManifest, directory: String, samples: PackedByteArray) -> void:
	var path := directory.path_join("sea-bed.bin")
	var stream := FileAccess.open(path, FileAccess.WRITE)
	stream.store_buffer(samples.compress(FileAccess.COMPRESSION_DEFLATE))
	stream.close()
	chunk.data.seaBed = {"size": [2, 2], "channels": 2.0, "origin": [-22, 44], "extent": [4, 4],
		"sha256": FileAccess.get_sha256(path)}
	var costs := Fields.resident_costs(chunk)
	_expect(costs.size() == 2 and costs.values().has(8), "two bytes per coast sample after JSON decoding")
	var cell := Node3D.new()
	Fields.install(cell, chunk)
	var sand := ShaderMaterial.new()
	sand.shader = preload("res://src/world/look/painted_ground.gdshader")
	Fields.bind_material(cell, sand)
	_expect(sand.get_shader_parameter(&"look_tide_map") is Texture2D, "sea cut extends over the dry bank")
	var water := MeshInstance3D.new()
	water.name = "Water_0"
	water.mesh = PlaneMesh.new()
	var source := ShaderMaterial.new()
	source.shader = preload("res://src/world/continent_water.gdshader")
	water.set_surface_override_material(0, source)
	cell.add_child(water)
	for mode: String in ["painted_ground", "full_painted", "original", "painted_ground"]:
		OS.set_environment(LookProfile.ENABLE_VARIABLE, mode)
		LookSwitch.sync(cell, chunk)
		var material := water.get_surface_override_material(0) as ShaderMaterial
		if mode == "original":
			_expect(material == source, "Original recovers the loader's water in place")
			continue
		_expect(material != null and material != source, "a copy draws the sea in " + mode)
		if material != null:
			_expect(material.get_shader_parameter(&"look_sea_bed") is Texture2D,
				"water retains the depth map in " + mode)
			_expect(material.get_shader_parameter(&"look_sea_bed") == sand.get_shader_parameter(&"look_tide_map"),
				"wet sand and sea share a single map")
			_expect(material.get_shader_parameter(&"look_bed_bounds") == Vector4(-22, 44, 0.25, 0.25),
				"the sea keeps its sample rectangle across switches")
			_expect(LookSwitch.source_of(material) == source, "the source material is still recoverable")
	_expect(source.get_shader_parameter(&"look_sea_bed") == null, "the loader's water stays untouched")
	cell.free()
	DirAccess.remove_absolute(path)


func _test_canopy_cutaway(tree: MeshInstance3D, option: StringName) -> void:
	var crown := tree.get_active_material(0) as ShaderMaterial
	_expect(crown != null and crown.get_shader_parameter(option) == true, "Paint " + tree.name)
	_expect(LookFade.isle_canopy(tree), "Recognise a painted island tree")
	var occluder := OccluderFade.Occluder.new()
	occluder.node = tree
	occluder.fade = 1.0
	occluder.apply()
	var faded := tree.get_active_material(0) as ShaderMaterial
	_expect(faded != null and faded != crown and faded.get_shader_parameter(option) == true
		and faded.get_shader_parameter(&"look_fade_canopy") == true
		and faded.get_shader_parameter(&"look_fade_open") == 1.0,
		"A painted crown opens for the player and retains its detail")
	occluder.restore()
	_expect(tree.get_active_material(0) == crown and not tree.has_meta(LookFade.MODE_META),
		"Restore the resting crown and shadow state")


func _check_near_branches() -> void:
	# A low branch across the upper third. The lens is inside the
	# crown's bounds, with the player's centre line clear below it.
	var eye := Camera3D.new()
	eye.position = Vector3(0., -.6, 2.)
	root.add_child(eye)
	var canopy := MeshInstance3D.new()
	var limb := BoxMesh.new()
	limb.size = Vector3(5., .4, 1.)
	limb.surface_set_material(0, StandardMaterial3D.new())
	canopy.mesh = limb
	canopy.name = "kit-umbrella-pine-tree-17"
	var block := OccluderFade.Occluder.new()
	block.node = canopy
	block.box = AABB(Vector3(-3, -3, -3), Vector3(6, 6, 6))
	var trace := OccluderFade.new()
	var start := eye.position
	var target := start + Vector3.FORWARD * 19.
	_expect(trace._blocks_body(block, Transform3D.IDENTITY, start, target, eye),
		"close branches clear even when the player is visible through the middle")
	block.box = limb.get_aabb()
	_expect(not trace._blocks_body(block, Transform3D.IDENTITY, start, target, eye),
		"a tree framing the view stays put outside the lens")
	block.box = block.box.grow(3.)
	canopy.name = "kit-wood-bridge"
	_expect(not trace._blocks_body(block, Transform3D.IDENTITY, start, target, eye),
		"the wider crown test leaves a bridge alone")
	eye.free()
	canopy.free()


func _check_sign_socket() -> void:
	var eye := Camera3D.new()
	root.add_child(eye)
	var facade := MeshInstance3D.new()
	facade.mesh = BoxMesh.new()
	root.add_child(facade)
	var block := OccluderFade.Occluder.new()
	block.node = facade
	block.fade = 1.
	facade.set_meta(LookFade.MODE_META, LookFade.Mode.HOLE)
	var saved := LookFade.focus
	LookFade.focus = Vector3(0, 0, -20)
	_expect(block.fitting_fade(Vector3(0, 0, -5), eye) == 1., "a hidden hook takes the sign with it")
	_expect(block.fitting_fade(Vector3(1, 0, -5), eye) == 0., "adjacent sign stays visible in perspective")
	_expect(block.fitting_fade(Vector3(0, 0, -21), eye) == 0., "shop behind the player stays whole")
	eye.projection = Camera3D.PROJECTION_ORTHOGONAL
	_expect(block.fitting_fade(Vector3(1, 0, -5), eye) == 1., "no perspective correction in an orthographic view")
	facade.set_meta(LookFade.MODE_META, LookFade.Mode.VANISH)
	block.fade = .41
	_expect(is_equal_approx(block.fitting_fade(Vector3(6, 0, -5), eye), .41), "whole building fades together")
	LookFade.focus = saved
	facade.free()
	eye.free()


func _check_alpine_pines() -> void:
	var root_pines := Node3D.new()
	var source := StandardMaterial3D.new()
	var pine := MeshInstance3D.new()
	pine.mesh = BoxMesh.new()
	pine.mesh.surface_set_material(0, source)
	pine.name = "kit-windbent-pine-tree-1"
	root_pines.add_child(pine)
	var fir := MeshInstance3D.new()
	fir.mesh = pine.mesh
	fir.name = "kit-alpine-fir-tree-2"
	root_pines.add_child(fir)
	OS.set_environment(LookProfile.ENABLE_VARIABLE, "painted_ground")
	_expect(LookFoliage.paint(root_pines, "hearthcroft") == 0, "a warm-region pine keeps the kit colour")
	_expect(LookFoliage.paint(root_pines, "whitepeak") == 1, "only the windbent pine takes frost")
	var frosted := pine.get_active_material(0) as ShaderMaterial
	_expect(frosted != null and frosted.get_shader_parameter(&"look_frost") == true,
		"frost on an alpine crown")
	_test_canopy_cutaway(pine, &"look_frost")
	_expect(fir.get_active_material(0) == source, "a snow-painted kit tree retains its own texture")
	OS.set_environment(LookProfile.ENABLE_VARIABLE, "original")
	LookSwitch.revert(root_pines)
	_expect(LookFoliage.paint(root_pines, "whitepeak") == 0 and pine.get_active_material(0) == source,
		"original mode and shared tree mesh unmodified")
	root_pines.free()


func _check_road_depth() -> void:
	var road := preload("res://src/world/road_ground/road_ground.gd")
	var source := StandardMaterial3D.new()
	var patch := MeshInstance3D.new()
	var ground := ArrayMesh.new()
	ground.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, PlaneMesh.new().get_mesh_arrays())
	patch.mesh = ground
	var adapted := road._raw_base(source, patch, 0, "landfall")
	_expect(adapted != null and is_zero_approx(float(adapted.get_shader_parameter(&"look_depth_push"))),
		"Original keeps the road above unpushed terrain at all zoom levels")
	patch.free()


func _check_sky(island: WorldManifest) -> void:
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_SKY
	environment.environment.sky = Sky.new()
	environment.environment.sky.sky_material = ProceduralSkyMaterial.new()
	var inland := WorldManifest.new()
	inland.data = island.data.duplicate(true)
	inland.data.asset.id = "amberwood"
	_expect(not LookSky.install(inland, environment), "other regions keep their default sky")
	OS.set_environment(LookProfile.ENABLE_VARIABLE, "original")
	_expect(not LookSky.install(island, environment), "Original keeps its procedural island sky")
	OS.set_environment(LookProfile.ENABLE_VARIABLE, "painted_ground")
	_expect(LookSky.install(island, environment), "Painted ground gives the island a cloudscape")
	_expect(is_equal_approx(LookGround.paint_all_of("boarsend"), 0.8),
		"OpenGL and linear renderers both use Boarsend's bare ground set")
	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.3
	_expect(not LookGrade.apply(inland, environment, sun), "Other land keeps its original daylight")
	for step: int in 3:
		LookGrade.apply(island, environment, sun)
	var noon := 1.3 if LookProfile.linear_renderer() else 1.3 * LookProfile.ISLAND_GL_SUN
	_expect(is_equal_approx(sun.light_energy, noon), "Island sunlight never compounds")
	LookGrade.revert_key(sun)
	_expect(is_equal_approx(sun.light_energy, 1.3), "Restore the sun on appearance change")
	for field: String in ["practiceGround", "trailGround"]:
		inland.data[field] = {}
		for step: int in 3:
			LookGrade.apply(inland, environment, sun)
		_expect(is_equal_approx(sun.light_energy, noon), field + " keeps detail in bright surfaces")
		LookGrade.revert_key(sun)
		inland.data.erase(field)
	sun.light_energy = 0.1
	LookGrade.apply(island, environment, sun)
	_expect(is_equal_approx(sun.light_energy, 0.1), "Keep dim light unchanged")
	sun.free()
	for minute: float in [180.0, 540.0, 1080.0]:
		_expect(LookSky.apply(island, environment, minute), "update island sky for the hour")
		var sky := environment.environment.sky.sky_material as ShaderMaterial
		var colours := LookSky.sky_colours(island, minute)
		if sky != null:
			_expect(sky.get_shader_parameter(&"radiance_top") == colours.top,
				"clouds leave the ambient light unchanged")
			_expect(sky.get_shader_parameter(&"radiance_horizon") == colours.horizon,
				"clouds preserve the horizon light")
	# Exercise the installed sky on a real viewport. On OpenGL an undrawn
	# replacement leaves the sky radiance textures pending at shutdown.
	root.add_child(environment)
	var camera := Camera3D.new()
	root.add_child(camera)
	await process_frame
	await process_frame
	camera.free()
	environment.free()


func _expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)
