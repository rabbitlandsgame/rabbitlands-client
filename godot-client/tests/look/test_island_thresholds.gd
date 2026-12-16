extends SceneTree
## Threshold light belongs to the outside artwork. An exit reuses the
## server object number. It must never acquire a second entrance or pick.

const Aperture := preload("res://src/world/look/entrance_light.gd")
const CATALOG := "res://data/world/objects.json"
var failures := 0


func _init() -> void:
	call_deferred("_run")


func _expect(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _run() -> void:
	var previous := OS.get_environment(LookProfile.ENABLE_VARIABLE)
	OS.set_environment(LookProfile.ENABLE_VARIABLE, "painted_ground")
	_entrances()
	_basin()
	_waymarks()
	_quayside()
	if previous.is_empty():
		OS.unset_environment(LookProfile.ENABLE_VARIABLE)
	else:
		OS.set_environment(LookProfile.ENABLE_VARIABLE, previous)
	await process_frame
	print("Island thresholds ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)


func _entrances() -> void:
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CATALOG))
	var tested := {}
	for key: String in catalog.authoredObjects:
		var record: Dictionary = catalog.authoredObjects[key]
		if not record.get("entrance", false) or not record.has("exteriorTile"):
			continue
		var style := str(record.get("scene", "")).get_file().get_basename()
		var tile := Vector2i(record.exteriorTile[0], record.exteriorTile[1])
		var dto := {"object_id": int(key), "kind": EloriaProtocol.MAP_OBJECT_INTERACTIVE,
			"x": tile.x, "y": tile.y, "label": "Portal"}
		var door := MapObject3D.new()
		door.configure(dto, CoordinateAdapter.new({}), catalog)
		root.add_child(door)
		var light := door.get_node_or_null("EntranceLight") as MeshInstance3D
		if Aperture.OPENINGS.has(style):
			var model := door.get_node_or_null("EntranceModel") as Node3D
			var pick := door.get_node_or_null("PickShape") as CollisionShape3D
			_expect(model != null and pick != null and light != null, "Missing exterior parts " + key)
			_expect(door.cave_entrance and door.has_node("EntranceLabel"), "Approach and label " + key)
			if model and pick and light:
				var before := model.transform
				var target := pick.shape
				_expect(light.layers == MapObject3D.GAMEPLAY_LAYER and light.visible
					and light.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
					"Decorative light must stay off the maps " + key)
				_expect(light.get_child_count() == 0 and door.collision_layer == MapObject3D.PICK_LAYER,
					"No new interaction " + key)
				_expect((light.get_active_material(0) as ShaderMaterial).shader == Aperture.LIGHT,
					"Entrance light material " + key)
				for mode: String in ["original", "full_painted", "painted_ground"]:
					OS.set_environment(LookProfile.ENABLE_VARIABLE, mode)
					door.sync_entrance_light()
					_expect(light.visible == (mode != "original") and model.transform == before
						and door.server_tile == tile and pick.shape == target, "Look switch " + key)
				if style == "serpent_arch" and not tested.has(style):
					_through_entrance(door, light)
				tested[style] = true
		else:
			_expect(light == null, "No projected arch over a building or well " + key)
		door.free()
		# The underground end of the portal has a different tile.
		dto.x = tile.x + 1
		var back := MapObject3D.new()
		back.configure(dto, CoordinateAdapter.new({}), catalog)
		_expect(not back.cave_entrance and not back.has_node("EntranceLight"), "Interior " + key)
		back.free()
	_expect(tested.size() == Aperture.OPENINGS.size(), "Every lit exterior kit has a live placement")


func _through_entrance(door: MapObject3D, light: MeshInstance3D) -> void:
	var manifest := WorldManifest.new()
	manifest.data = {"asset": {"id": "coilmere"}, "environment": {"sun": {"enabled": true}}}
	LookFade.bind(manifest)
	var manager := preload("res://src/world/occluder_fade_manager.gd").new()
	var camera := Camera3D.new()
	var player := Node3D.new()
	root.add_child(camera)
	root.add_child(player)
	var centre := light.global_position
	var facing := light.global_transform.basis.z.normalized()
	camera.position = centre - facing * 5.
	camera.look_at(centre)
	player.position = centre + facing * 6. - Vector3.UP * OccluderFade.PROBE_HEIGHT
	var original := light.get_active_material(0)
	var outsiders := {0: player, 1: camera}
	_expect(manager.sync_worlds(manifest, null, {}, outsiders) == 0, "Only entrance scenery is indexed")
	var entrances := {door.object_id: door}
	var model := door.get_node("EntranceModel")
	var expected := model.find_children("*", "MeshInstance3D", true, false).size() + 1
	_expect(manager.sync_worlds(manifest, null, {}, entrances) == expected and expected > 1,
		"Index arch and light, excluding rings and markers")
	manager.update(1., camera, player)
	_expect(light.get_active_material(0) == original, "Respect disabled obstacle fading")
	manager.set_enabled(true)
	manager.update(1., camera, player)
	var cut := light.get_active_material(0) as ShaderMaterial
	_expect(manager.is_active() and cut != original and cut != null
		and cut.get_shader_parameter(LookFade.OPEN_PARAMETER) == 1., "Step behind a lit arch")
	manager.sync_worlds(manifest, null, {}, entrances)
	_expect(light.get_active_material(0) == cut, "A stationary entrance retains its fade")
	manager.sync_worlds(manifest, null, {})
	_expect(not manager.is_active() and light.get_active_material(0) == original,
		"Removing the portal restores the original shader")
	camera.free()
	player.free()
	LookFade.bind(null)


