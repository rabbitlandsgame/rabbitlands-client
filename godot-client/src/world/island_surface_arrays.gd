extends RefCounted
## Read the two visible surfaces already stored in an island chunk. Work runs
## off the render thread. No material, image, collision, prop or external URI
## is loaded. Unsupported layouts leave the cell to the normal world loader.
## Only the packed continent-v2 GLB attributes are eligible (after the space
## passes in publish_finish). Both surfaces use absolute continent positions.

const MAX_DOCUMENT_BYTES := 4 * 1024 * 1024
const MAX_VERTICES := 8192
const MAX_INDICES := 49152


static func read(path: String, suffix: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() < 28 or f.get_32() != 0x46546c67 or f.get_32() != 2 \
			or f.get_32() != f.get_length():
		return {}
	var length := f.get_32()
	if length < 2 or length > MAX_DOCUMENT_BYTES or length + 28 > f.get_length() or f.get_32() != 0x4e4f534a:
		return {}
	var parser := JSON.new()
	if parser.parse(f.get_buffer(length).get_string_from_utf8()) != OK or parser.data is not Dictionary:
		return {}
	var doc: Dictionary = parser.data
	for key: String in ["nodes", "meshes", "accessors", "bufferViews", "buffers"]:
		if doc.get(key) is not Array:
			return {}
	var size := f.get_32()
	if f.get_32() != 0x004e4942 or f.get_position() + size != f.get_length():
		return {}
	if doc.buffers.size() != 1 or doc.buffers[0] is not Dictionary or doc.buffers[0].has("uri"):
		return {}
	var start := f.get_position()
	var result := {}
	for node: Variant in doc.nodes:
		if node is not Dictionary or not node.has("mesh"):
			continue
		var label := str(node.get("name", ""))
		var terrain := label == "Terrain_" + suffix
		if not terrain and label != "Water_" + suffix:
			continue
		# Continental surfaces bake all transforms into their positions.
		if node.has("matrix") or node.has("translation") or node.has("rotation") or node.has("scale"):
			continue
		var mesh := _entry(doc.meshes, node.mesh)
		var primitives: Variant = mesh.get("primitives")
		if primitives is not Array or primitives.size() != 1 or primitives[0] is not Dictionary:
			continue
		var arrays := _arrays(f, start, doc, primitives[0], terrain)
		if not arrays.is_empty():
			result["terrain" if terrain else "water"] = arrays
	return result


static func _integer(value: Variant) -> bool:
	return (value is int or value is float) and value >= 0 and value <= 0x7fffffff and value == int(value)


static func _entry(items: Array, key: Variant) -> Dictionary:
	if not _integer(key):
		return {}
	var index := int(key)
	if index < 0 or index >= items.size() or items[index] is not Dictionary:
		return {}
	return items[index]


static func _attribute(f: FileAccess, start: int, doc: Dictionary, key: Variant,
		kind: String, component: int, stride: int) -> PackedByteArray:
	var accessor := _entry(doc.accessors, key)
	var view := _entry(doc.bufferViews, accessor.get("bufferView"))
	var n: Variant = accessor.get("count")
	var at: Variant = view.get("byteOffset", 0)
	# The publisher uses a dedicated view per attribute. Reject sparse,
	# interleaved and out-of-view reads, even when the file itself is long.
	if not _integer(n) or not _integer(at) or accessor.has("sparse") or accessor.get("byteOffset", 0) != 0 \
			or accessor.get("type") != kind or accessor.get("componentType") != component \
			or accessor.get("normalized", false) != (component == 5120 or component == 5121) \
			or view.get("buffer") != 0 or view.get("byteStride", stride) != stride:
		return PackedByteArray()
	var count := int(n)
	var offset := int(at)
	var length := count * stride
	if count <= 0 or count > (MAX_INDICES if kind == "SCALAR" else MAX_VERTICES) \
			or view.get("byteLength") != length or offset + length > f.get_length() - start:
		return PackedByteArray()
	f.seek(start + offset)
	return f.get_buffer(length)


static func _arrays(f: FileAccess, start: int, doc: Dictionary, part: Dictionary, terrain: bool) -> Array:
	if part.get("attributes") is not Dictionary or part.get("mode", 4) != 4:
		return []
	var attrs: Dictionary = part.attributes
	var points := _attribute(f, start, doc, attrs.get("POSITION"), "VEC3", 5126, 12).to_vector3_array()
	var tex := _attribute(f, start, doc, attrs.get("TEXCOORD_0"), "VEC2", 5126, 8).to_vector2_array()
	var axes := _attribute(f, start, doc, attrs.get("NORMAL"), "VEC3", 5120, 4)
	var tint := PackedByteArray()
	if terrain:
		tint = _attribute(f, start, doc, attrs.get("COLOR_0"), "VEC4", 5121, 4)
	var faces := _attribute(f, start, doc, part.get("indices"), "SCALAR", 5123, 2)
	var count := points.size()
	if count == 0 or tex.size() != count or axes.size() != count * 4 or faces.is_empty() \
			or faces.size() % 6 != 0 or (terrain and tint.size() != count * 4):
		return []
	var normals := PackedVector3Array()
	var colours := PackedColorArray()
	normals.resize(count)
	if terrain:
		colours.resize(count)
	for i in count:
		if not points[i].is_finite() or not tex[i].is_finite():
			return []
		var k := i * 4
		normals[i] = Vector3(axes.decode_s8(k), axes.decode_s8(k + 1), axes.decode_s8(k + 2)).normalized()
		if terrain:
			colours[i] = Color8(tint[k], tint[k + 1], tint[k + 2], tint[k + 3])
	# glTF winds counter-clockwise. Godot uses clockwise faces.
	var indices := PackedInt32Array()
	indices.resize(faces.size() >> 1)
	for i in range(0, indices.size(), 3):
		var k := i * 2
		var a := faces.decode_u16(k)
		var b := faces.decode_u16(k + 2)
		var c := faces.decode_u16(k + 4)
		if maxi(a, maxi(b, c)) >= count:
			return []
		indices[i] = a
		indices[i + 1] = c
		indices[i + 2] = b
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = tex
	arrays[Mesh.ARRAY_INDEX] = indices
	if terrain:
		arrays[Mesh.ARRAY_COLOR] = colours
	return arrays
