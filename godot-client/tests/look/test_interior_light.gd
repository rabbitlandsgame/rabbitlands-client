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
		var section := "tavern_ground" if town else "lantern_mine"
		var tint := StandardMaterial3D.new()
		tint.albedo_color = Color("c68951")
		var floor_piece := _piece(world, "Walk_" + section + "_own")
		var custom := _piece(world, "Walk_" + section + "_dressed", tint)
		var wall := _piece(world, "Build_" + section + "_east_lime_plaster")
		var door := _piece(world, "Door_" + section + "_street")
		var original := floor_piece.get_active_material(0)
		var original_door := door.get_active_material(0)
		OS.set_environment(LookProfile.ENABLE_VARIABLE, "painted_ground")
		LookGround.paint_loaded(world, manifest)
		_check(world.has_meta(Light.ATLAS) and floor_piece.get_active_material(0) == original,
			id + " prepares after the cache snapshot and waits for scenery")
		var changed := LookGround.paint_bound(world, manifest)
		_check(changed == (3 if town else 2), id + " paints both floors and just the town wall")
		var lit := custom.get_active_material(0) as StandardMaterial3D
		var own := floor_piece.get_active_material(0) as StandardMaterial3D
		_check(lit != tint and lit.albedo_color == tint.albedo_color and not tint.detail_enabled,
			id + " preserves the authored colour and leaves the kit material alone")
		_check(lit.detail_albedo != null and lit.detail_albedo == own.detail_albedo and lit.uv2_triplanar,
			id + " shares a local projection across materials")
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
