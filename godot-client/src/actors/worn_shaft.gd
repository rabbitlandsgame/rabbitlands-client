extends RefCounted
## Offsets measured in the animated calf's local frame, carried by the same
## skin as the imported boot or trouser leg. See fit_worn_shafts.py.
const LODS := preload("res://src/actors/mesh_lods.gd")
const FORMAT := preload("res://src/actors/mesh_rest_coordinates.gd")
const TABLE := "res://data/actors/worn_shafts.json"
const AXIS := &"worn_shaft"
const SAMPLES := 31
const START := .080
const STEP := .015
static var _fits := {}


static func clear() -> void:
	_fits.clear()


static func entry(path: String, sex: String, part: int, visual: int) -> Dictionary:
	if path.get_base_dir().get_file() != "human_" + sex:
		return {}
	if _fits.is_empty() and FileAccess.file_exists(TABLE):
		_fits = JSON.parse_string(FileAccess.get_file_as_string(TABLE))
	var row: Dictionary = _fits.get("%s_%d_%d" % [sex, part, visual], {})
	if row.get("file", "") != path.get_file():
		return {}
	return row


## Return the section's translation in the horizontal plane. Cuffs use the
## same curve to carry a tucked hem with the opening of the actual boot.
static func shift(axis: PackedVector2Array, x: float, y: float) -> Vector2:
	if axis.is_empty() or y <= START or y >= START + (SAMPLES - 1) * STEP:
		return Vector2.ZERO
	var h := (y - START) / STEP
	var i := mini(floori(h), SAMPLES - 2)
	var left := axis[i].lerp(axis[i + 1], h - i)
	var right := axis[i + SAMPLES].lerp(axis[i + SAMPLES + 1], h - i)
	return right.lerp(left, smoothstep(-.030, .030, x))


static func _basis(axis: PackedVector2Array, x: float, y: float) -> Basis:
	var h := (y - START) / STEP
	var i := mini(floori(h), SAMPLES - 2)
	var j := i + SAMPLES
	var t := clampf(x / .060 + .5, 0.0, 1.0)
	var separation := (axis[i] - axis[j]).lerp(axis[i + 1] - axis[j + 1], h - i)
	var dx := separation * (100.0 * t * (1.0 - t))
	var dy := (axis[j + 1] - axis[j]).lerp(axis[i + 1] - axis[i], t * t * (3.0 - 2.0 * t)) / STEP
	return Basis(Vector3(1.0 + dx.x, 0, dx.y), Vector3(dy.x, 1, dy.y), Vector3.BACK)


static func fit(source: Mesh, row: Dictionary) -> Mesh:
	if source.get_blend_shape_count() or source.surface_get_primitive_type(0) != Mesh.PRIMITIVE_TRIANGLES:
		return source
	var arrays := source.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if points.size() != int(row.vertices) or arrays[Mesh.ARRAY_BONES] == null \
			or arrays[Mesh.ARRAY_NORMAL] == null or row.axes.size() != 4 * SAMPLES:
		return source
	var axis := PackedVector2Array()
	for i in range(0, row.axes.size(), 2):
		var d := Vector2(row.axes[i], row.axes[i + 1]) * .0001
		if d.length_squared() > .0135 * .0135:
			return source
		axis.append(d)
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var tangents := PackedFloat32Array()
	if arrays[Mesh.ARRAY_TANGENT] != null:
		tangents = arrays[Mesh.ARRAY_TANGENT]
	for i in points.size():
		var p := points[i]
		if p.y <= START or p.y >= START + (SAMPLES - 1) * STEP:
			continue
		var delta := shift(axis, p.x, p.y)
		var jacobian := _basis(axis, p.x, p.y)
		points[i] += Vector3(delta.x, 0, delta.y)
		normals[i] = (jacobian.inverse().transposed() * normals[i]).normalized()
		if tangents.size() == points.size() * 4:
			var tangent := Vector3(tangents[4*i], tangents[4*i+1], tangents[4*i+2])
			tangent = (jacobian * tangent).normalized()
			for k in 3:
				tangents[4*i+k] = tangent[k]
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	if not tangents.is_empty():
		arrays[Mesh.ARRAY_TANGENT] = tangents
	var result := ArrayMesh.new()
	result.resource_name = source.resource_name
	LODS.add_surface(result, Mesh.PRIMITIVE_TRIANGLES, arrays, [], LODS.read(source, 0),
		FORMAT.surface_flags(source.surface_get_format(0)))
	result.surface_set_name(0, source.surface_get_name(0))
	result.surface_set_material(0, source.surface_get_material(0))
	result.set_meta(AXIS, axis)
	return result
