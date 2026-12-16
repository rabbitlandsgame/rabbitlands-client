extends SceneTree
## Landfall's two walkable interior kits share one light map apiece.
## Exercise the source materials used by a fresh load and by parked worlds.

const Light := preload("res://src/world/look/look_interior.gd")

var failures := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _piece(world: Node3D, label: String, custom: Material = null) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	piece.name = label
	var mesh := PlaneMesh.new()
	mesh.material = StandardMaterial3D.new()
	piece.mesh = mesh
	piece.material_override = custom
	world.add_child(piece)
	return piece


func _run() -> void:
	var preference := OS.get_environment(LookProfile.ENABLE_VARIABLE)
	for id: String in Light.MAPS:
		var manifest := WorldManifest.new()
		manifest.data = {"asset": {"id": id}, "sectioned": true}
		var world := Node3D.new()
		var town := id == "landfall_town"
		var section := "tavern_ground" if town else "spindle_cavern"
		var tint := StandardMaterial3D.new()
		tint.albedo_color = Color("c68951")
		var floor_piece := _piece(world, "Walk_" + section + "_own")
		var custom := _piece(world, "Walk_" + section + "_dressed", tint)
		var wall := _piece(world, "Build_" + section + "_east_lime_plaster")
		var door := _piece(world, "Door_" + section + "_street")
		var rays := ShaderMaterial.new()
		rays.shader = Light.SHAFT
		var water := ShaderMaterial.new()
		water.shader = Light.WATER
		water.set_shader_parameter(&"deep_colour", Vector3(.5, .3, .1))
		var shaft := _piece(world, "Shaft_spindle_cavern_light_shaft", rays)
		var basin := _piece(world, "Water_spindle_cavern_water_cenote", water)
		var bank := _piece(world, "Bank_spindle_cavern_verdant_wet_limestone")
		var original_bank := bank.get_active_material(0)
		var original := floor_piece.get_active_material(0)
		var original_door := door.get_active_material(0)
		OS.set_environment(LookProfile.ENABLE_VARIABLE, "painted_ground")
		LookGround.paint_loaded(world, manifest)
		_check(world.has_meta(Light.ATLAS) and floor_piece.get_active_material(0) == original,
			id + " prepares after the cache snapshot and waits for scenery")
		var changed := LookGround.paint_bound(world, manifest)
		_check(changed == (3 if town else 5), id + " paints both floors and the matching kit")
		_check(LookSwitch.look_surfaces(world) == changed, id + " reports every painted surface")
		var lit := custom.get_active_material(0) as StandardMaterial3D
		var own := floor_piece.get_active_material(0) as StandardMaterial3D
		_check(lit != tint and lit.albedo_color == tint.albedo_color and not tint.detail_enabled,
			id + " preserves the authored colour and leaves the kit material alone")
		_check(lit.detail_albedo != null and lit.detail_albedo == own.detail_albedo and lit.uv2_triplanar,
			id + " shares a local projection across materials")
		if town:
			_check(basin.material_override == water and shaft.material_override == rays and
					bank.get_active_material(0) == original_bank, "Cave effects stay underground")
		else:
			var surface := basin.material_override as ShaderMaterial
			var beam := shaft.material_override as ShaderMaterial
			_check(beam != rays and beam.get_shader_parameter(&"painted") == true, "Soft edges on sunbeams")
			_check(surface != water and surface.get_shader_parameter(&"painted") == true and
					surface.get_shader_parameter(&"deep_colour") == water.get_shader_parameter(&"deep_colour"),
				"Water keeps the authored tint")
			_check(surface.get_shader_parameter(&"basin") == lit.detail_albedo and
					surface.get_shader_parameter(&"basin_uv") == Vector4(lit.uv2_scale.x, lit.uv2_scale.z,
						lit.uv2_offset.x, lit.uv2_offset.z), "Water samples its own section of the floor atlas")
		_check(door.get_active_material(0) == original_door, id + " leaves the portal alone")
		_check(Light.resident_bytes(id) > 0, id + " accounts for the light map in the parking budget")
		if lit.detail_albedo != null:
			var light_size := lit.detail_albedo.get_size()
			_check(Light.resident_bytes(id) >= light_size.x * light_size.y * 4.0, id + " counts base pixels")
			_check(is_equal_approx(lit.uv2_scale.x * light_size.x, lit.uv2_scale.z * light_size.y),
				id + " has equal metres per texel in both directions")
		_check(LookGround.paint_bound(world, manifest) == 0, id + " can be rebound without stacking")
		OS.set_environment(LookProfile.ENABLE_VARIABLE, "original")
		LookSwitch.sync(world, manifest, true)
		_check(not world.has_meta(Light.ATLAS) and custom.material_override == tint
				and floor_piece.get_active_material(0) == original and wall.get_surface_override_material(0) == null,
			id + " restores the exact overrides and releases the atlas")
		_check(LookSwitch.look_surfaces(world) == 0 and shaft.material_override == rays and
				basin.material_override == water and bank.get_active_material(0) == original_bank and
				water.get_shader_parameter(&"basin") == null, id + " leaves no painted water or shafts")
		OS.set_environment(LookProfile.ENABLE_VARIABLE, "full_painted")
		LookSwitch.sync(world, manifest, true)
		_check(custom.material_override != tint and floor_piece.get_active_material(0) != original,
			id + " can be painted again after a live switch")
		world.free()
	if preference.is_empty():
		OS.unset_environment(LookProfile.ENABLE_VARIABLE)
	else:
		OS.set_environment(LookProfile.ENABLE_VARIABLE, preference)
	print("Interior light tests: ", failures, " failures")
	quit(1 if failures else 0)
