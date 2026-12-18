extends SceneTree
const Writer := preload("res://src/world/map_geometry_writer.gd")
const CACHE_ROOT := "user://map-geometry-writer-tests/blobs"
var _failures := 0

func _init() -> void:
	_run.call_deferred()

func _expect(value: bool, message: String) -> void:
	if value: print("ok ", message)
	else:
		_failures += 1
		push_error("FAIL " + message)

func _triangle(material: Material) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO,Vector3.RIGHT,Vector3.UP])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.FORWARD,Vector3.FORWARD,Vector3.FORWARD])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO,Vector2.RIGHT,Vector2.DOWN])
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	mesh.surface_set_material(0,material)
	return mesh

func _scene(mesh: Mesh) -> PackedScene:
	var origin := Node3D.new()
	origin.name = "Fixture"
	for label: String in ["A","B"]:
		var node := MeshInstance3D.new()
		node.name = label
		node.mesh = mesh
		origin.add_child(node)
		node.owner = origin
	var packed := PackedScene.new()
	_expect(packed.pack(origin) == OK,"synthetic scene packs")
	origin.free()
	return packed

func _collision_scene(mesh: Mesh) -> PackedScene:
	var loader := WorldLoader.new()
	loader.geometry_capture = true
	var origin := Node3D.new()
	origin.name = "Fixture"
	loader.world_root = origin
	var ground := MeshInstance3D.new()
	ground.name = "Ground"
	ground.mesh = mesh
	origin.add_child(ground)
	loader._create_static_collision(ground)
	loader._create_static_collision(ground,WorldLoader.NAVIGATION_SURFACE_LAYER,"_WalkSurfaceCollision")
	for node: Node in origin.find_children("*","",true,false):
		node.owner = origin
	var first := origin.get_node_or_null("Ground/Ground_Collision/Shape") as CollisionShape3D
	var walk := origin.get_node_or_null("Ground/Ground_WalkSurfaceCollision/Shape") as CollisionShape3D
	_expect(first != null and walk != null and first.shape is ConcavePolygonShape3D \
		and first.shape == walk.shape,"capture preserves shared collision under stable body-local names")
	var packed := PackedScene.new()
	_expect(packed.pack(origin) == OK,"generated collision scene packs")
	loader.world_root = null
	origin.free()
	loader.free()
	return packed

func _texture() -> ImageTexture:
	return ImageTexture.create_from_image(Image.create_from_data(1,1,false,Image.FORMAT_RGBA8,
		PackedByteArray([12,34,56,255])))

func _release_reuse() -> void:
	var reuse := Writer.ReleaseMeshes.new()
	var material := StandardMaterial3D.new()
	material.albedo_texture = _texture()
	material.normal_texture = material.albedo_texture
	var mesh := _triangle(material)
	var source := ["map/tree.glb","a".repeat(64)]
	var saved := {"resource":_triangle(null),"payloads":{"fixture":true},"path":""}
	reuse.begin({"tree":source})
	reuse.retain("tree",mesh,saved)
	var cost := Writer.MeshPool.mesh_bytes(mesh) + Writer.MeshPool.mesh_bytes(saved.resource) \
		+ Writer.ResourceBytes.texture_bytes(material.albedo_texture)
	_expect(reuse.bytes == cost,"release retention counts both meshes and the shared texture once")
	_expect(reuse.lookup("tree",mesh) == saved and reuse.bytes == cost,"a hit refreshes recency without charging twice")
	reuse.begin({"tree":[source[0],"b".repeat(64)]})
	_expect(reuse.meshes.is_empty() and reuse.bytes == 0,"a replacement source digest drops the retained mesh")
	reuse.begin({"tree":source})
	reuse.retain("tree",mesh,saved)
	reuse.begin({"tree":["other/tree.glb",source[1]]})
	_expect(reuse.meshes.is_empty(),"a different prototype directory also drops the retained mesh")
	var models := {"large":source,"oversized":source,"extra":source}
	for index: int in reuse.MAX_MESHES: models[str(index)] = source
	reuse.begin(models)
	for index: int in reuse.MAX_MESHES:
		reuse.retain(str(index),_triangle(material),saved)
	reuse.lookup("0",reuse.meshes["0"].mesh)
	reuse.retain("extra",mesh,saved)
	_expect(reuse.meshes.size() == reuse.MAX_MESHES and reuse.meshes.has("0") and not reuse.meshes.has("1"),
		"release retention evicts the least recently used prototype at its count limit")
	var large := _triangle(material)
	large.set_meta(Writer.MeshPool.LOD_BYTES_META,reuse.MAX_BYTES-2*cost)
	reuse.retain("large",large,saved)
	_expect(reuse.bytes <= reuse.MAX_BYTES and reuse.meshes.has("large") and reuse.meshes.size() <= 2,
		"release retention charges generated LODs against its independent byte limit")
	var oversized := _triangle(material)
	oversized.set_meta(Writer.MeshPool.LOD_BYTES_META,reuse.MAX_BYTES)
	reuse.retain("oversized",oversized,saved)
	_expect(not reuse.meshes.has("oversized") and reuse.meshes.has("large"),
		"an oversized mesh stays usable without displacing the cache")
	var weak: WeakRef = weakref(large)
	large = null
	reuse = null
	_expect(weak.get_ref() == null,"releasing the job drops its last mesh references")

