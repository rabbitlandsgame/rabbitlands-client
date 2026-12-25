extends RefCounted
## A fitted derivative per imported garment. The animated skin, original mesh,
## paint, sockets and clipping masks stay shared with the existing wardrobe.
const LODS := preload("res://src/actors/mesh_lods.gd")
const FORMAT := preload("res://src/actors/mesh_rest_coordinates.gd")
const FINISH := preload("res://src/actors/worn_material.gdshader")
const SHAFT := preload("res://src/actors/worn_shaft.gd")
const TABLE := "res://data/actors/worn_wardrobe.json"
const MAX_CACHED := 96
static var _fits := {}
static var _meshes := {}
static var _materials := {}


static func clear() -> void:
	SHAFT.clear()
	_fits.clear()
	_meshes.clear()
	_materials.clear()


## Keep the frontier shirts' inner cloth inside the shoulder seam. Apply
## in author space once on a new binding, before sharing the finished skin.
static func fit_lining(skin: Skin) -> void:
	var centre := Vector3(0.0, 1.416, -.033)
	var scale := Basis.from_scale(Vector3(.97, .84, .76))
	var inset := Transform3D(scale, centre - scale * centre)
	for i in skin.get_bind_count():
		if skin.get_bind_name(i) in [&"spine_03", &"clavicle_l", &"clavicle_r", &"upperarm_l", &"upperarm_r"]:
			skin.set_bind_pose(i, skin.get_bind_pose(i) * inset)


static func dress(node: MeshInstance3D, part: int, visual: int, sex: String,
		path: String, name: String, dyes: Dictionary = {}) -> void:
	var pack := part == 2 and path.get_file() in ["rl-small-pack.glb", "rl-large-pack.glb"]
	var quiver := part == 8 and path.get_file().begins_with("rl-quiver-")
	if node.mesh == null or name == "EquipmentForearmSkin":
		return
	if not pack and not quiver and part not in [3, 4, 5, 6]:
		return
	var backing := name.begins_with("Generated")
	if part in [4, 5, 6] and not backing and name != "ReconstructedInseams" and node.mesh.get_surface_count() == 1 \
			and path.get_base_dir().get_file() == "human_" + sex:
		var fit := {}
		if part == 5:
			if _fits.is_empty() and FileAccess.file_exists(TABLE):
				_fits = JSON.parse_string(FileAccess.get_file_as_string(TABLE))
			fit = _fits.get("%s_%d" % [sex, visual], {})
		else:
			fit = SHAFT.entry(path, sex, part, visual)
		if not fit.is_empty() and path.get_file() == str(fit.file):
			var mesh_id := node.mesh.get_instance_id()
			if not _meshes.has(mesh_id):
				if _meshes.size() >= MAX_CACHED:
					_meshes.erase(_meshes.keys()[0])
				_meshes[mesh_id] = _fit(node.mesh, fit) if part == 5 else SHAFT.fit(node.mesh, fit)
			node.mesh = _meshes[mesh_id]
			if node.mesh.has_meta(SHAFT.AXIS):
				node.set_meta(SHAFT.AXIS, node.mesh.get_meta(SHAFT.AXIS))
	if node.material_override != null:
		return
	var feel := _response(path.get_file(), part, visual) if not backing else Vector2.ZERO
	var colour := Color.TRANSPARENT
	var trim := Color.TRANSPARENT
	if not dyes.is_empty() and part in [4, 5, 6] and (not backing or part == 5):
		colour = dyes.get(["pants", "shirt", "boots"][part - 4], Color.TRANSPARENT)
		trim = dyes.get("trim", Color.TRANSPARENT)
	for surface in node.mesh.get_surface_count():
		var origin := node.get_active_material(surface) as StandardMaterial3D
		# Preserve specialty shaders, alpha-cut feathers, enchanted equipment,
		# existing PBR maps and any independently authored render passes.
		if origin == null or origin.albedo_texture == null or origin.emission_enabled \
				or origin.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED \
				or origin.normal_enabled or origin.next_pass != null or origin.metallic_texture != null \
				or origin.roughness_texture != null:
			continue
		var bound := node.mesh.has_meta(&"worn_fit")
		var key := [origin.albedo_texture.get_instance_id(), origin.albedo_color,
			origin.roughness, origin.metallic, feel, bound, colour, trim]
		if not _materials.has(key):
			var material := ShaderMaterial.new()
			material.resource_name = origin.resource_name
			material.shader = FINISH
			material.set_shader_parameter("paint", origin.albedo_texture)
			material.set_shader_parameter("dye", origin.albedo_color)
			material.set_shader_parameter("leather", feel.x)
			material.set_shader_parameter("plate", maxf(feel.y, origin.metallic))
			material.set_shader_parameter("source_roughness", origin.roughness)
			material.set_shader_parameter("bound_edges", bound)
			material.set_shader_parameter("cloth_colour", colour)
			material.set_shader_parameter("trim_colour", trim)
			if _materials.size() >= MAX_CACHED * 3:
				_materials.erase(_materials.keys()[0])
			_materials[key] = material
		node.set_surface_override_material(surface, _materials[key])


