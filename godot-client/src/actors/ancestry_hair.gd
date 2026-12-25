extends RefCounted
## Settle the front rim of the fitted ancestry styles against their own
## skulls. The three tied styles share the short cap on surface zero.
## Their individual lengths and bindings are kept as imported.
const LANDMARKS := preload("res://src/actors/ancestry_finish.gd")
const REST := preload("res://src/actors/mesh_rest_coordinates.gd")
const FINISH := preload("res://src/actors/ancestry_hair.gdshader")
const TABLE := "res://data/actors/ancestry_hairlines.json"
const MAX_MESHES := 48
const MAX_MATERIALS := 128
static var _fits := {}
static var _meshes := {}
static var _materials := {}


static func clear() -> void:
	_fits.clear()
	_meshes.clear()
	_materials.clear()


static func apply(node: MeshInstance3D, config: Dictionary, style: int, tint: Color) -> bool:
	var slug := LANDMARKS.key(config)
	if not LANDMARKS.PROFILES.has(slug) or style < 1 or style > 9 or node.mesh is not ArrayMesh:
		return false
	var source := node.mesh as ArrayMesh
	for i in source.get_surface_count():
		var paint := source.surface_get_material(i) as StandardMaterial3D
		if paint == null or paint.albedo_texture == null:
			return false
	var short_cut := style in [4, 6, 7, 8]
	if style != 9:
		var id := source.get_instance_id()
		if not _meshes.has(id):
			if _fits.is_empty() and FileAccess.file_exists(TABLE):
				_fits = JSON.parse_string(FileAccess.get_file_as_string(TABLE))
			var row: Dictionary = _fits.get(slug, {})
			var entry: Dictionary = row.get(str(4 if short_cut else style), {})
			var fitted := _fit(source, entry, float(row.get("pivot_mm", 0)) * .001)
			if fitted == null:
				return false
			if _meshes.size() >= MAX_MESHES:
				_meshes.erase(_meshes.keys()[0])
			_meshes[id] = fitted
		node.mesh = _meshes[id]
	node.set_meta("authored_surface_finish", true)
	for i in source.get_surface_count():
		var paint := source.surface_get_material(i) as StandardMaterial3D
		var mode := (2 if short_cut else 1) if i == 0 and style != 9 else 0
		node.set_surface_override_material(i, _finish(paint, tint, mode))
	return true


static func _finish(paint: StandardMaterial3D, tint: Color, mode: int) -> ShaderMaterial:
	var key := [paint.get_instance_id(), tint, mode]
	if _materials.has(key):
		return _materials[key]
	var material := ShaderMaterial.new()
	material.shader = FINISH
	material.set_shader_parameter("paint", paint.albedo_texture)
	material.set_shader_parameter("dye", tint * paint.albedo_color)
	material.set_shader_parameter("cut", mode)
	if paint.normal_enabled and paint.normal_texture != null:
		material.set_shader_parameter("relief", paint.normal_texture)
		material.set_shader_parameter("normal_scale", paint.normal_scale)
	if _materials.size() >= MAX_MATERIALS:
		_materials.erase(_materials.keys()[0])
	_materials[key] = material
	return material


static func _fit(source: ArrayMesh, entry: Dictionary, eye_height: float) -> ArrayMesh:
	if entry.is_empty() or source.get_surface_count() == 0:
		return null
	var surfaces: Array = source.get("_surfaces")
	var cap: Dictionary = surfaces[0].duplicate()
	var format: int = cap.format
	var count: int = cap.vertex_count
	# This packer is specific to the loose hair GLBs with XYZ and UV0.
	# Never apply an older fit to a replacement mesh or a reordered import.
	if count != int(entry.count) or format & (Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES | Mesh.ARRAY_FORMAT_CUSTOM0) \
			or not format & Mesh.ARRAY_FORMAT_TEX_UV \
			or RenderingServer.mesh_surface_get_format_attribute_stride(format, count) != 8:
		return null
	var buffer: PackedByteArray = cap.vertex_data
	var positions := buffer.slice(0, 12 * count)
	var check := HashingContext.new()
	check.start(HashingContext.HASH_SHA256)
	check.update(positions)
	if check.finish().hex_encode() != entry.positions:
		return null
	var codes := Marshalls.base64_to_raw(entry.taper).decompress(count, FileAccess.COMPRESSION_DEFLATE)
	if codes.size() != count:
		return null
	var pivot := Vector3(0, eye_height, 0)
	var points := positions.to_vector3_array()
	var original: PackedByteArray = cap.attribute_data
	var attributes := PackedByteArray()
	attributes.resize(16 * count)
	for i in count:
		var axis := points[i] - pivot
		var amount := codes[i] / 510.0
		if codes[i]:
			var p := points[i] - axis * amount
			buffer.encode_float(12 * i, p.x)
			buffer.encode_float(12 * i + 4, p.y)
			buffer.encode_float(12 * i + 8, p.z)
		# Bind coordinates relative to the eyes remain stable under animation.
		# Keep UVs bit-exact, including the separate islands at the temples.
		attributes.encode_u64(16 * i, original.decode_u64(8 * i))
		attributes.encode_half(16 * i + 8, axis.x)
		attributes.encode_half(16 * i + 10, axis.y)
		attributes.encode_half(16 * i + 12, axis.z)
		attributes.encode_half(16 * i + 14, amount)
	cap.attribute_data = attributes
	cap.vertex_data = buffer
	cap.format = format | Mesh.ARRAY_FORMAT_CUSTOM0 | (Mesh.ARRAY_CUSTOM_RGBA_HALF << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	surfaces[0] = cap
	var result := REST.copy_layout(source)
	result.set("_surfaces", surfaces)
	return result
