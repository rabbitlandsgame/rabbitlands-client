extends SceneTree
## Practice floors are data-driven, including the sea beneath the courts.
## Verify the shipped fields, both override paths and the real gate states.

const SOURCE := "res://../eloria-assets/maps/%s/world.json"
const Watch := preload("res://src/world/bell_scene.gd")
const Observatory := preload("res://src/world/sky_scene.gd")
const Road := preload("res://src/world/road_scene.gd")
const Practice := preload("res://src/world/look/look_practice.gd")
var failures := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var previous := OS.get_environment(LookProfile.ENABLE_VARIABLE)
	_shared_scenery()
	for folder: String in ["lantern-reach", "bellwatch", "stillglass", "reedway", "cinderbank",
			"echo_court", "wayfarer_bastion", "lantern_exchange", "waystone_yard"]:
		var package := WorldManifest.load_file(ProjectSettings.globalize_path(SOURCE % folder))
		_expect(package.is_valid(), folder + ": " + str(package.errors))
		if package.is_valid():
			_surfaces(package)
			_gates(package)
	if previous.is_empty():
		OS.unset_environment(LookProfile.ENABLE_VARIABLE)
	else:
		OS.set_environment(LookProfile.ENABLE_VARIABLE, previous)
	print("Practice ground %s" % ("PASS" if failures == 0 else "FAIL"))
	quit(0 if failures == 0 else 1)


func _shared_scenery() -> void:
	var imported := Node3D.new()
	var original := StandardMaterial3D.new()
	var shared := StandardMaterial3D.new()
	_place(imported, "Walk_Court_2", original)
	var tree := _place(imported, "Scenery_oak", shared)
	tree.set_meta(Practice.MeshPool.POOLED_META, "oak")
	var filtering := shared.texture_filter
	Practice.prepare_shell(imported, true)
	_expect(original.vertex_color_use_as_albedo, "preserve original shell colouring")
	_expect(not shared.vertex_color_use_as_albedo and shared.texture_filter == filtering,
		"the practice scene must never modify a pooled material")
	imported.free()


func _surfaces(package: WorldManifest) -> void:
	var id := package.asset_id()
	var world := Node3D.new()
	root.add_child(world)
	var shared := StandardMaterial3D.new()
	var ground := _place(world, "Walk_Workshop_19" if id == "cinderbank" else "Walk_Court_2", shared)
	var other := _place(world, "Prop_lamp", shared)
	var bank := _place(world, "Scenery_Walls_2", shared)
	var post := _place(world, "Scenery_Gate_east_2", shared)
	var beacon := _place(world, "Scenery_waystone_14", shared)
	var pool := _place(world, "Scenery_Fountain_14", shared)
	var stone := StandardMaterial3D.new()
	bank.material_override = stone
	var sea := _place(world, "Scenery_Water_14" if id == "lantern_reach" else "Scenery_Foundation_8", shared)
	for mode: String in ["painted_ground", "full_painted"]:
		OS.set_environment(LookProfile.ENABLE_VARIABLE, mode)
		LookSwitch.sync(world, package, true)
		var base := ground.get_active_material(0) as ShaderMaterial
		var water := sea.get_active_material(0) as ShaderMaterial
		var wall := bank.material_override as ShaderMaterial
		var expected := {post: 0, beacon: 1, pool: 3}
		for prop: MeshInstance3D in expected:
			var surface := prop.get_active_material(0) as ShaderMaterial
			_expect(surface != null and surface.shader == Practice.Stone
				and surface.get_shader_parameter(&"finish") == expected[prop]
				and surface.get_meta(LookFade.FADED_SHADER_META, null) == Practice.Stone,
				id + " stone finish " + str(prop.name))
		_expect(base != null and wall != null and water != null, id + " binds " + mode)
		if base and wall and water:
			var field := base.get_shader_parameter(&"field") as Texture2D
			_expect(field != null and field.get_width() == int(package.data.practiceGround["size"][0])
				and field.get_height() == int(package.data.practiceGround["size"][1]), id + " field size")
			_expect(water.get_shader_parameter(&"field") == field and wall.get_shader_parameter(&"field") == field,
				id + " shares its footprint across materials")
			_expect(wall.get_meta(LookProfile.OVERRIDE_META, null) == stone, "preserve instance override")
			_expect(base.get_meta(LookProfile.SOURCE_META, null) == shared, "preserve surface source")
			_expect(LookGround.paint_bound(world, package) == 0, id + " repeat binding")
		_expect(other.get_active_material(0) == shared, id + " preserves working prop")
		OS.set_environment(LookProfile.ENABLE_VARIABLE, "original")
		LookSwitch.sync(world, package, true)
		_expect(bank.material_override == stone and ground.get_active_material(0) == shared
			and sea.get_active_material(0) == shared and post.get_active_material(0) == shared
			and beacon.get_active_material(0) == shared and pool.get_active_material(0) == shared,
			id + " restores original")
	OS.set_environment(LookProfile.ENABLE_VARIABLE, "painted_ground")
	var original: Dictionary = package.data.practiceGround
	for invalid: Dictionary in [{"palette": {}}, {"channels": 2}, {"sha256": "0".repeat(64)}]:
		package.data.practiceGround = original.merged(invalid, true)
		_expect(LookGround.paint_bound(world, package) == 0 and bank.material_override == stone,
			id + " bad field leaves materials alone")
	package.data.practiceGround = original
	world.free()


func _gates(package: WorldManifest) -> void:
	var id := package.asset_id()
	# Lantern Reach and the two artisan villages use their own mechanisms.
	if id in ["lantern_reach", "reedway", "cinderbank"]:
		return
	var scene: Node3D = Watch.new() if id == "bellwatch" else Observatory.new() if id == "stillglass" else Road.new()
	var imported := Node3D.new()
	root.add_child(scene)
	scene.call("configure", imported, package)
	var gates: Dictionary = scene.get("gates")
	_expect(gates.size() == 4, id + " gate count")
	for key: String in gates:
		var flags := {}
		flags[key] = true
		scene.call("apply_state", {"flags": flags})
		for side: String in gates:
			_expect(gates[side].visible == (key != side), id + " opens only " + key)
		if id != "bellwatch":
			var leaf := gates[key] as MeshInstance3D
			var paint := leaf.material_override as ShaderMaterial
			_expect(paint != null and paint.shader == Practice.Grille, id + " grille on " + key)
			_expect((leaf.mesh as BoxMesh).size == Vector3(9, 2.8, .25), "gate footprint")
	scene.call("apply_state", {})
	if id == "bellwatch":
		var cart := scene.get("cart") as Node3D
		_expect(cart.position.is_equal_approx(Vector3(59, .4, -72)), "waiting cart remains at the boarding point")
		_expect(cart.get_child_count() == 7, "cart deck, sides and wheels")
	imported.free()
	scene.free()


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
