extends SceneTree
## A distant surface is drawn in the resident terrain's coordinates and
## relinquishes the cell as soon as the full chunk takes over.

const Quantization := preload("res://src/world/gltf_quantization.gd")
const Reader := preload("res://src/world/island_surface_arrays.gd")
const Backdrop := preload("res://src/world/island_backdrop.gd")
const TERRITORY := "res://../eloria-assets/maps/continent-v2/hearthcroft/client/"
const CHUNK := TERRITORY + "chunks/08_09/"
const SUFFIX := "hearthcroft_08_09"

var failures := 0


func _init() -> void:
	call_deferred("_run")


func _expect(passed: bool, message: String) -> void:
	if not passed:
		failures += 1
		push_error(message)


func _check_surface(arrays: Array, node: MeshInstance3D, terrain: bool) -> void:
	_expect(node != null and node.mesh != null, "WorldLoader must supply the reference surface")
	if node == null or node.mesh == null:
		return
	var original := node.mesh.surface_get_arrays(0)
	var name := str(node.name)
	_expect(arrays[Mesh.ARRAY_INDEX] == original[Mesh.ARRAY_INDEX], name + " winding matches the loader")
	var count: int = arrays[Mesh.ARRAY_VERTEX].size()
	_expect(count == original[Mesh.ARRAY_VERTEX].size(), name + " vertex count")
	if count != original[Mesh.ARRAY_VERTEX].size():
		return
	var max_position := 0.0
	var max_uv := 0.0
	var normal_agreement := 1.0
	var colours_match := true
	for i in count:
		var position: Vector3 = arrays[Mesh.ARRAY_VERTEX][i]
		var uv: Vector2 = arrays[Mesh.ARRAY_TEX_UV][i]
		var normal: Vector3 = arrays[Mesh.ARRAY_NORMAL][i]
		max_position = maxf(max_position, position.distance_to(original[Mesh.ARRAY_VERTEX][i]))
		max_uv = maxf(max_uv, uv.distance_to(original[Mesh.ARRAY_TEX_UV][i]))
		normal_agreement = minf(normal_agreement, normal.dot(original[Mesh.ARRAY_NORMAL][i]))
		if terrain:
			var colour: Color = arrays[Mesh.ARRAY_COLOR][i]
			colours_match = colours_match and colour.is_equal_approx(original[Mesh.ARRAY_COLOR][i])
	# The ordinary GLTF importer's compressed mesh uses 16-bit positions
	# over a 96 m cell. UVs are already in the 1000s in continent space.
	_expect(max_position < 0.003, name + " positions differ by " + str(max_position))
	_expect(max_uv < 0.045, name + " UVs differ by " + str(max_uv))
	_expect(normal_agreement > 0.999, name + " normal agreement " + str(normal_agreement))
	_expect(colours_match, name + " terrain palette and alpha")


