extends SceneTree
## Procedural paving follows the server's rooms, thresholds and props without
## altering the walk mesh. Exercise both late arrivals and live look changes.

const Builder := preload("res://src/world/descent_floor_builder.gd")
const Art := preload("res://src/world/look/look_descent.gd")
const FIXTURE := "res://tests/fixtures/descent_layouts.json"
const FRAME := "res://../eloria-assets/maps/continent-v2/serpent_deep_descent/client/world.json"
var failures := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, hint: String) -> void:
	if not ok:
		failures += 1
		push_error(hint)


func _run() -> void:
	var previous := OS.get_environment(LookProfile.ENABLE_VARIABLE)
	var maps: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	var package := WorldManifest.load_file(ProjectSettings.globalize_path(FRAME))
	var adapter := CoordinateAdapter.new({"metresPerTile": 1.0, "origin": [0., 0., 0.],
		"serverOrigin": [0., 512.], "invertServerY": true, "walkingHeight": 0.})
	_check(package.is_valid(), "load descent frame")
	for sample: Dictionary in maps.layouts:
		var event := EloriaProtocol.decode_server(EloriaProtocol.ServerMessage.ELORIA_DESCENT_STATE,
			JSON.stringify(sample).to_utf8_buffer())
		var layout: Dictionary = event.data
		_check_floor(package, adapter, layout)
	if previous.is_empty():
		OS.unset_environment(LookProfile.ENABLE_VARIABLE)
	else:
		OS.set_environment(LookProfile.ENABLE_VARIABLE, previous)
	print("Descent art %s" % ("PASS" if failures == 0 else "FAIL"))
	quit(0 if failures == 0 else 1)


func _check_floor(package: WorldManifest, adapter: CoordinateAdapter, layout: Dictionary) -> void:
	var world := Node3D.new()
	root.add_child(world)
	OS.set_environment(LookProfile.ENABLE_VARIABLE, "painted_ground")
	var built := Builder.build(layout, Builder.load_themes(), adapter, false)
	var section: Node3D = built.root
	world.add_child(section)
	var walk := section.get_node("Walk_%s_floor" % layout.section) as MeshInstance3D
	var original := walk.mesh.surface_get_material(0)
	var vertices: PackedVector3Array = walk.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var painted := walk.get_active_material(0) as ShaderMaterial
	if painted == null:
		_check(false, "late arrival missed the current look")
		world.free()
		return
	_check(painted.shader == Art.FLOOR and LookSwitch.source_of(painted) == original, "floor source")
	_check(LookGround.paint_bound(world, package) == 0, "repeat binding")
	var frame: Vector4 = painted.get_shader_parameter(&"frame")
	var zero := adapter.server_to_godot(layout.origin[0], layout.origin[1], 0.)
	_check(frame == Vector4(zero.x, zero.z, 1., -1.), "map-to-floor axes")
	var plan := (painted.get_shader_parameter(&"plan") as Texture2D).get_image()
	var contact := (painted.get_shader_parameter(&"masonry") as Texture2D).get_image()
	_check(plan.get_size() == Vector2i(layout.width, layout.height), "one mark per cell")
	_check(contact.get_size() == plan.get_size() * Art.DENSITY and contact.has_mipmaps(), "contact samples")
	var rooms := 0
	for index: int in layout.cells.size():
		var u := index % int(layout.width)
		var v := index / int(layout.width)
		var marker := plan.get_pixel(u, v)
		match int(layout.cells[index]):
			Builder.ROOM:
				if marker.b8 > 0:
					rooms += 1
			Builder.PILLAR:
				_check(marker.a8 == 3 and contact.get_pixel(4 * u + 2, 4 * v + 2).b > .7, "column foot")
			Builder.DOOR:
				_check(marker.a8 in [1, 2] and marker.b8 == 0, "threshold separates chambers")
			_:
				_check(marker.b8 == 0 and marker.a8 == 0, "no chamber art outside a room")
	_check(rooms > 0, "at least one decorated chamber")
	for mouth: MeshInstance3D in section.find_children("Build_*_mouth*", "MeshInstance3D", true, false):
		var gate: Dictionary = mouth.get_meta(Art.GATE)
		_check(gate.plane == painted.get_shader_parameter(&"up" if gate.up else &"down"), "stair landing")
		for i: int in mouth.mesh.get_surface_count():
			var skin := mouth.get_active_material(i) as ShaderMaterial
			_check(skin != null and skin.shader == Art.STONE, "stair surface")
			if skin != null:
				var copy := LookFade.dither_copy(skin, mouth)
				_check(copy != null and copy.shader == Art.FADED and copy.get_shader_parameter(&"entrance")
					== gate.plane, "mouth keeps its art during cutaway")
	OS.set_environment(LookProfile.ENABLE_VARIABLE, "original")
	LookSwitch.sync(world, package, true)
	_check(walk.get_active_material(0) == original and LookSwitch.look_surfaces(world) == 0, "original shell")
	OS.set_environment(LookProfile.ENABLE_VARIABLE, "full_painted")
	LookSwitch.sync(world, package, true)
	var again := walk.get_active_material(0) as ShaderMaterial
	_check(again != null and (again.get_shader_parameter(&"plan") as Texture2D).get_image().get_data()
		== plan.get_data(), "deterministic rebind")
	_check(walk.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] == vertices, "walk floor unchanged")
	world.free()
