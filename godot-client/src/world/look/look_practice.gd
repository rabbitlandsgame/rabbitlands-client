extends RefCounted
## The original lesson shells own the gates, working props and walkable
## surfaces. The practice field follows their one-metre X/-Z plan on all
## materials, including across a change from stone to earth at a gate.

const MeshPool := preload("res://src/world/external_mesh_pool.gd")
const Ground := preload("res://src/world/look/practice_ground.gdshader")
const Water := preload("res://src/world/look/practice_water.gdshader")
const Grille := preload("res://src/world/look/practice_grille.gdshader")
const Stone := preload("res://src/world/look/practice_stone.gdshader")
const Field := preload("res://src/world/look/ground_shade.gd")
enum Surface {
	PAVING, COURT, WOODLAND, MEADOW, MASONRY, CAP, CLIFF, WORKSHOP, SEA,
	# Keep the final six finishes in practice_stone.gdshader order.
	GATE, WAYSTONE, PLINTH, WATER, IRON, COAL,
}


## Only the original lesson meshes encode their tint in vertex colours.
## The additional scenery shares live materials with other maps.
static func prepare_shell(imported: Node, anisotropic := false, water: ShaderMaterial = null) -> void:
	for part: MeshInstance3D in imported.find_children("*", "MeshInstance3D", true, false):
		if MeshPool.is_pooled(part) or part.mesh == null:
			continue
		for i: int in part.mesh.get_surface_count():
			var material := part.get_active_material(i) as BaseMaterial3D
			if material:
				material.vertex_color_use_as_albedo = true
				if anisotropic:
					material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if water != null and str(part.name).begins_with("Scenery_Water"):
			part.material_override = water


static func _surface(label: String, map_id: String) -> int:
	if label.begins_with("Walk_"):
		if map_id in ["reedway", "lantern_reach"] or label.begins_with("Walk_Road_"):
			return Surface.WOODLAND
		if map_id == "cinderbank":
			return Surface.PAVING if label == "Walk_Workshop_19" else Surface.WORKSHOP
		return Surface.COURT
	if label == "Scenery_Water_14" or label == "Scenery_Foundation_8":
		return Surface.SEA
	if label in ["Scenery_Landscape_17", "Scenery_WoodlandGround_0", "Scenery_Foundation_0"]:
		return Surface.MEADOW
	if label == "Scenery_ShoreCliffs_2":
		return Surface.CLIFF
	if label.begins_with("Scenery_Walls_"):
		return Surface.MASONRY if label.ends_with("_2") else Surface.CAP
	if label.begins_with("Scenery_Gate_") and label.ends_with("_2"):
		return Surface.GATE
	if label == "Scenery_waystone_14":
		return Surface.WAYSTONE
	if label in ["Scenery_Fountain_2", "Scenery_Prism_2"] or label.ends_with("_object_2"):
		return Surface.PLINTH
	if label == "Scenery_Fountain_14":
		return Surface.WATER
	if label == "Scenery_ore_7":
		return Surface.IRON
	if label == "Scenery_coal_8":
		return Surface.COAL
	return -1


static func paint(root: Node, manifest: WorldManifest, class_texture: Callable) -> int:
	var record: Variant = manifest.data.get("practiceGround")
	if record is not Dictionary or record.get("channels") != 4 or record.get("palette") is not Dictionary:
		return 0
	var palette: Dictionary = record.palette
	for key: String in ["base", "track", "cut", "inlay", "beyond"]:
		if palette.get(key) is not String or not Color.html_is_valid(palette[key]):
			return 0
	var turf := class_texture.call(str(palette.get("turf", ""))) as Texture2D
	var track := class_texture.call(str(palette.get("road", ""))) as Texture2D
	var slab := class_texture.call("flagstone") as Texture2D
	var rock := class_texture.call("cliff_painted") as Texture2D
	if turf == null or track == null or slab == null or rock == null or manifest.source_path.is_empty():
		return 0
	var file := manifest.source_path.get_base_dir().path_join("practice-ground.bin")
	var field := Field.read_field(file, record, true)
	if field.is_empty():
		return 0
	var map_id := manifest.asset_id()
	var count := 0
	for part: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var label := str(part.name)
		var kind := _surface(label, map_id)
		if kind == -1 or MeshPool.is_pooled(part) or part.mesh == null or part.mesh.get_surface_count() != 1:
			continue
		var source := part.get_active_material(0)
		if source == null or source.has_meta(LookProfile.OVERRIDE_META) or source.has_meta(LookProfile.SOURCE_META):
			continue
		var painted := ShaderMaterial.new()
		if kind >= Surface.GATE:
			painted.shader = Stone
			painted.set_meta(LookFade.FADED_SHADER_META, Stone)
			painted.set_shader_parameter(&"finish", kind - Surface.GATE)
			painted.set_shader_parameter(&"rock", rock)
			painted.set_shader_parameter(&"enamel", Color.html(palette.cut))
			painted.set_shader_parameter(&"gilding", Color.html(palette.inlay))
		else:
			painted.shader = Water if kind == Surface.SEA else Ground
			painted.set_shader_parameter(&"field", field.texture)
			painted.set_shader_parameter(&"bounds", field.bounds)
		if kind == Surface.SEA:
			painted.set_shader_parameter(&"tint", Color.html(palette.beyond))
			painted.set_shader_parameter(&"lagoon", label == "Scenery_Foundation_8")
		elif kind < Surface.SEA:
			if source is not BaseMaterial3D:
				continue
			if kind == Surface.WORKSHOP:
				var tile := (source as BaseMaterial3D).albedo_texture
				if tile == null:
					continue
				painted.set_shader_parameter(&"original", tile)
			painted.set_shader_parameter(&"kind", kind)
			painted.set_shader_parameter(&"turf", turf)
			painted.set_shader_parameter(&"track", track)
			painted.set_shader_parameter(&"slab", slab)
			painted.set_shader_parameter(&"rock", rock)
			for key: String in ["base", "track", "cut", "inlay", "beyond"]:
				painted.set_shader_parameter(StringName(key + "_tint"), Color.html(palette[key]))
		if part.material_override != null:
			painted.set_meta(LookProfile.OVERRIDE_META, source)
			part.material_override = painted
		else:
			painted.set_meta(LookProfile.SOURCE_META, source)
			part.set_surface_override_material(0, painted)
		count += 1
	return count


## A gate still opens by hiding the same leaf in the adventure scene.
## The upper grille lets players see what the next wing contains.
static func gate_leaf(gate: Dictionary, manifest: WorldManifest) -> MeshInstance3D:
	var leaf := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(9, 2.8, .25)
	leaf.mesh = box
	leaf.position = Vector3(gate.at[0], 1.8, -gate.at[1])
	leaf.rotation.y = deg_to_rad(float(gate.rotation))
	var material := ShaderMaterial.new()
	material.shader = Grille
	var record: Variant = manifest.data.get("practiceGround")
	if record is Dictionary and record.get("palette") is Dictionary:
		for key: String in ["cut", "inlay"]:
			var value := str(record.palette.get(key, ""))
			if Color.html_is_valid(value):
				material.set_shader_parameter(&"enamel" if key == "cut" else &"metal", Color.html(value))
	leaf.material_override = material
	return leaf