## Leather and metal coverage of the main panels. Studs, buckles and
## piping are selected locally from the source atlas in the material.
static func _response(file: String, part: int, visual: int) -> Vector2:
	if part == 8 or part == 2:
		return Vector2(.94, .03)
	if part == 5:
		if visual >= 232 and visual <= 239:
			return Vector2.ZERO
		if visual in [185, 186, 189, 208, 216, 217, 221, 222, 240, 241, 245]:
			return Vector2(.18, .08)
		if visual in [184, 187, 188, 209, 242, 243, 246, 247] or (visual >= 224 and visual <= 231):
			return Vector2(.87, .06)
		return Vector2(.21, .87)
	if "ranger" in file or "leather" in file or "adventurer" in file or "woodland" in file:
		return Vector2(.84, .04)
	if "militia" in file and file.ends_with("_02.glb"):
		return Vector2(.76, .15)
	if "plate" in file or "heavy" in file or "militia" in file or "great_helm" in file:
		return Vector2(.22, .84)
	return Vector2(.21, .08)


static func _lookup(data: PackedByteArray) -> Dictionary:
	var result := {}
	if data.size() % 12 != 0:
		return result
	for offset in range(0, data.size(), 12):
		var key := Vector3i(data.decode_s16(offset), data.decode_s16(offset + 2), data.decode_s16(offset + 4))
		result[key] = Vector3(data.decode_s16(offset + 6), data.decode_s16(offset + 8),
			data.decode_s16(offset + 10)) * .0001
	return result


static func _fit(source: Mesh, entry: Dictionary) -> Mesh:
	if source.get_blend_shape_count() or source.surface_get_primitive_type(0) != Mesh.PRIMITIVE_TRIANGLES:
		return source
	var arrays := source.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if points.size() != int(entry.get("vertices", 0)) or arrays[Mesh.ARRAY_BONES] == null \
			or arrays[Mesh.ARRAY_COLOR] != null or arrays[Mesh.ARRAY_INDEX] == null:
		return source
	var correction := _lookup(Marshalls.base64_to_raw(entry.adjustment))
	var welded := PackedInt32Array()
	welded.resize(points.size())
	var representatives := {}
	var matched := 0
	for i in points.size():
		# Match the offline float64 grid calculation. Multiplying the whole
		# Vector3 here would round to float32 before finding the closest key.
		var point := points[i]
		var key := Vector3i(roundi(point.x * 10000.0), roundi(point.y * 10000.0),
			roundi(point.z * 10000.0))
		if not representatives.has(key):
			representatives[key] = i
			if correction.has(key):
				matched += 1
		welded[i] = representatives[key]
		points[i] += correction.get(key, Vector3.ZERO) as Vector3
	# A replacement model must get its own measured fit. Never partially
	# project the old offsets onto a source with different geometry.
	if matched == 0 or matched != correction.size():
		return source
	arrays[Mesh.ARRAY_VERTEX] = points
	var lods := LODS.read(source, 0)
	# The seam bands are part of this surface, with the same draw call and
	# skin as the panel they border. UV duplicates on a closed seam are not
	# open edges. Never extrude the boundaries of an internal LOD collapse.
	var edges := _open_edges(arrays[Mesh.ARRAY_INDEX], welded)
	_bind_edges(arrays, edges, lods)
	var result := ArrayMesh.new()
	result.resource_name = source.resource_name
	LODS.add_surface(result, Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods,
		FORMAT.surface_flags(source.surface_get_format(0)))
	result.surface_set_name(0, source.surface_get_name(0))
	result.surface_set_material(0, source.surface_get_material(0))
	result.set_meta(&"worn_fit", {"adjusted": matched, "anchors": correction.size(),
		"edges": edges.size(), "source_vertices": welded.size(), "lods": lods.size()})
	return result


