extends RefCounted
## All creature bodies use the same two rank-one finishes. Only the Frontier
## roster needs the additional size multipliers.

const MINI_SCALE := 1.14
const RARE_SCALE := 1.22
const DYE := preload("res://src/actors/frontier_rank.gdshader")
const LABELS := preload("res://src/ui/world_label_style.gd")

static func _set_palette(dye: ShaderMaterial, rare: bool) -> void:
	dye.set_shader_parameter("rare", rare)
	dye.set_shader_parameter("rank_color", LABELS.rank_colour(1, rare))

static func apply(model: Node3D, promoted: bool, rare: bool) -> void:
	# Only this instance owns the override. Leave the shared mesh and the
	# texture pool untouched, including while a normal sibling is on screen.
	# Retain the per-instance materials on the parent until its mesh children
	# have released their rendering instances. Godot can query shader parameters
	# while freeing a MeshInstance3D after it has dropped its own overrides.
	var paints: Array[ShaderMaterial] = []
	for node: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if node.mesh == null or node.material_override != null:
			continue
		for i in node.mesh.get_surface_count():
			var current := node.get_surface_override_material(i)
			if current is ShaderMaterial and current.shader == DYE:
				if promoted:
					_set_palette(current, rare)
					paints.append(current)
				else:
					node.set_surface_override_material(i, null)
				continue
			if not promoted or current != null:
				continue
			var source := node.mesh.surface_get_material(i) as StandardMaterial3D
			if source == null or source.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
				continue
			var dye := ShaderMaterial.new()
			dye.shader = DYE
			# Some wing panels are painted entirely with vertex colors. Others
			# combine those colors with a texture or use a packed glTF PBR map.
			dye.set_shader_parameter("base_texture", source.albedo_texture)
			dye.set_shader_parameter("base_color", source.albedo_color)
			dye.set_shader_parameter("use_vertex_color", source.vertex_color_use_as_albedo)
			dye.set_shader_parameter("cull_back_faces", source.cull_mode == BaseMaterial3D.CULL_BACK)
			dye.set_shader_parameter("roughness", source.roughness)
			dye.set_shader_parameter("metallic", source.metallic)
			dye.set_shader_parameter("specular", source.metallic_specular)
			if source.normal_enabled and source.normal_texture != null:
				dye.set_shader_parameter("normal_texture", source.normal_texture)
				dye.set_shader_parameter("normal_strength", source.normal_scale)
			if source.metallic_texture != null:
				dye.set_shader_parameter("metallic_roughness", source.metallic_texture)
			_set_palette(dye, rare)
			node.set_surface_override_material(i, dye)
			paints.append(dye)
	model.set_meta(&"_frontier_paints", null if paints.is_empty() else paints)
