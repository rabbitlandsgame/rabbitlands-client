extends RefCounted
## Per-instance surfaces: shared scene-cache meshes/materials are never mutated.
## Mask only the imported animal, preserving tack and the face/head attachment.
const Coats := preload("res://src/mounts/mount_coats.gd")
const Materials := preload("res://src/mounts/mount_materials.gd")
const Rest := preload("res://src/actors/mesh_rest_coordinates.gd")
const Lods := preload("res://src/actors/mesh_lods.gd")
const MountFit := preload("res://src/mounts/mount_skin_fit.gd")
const RatWhiskers := preload("res://src/mounts/rat_whiskers.gd")
const RetainedSkin := preload("res://src/mounts/retained_mount_skin.gd")
var current := "original"
var mount_id := ""
var parts: Array[Dictionary] = []
var rig: Skeleton3D
var protected := {}
var _region := {}

# The rein socket isn't necessarily the head. Some sockets live on the spine,
# or on a control bone with no skin weights. Follow only the painted model's
# named bone trees. Keep profile-specific exclusions authoritative.

func configure(actor: ReplicatedActor3D, id: String, profile: Dictionary, fit_skin: Callable = Callable()) -> Array[String]:
	mount_id = id
	rig = actor.get_skeleton()
	_region = Coats.catalogue().get("regions", {}).get(id, {})
	if profile.has("appearanceProtectedBones"):
		_region = _region.merged({"blend": 0.0}, true)
	var names: Array = profile.get("appearanceProtectedBones",
		_region.get("protect", [str(profile.reins.headBone)]))
	if id == "moor_pony": names = names + ["Bone_021"]
	for index: int in rig.get_bone_count():
		var parent := index
		while parent >= 0:
			if rig.get_bone_name(parent) in names:
				protected[index] = true
				break
			parent = rig.get_bone_parent(parent)
	for node: Node in actor.get_node("NativeModel").find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.mesh != null:
			var source := mesh.mesh
			var retained := RetainedSkin.for_mount(source, mesh.skin, rig)
			if not retained.errors.is_empty(): return Array(retained.errors,TYPE_STRING,"",null)
			mesh.mesh = retained.mesh
			# Record the fitted paws as the base of every pattern, including
			# the original coat when the player switches back to it.
			if fit_skin.is_valid():
				fit_skin.call(mesh)
			MountFit.apply(id, source, mesh, rig)
			var materials: Array = []
			var active: Array = []
			for surface: int in mesh.mesh.get_surface_count():
				materials.append(mesh.get_surface_override_material(surface))
				active.append(mesh.get_active_material(surface))
			parts.append({"node":mesh, "mesh":mesh.mesh, "overrides":materials,
				"materialOverride":mesh.material_override,"active":active,"masked":null,
				"patternHeight":_pattern_height(mesh.mesh)})
	if id == "giant_rat":
		RatWhiskers.attach(rig, actor.actor_id)
	return []

