extends SceneTree
## Real trail plan and loader contrast, with a small shared-material scene.

const Contrast := preload("res://src/world/gauntlet_surface_contrast.gd")
const SOURCE := "res://../eloria-assets/maps/gauntlets/drowned_arcades_gauntlet/client/world.json"
var failures := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var previous := OS.get_environment(LookProfile.ENABLE_VARIABLE)
	var package := WorldManifest.new()
	package.source_path = ProjectSettings.globalize_path(SOURCE)
	package.data = JSON.parse_string(FileAccess.get_file_as_string(package.source_path))
	var world := Node3D.new()
	root.add_child(world)
	var shared := StandardMaterial3D.new()
	shared.roughness = 0.88
	var water := StandardMaterial3D.new()
	water.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var walk := _place(world, "Walk_Terrain_ground", shared)
	var bank := _place(world, "Terrain_ground", shared)
	var pool := _place(world, "Water_water_lagoon", water)
	var prop := _place(world, "Kit_boat", shared)
	var masonry := StandardMaterial3D.new()
	masonry.resource_name = "kitmat_house_limestone"
	var building := _place(world, "Kit_house", masonry)
	_expect(Contrast.apply(package, world) == 2, "loader identifies the route and verge")
	var route_source := walk.get_active_material(0)
	var bank_source := bank.get_active_material(0)
	for mode: String in ["painted_ground", "full_painted"]:
		OS.set_environment(LookProfile.ENABLE_VARIABLE, mode)
		LookSwitch.sync(world, package, true)
		var path_material := walk.get_active_material(0) as ShaderMaterial
		var bank_material := bank.get_active_material(0) as ShaderMaterial
		var lake := pool.get_active_material(0) as ShaderMaterial
		_expect(path_material != null and bank_material != null and lake != null,
			"painted plan reaches each eligible surface in " + mode)
		if path_material != null and bank_material != null and lake != null:
			var field := path_material.get_shader_parameter(&"trail_field") as Texture2D
			_expect(field != null and field.get_size() == Vector2(768, 1536),
				"the two pages share one field")
			_expect(bank_material.get_shader_parameter(&"trail_field") == field
				and lake.get_shader_parameter(&"trail_field") == field, "the same field covers all surfaces")
			_expect(path_material.get_shader_parameter(&"on_road")
				and not bank_material.get_shader_parameter(&"on_road"), "walk and bank stay distinct")
			_expect(path_material.get_meta(LookProfile.SOURCE_META) == route_source,
				"the reversible material retains the route grade")
			_expect(LookGround.paint_bound(world, package) == 0, "repeated binding is idempotent")
		_expect(prop.get_active_material(0) == shared, "unnamed props retain their materials")
		var toned := mode == "full_painted" or not LookProfile.linear_renderer()
		var current := building.get_active_material(0)
		if toned:
			_expect(current is ShaderMaterial and current.get_meta(LookProfile.SOURCE_META, null) == masonry,
				"highlight control preserves the source of pale masonry")
		else:
			_expect(current == masonry, "ordinary daylight keeps the source tint")
		OS.set_environment(LookProfile.ENABLE_VARIABLE, "original")
		LookSwitch.sync(world, package, true)
		_expect(walk.get_active_material(0) == route_source and bank.get_active_material(0) == bank_source
			and pool.get_active_material(0) == water and building.get_active_material(0) == masonry,
			"original restores every graded source")
	OS.set_environment(LookProfile.ENABLE_VARIABLE, "painted_ground")
	var original: Dictionary = package.data.trailGround
	for change: Dictionary in [
		{"palette": null}, {"inlays": 1}, {"strength": null},
		{"inlays": [null], "strength": [1]},
		{"inlays": [[0, "invalid", 0, 0]], "strength": [1]},
		{"inlays": [[0, 0, 1, 0]], "strength": [NAN]},
	]:
		package.data.trailGround = original.merged(change, true)
		_expect(LookGround.paint_bound(world, package) == 0 and walk.get_active_material(0) == route_source,
			"malformed plan retains the loader grade")
	package.data.trailGround = original
	package.data.trailGround.sha256 = "0".repeat(64)
	LookSwitch.sync(world, package, true)
	_expect(walk.get_active_material(0) == route_source and pool.get_active_material(0) == water,
		"unreadable field leaves the playable scene intact")
	world.free()
	if previous.is_empty():
		OS.unset_environment(LookProfile.ENABLE_VARIABLE)
	else:
		OS.set_environment(LookProfile.ENABLE_VARIABLE, previous)
	print("Trail ground %s" % ("PASS" if failures == 0 else "FAIL"))
	quit(0 if failures == 0 else 1)


func _place(parent: Node, label: String, source: StandardMaterial3D) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.name = label
	mesh.mesh = PlaneMesh.new()
	mesh.mesh.surface_set_material(0, source)
	parent.add_child(mesh)
	return mesh


func _expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)