func _lifecycle(data: Dictionary, source: Node3D) -> void:
	var stream := ContinentChunkStream.new()
	root.add_child(stream)
	stream.territory = WorldManifest.load_file(TERRITORY + "world.json")
	var backdrop := Backdrop.new()
	stream._backdrop = backdrop
	var entry := {"id": "08_09", "path": CHUNK + "world.json",
		"bounds": {"min": [-8, 0, -8], "max": [8, 8, 8]}}
	stream.entries.append(entry)
	for i in 40:
		var x := 32 + 4 * i
		stream.entries.append({"id": "candidate_%d" % i,
			"bounds": {"min": [x, 0, 0], "max": [x + 4, 0, 4]}})
	stream.cells.other = {"root": source, "entry": entry}
	stream.preload_distance = 512
	backdrop._select(stream)
	_expect(backdrop._queue.size() == Backdrop.MAX_CELLS and backdrop._queue.front() == entry.id,
		"queue is bounded and nearest first")
	stream.entries.resize(1)
	backdrop.update(stream, false)
	_expect(backdrop._task >= 0, "the read was dispatched")
	var deadline := Time.get_ticks_msec() + 5000
	while backdrop._task >= 0 and Time.get_ticks_msec() < deadline:
		await process_frame
		backdrop.update(stream, false)
	_expect(backdrop.bytes > 0 and backdrop.bytes <= Backdrop.RESERVE, "resident cost within reserve")
	_expect(stream.get_child_count() == 2, "only terrain and water were added")
	var original := source.find_child("Terrain_" + SUFFIX, true, false) as MeshInstance3D
	for child: Node in stream.get_children():
		_expect(child is MeshInstance3D, "no collision or scenery node was instantiated")
		var mesh := child as MeshInstance3D
		if mesh == null:
			continue
		_expect(mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no distant shadows")
		_expect(mesh.material_override != null, "resident material bound")
		_expect(mesh.position.is_equal_approx((original.get_parent() as Node3D).position), "territory frame")
	# An almanac arriving after the initial load must reach the distant
	# meshes without waiting for movement or the next cell activation.
	var water: Material = backdrop._materials.water
	Backdrop.Seasons.set_season({"index": 0})
	backdrop.update(stream, false)
	var winter := backdrop._materials.terrain as ShaderMaterial
	_expect(winter != null and winter.get_shader_parameter(&"rl_snow_line") == Backdrop.Seasons.ISLAND_SNOW_LINE
		and winter.get_shader_parameter(&"rl_season") == 0.0, "snow continues into the distant terrain")
	_expect(water == backdrop._materials.water, "the calendar preserves the sea")
	Backdrop.Seasons.set_season({"index": 1})
	_expect(winter != null and winter.get_shader_parameter(&"rl_season") == 1.0,
		"spring reaches the backdrop without rebuilding it")
	Backdrop.Seasons.set_season({})
	# Exercise the real terrain-first queue, asynchronous model handoff
	# and a live quality change with no cell changes.
	if DisplayServer.get_name() != "headless":
		OS.set_environment("ELORIA_LOOK_QUALITY", "high")
		backdrop.configure("hearthcroft", {})
		deadline = Time.get_ticks_msec() + 5000
		var scenery := backdrop._scenery
		while scenery != null and scenery.batches < 2 and Time.get_ticks_msec() < deadline:
			backdrop.update(stream, false)
			await process_frame
		_expect(scenery != null and scenery.batches == 2, "worker adds both visible stands")
		OS.set_environment("ELORIA_LOOK_QUALITY", "medium")
		_expect(backdrop.sync_quality() and backdrop._scenery == null, "quality downgrade while standing still")
		await process_frame
		await process_frame
		_expect(stream.get_child_count() == 2 and backdrop.bytes > 0, "demotion keeps terrain and water")
		OS.unset_environment("ELORIA_LOOK_QUALITY")
	for i in 36:
		backdrop._attach(stream, "test_%d" % i, data)
	_expect(backdrop.bytes <= Backdrop.RESERVE and backdrop._drawn.size() < 37, "memory limit stops additions")
	stream.cells[entry.id] = stream.cells.other
	backdrop._select(stream)
	_expect(backdrop.bytes == 0 and backdrop._drawn.is_empty(), "resident cell takes priority")
	await process_frame
	await process_frame
	_expect(stream.get_child_count() == 0, "obsolete meshes released")
	stream.cells.erase(entry.id)
	stream.revision += 1
	backdrop.update(stream, false)
	_expect(backdrop._task >= 0, "missing surface readmitted")
	stream.free()
	_expect(Backdrop.orphans_pending() == 1, "exit detached the pending read")
	deadline = Time.get_ticks_msec() + 5000
	while ContinentChunkStream.reap_orphans() > 0 and Time.get_ticks_msec() < deadline:
		await process_frame
	_expect(Backdrop.orphans_pending() == 0, "worker completion reaped after exit")


func _check_horizon() -> void:
	var coast := Backdrop.Relief.new()
	_expect(coast.build(), "decode the continental relief")
	if coast.mesh == null:
		coast.free()
		return
	var surface := coast.mesh as PlaneMesh
	_expect(surface != null and surface.size.x >= 2.0 * (Backdrop.Relief.reach() + 100.0)
		and is_equal_approx(surface.size.x / (surface.subdivide_width + 1), 10.0),
		"the plane covers the view on the 10 m lattice")
	_expect(coast.layers == 2 and coast.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		and coast.get_child_count() == 0, "play camera only, no physics or shadow casters")
	var material := coast.material_override as ShaderMaterial
	_expect(material.render_priority < 0 and material.get_shader_parameter(&"reach") == Backdrop.Relief.reach(),
		"mist gives way to the sky behind transparent shores")
	var field := material.get_shader_parameter(&"relief") as Texture2D
	_expect(field != null and field.get_size() == Vector2(Backdrop.Relief.SIZE), "relief atlas shape")
	var sea := ShaderMaterial.new()
	sea.shader = preload("res://src/world/continent_water.gdshader")
	sea.set_shader_parameter(&"wave_texture", field)
	sea.set_shader_parameter(&"look_sea_bed", field)
	sea.set_shader_parameter(&"look_bed_bounds", Vector4(811, 7565, .001, .002))
	sea.set_shader_parameter(&"look_decode_albedo", true)
	coast.bind_sea(sea)
	_expect(material.get_shader_parameter(&"has_sea") == true
		and material.get_shader_parameter(&"look_decode_albedo") == true
		and material.get_shader_parameter(&"look_bed_bounds") == Vector4(811, 7565, .001, .002)
		and material.get_shader_parameter(&"look_sea_bed") == field
		and material.get_shader_parameter(&"wave_texture") == field,
		"beyond the dock, reuse the water, bed and colour settings of the resident island")
	coast.bind_sea(null)
	_expect(material.get_shader_parameter(&"has_sea") == false
		and material.get_shader_parameter(&"look_sea_bed") == null
		and material.get_shader_parameter(&"wave_texture") == null,
		"a dry arrival releases all references to the last sea")
	coast.align_to(Vector3(245, 170, 54), Vector3(-614, 0, -7171))
	var snapped: Vector2 = material.get_shader_parameter(&"centre")
	_expect(snapped == Vector2(861, 7221) and coast.position == Vector3(247, 0, 50),
		"the whole grid lands on the actual continent samples")
	coast.align_to(Vector3(-268, 170, -132), Vector3(-1127, 0, -7357))
	_expect(material.get_shader_parameter(&"centre") == snapped and coast.position == Vector3(-266, 0, -136),
		"crossing into Landfall rebases the same centre")
	coast.free()

	var stream := ContinentChunkStream.new()
	root.add_child(stream)
	var backdrop := Backdrop.new()
	stream._backdrop = backdrop
	backdrop._horizon(stream, false)
	_expect(stream.get_child_count() == 0, "no second horizon on a neighbouring preview")
	backdrop._horizon(stream, true)
	backdrop._horizon(stream, true)
	_expect(stream.get_child_count() == int(Backdrop.Relief.enabled()), "only one horizon on a playable map")
	stream.set_physics_mode(false, true)
	await process_frame
	_expect(stream.get_child_count() == 0, "demoted islands relinquish their horizon")
	stream.set_physics_mode(true, false)
	backdrop._horizon(stream, true)
	stream.pause_streaming()
	await process_frame
	_expect(stream.get_child_count() == 0, "a parked island releases the horizon")
	stream.free()


func _check_contract() -> void:
	var file := FileAccess.open(CHUNK + "world.glb", FileAccess.READ)
	var accessor := {"count": 2, "componentType": 5123, "bufferView": 0, "type": "SCALAR"}
	var view := {"byteLength": 4, "buffer": 0}
	var doc := {"bufferViews": [view], "accessors": [accessor]}
	var probe := func() -> bool:
		return Reader._attribute(file, 0, doc, 0, "SCALAR", 5123, 2).is_empty()
	_expect(not probe.call(), "valid contiguous view")
	accessor.byteOffset = 2
	_expect(probe.call(), "reject reading past the view")
	accessor.byteOffset = 0
	accessor.count = 1.5
	_expect(probe.call(), "reject fractional attribute counts")
	accessor.count = 2
	accessor.normalized = true
	_expect(probe.call(), "reject normalized indices")
	accessor.normalized = false
	view.byteOffset = file.get_length() - 2
	_expect(probe.call(), "reject reading past the BIN chunk")
	file.close()


func _run() -> void:
	_check_contract()
	await _check_horizon()
	Quantization.ensure_registered()
	var data := Reader.read(CHUNK + "world.glb", SUFFIX)
	_expect(Reader.read(CHUNK + "world.glb", "other_cell").is_empty(), "unrelated surfaces skipped")
	_expect(Reader.read(CHUNK + "world.json", SUFFIX).is_empty(), "non-GLB input skipped")
	_expect(data.has("terrain") and data.has("water"), "both reference surfaces decoded")
	var loader := WorldLoader.prepare_detached(CHUNK + "world.json", false)
	_expect(loader.world_root != null, "reference island chunk loaded")
	if loader.world_root != null and failures == 0:
		for key: String in ["terrain", "water"]:
			var label := ("Terrain_" if key == "terrain" else "Water_") + SUFFIX
			var mesh := loader.world_root.find_child(label, true, false) as MeshInstance3D
			_check_surface(data[key], mesh, key == "terrain")
		await _lifecycle(data, loader.world_root)
	if loader.world_root != null and loader.world_root.get_parent() == null:
		loader.world_root.free()
	loader.free()
	await process_frame
	print("Island backdrop failures ", failures)
	quit(1 if failures else 0)
