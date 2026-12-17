extends RefCounted
## Each Human cape shares the native materials, binds and motion player.
## The same point drives both sides of a trim seam, and the lining is an inward
## offset from that point. Mounted armor uses the seated garment directly.
## The shirt retains the original cloth driver and defensive clasp pivot.

const SLING := preload("res://src/actors/cape_quiver_fit.gd")
const PATH := "res://data/actors/cape_motion/human-fit.bin"
const MAGIC := "RLCAPE04"
const DRAW := &"Bow_Clearance"
const REACH := &"Reach_Clearance"
const CORRECTIONS := [DRAW, REACH]
const RELAXED := [&"idle", &"turn", &"combat_idle", &"walk", &"run",
	&"ranged_draw", &"ranged_hold", &"ranged_attack"]
const REFERENCE := &"cape_mounted_source"
const OUTFIT := &"cape_outfit"
const THICKNESS := 0.0034
const MAX_RECORD := 1024 * 1024
const CACHE_LIMIT := 32
const YOKE_CARRY := [0.0, 1.0, .68, .40]

static var _records: Dictionary = {}
static var _start := 0
static var _layouts: Dictionary = {}
static var _meshes: Dictionary = {}


static func clear() -> void:
	_records.clear()
	_layouts.clear()
	_meshes.clear()
	_start = 0


## On a deep bend the simulated waist can rise through the shoulder blades.
## Keep the yoke's first moving row on the back of the garment. Let the two
## lower rows carry progressively less of the correction. These distances
## are in the mesh's spine frame, independent of the actor's world scale.
static func yoke_offset(displacement: Vector3) -> Vector3:
	var excess := maxf(absf(displacement.x) - .075,
		maxf(displacement.y - .025, displacement.z - .095))
	if excess <= 0.0:
		return Vector3.ZERO
	var side := .092 * tanh(displacement.x / .092)
	var lift := .058 * tanh(displacement.y / .058)
	var forward := minf(displacement.z, .068 - .96 * lift - .47 * absf(side))
	var bounded := Vector3(side, lift, forward)
	return (bounded - displacement) * smoothstep(0.0, .065, excess)


## A shoulder pulling sideways or upward leaves less room to travel forward
## across the ribs. The center fold runs over the spine and has less slack.
## Keep the first free row behind the torso even when a bent leg pushes a
## chain toward the body. Do not constrain its backward swing.
static func forward_limit(shift: Vector3, chain: int) -> float:
	var room := .057 if chain == 1 else .086
	return minf(room - .91 * absf(shift.x) - .89 * maxf(shift.y, 0.0) - shift.z, 0.0)


static func mounted_source(mesh: Mesh) -> Mesh:
	return mesh.get_meta(REFERENCE, mesh) as Mesh if mesh != null else null


static func for_outfit(template: String, torso: int, source: Mesh, quiver := false) -> Mesh:
	if source == null or source.get_surface_count() != 3:
		return source
	if template not in ["luminous_male", "luminous_female"]:
		return source
	var name := "%s-%d" % [template.trim_prefix("luminous_"), torso]
	var fit := _cached("shirt" if torso == 0 else "armor", name, source, false, quiver)
	return fit if fit != null else source


static func for_rider(on_foot: Mesh) -> Mesh:
	if on_foot == null or not on_foot.has_meta(OUTFIT):
		return null
	var name := str(on_foot.get_meta(OUTFIT))
	var layout := "rider-shirt" if name.ends_with("-0") else "rider-armor"
	return _cached(layout, "rider-" + name, mounted_source(on_foot), true)


static func _cached(layout: String, name: String, source: Mesh, riding: bool, quiver := false) -> Mesh:
	var key := "%s/%d/%d" % [name, source.get_instance_id(), int(quiver)]
	if _meshes.has(key):
		return _meshes[key] as Mesh
	var mesh := _load_fit(layout, name, source, riding, quiver)
	if mesh == null:
		return null
	if not riding:
		mesh.set_meta(REFERENCE, source)
		mesh.set_meta(OUTFIT, name)
	if _meshes.size() >= CACHE_LIMIT:
		_meshes.erase(_meshes.keys()[0])
	_meshes[key] = mesh
	return mesh