func _release_writer() -> void:
	var writer := Writer.new()
	_expect(writer.configure(CACHE_ROOT+"-release") and writer.release_meshes == null,
		"ordinary writers start without cross-chunk retention")
	var material := StandardMaterial3D.new()
	material.albedo_texture = _texture()
	var mesh := _triangle(material)
	var id := mesh.get_instance_id()
	var packed := _scene(mesh)
	writer.external_mesh_ids = {id:"tree"}
	var models := {"tree":["map/tree.glb","a".repeat(64)]}
	writer.release_meshes = Writer.ReleaseMeshes.new()
	writer.release_meshes.begin(models)
	var first := writer.write(packed)
	_expect(bool(first.ok) and first.payloads.size() == 2 and first.bindings.size() == 1,"a release prototype includes its own bindings")
	if not bool(first.ok): return
	var saved: Resource = writer.saved_resources[id]
	var path: String = writer.saved_paths[id]
	writer.release_meshes.begin(models)
	var second := writer.write(packed)
	_expect(bool(second.ok) and writer.saved_resources.get(id) == saved and second.path == first.path \
		and second.payloads == first.payloads and second.bindings == first.bindings and second.inputs == first.inputs,
		"the same immutable prototype can reuse a verified file with its complete binding closure")
	writer.release_meshes.begin({})
	_expect(writer.release_meshes.lookup("tree",mesh).is_empty(),"undeclared prototypes never hit the release cache")
	writer.release_meshes.begin(models)
	var record := writer.release_meshes.lookup("tree",mesh)
	if record.is_empty():
		_expect(false,"the declared prototype remains available")
		return
	# Give the retained record an obsolete input digest without editing any
	# project files. The native blob itself still has its correct checksum.
	record.inputs["godot-client/project.godot"] = "0".repeat(64)
	var changed := writer.write(packed)
	_expect(not bool(changed.ok) and "source input changed" in str(changed.error),
		"a retained prototype cannot hide a changed source input")
	record.inputs.erase("godot-client/project.godot")
	var bytes := FileAccess.get_file_as_bytes(path)
	var file := FileAccess.open(path,FileAccess.WRITE)
	file.store_buffer(PackedByteArray([1,2,3]))
	file.close()
	_expect(not writer.write(packed).ok,"a retained prototype cannot hide a corrupt native file")
	DirAccess.remove_absolute(path)
	_expect(not writer.write(packed).ok,"a retained prototype cannot hide a missing native file")
	file = FileAccess.open(path,FileAccess.WRITE)
	file.store_buffer(bytes)
	file.close()
	_expect(writer.write(packed).ok,"restoring the verified native file repairs the closure")
	_expect(writer.release_meshes.lookup("tree",_triangle(material)).is_empty(),
		"a different mesh object with the same key cannot inherit a native file")
	_expect(writer.configure(CACHE_ROOT) and writer.release_meshes == null,"reconfiguration releases the previous job")

