extends RefCounted
## Distant copies of actual tall island props. In a nonresident cell,
## repeated trees use one draw per species. Reuse a reduced mesh across
## cells but never pin a resident model, its materials or its textures.

const Archive := preload("res://src/world/island_scenery_archive.gd")
const Retired := preload("res://src/actors/archived_model_policy.gd")
# Includes room for the directory and one worker handoff. Textures,
# geometry, transforms and node overhead are charged before attaching.
const LIMIT := 13 * 1024 * 1024
const RESERVE := LIMIT + Archive.MAX_CELL + 1024 * 1024
const MAX_TRIANGLES := 540000
const MAX_BATCHES := 148
const UPLOAD_USEC := 950

var archive := Archive.new()
var bytes := 0
var triangles := 0
var batches := 0
var _cells := {}
var _models := {}
# Keep costs, never geometry, for groups which lost their places. As we
# travel, a nearer stand can replace a more distant one within the caps.
var _distance := {}
var _costs := {}
var _targets := {}
var _current := ""
var _pending := []


static func enabled() -> bool:
	return LookProfile.enabled() and LookProfile.quality() == LookProfile.Quality.HIGH \
		and DisplayServer.get_name() != "headless" and not OS.has_feature("web")


func cached() -> Array:
	return _models.keys()


func prioritize(distances: Dictionary) -> void:
	_distance = distances
	_plan()


func _plan() -> void:
	# Give existing stands 16 m of hysteresis. Only changes in range,
	# residency and the discovery of a cell's costs run this selection.
	var rank := {}
	for identity: String in _costs:
		var held: bool = not _cells[identity].is_empty()
		rank[identity] = float(_distance.get(identity, 0.0)) - (16.0 if held else 0.0)
	var order := rank.keys()
	order.sort_custom(func(a: String, b: String) -> bool:
		return a < b if rank[a] == rank[b] else rank[a] < rank[b])
	_targets.clear()
	var unique := {}
	var memory := 0
	var faces := 0
	var draws := 0
	for identity: String in order:
		var keep := {}
		for group: Dictionary in _costs[identity]:
			var cost := int(group.batch) + (0 if unique.has(group.key) else int(group.model))
			if draws >= MAX_BATCHES or memory + cost > LIMIT or faces + int(group.faces) > MAX_TRIANGLES:
				continue
			unique[group.key] = true
			keep[group.key] = true
			memory += cost
			faces += int(group.faces)
			draws += 1
		_targets[identity] = keep
		for key: String in _cells[identity].keys():
			if not keep.has(key):
				_release(identity, key)


func next(wanted: Dictionary, ground: Dictionary) -> String:
	if not _pending.is_empty():
		return ""
	for identity: String in wanted:
		if ground.has(identity) and (not _cells.has(identity) or _targets[identity].size() > _cells[identity].size()):
			return identity
	return ""


func accept(identity: String, groups: Array) -> void:
	var costs := []
	for data: Dictionary in groups:
		if Retired.is_retired_prototype(data.key):
			continue
		# If a model was shared at dispatch but has since left, request
		# this cell again with the new cache contents.
		var model: Dictionary = _models.get(data.key, data)
		if not model.has("triangles"):
			return
		var count: int = data.poses.size() >> 2
		costs.append({"key": data.key, "batch": 4096 + 128 * count,
			"model": model.bytes, "faces": count * int(model.triangles)})
	if not _cells.has(identity):
		_cells[identity] = {}
	_costs[identity] = costs
	_plan()
	_current = identity
	_pending = []
	for data: Dictionary in groups:
		if _targets[identity].has(data.key) and not _cells[identity].has(data.key):
			_pending.append(data)
	_pending.reverse()


func upload(stream: ContinentChunkStream) -> void:
	if _pending.is_empty():
		return
	var deadline := Time.get_ticks_usec() + UPLOAD_USEC
	for step in 4:
		_add(stream, _pending.pop_back())
		if _pending.is_empty() or Time.get_ticks_usec() >= deadline:
			break


static func _mesh(data: Dictionary) -> ArrayMesh:
	var image := Image.create_from_data(data.width, data.height, true, Image.FORMAT_RGB8, data.rgb)
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(image)
	material.roughness = 1.0
	material.metallic_specular = 0.0
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data.arrays)
	mesh.surface_set_material(0, material)
	return mesh


func _add(stream: ContinentChunkStream, data: Dictionary) -> void:
	var key: String = data.key
	if not _targets[_current].has(key) or batches >= MAX_BATCHES:
		return
	var poses: PackedVector3Array = data.poses
	var count := poses.size() >> 2
	var model: Dictionary = _models.get(key, {})
	# The last sharer could have gone away during the worker read.
	if model.is_empty() and not data.has("arrays"):
		return
	var cost := 4096 + 128 * count
	var extra := int(data.bytes) if model.is_empty() else 0
	var faces := count * int((data if model.is_empty() else model).triangles)
	if bytes + cost + extra > LIMIT or triangles + faces > MAX_TRIANGLES:
		return
	if model.is_empty():
		model = {"mesh": _mesh(data), "bytes": extra, "users": 0, "triangles": data.triangles}
		_models[key] = model
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = model.mesh
	multi.instance_count = count
	for i in count:
		var j := i * 4
		var basis := Basis(poses[j], poses[j + 1], poses[j + 2])
		multi.set_instance_transform(i, Transform3D(basis, poses[j + 3]))
	# Poses are already relative to the territory, unlike the continental
	# vertices used by the ground and sea. No second translation.
	var node := MultiMeshInstance3D.new()
	node.name = "Distant_scenery_" + _current + "_" + key.left(12)
	node.multimesh = multi
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	node.layers = 2
	stream.add_child(node)
	model.users += 1
	_cells[_current][key] = {"node": node, "bytes": cost, "faces": faces}
	bytes += cost + extra
	triangles += faces
	batches += 1


func _release(identity: String, key: String) -> void:
	var group: Dictionary = _cells[identity][key]
	var model: Dictionary = _models[key]
	model.users -= 1
	if model.users == 0:
		bytes -= int(model.bytes)
		_models.erase(key)
	bytes -= int(group.bytes)
	triangles -= int(group.faces)
	batches -= 1
	group.node.visible = false
	group.node.queue_free()
	_cells[identity].erase(key)


func remove(identity: String) -> void:
	if not _cells.has(identity):
		return
	if identity == _current:
		_pending.clear()
		_current = ""
	for key: String in _cells[identity].keys():
		_release(identity, key)
	_cells.erase(identity)
	_targets.erase(identity)
	_costs.erase(identity)


func clear() -> void:
	for identity: String in _cells.keys():
		remove(identity)