static func _load_fit(layout: String, name: String, source: Mesh, riding: bool, quiver := false) -> ArrayMesh:
	# Decode one torso at a time. Missing or newer equipment keeps its normal
	# shared fit, including when the optional data has not arrived yet.
	if not FileAccess.file_exists(PATH):
		return null
	var file := FileAccess.open(PATH, FileAccess.READ)
	if file == null:
		return null
	if _records.is_empty():
		if file.get_buffer(MAGIC.length()).get_string_from_ascii() != MAGIC:
			return null
		var length := file.get_32()
		if length <= 0 or length > MAX_RECORD or file.get_position() + length > file.get_length():
			return null
		var index: Variant = bytes_to_var(file.get_buffer(length))
		if not index is Dictionary or not index.has("shirt") or not index.has("armor"):
			return null
		_records = index
		_start = file.get_position()
	if not _records.has(name):
		return null
	if not _layouts.has(layout):
		var shared := _read(file, layout)
		if not _valid_layout(shared):
			return null
		_layouts[layout] = shared
	var fit := _read(file, name, 5 if riding else 5 + CORRECTIONS.size() * 2)
	if fit.is_empty() or fit[0].size() != fit[1].size():
		return null
	var cut: Array = _layouts[layout]
	# Packed arrays pulled from an Array are shared. Never append a torso's
	# data into the common hem or the next outfit will inherit both fits.
	var points: PackedVector3Array = cut[0].duplicate()
	var normals: PackedVector3Array = cut[1].duplicate()
	points.append_array(fit[0])
	normals.append_array(fit[1])
	if points.is_empty() or points.size() != normals.size():
		return null
	# At rest the clasps sit close to the garment. An open draw and a
	# reach across the chest need different shoulder elevations. Reuse the
	# hem in both corrections and apply them on the GPU before skinning.
	var mesh := ArrayMesh.new()
	var poses: Array[PackedVector3Array] = []
	var directions: Array[PackedVector3Array] = []
	if not riding:
		mesh.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_NORMALIZED
		var start: int = cut[0].size()
		for k: int in CORRECTIONS.size():
			var index := 5 + 2 * k
			if not fit[index] is PackedVector3Array or not fit[index + 1] is PackedVector3Array:
				return null
			var lift: PackedVector3Array = fit[index]
			var turn: PackedVector3Array = fit[index + 1]
			if lift.size() != fit[0].size() or turn.size() != fit[1].size():
				return null
			var shifted := points.duplicate()
			var rotated := normals.duplicate()
			for j: int in lift.size():
				shifted[j + start] += lift[j]
				rotated[j + start] += turn[j]
			poses.append(shifted)
			directions.append(rotated)
			mesh.add_blend_shape(CORRECTIONS[k])
	if quiver:
		SLING.fit(name, points, normals)
		for k: int in poses.size():
			SLING.fit(name, poses[k], directions[k])
	for i: int in 3:
		if not fit[2 + i] is PackedFloat32Array:
			return null
		var layer: Array = cut[2 + i]
		var arrays := _shape(points, normals, layer[0])
		if arrays.is_empty():
			return null
		var weights: PackedFloat32Array = layer[4].duplicate()
		weights.append_array(fit[2 + i])
		if weights.size() != layer[3].size():
			return null
		arrays[Mesh.ARRAY_TEX_UV] = layer[1]
		arrays[Mesh.ARRAY_INDEX] = layer[2]
		var bones: PackedInt32Array = layer[3]
		if quiver:
			bones = bones.duplicate()
			SLING.anchor_skin(points, layer[0], bones, weights)
		arrays[Mesh.ARRAY_BONES] = bones
		arrays[Mesh.ARRAY_WEIGHTS] = weights
		var shapes: Array[Array] = []
		for k: int in poses.size():
			var pose := _shape(poses[k], directions[k], layer[0])
			if pose.is_empty():
				return null
			shapes.append(pose)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, shapes, {},
			Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
		mesh.surface_set_material(i, source.surface_get_material(i))
		mesh.surface_set_name(i, source.surface_get_name(i))
	return mesh


## Every outfit with the same cut uses the same triangles and joint order.
## Validate those buffers once, before sharing them across the whole wardrobe.
static func _valid_layout(cut: Array) -> bool:
	if cut.is_empty() or cut[0].size() != cut[1].size():
		return false
	for i: int in 3:
		if not cut[2 + i] is Array:
			return false
		var layer: Array = cut[2 + i]
		if layer.size() != 5 or not layer[0] is PackedInt32Array or not layer[1] is PackedVector2Array \
				or not layer[2] is PackedInt32Array or not layer[3] is PackedInt32Array \
				or not layer[4] is PackedFloat32Array:
			return false
		var count: int = layer[0].size()
		if count != layer[1].size() or layer[2].is_empty() or layer[2].size() % 3 != 0 \
				or layer[3].size() != count * 8 or layer[4].size() > count * 8:
			return false
		if not _valid_indices(layer[2], count) or not _valid_indices(layer[3], 17):
			return false
	return true


static func _valid_indices(values: PackedInt32Array, size: int) -> bool:
	for value: int in values:
		if value < 0 or value >= size:
			return false
	return true


static func _read(file: FileAccess, key: String, field_count := 5) -> Array:
	if not _records.get(key) is Vector3i:
		return []
	var block: Vector3i = _records[key]
	if block.x < 0 or block.y <= 0 or _start + block.x + block.y > file.get_length() \
			or block.z <= 0 or block.z > MAX_RECORD or block.y > MAX_RECORD:
		return []
	file.seek(_start + block.x)
	var data := file.get_buffer(block.y).decompress(block.z, FileAccess.COMPRESSION_ZSTD)
	if data.size() != block.z:
		return []
	var fields: Variant = bytes_to_var(data)
	if not fields is Array or fields.size() != field_count \
			or not fields[0] is PackedVector3Array or not fields[1] is PackedVector3Array:
		return []
	return fields


static func _shape(points: PackedVector3Array, directions: PackedVector3Array,
		ids: PackedInt32Array) -> Array:
	var count := ids.size()
	if count == 0:
		return []
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var tangents := PackedFloat32Array()
	vertices.resize(count)
	normals.resize(count)
	tangents.resize(count * 4)
	for i: int in count:
		# Negative entries are the inside of the panel. The seam along the
		# rolled edge shares the positive outer points exactly.
		var id := ids[i]
		var point := id if id >= 0 else -1 - id
		if point >= points.size():
			return []
		var normal := directions[point].normalized()
		if not normal.is_finite() or normal.is_zero_approx() or not points[point].is_finite():
			return []
		vertices[i] = points[point] if id >= 0 else points[point] - THICKNESS * normal
		if id < 0:
			normal = -normal
		normals[i] = normal
		var tangent := Vector3.RIGHT - normal * normal.x
		if tangent.length_squared() < 1.0e-8:
			tangent = normal.cross(Vector3.UP)
		tangent = tangent.normalized()
		tangents[i * 4] = tangent.x
		tangents[i * 4 + 1] = tangent.y
		tangents[i * 4 + 2] = tangent.z
		tangents[i * 4 + 3] = 1.0
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	return arrays
