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
	backdrop.update(stream)
	_expect(backdrop._task >= 0, "the read was dispatched")
	var deadline := Time.get_ticks_msec() + 5000
	while backdrop._task >= 0 and Time.get_ticks_msec() < deadline:
		await process_frame
		backdrop.update(stream)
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
	backdrop.update(stream)
	_expect(backdrop._task >= 0, "missing surface readmitted")
	stream.free()
	_expect(Backdrop.orphans_pending() == 1, "exit detached the pending read")
	deadline = Time.get_ticks_msec() + 5000
	while ContinentChunkStream.reap_orphans() > 0 and Time.get_ticks_msec() < deadline:
		await process_frame
	_expect(Backdrop.orphans_pending() == 0, "worker completion reaped after exit")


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
