extends SceneTree
## Fit named single-surface actors beside a fresh instance of the same GLB.
const Story := preload("res://src/actors/npc_story_costumes.gd")
var failures := 0
var checks := 0
var triangles := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures <= 10:
			push_error(message)


func _body(model: Node3D) -> MeshInstance3D:
	for obj in model.find_children("*", "MeshInstance3D", true, false):
		var item := obj as MeshInstance3D
		if item.skin != null:
			return item
	return null


func _mesh(source: ArrayMesh, mesh: ArrayMesh, label: String) -> void:
	var base := source.surface_get_arrays(0)
	var fit := mesh.surface_get_arrays(0)
	for channel in [Mesh.ARRAY_TEX_UV, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS, Mesh.ARRAY_INDEX]:
		_check(fit[channel] == base[channel], label + " original channel " + str(channel))
	_check(Story.LODS.read(mesh, 0) == Story.LODS.read(source, 0), label + " LOD chains")
	var positions: PackedVector3Array = base[Mesh.ARRAY_VERTEX]
	var vertices: PackedVector3Array = fit[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = fit[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = fit[Mesh.ARRAY_INDEX]
	_check(vertices.size() == positions.size() and fit[Mesh.ARRAY_COLOR].size() == vertices.size(),
		label + " vertex layout")
	var seams := {}
	for i in vertices.size():
		_check(vertices[i].is_finite() and normals[i].is_normalized(), label + " finite shaded vertex")
		_check(seams.get(positions[i], vertices[i]) == vertices[i], label + " joined UV seams")
		seams[positions[i]] = vertices[i]
	for i in range(0, indices.size(), 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		var n := (positions[b] - positions[a]).cross(positions[c] - positions[a])
		if n.length_squared() < 1e-18:
			continue
		var m := (vertices[b] - vertices[a]).cross(vertices[c] - vertices[a])
		_check(n.dot(m) > 0.0, label + " triangle " + str(i / 3))
		triangles += 1


func _group(path: String, type: int, roles: Array) -> void:
	var ordinary := GlbSceneCache.instantiate(path)
	var shared := _body(ordinary)
	var source := shared.mesh as ArrayMesh
	var material := shared.get_active_material(0) as StandardMaterial3D
	var vertex_hashes := {}
	var colours := {}
	for label: String in roles:
		var dto := {"kind": 2, "actor_type": type, "name": label}
		var root_model := GlbSceneCache.instantiate(path)
		var node := _body(root_model)
		var skin := node.skin
		Story.apply(dto, path, root_model)
		var mesh := node.mesh as ArrayMesh
		var finish := node.get_active_material(0) as StandardMaterial3D
		_check(mesh != source and node.skin == skin, label + " fitted on original rig")
		_check(finish.vertex_color_use_as_albedo and finish.albedo_texture == material.albedo_texture
			and finish.normal_texture == material.normal_texture, label + " keeps imported textures")
		if mesh != source:
			_mesh(source, mesh, label)
			var fit := mesh.surface_get_arrays(0)
			vertex_hashes[hash(fit[Mesh.ARRAY_VERTEX])] = true
			colours[hash(fit[Mesh.ARRAY_COLOR])] = true
		root_model.free()
		var repeat := GlbSceneCache.instantiate(path)
		Story.apply(dto, path, repeat)
		_check(_body(repeat).mesh == mesh, label + " shares its own cache")
		repeat.free()
		dto.kind = 3
		Story.apply(dto, path, ordinary)
		_check(shared.mesh == source, label + " combat creature untouched")
	_check(vertex_hashes.size() == roles.size() and colours.size() == roles.size(), "distinct " + path)
	Story.apply({"kind": 2, "actor_type": type, "name": "Unlisted"}, path, ordinary)
	_check(shared.mesh == source and shared.get_active_material(0) == material and
		not material.vertex_color_use_as_albedo, "shared source is pristine")
	ordinary.free()


func _run() -> void:
	_group(Story.GOBLIN, 624, ["Goblin guard", "Goblin abductor", "Goblin raider"])
	_group(Story.RABBIT, 685, ["Button"])
	Story.clear()
	GlbSceneCache.clear()
	print("Story costumes: %d triangles, %d checks, %d failures" % [triangles, checks, failures])
	quit(1 if failures else 0)