static func _open_edges(indices: PackedInt32Array, welded: PackedInt32Array) -> Dictionary:
	var edges := {}
	for i in range(0, indices.size(), 3):
		for side in 3:
			var a := indices[i + side]
			var b := indices[i + (side + 1) % 3]
			var x := welded[a]
			var y := welded[b]
			if x == y:
				continue
			var key := Vector2i(mini(x, y), maxi(x, y))
			if edges.has(key):
				edges[key] = null
			else:
				edges[key] = Vector2i(a, b)
	var open := {}
	for key: Vector2i in edges:
		if edges[key] != null:
			open[key] = edges[key]
	return open


static func _bind_edges(arrays: Array, edges: Dictionary, lods: Dictionary) -> void:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var count := points.size()
	var colors := PackedColorArray()
	colors.resize(count)
	colors.fill(Color.WHITE)
	var copies := {}
	var strips := {}
	for seam: Vector2i in edges:
		var edge: Vector2i = edges[seam]
		# Avoid making pinholes and the ends of tiny thread triangles into
		# broad flanges. Follow the sleeve around the arm and the hem around
		# the waist instead of shrinking the entire piece towards the origin.
		if points[edge.x].distance_squared_to(points[edge.y]) < .00000625:
			continue
		for side in 2:
			var i := edge[side]
			if copies.has(i):
				continue
			var p := points[i]
			var trunk := Vector3(p.x, 0, p.z + .027).normalized()
			var arm := Vector3(0, p.y - 1.408, p.z + .038).normalized()
			var sleeve := smoothstep(.173, .250, absf(p.x)) * smoothstep(1.168, 1.270, p.y)
			var inward := -trunk.lerp(arm, sleeve).normalized()
			var depth := .0036 if p.y > 1.37 else .0045
			copies[i] = points.size()
			points.append(p + depth * inward)
			colors.append(Color(.49, .49, .49, 1.0))
			normals.append(normals[i].lerp(inward, .22).normalized())
		var strip := PackedInt32Array([edge.y, edge.x, copies[edge.x], edge.y, copies[edge.x], copies[edge.y]])
		indices.append_array(strip)
		strips[Vector2i(mini(edge.x, edge.y), maxi(edge.x, edge.y))] = strip
	for key: Variant in lods:
		var coarse: PackedInt32Array = lods[key]
		var original_size := coarse.size()
		for i in range(0, original_size, 3):
			for side in 3:
				var a := coarse[i + side]
				var b := coarse[i + (side + 1) % 3]
				var edge := Vector2i(mini(a, b), maxi(a, b))
				if strips.has(edge):
					coarse.append_array(strips[edge])
		lods[key] = coarse
	for channel: int in [Mesh.ARRAY_TANGENT, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_BONES,
			Mesh.ARRAY_WEIGHTS, Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3]:
		var values: Variant = arrays[channel]
		if values == null or values.is_empty():
			continue
		var stride: int = values.size() / count
		values.resize(points.size() * stride)
		for old: int in copies:
			for component in stride:
				values[int(copies[old]) * stride + component] = values[old * stride + component]
		arrays[channel] = values
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
