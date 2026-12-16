extends RefCounted
## Trail wear, inlaid stone and contact shade use the same plan coordinates
## across the floor, path ribbons and their banks. Installed after the route
## contrast pass so a look switch can restore its exact materials.

const Field := preload("res://src/world/look/ground_shade.gd")
const WATER := preload("res://src/world/look/trail_water.gdshader")
const GROUND := preload("res://src/world/look/painted_trail.gdshader")


static func _number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))


static func paint(root: Node, manifest: WorldManifest, class_texture: Callable) -> int:
	var data: Variant = manifest.data.get("trailGround")
	if data is not Dictionary or manifest.source_path.is_empty() or data.get("palette") is not Dictionary:
		return 0
	if not _number(data.get("channels")) or data.channels != 4:
		return 0
	var palette: Dictionary = data.palette
	var stone: Variant = palette.get("stone", 0.0)
	if not _number(stone) or stone < 0 or stone > 1:
		return 0
	for key: String in ["base", "track", "cut", "inlay", "water"]:
		if palette.get(key) is not String or not Color.html_is_valid(palette[key]):
			return 0
	var turf := class_texture.call(str(palette.get("turf", ""))) as Texture2D
	var road := class_texture.call(str(palette.get("road", ""))) as Texture2D
	var slabs := class_texture.call("flagstone") as Texture2D
	if turf == null or road == null or slabs == null:
		return 0
	var inlays := PackedVector4Array()
	var strengths := PackedFloat32Array()
	var transforms: Variant = data.get("inlays")
	var weights: Variant = data.get("strength")
	if transforms is not Array or weights is not Array:
		return 0
	if transforms.size() > 12 or weights.size() != transforms.size():
		return 0
	for i: int in transforms.size():
		var t: Variant = transforms[i]
		if t is not Array or t.size() != 4 or not _number(weights[i]) or weights[i] < 0 or weights[i] > 1:
			return 0
		for component: Variant in t:
			if not _number(component):
				return 0
		inlays.append(Vector4(t[0], t[1], t[2], t[3]))
		strengths.append(float(weights[i]))
	var path := manifest.source_path.get_base_dir().path_join("trail-ground.bin")
	var field := Field.read_field(path, data)
	if field.is_empty():
		return 0
	inlays.resize(12)
	strengths.resize(12)
	var changed := 0
	for node: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var label := str(node.name)
		if node.mesh == null or node.material_override != null or node.has_meta("static_batch"):
			continue
		var walk := label.begins_with("Walk_")
		var water := label.begins_with("Water_") and label != "Water_amber_resin"
		if not walk and not water and not label.begins_with("Terrain_"):
			continue
		for surface: int in node.mesh.get_surface_count():
			var source := node.get_active_material(surface) as BaseMaterial3D
			if source == null or (not water and source.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED):
				continue
			var paint_material := ShaderMaterial.new()
			paint_material.shader = WATER if water else GROUND
			paint_material.set_meta(LookProfile.SOURCE_META, source)
			LookFade.copy_standard_surface(source, paint_material)
			paint_material.set_shader_parameter(&"trail_field", field.texture)
			paint_material.set_shader_parameter(&"field_bounds", field.bounds)
			if water:
				paint_material.set_shader_parameter(&"water_tint", Color.html(palette.water))
				paint_material.set_shader_parameter(&"pool", label.ends_with("_pool"))
				node.set_surface_override_material(surface, paint_material)
				changed += 1
				continue
			paint_material.set_shader_parameter(&"slab_texture", slabs)
			paint_material.set_shader_parameter(&"carving", inlays)
			paint_material.set_shader_parameter(&"strength", strengths)
			paint_material.set_shader_parameter(&"turf_texture", turf)
			paint_material.set_shader_parameter(&"road_texture", road)
			paint_material.set_shader_parameter(&"on_road", walk)
			paint_material.set_shader_parameter(&"deck", label == "Walk_deck")
			paint_material.set_shader_parameter(&"masonry", float(stone))
			for key: String in ["base", "track", "cut", "inlay"]:
				paint_material.set_shader_parameter(StringName(key + "_tint"), Color.html(palette[key]))
			node.set_surface_override_material(surface, paint_material)
			changed += 1
	return changed