func _run() -> void:
	for ids: Variant in [PackedInt32Array([340, 102, 97]), PackedInt64Array([701, 324, 810])]:
		var original: Variant = ids.duplicate()
		var bundle := {"node_ids": ids, "node_count": 3}
		_expect(Writer.stabilize_scene_ids(bundle) and Array(bundle.node_ids) == [1, 2, 3],
			"both native writers use stable editor IDs in packed node order")
		_expect(ids == original and typeof(ids) == typeof(bundle.node_ids) and bundle.node_count == 3,
			"normalization preserves the source IDs, array type and other bundled fields")
	_expect(Writer.stabilize_scene_ids({}) and not Writer.stabilize_scene_ids({"node_ids": [1]}),
		"missing editor IDs are optional and unexpected storage is refused")
	_release_reuse()
	_release_writer()
	var writer := Writer.new()
	_expect(not writer.configure("user://map-geometry-writer-tests/../other"),"noncanonical writer root is rejected")
	_expect(writer.configure(CACHE_ROOT),"owned native directory is writable")
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(.25,.5,.75,1)
	material.roughness = .6
	var mesh := _triangle(material)
	var first_capture: Dictionary = writer.write(_collision_scene(mesh))
	var unrelated := Node.new()
	unrelated.add_child(CollisionShape3D.new())
	unrelated.free()
	var next_capture: Dictionary = writer.write(_collision_scene(mesh))
	_expect(bool(first_capture.ok) and bool(next_capture.ok) and first_capture.path == next_capture.path,
		"unrelated collision nodes cannot change a captured scene's content address")
	var packed := _scene(mesh)
	var original_editor_ids: Variant = (packed.get("_bundled") as Dictionary).get("node_ids")
	var result: Dictionary = writer.write(packed)
	_expect(bool(result.ok),"native geometry writes: "+str(result.get("error","")))
	if bool(result.ok):
		_expect(result.payloads.size() == 1,"local geometry, shapes and materials stay in one primary file")
		_expect(result.bindings.is_empty(),"texture-free scene needs no bindings")
		_expect(mesh.resource_path.is_empty() and material.resource_path.is_empty(),"source resource paths stay unchanged")
		_expect((packed.get("_bundled") as Dictionary).get("node_ids") == original_editor_ids,"generated editor-ID normalization does not mutate source scene")
		_expect(mesh.surface_get_material(0) == material,"source material sharing stays unchanged")
		_expect(writer.saved_resources.get(mesh.get_instance_id()) != mesh,"native mesh is a private duplicate")
		var native := ResourceLoader.load(str(result.path),"PackedScene",ResourceLoader.CACHE_MODE_IGNORE_DEEP) as PackedScene
		_expect(native != null,"native file and dependency closure reload")
		if native != null:
			var state := native.get_state()
			var source_state := packed.get_state()
			var hierarchy_same := state.get_node_count() == source_state.get_node_count()
			for index: int in mini(state.get_node_count(),source_state.get_node_count()):
				hierarchy_same = hierarchy_same and state.get_node_path(index) == source_state.get_node_path(index) \
					and state.get_node_type(index) == source_state.get_node_type(index)
			_expect(hierarchy_same,"normalized native scene preserves effective hierarchy and node types")
			var root := native.instantiate() as Node3D
			var a := root.get_node("A") as MeshInstance3D
			var b := root.get_node("B") as MeshInstance3D
			_expect(a.mesh == b.mesh,"round-trip retains within-scene mesh sharing")
			_expect(a.mesh.surface_get_material(0) == b.mesh.surface_get_material(0),"round-trip retains material sharing")
			_expect(a.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] == mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX],"vertex arrays are lossless")
			root.free()
		var repeated: Dictionary = writer.write(packed)
		_expect(bool(repeated.ok) and repeated.path == result.path,"identical content reuses the same native blobs")
		var other_material := StandardMaterial3D.new()
		other_material.albedo_color = material.albedo_color
		other_material.roughness = material.roughness
		var independently_created: Dictionary = writer.write(_scene(_triangle(other_material)))
		_expect(bool(independently_created.ok) and independently_created.path == result.path,"equivalent independent graphs deduplicate deterministically: "+str(result.path)+" / "+str(independently_created.get("path","")))
		writer.external_mesh_ids = {mesh.get_instance_id(): "fixture-prototype"}
		var external: Dictionary = writer.write(packed)
		_expect(bool(external.ok) and external.payloads.size() == 2,"a declared prototype is the only external resource blob")
		var prototype_path := str(writer.saved_paths.get(mesh.get_instance_id(),""))
		_expect(not prototype_path.is_empty() and not writer.saved_paths.has(material.get_instance_id()),"prototype path is exposed while its material stays inline")
		var other_root := Node3D.new()
		other_root.name = "AnotherChunk"
		var local_mesh := _triangle(material)
		for item: Array in [["Before",local_mesh],["Prototype",mesh]]:
			var instance := MeshInstance3D.new()
			instance.name = str(item[0])
			instance.mesh = item[1]
			other_root.add_child(instance)
			instance.owner = other_root
		var other_scene := PackedScene.new()
		_expect(other_scene.pack(other_root) == OK,"second chunk fixture packs")
		other_root.free()
		var reordered: Dictionary = writer.write(other_scene)
		_expect(bool(reordered.ok) and writer.saved_paths.get(mesh.get_instance_id(),"") == prototype_path,"prototype bytes ignore local resource visitation order")
	var texture := _texture()
	var textured := StandardMaterial3D.new()
	textured.albedo_texture = texture
	var textured_mesh := _triangle(textured)
	var textured_result: Dictionary = writer.write(_scene(textured_mesh))
	_expect(bool(textured_result.ok),"material texture becomes an explicit binding: "+str(textured_result.get("error","")))
	if bool(textured_result.ok):
		_expect(textured_result.bindings.size() == 1,"one stable texture binding is recorded")
		_expect(textured.albedo_texture == texture and texture.resource_path.is_empty(),"original pixels and material are not mutated")
		var saved := writer.saved_resources.get(textured.get_instance_id()) as Material
		_expect(saved != null and saved.get("albedo_texture") == null,"native material contains no texture payload")
		_expect(saved != null and saved.get_meta(Writer.SLOT_META,{}).has("albedo_texture"),"native material records the texture slot")
		_expect(not writer.saved_resources.has(mesh.get_instance_id()),"per-entry strong memo does not retain prior chunk geometry")
	var animation_result: Dictionary = writer.write(Animation.new())
	_expect(not bool(animation_result.ok),"animation clocks are rejected rather than narrowed")
	var leaked_image := Resource.new()
	leaked_image.set_meta("texture",texture)
	_expect(not bool(writer.write(leaked_image).ok),"textures outside material slots are rejected")
	var live_node := Node.new()
	var live := Resource.new()
	live.set_meta("callback_target",live_node)
	_expect(not bool(writer.write(live).ok),"live object graph is rejected")
	live_node.free()
	var cyclic := Resource.new()
	cyclic.set_meta("self",cyclic)
	_expect(not bool(writer.write(cyclic).ok),"cyclic resource graph is rejected")
	cyclic.remove_meta("self")
	var shader := Shader.new()
	shader.code = "shader_type spatial;\nuniform sampler2D sample_texture;\nvoid fragment(){ALBEDO=texture(sample_texture,UV).rgb;}"
	shader.set_default_texture_parameter("sample_texture",texture)
	_expect(not bool(writer.write(shader).ok),"Shader-owned default texture is rejected")
	var before := writer.root_path
	var worker := Thread.new()
	worker.start(func() -> Dictionary: return writer.write(packed))
	var off_thread: Dictionary = worker.wait_to_finish()
	_expect(not bool(off_thread.ok) and writer.root_path == before,"worker write rejects before mutating writer state")
	_expect(FileAccess.file_exists(str(result.get("path",""))),"failed attempts preserve earlier qualified blobs")
	print("map geometry writer: ","PASS" if _failures == 0 else "FAIL", " (",_failures,")")
	quit(_failures)
