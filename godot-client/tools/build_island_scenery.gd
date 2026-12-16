extends SceneTree
## CPU-only authoring step for bake_island_scenery.py. Use the same importer
## and level generator as resident props. No mesh, scene or GPU texture is
## created. Keep only the small, distant mip chain from the base colour.

const Import := preload("res://tools/build_browser_prototype_lods.gd")
const Classes := preload("res://src/world/world_distance_classes.gd")


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		push_error("Expected one island scenery job after --")
		quit(1)
		return
	var job: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var extension := Import.Quantization.new()
	GLTFDocument.register_gltf_document_extension(extension)
	for item: Dictionary in job.items:
		if not _write(item, str(job.output)):
			push_error("Could not reduce island scenery " + str(item.mesh))
			GLTFDocument.unregister_gltf_document_extension(extension)
			quit(1)
			return
	GLTFDocument.unregister_gltf_document_extension(extension)
	print("Generated ", job.items.size(), " scenery level sets")
	quit(0)


func _write(item: Dictionary, output: String) -> bool:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	state.handle_binary_image = GLTFState.HANDLE_BINARY_DISCARD_TEXTURES
	if doc.append_from_file(str(item.mesh), state) != OK or state.get_meshes().size() != 1:
		return false
	var mesh: ImporterMesh = (state.get_meshes()[0] as GLTFMesh).mesh
	if mesh == null or mesh.get_surface_count() != 1:
		return false
	mesh.generate_lods(Classes.LOD_NORMAL_MERGE_ANGLE, Classes.LOD_NORMAL_SPLIT_ANGLE, [])
	var arrays := mesh.get_surface_arrays(0)
	var n: int = arrays[Mesh.ARRAY_VERTEX].size()
	if n == 0 or arrays[Mesh.ARRAY_NORMAL] == null or arrays[Mesh.ARRAY_TEX_UV] == null \
			or arrays[Mesh.ARRAY_NORMAL].size() != n or arrays[Mesh.ARRAY_TEX_UV].size() != n:
		return false
	var picture := Image.load_from_file(str(item.albedo))
	if picture == null or picture.is_empty():
		return false
	picture.convert(Image.FORMAT_RGB8)
	if picture.generate_mipmaps() != OK:
		return false
	var w := picture.get_width()
	var h := picture.get_height()
	var level := 0
	while maxi(w, h) > int(item.size):
		level += 1
		w = maxi(1, w >> 1)
		h = maxi(1, h >> 1)
	var file := FileAccess.open(output.path_join(str(item.id) + ".levels"), FileAccess.WRITE)
	if file == null:
		return false
	file.store_32(n)
	for a in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV]:
		file.store_buffer(arrays[a].to_byte_array())
	var count := mesh.get_surface_lod_count(0)
	file.store_32(count + 1)
	file.store_32(arrays[Mesh.ARRAY_INDEX].size())
	file.store_buffer(arrays[Mesh.ARRAY_INDEX].to_byte_array())
	for j in count:
		var indices := mesh.get_surface_lod_indices(0, j)
		file.store_32(indices.size())
		file.store_buffer(indices.to_byte_array())
	file.store_32(w)
	file.store_32(h)
	file.store_buffer(picture.get_data().slice(picture.get_mipmap_offset(level)))
	file.flush()
	return file.get_error() == OK
