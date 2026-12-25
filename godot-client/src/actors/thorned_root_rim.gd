extends RefCounted
## Fit the thin, edge-on sprigs to the timber. Four chips are completely
## detached. They and only they drop out of the rendered index buffers.
const Islands := preload("res://src/actors/mesh_islands.gd")
const Lods := preload("res://src/actors/mesh_lods.gd")
const Rest := preload("res://src/actors/mesh_rest_coordinates.gd")
static var _source_id := 0
static var _rim: ArrayMesh


static func clear() -> void:
	_rim = null
	_source_id = 0


static func fitted(mesh: Mesh) -> Mesh:
	if mesh == _rim or not mesh is ArrayMesh:
		return mesh
	if _source_id == mesh.get_instance_id():
		return _rim
	# Only the current painted shield. Leave other surfaces (including
	# its grip), replacement artwork and animated props alone.
	if mesh.get_surface_count() != 1 or mesh.get_blend_shape_count() != 0 \
			or mesh.surface_get_array_len(0) != 1839 or mesh.surface_get_array_index_len(0) != 3801:
		return mesh
	var arrays := mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var keys := Islands.labels(points, indices)
	var pieces := {}
	for i in points.size():
		if not pieces.has(keys[i]):
			pieces[keys[i]] = []
		pieces[keys[i]].append(i)
	var map := PackedInt32Array()
	map.resize(points.size())
	for i in points.size():
		map[i] = i
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
	for key: int in pieces:
		var group: Array = pieces[key]
		var box := AABB(points[key], Vector3.ZERO)
		var base := points[key]
		var tip := base
		for i: int in group:
			var p := points[i]
			box = box.expand(p)
			if p.length_squared() < base.length_squared(): base = p
			if p.length_squared() > tip.length_squared(): tip = p
		# The raised carvings and bosses are much deeper than the thorns.
		if box.size.z > .007 or box.size.length() > .057:
			continue
		if box.size.length() < .012:
			for i: int in group: map[i] = -1
		else:
			_turn_out(group, box, base, tip, points, normals, tangents)
	arrays[Mesh.ARRAY_INDEX] = Lods.remap({0: indices}, map)[0]
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	var result := ArrayMesh.new()
	result.resource_name = mesh.resource_name
	Lods.add_surface(result, Mesh.PRIMITIVE_TRIANGLES, arrays, [],
		Lods.remap(Lods.read(mesh, 0), map), Rest.surface_flags(mesh.surface_get_format(0)))
	result.surface_set_material(0, mesh.surface_get_material(0))
	result.surface_set_name(0, mesh.surface_get_name(0))
	_rim = result
	_source_id = mesh.get_instance_id()
	return _rim


static func _turn_out(group: Array, box: AABB, base: Vector3, tip: Vector3,
		points: PackedVector3Array, normals: PackedVector3Array, tangents: PackedFloat32Array) -> void:
	var centre := box.get_center()
	var axis := Vector3(tip.x - base.x, tip.y - base.y, 0).normalized()
	var span := (tip - base).dot(axis)
	if span < .002: return
	# Face the painted edge outward on either side of the oval.
	# The split sprigs have their painted side reversed.
	var fork := box.size.y > .017 and box.size.x > .022
	var twist := Basis(axis, signf(axis.x) * (-.96 if fork else .94))
	var root := centre - Vector3(centre.x, centre.y * .4, 0).normalized() * .0089
	for i: int in group:
		var p := points[i] - centre
		var depth := 3.65 - 3.22 * (points[i] - base).dot(axis) / span
		var stretch := Basis.from_scale(Vector3(1.27, 1.22, maxf(1.0, depth)))
		points[i] = root + twist * (stretch * p)
		# Include the taper in the derivative for the painted normals.
		if depth > 1.0:
			stretch.x.z -= p.z * 3.22 * axis.x / span
			stretch.y.z -= p.z * 3.22 * axis.y / span
		stretch = twist * stretch
		normals[i] = (stretch.inverse().transposed() * normals[i]).normalized()
		if not tangents.is_empty():
			var j := i * 4
			var t := Vector3(tangents[j], tangents[j + 1], tangents[j + 2])
			t = (stretch * t).normalized()
			for a in 3:
				tangents[j + a] = t[a]
