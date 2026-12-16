extends SceneTree
## Validate a forest, a busy town and their handoff to full-detail cells.

const Backdrop := preload("res://src/world/island_backdrop.gd")
const Scenery := preload("res://src/world/island_scenery.gd")
const Archive := preload("res://src/world/island_scenery_archive.gd")
const ISLES := "res://../eloria-assets/maps/continent-v2/"
var failures := 0


func _init() -> void:
	call_deferred("_run")


func _expect(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)


func _path(island: String, cell: String) -> String:
	return ISLES + island + "/client/chunks/" + cell + "/world.glb"


func _check_data() -> void:
	var archive := Archive.new()
	_expect(archive.read(_path("landfall", "09_11"), "landfall_10_11", []).is_empty(),
		"a changed GLB must not reuse the old layout")
	_expect(archive.read("", "absent", []).is_empty(), "a cell without tall props is empty")
	var source := _path("pinebrow", "09_06")
	var trees := archive.read(source, "pinebrow_09_06", [])
	_expect(not trees.is_empty(), "the forest road has distant trees")
	var keys := []
	for group: Dictionary in trees:
		keys.append(group.key)
		_expect(group.arrays[Mesh.ARRAY_INDEX].size() == group.triangles * 3,
			"the mesh cost agrees with its index array")
		_expect(group.width <= 256 and group.height <= 256 and group.rgb.size() > group.width * group.height * 3,
			"only the small mip chain is stored")
	var cached := archive.read(source, "pinebrow_09_06", keys)
	_expect(cached.size() == trees.size(), "cached models still get new transforms")
	for group: Dictionary in cached:
		_expect(not group.has("arrays") and not group.has("rgb"), "no second read for a live model")
	var raw := PackedByteArray()
	raw.resize(16)
	raw.encode_u32(0, 3)
	raw.encode_u32(4, 3)
	raw.encode_u32(8, 1)
	raw.encode_u32(12, 1)
	_expect(Archive._model(raw).is_empty(), "truncated model")
	raw.resize(16 + 32 * 3 + 4 * 3 + 3)
	raw.encode_u32(16 + 32 * 3, 3)
	_expect(Archive._model(raw).is_empty(), "index outside of vertex array")
	raw.encode_u32(16 + 32 * 3, 0)
	raw.encode_float(16, NAN)
	_expect(Archive._model(raw).is_empty(), "non-finite attribute")
	_expect(not Archive._entry(["a".repeat(64), 4, 9.5], 3, 20, 20), "fractional record size")
	_expect(not Archive._entry(["b".repeat(64), 12, 12], 3, 20, 20), "out of bounds record")


func _cluster() -> void:
	var stream := ContinentChunkStream.new()
	root.add_child(stream)
	var scenery := Scenery.new()
	var first := "10_11"
	var next_door := "09_11"
	var copies := 0
	var surfaces := 0
	for cell in [first, next_door]:
		var data := scenery.archive.read(_path("landfall", cell), "landfall_" + cell, scenery.cached())
		_expect(not data.is_empty(), "the town cell has placements")
		surfaces += data.size()
		for group: Dictionary in data:
			copies += group.poses.size() >> 2
		scenery.accept(cell, data)
		for frame in 100:
			if scenery._pending.is_empty():
				break
			scenery.upload(stream)
	_expect(scenery._pending.is_empty(), "bounded uploads finish")
	_expect(scenery.batches > 0 and scenery.batches <= surfaces and surfaces < copies, "shared props are batched")
	_expect(scenery.bytes > 0 and scenery.bytes <= Scenery.LIMIT and scenery.triangles <= Scenery.MAX_TRIANGLES,
		"the busy town stays within both limits")
	var shared := false
	for model: Dictionary in scenery._models.values():
		shared = shared or model.users > 1
	_expect(shared, "two town cells share at least one mesh")
	for child: Node in stream.get_children():
		var node := child as MultiMeshInstance3D
		_expect(node != null and node.transform == Transform3D.IDENTITY and node.layers == 2,
			"visible only to the play camera, no continental offset")
		if node != null:
			_expect(node.multimesh.instance_count > 0 and node.get_child_count() == 0 and
				node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no collisions or shadows")
	scenery.remove(first)
	_expect(scenery.batches > 0 and scenery.bytes > 0, "a neighbour can retain its shared art")
	scenery.clear()
	_expect(scenery.cached().is_empty() and scenery.triangles == 0 and scenery.bytes == 0 and scenery.batches == 0,
		"the last removal releases every reference and charge")
	await process_frame
	_expect(stream.get_child_count() == 0, "the resident cells inherit no view copies")
	stream.free()


func _priority() -> void:
	var stream := ContinentChunkStream.new()
	root.add_child(stream)
	var scenery := Scenery.new()
	var groups := scenery.archive.read(_path("pinebrow", "09_06"), "pinebrow_09_06", [])
	if groups.is_empty():
		stream.free()
		return
	# Use one real mesh. Inflate its charged cost so the budget fits
	# exactly one of the two stands without drawing half a million faces.
	var stand: Dictionary = groups.front()
	stand.poses = stand.poses.slice(0, 4)
	stand.triangles = Scenery.MAX_TRIANGLES / 2 + 1
	var distances := {"east": 120.0, "west": 185.0}
	scenery.prioritize(distances)
	scenery.accept("east", [stand])
	scenery.upload(stream)
	scenery.accept("west", [stand])
	scenery.upload(stream)
	_expect(scenery.batches == 1 and scenery._cells.east.has(stand.key), "pressure favours nearer trees")
	_expect(scenery.next(distances, distances) == "", "no repeated read of the losing group")
	scenery.prioritize({"east": 161.0, "west": 157.0})
	_expect(scenery.next(distances, distances) == "", "small turns keep existing trees")
	scenery.prioritize({"east": 201.0, "west": 105.0})
	_expect(scenery.next(distances, distances) == "west" and scenery.bytes == 0,
		"moving across town releases far stands and reconsiders skipped ones")
	# The final user of the model disappeared while this read was pending.
	scenery.accept("west", [{"key": stand.key, "poses": stand.poses}])
	_expect(scenery.next(distances, distances) == "west", "a late cache miss is retried")
	scenery.accept("west", [stand])
	scenery.upload(stream)
	_expect(scenery.batches == 1 and scenery._cells.west.has(stand.key), "new near stand is visible")
	scenery.clear()
	_expect(scenery._costs.is_empty() and scenery.bytes == 0, "release includes deferred costs")
	await process_frame
	stream.free()


func _quality() -> void:
	var backdrop := Backdrop.new()
	var fields := {}
	OS.set_environment("ELORIA_LOOK_QUALITY", "high")
	backdrop.configure("pinebrow", fields)
	var available := Scenery.enabled()
	_expect(fields["backdrop:pinebrow"] == Backdrop.RESERVE + (Scenery.RESERVE if available else 0),
		"the shared budget includes the selected tier")
	OS.set_environment("ELORIA_LOOK_QUALITY", "low")
	backdrop.sync_quality()
	_expect(backdrop._scenery == null and fields["backdrop:pinebrow"] == Backdrop.RESERVE,
		"lowering quality releases the scenery and reserve")
	OS.unset_environment("ELORIA_LOOK_QUALITY")


func _run() -> void:
	_check_data()
	await _cluster()
	await _priority()
	_quality()
	print("Island scenery failures ", failures)
	quit(1 if failures else 0)
