extends RefCounted
## Presentation of rank-one Landfall creatures. A rare and a miniboss use
## the same wire rank. Both can revert to ordinary on the same actor node.

const MINI_SCALE := 1.14
const RARE_SCALE := 1.22
const DYE := preload("res://src/actors/frontier_rank.gdshader")

static func apply(model: Node3D, promoted: bool, rare: bool) -> void:
	# The Frontier GLBs have a single opaque, double-sided painted surface.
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
					current.set_shader_parameter("rare", rare)
					paints.append(current)
				else:
					node.set_surface_override_material(i, null)
				continue
			if not promoted or current != null:
				continue
			var source := node.mesh.surface_get_material(i) as StandardMaterial3D
			if source == null or source.albedo_texture == null:
				continue
			var dye := ShaderMaterial.new()
			dye.shader = DYE
			dye.set_shader_parameter("base_texture", source.albedo_texture)
			dye.set_shader_parameter("base_color", source.albedo_color)
			dye.set_shader_parameter("roughness", source.roughness)
			dye.set_shader_parameter("specular", source.metallic_specular)
			dye.set_shader_parameter("rare", rare)
			node.set_surface_override_material(i, dye)
			paints.append(dye)
	model.set_meta(&"_frontier_paints", null if paints.is_empty() else paints)
