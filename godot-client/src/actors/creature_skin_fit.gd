extends RefCounted
## Utilities for fitting a native actor's existing skin. Keep compression,
## channels, correctives, LODs and imported materials exactly as supplied.
## A fit is private until complete and can then be reused by other actors.

static func slots(skin: Skin, rig: Skeleton3D) -> Dictionary:
	var result := {}
	for i in skin.get_bind_count():
		var name := skin.get_bind_name(i)
		var bone := skin.get_bind_bone(i)
		if name.is_empty() and bone >= 0 and bone < rig.get_bone_count():
			name = rig.get_bone_name(bone)
		result[name] = i
	return result

static func fitted(mesh: ArrayMesh, surfaces: Array) -> ArrayMesh:
	var copy := preload("res://src/actors/mesh_rest_coordinates.gd").copy_layout(mesh)
	copy.set("_surfaces", surfaces)
	return copy

# Keep UV splits in the rendered model, but resolve the same connected
# component on both sides of a seam when choosing skin influences.
static func components(points: PackedVector3Array, triangles: PackedInt32Array) -> PackedInt32Array:
	var welded := {}
	var next := PackedInt32Array()
	next.resize(points.size())
	for i in points.size():
		var p := points[i]
		if not welded.has(p):
			welded[p] = i
		next[i] = welded[p]
	for t in range(0, triangles.size(), 3):
		var start := _root(next, triangles[t])
		next[_root(next, triangles[t + 1])] = start
		next[_root(next, triangles[t + 2])] = start
	for i in points.size():
		next[i] = _root(next, i)
	return next

static func _root(next: PackedInt32Array, i: int) -> int:
	while next[i] != i:
		next[i] = next[next[i]]
		i = next[i]
	return i

# The mount and sapling fits use the same records. A new skeleton must
# supply every row. Any other source mesh or binding order keeps its
# original weights, even if it happens to have the same vertex count.
static func paint(mesh: ArrayMesh, profile: Dictionary, names: PackedStringArray, rebind := false) -> ArrayMesh:
	var points: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(points.to_byte_array())
	if hash.finish().hex_encode() != profile.positions or "|".join(names).sha256_text() != profile.bindings:
		return mesh
	var data: Array = mesh.get("_surfaces").duplicate(true)
	var stream: PackedByteArray = data[0].skin_data
	var boxes: Array = data[0].bone_aabbs
	var width := int(profile.influences)
	var count := int(profile.changed)
	if rebind:
		if count != points.size():
			return mesh
		boxes.resize(names.size())
		boxes.fill(AABB(Vector3.ZERO, -Vector3.ONE))
	var stride := width * 4
	if width not in [4, 8] or stream.size() != points.size() * stride or boxes.size() != names.size() \
			or count <= 0 or count > points.size():
		return mesh
	# Little-endian u16 vertex index followed by the original layout
	# (four or eight bind indices, then their normalized weights).
	var size := count * (stride + 2)
	var packed := Marshalls.base64_to_raw(profile.rows).decompress(size, FileAccess.COMPRESSION_DEFLATE)
	if packed.size() != size:
		return mesh
	var last := -1
	for row in count:
		var offset := row * (stride + 2)
		var index := packed.decode_u16(offset)
		if index <= last or index >= points.size():
			return mesh
		last = index
		var total := 0
		for j in width:
			var at := offset + 2 + 2 * j
			var bind := packed.decode_u16(at)
			var amount := packed.decode_u16(at + 2 * width)
			if bind >= names.size():
				return mesh
			var slot := index * stride + 2 * j
			stream.encode_u16(slot, bind)
			stream.encode_u16(slot + 2 * width, amount)
			total += amount
			if amount:
				var box: AABB = boxes[bind]
				boxes[bind] = box.expand(points[index]) if box.size.x >= 0.0 else AABB(points[index], Vector3.ONE * .00001)
		if total != 65535:
			return mesh
	data[0].skin_data = stream
	data[0].bone_aabbs = boxes
	var copy := fitted(mesh, data)
	if rebind:
		copy.shadow_mesh = null
	return copy