func _waymarks() -> void:
	const Signs := LookFoliage.Waymarks
	for region: String in ["landfall", "reedfall", "whitepeak"]:
		for label: String in ["kit-lantern-post-1", "kit-lantern-post-110",
				"Prop_Banner_Harbour_0__canvas_awning3",
				"StreamView_5__Prop_Banner_Harbour_1__canvas_awning", "kit-trail-lantern-post-1"]:
			var world := Node3D.new()
			root.add_child(world)
			var original := StandardMaterial3D.new()
			original.albedo_texture = GradientTexture1D.new()
			var prop := MeshInstance3D.new()
			prop.name = label
			prop.mesh = BoxMesh.new()
			(prop.mesh as BoxMesh).material = original
			world.add_child(prop)
			OS.set_environment(LookProfile.ENABLE_VARIABLE, "painted_ground")
			_expect(LookFoliage.paint(world, region) == 1, "One finish " + label)
			var painted := prop.get_active_material(0) as ShaderMaterial
			var flag := label.contains("Banner")
			var shader: Shader = Signs.BANNER if flag else Signs.LANTERN
			_expect(painted != null and painted.shader == shader, "Harbour and trail material " + label)
			if painted:
				_expect(painted.get_meta(LookProfile.SOURCE_META) == original, "Keep the shared source")
				_expect(painted.get_meta(LookFade.FADED_SHADER_META) == shader, "Supports fade " + label)
				if flag:
					_expect(painted.get_shader_parameter(&"dye_colour") == Color(Signs.CLOTH[region][1]),
						"Use the source island's flag")
			_expect(LookFoliage.paint(world, region) == 0, "A second pass is safe")
			OS.set_environment(LookProfile.ENABLE_VARIABLE, "original")
			LookSwitch.revert(world)
			_expect(prop.get_active_material(0) == original and LookFoliage.paint(world, region) == 0,
				"Restore original at " + label)
			world.free()
	_expect(Signs.style("Prop_Banner_Harbour_0__dark_iron", "landfall").is_empty(),
		"Leave the banner standard solid")


## Load two references to the game's harbour model into a static batch.
## Changing the look must preserve their shared material and shape.
func _quayside() -> void:
	const Kit := preload("res://assets/world/heraldry/harbour.glb")
	var world := Node3D.new()
	root.add_child(world)
	var kit := Kit.instantiate()
	var source := (kit.find_child("*canvas_awning*", true, false) as MeshInstance3D).mesh.duplicate() as ArrayMesh
	kit.free()
	var canvas := StandardMaterial3D.new()
	canvas.albedo_texture = GradientTexture1D.new()
	source.surface_set_material(0, canvas)
	var batch := MultiMeshInstance3D.new()
	batch.multimesh = MultiMesh.new()
	batch.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	batch.multimesh.mesh = source
	batch.multimesh.instance_count = 2
	world.add_child(batch)
	var members: Array[MeshInstance3D] = []
	for i in 2:
		var flag := MeshInstance3D.new()
		flag.name = "Prop_Banner_Harbour_%d__canvas_awning" % i
		flag.mesh = source
		flag.set_meta(LookFoliage.BATCH_META, batch)
		world.add_child(flag)
		members.append(flag)
	OS.set_environment(LookProfile.ENABLE_VARIABLE, "painted_ground")
	LookFoliage.paint(world, "suncoil")
	var wave := batch.multimesh.mesh as ArrayMesh
	_expect(wave != source and wave.surface_get_array_len(0) > 100, "Travelling ripples in a harbour batch")
	_expect(source.surface_get_array_len(0) == 24, "Leave the imported mesh alone")
	for member in members:
		_expect(member.mesh == wave and member.get_active_material(0) == batch.material_override,
			"The cloth and its lifted members match")
	OS.set_environment(LookProfile.ENABLE_VARIABLE, "original")
	LookSwitch.revert(world)
	_expect(batch.material_override == null and wave.surface_get_material(0) == canvas, "Restore batch canvas")
	_expect(members[0].get_active_material(0) == canvas, "Restore lifted canvas")
	OS.set_environment(LookProfile.ENABLE_VARIABLE, "full_painted")
	LookFoliage.paint(world, "suncoil")
	_expect(batch.multimesh.mesh == wave, "Switching styles does not subdivide the cloth twice")
	world.free()


func _basin() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var original := StandardMaterial3D.new()
	original.albedo_texture = GradientTexture1D.new()
	var basin := MeshInstance3D.new()
	basin.name = "kit-mirror-basin-1"
	basin.mesh = BoxMesh.new()
	(basin.mesh as BoxMesh).material = original
	world.add_child(basin)
	var batch := MultiMeshInstance3D.new()
	world.add_child(batch)
	basin.set_meta(LookFoliage.BATCH_META, batch)
	for mode: String in ["painted_ground", "full_painted"]:
		OS.set_environment(LookProfile.ENABLE_VARIABLE, mode)
		LookFoliage.paint(world, "hornmere")
		var surface := basin.get_active_material(0) as ShaderMaterial
		_expect(surface != null and surface.shader == LookFoliage.Waymarks.MIRROR_BASIN and
			surface.get_meta(LookFade.FADED_SHADER_META, null) == surface.shader,
			"The water and its stone lip support camera fading")
		_expect(batch.material_override == surface and basin.mesh.surface_get_material(0) == original,
			"A batch uses the same finish without editing the shared mesh")
		OS.set_environment(LookProfile.ENABLE_VARIABLE, "original")
		LookSwitch.revert(world)
		_expect(batch.material_override == null and basin.get_active_material(0) == original,
			"Restore both render paths")
	world.free()