func apply(coat_id: String) -> void:
	if not Coats.valid(mount_id, coat_id): coat_id = "original"
	if current == coat_id: return
	current = coat_id
	var preset := Coats.preset(mount_id, coat_id)
	for part: Dictionary in parts:
		var node := part.node as MeshInstance3D
		var source := part.mesh as Mesh
		if coat_id == "original":
			node.mesh = source
			node.material_override = part.materialOverride
			for surface: int in source.get_surface_count():
				node.set_surface_override_material(surface, part.overrides[surface])
			continue
		if part.masked == null: part.masked = _masked_mesh(node, source)
		node.mesh = part.masked
		node.material_override = null
		for surface: int in source.get_surface_count():
			var original := part.active[surface] as Material
			if not original is StandardMaterial3D: continue
			var base := original as StandardMaterial3D
			var texture: Texture2D = base.albedo_texture
			# Optional real texture replacement, by original material name. Only
			# repository paths in the curated catalogue can reach this loader.
			var override_path := str(preset.get("textures", {}).get(base.resource_name, ""))
			if not override_path.is_empty() and ResourceLoader.exists(override_path):
				texture = load(override_path) as Texture2D
			if texture == null: continue
			var material := ShaderMaterial.new()
			material.shader = Materials.COAT
			material.set_shader_parameter("coat_texture",texture)
			material.set_shader_parameter("base_colour",base.albedo_color)
			material.set_shader_parameter("use_vertex_colour",base.vertex_color_use_as_albedo)
			material.set_shader_parameter("coat_colour",Color(str(preset.colour)))
			material.set_shader_parameter("accent_colour",Color(str(preset.accent)))
			material.set_shader_parameter("coat_strength",float(preset.strength))
			material.set_shader_parameter("pattern",int(preset.pattern))
			material.set_shader_parameter("pattern_strength",float(preset.get("patternStrength",0.7)))
			var height := maxf(.05, float(_region.get("back", part.patternHeight)))
			material.set_shader_parameter("frame_origin", Vector3(float(_region.get("centre", 0.0)),
				0.0, float(_region.get("shoulder", 0.0))))
			material.set_shader_parameter("pattern_scale", 1.0 / height)
			material.set_shader_parameter("value_mid", float(_region.get("midtone", 0.18)))
			material.set_shader_parameter("marking_size", float(_region.get("spacing", 0.14)))
			material.set_shader_parameter("pale_points", float(_region.get("points", 0.6)))
			material.set_shader_parameter("face_blend", float(_region.get("blend", 0.0)))
			material.set_shader_parameter("is_shell", mount_id == "crystalback_tortoise")
			material.set_shader_parameter("is_stag", mount_id == "lantern_stag")
			material.set_shader_parameter("is_rat", mount_id == "giant_rat")
			material.set_shader_parameter("specular", base.metallic_specular)
			material.set_shader_parameter("roughness",base.roughness)
			material.set_shader_parameter("metallic",base.metallic)
			if base.metallic_texture != null:
				material.set_shader_parameter("use_metallic_map",true)
				material.set_shader_parameter("metallic_map",base.metallic_texture)
				material.set_shader_parameter("metallic_channel",_channel(base.metallic_texture_channel))
			if base.roughness_texture != null:
				material.set_shader_parameter("use_roughness_map",true)
				material.set_shader_parameter("roughness_map",base.roughness_texture)
				material.set_shader_parameter("roughness_channel",_channel(base.roughness_texture_channel))
			if base.normal_enabled and base.normal_texture != null:
				material.set_shader_parameter("has_normal",true)
				material.set_shader_parameter("coat_normal",base.normal_texture)
				material.set_shader_parameter("normal_strength",base.normal_scale)
			node.set_surface_override_material(surface,material)

static func _pattern_height(source: Mesh) -> float:
	var extras: Variant = source.get_meta("extras",{})
	if extras is Dictionary:
		var height := float(extras.get("rabbitlands_coat_pattern_height",0.0))
		if is_finite(height) and height > 0.0: return height
	return source.get_aabb().size.y

static func _channel(channel: int) -> Vector4:
	if channel == BaseMaterial3D.TEXTURE_CHANNEL_GRAYSCALE: return Vector4(.333333,.333333,.333333,0)
	var result := Vector4.ZERO
	result[clampi(channel,0,3)] = 1.0
	return result


# A bind names one bone for every vertex that uses it. Resolve it once for
# the entire skin, including the index-only binds of the native GLBs.
func _protected_binds(skin: Skin) -> PackedByteArray:
	var keep := PackedByteArray()
	if skin == null:
		return keep
	keep.resize(skin.get_bind_count())
	for bind in keep.size():
		var name := skin.get_bind_name(bind)
		var bone := rig.find_bone(name) if not name.is_empty() else skin.get_bind_bone(bind)
		keep[bind] = 1 if protected.has(bone) else 0
	return keep


func _masked_mesh(node: MeshInstance3D, source: Mesh) -> ArrayMesh:
	var output := Rest.copy_layout(source as ArrayMesh)
	var keep := _protected_binds(node.skin)
	for surface: int in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR] if arrays[Mesh.ARRAY_COLOR] != null else PackedColorArray()
		if colours.is_empty():
			colours.resize(vertices.size())
			colours.fill(Color.WHITE)
		if not keep.is_empty() and arrays[Mesh.ARRAY_BONES] != null:
			var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			var influences := joints.size() / maxi(1, vertices.size())
			for vertex in vertices.size():
				var mask := 1.0
				for influence in influences:
					var offset := vertex * influences + influence
					if keep[joints[offset]]:
						mask -= weights[offset]
				colours[vertex].a = clampf(mask, 0.0, 1.0)
		arrays[Mesh.ARRAY_COLOR] = colours
		# Fixed before skinning. The two tortoise surfaces share one frame.
		if arrays[Mesh.ARRAY_CUSTOM0] == null:
			Rest.add(arrays)
		Lods.add_surface(output, source.surface_get_primitive_type(surface), arrays,
			source.surface_get_blend_shape_arrays(surface), Lods.read(source, surface),
			Rest.with_rest(source.surface_get_format(surface)))
		output.surface_set_material(surface, source.surface_get_material(surface))
		output.surface_set_name(surface, source.surface_get_name(surface))
	return output
