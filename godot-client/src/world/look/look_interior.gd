extends RefCounted
## The walkable surfaces in Landfall's buildings and underground already
## have authored finishes. Modulate their existing materials, leaving the
## main UVs, normal maps, decals, cutaway and light markers alone. Atlas
## offsets come from tools/bake_interior_light.py in the same local frame.

const Field := preload("res://src/world/look/ground_shade.gd")
const WATER := preload("res://src/world/cenote_water.gdshader")
const SHAFT := preload("res://src/world/daylight_shaft.gdshader")
const Scenery := preload("res://src/world/underground_scenery.gd")
const MAPS := Scenery.CONFIGS
const ATLAS := &"look_interior_light"
const OVERRIDE := LookProfile.OVERRIDE_META
const INDEX := "res://data/world/interior-light.json"


static func _record(map_id: String) -> Dictionary:
	if map_id not in MAPS or not FileAccess.file_exists(INDEX):
		return {}
	var index: Variant = JSON.parse_string(FileAccess.get_file_as_string(INDEX))
	var record: Variant = index.get(map_id) if index is Dictionary else null
	if record is not Dictionary or record.get("channels") != 4 or record.get("offsets") is not Dictionary:
		return {}
	for offset: Variant in record.offsets.values():
		if offset is not Array or offset.size() != 2 or not str(offset[0]).is_valid_float() \
				or not str(offset[1]).is_valid_float():
			return {}
	return record


## Reserve the shared RGBA texture once, including its mip chain. A switch
## from Original may put it on a world whose estimate is already in use.
static func resident_bytes(map_id: String) -> int:
	var record := _record(map_id)
	if record.is_empty():
		return 0
	var size := Field._valid_size(record)
	return ceili(float(size.x * size.y) * 4.0 * 4.0 / 3.0)


## Decode during the loader's look pass, after the geometry cache snapshot.
## The scenery stepper may still be applying floor tints. Wait for the bind
## before copying those materials, including when a parked map is adopted.
static func prepare(root: Node, map_id: String) -> void:
	if root.has_meta(ATLAS):
		return
	var record := _record(map_id)
	if record.is_empty():
		return
	var path := "res://data/world/%s-light.bin" % map_id
	var field := Field.read_field(path, record, true)
	if not field.is_empty():
		field.offsets = record.offsets
		root.set_meta(ATLAS, field)


static func paint(root: Node, map_id: String) -> int:
	prepare(root, map_id)
	var field: Dictionary = root.get_meta(ATLAS, {})
	if field.is_empty():
		return 0
	var town := map_id == "landfall_town"
	var texture: Texture2D = field.texture
	var bounds: Vector4 = field.bounds
	var scale := Vector3(bounds.z, 1.0, bounds.w)
	var walls: Texture2D
	var count := 0
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		var key := str(mesh.name)
		if not town and key.begins_with("Shaft_"):
			count += _lit_effect(mesh, SHAFT)
		elif not town and key.begins_with("Bank_"):
			count += _bank(mesh, key)
		elif key.begins_with("Walk_") or (not town and key.begins_with("Water_")):
			var water := key.begins_with("Water_")
			var label := key.trim_prefix("Water_" if water else "Walk_")
			var section := ""
			for candidate: String in field.offsets:
				if candidate.length() > section.length() and label.begins_with(candidate + "_"):
					section = candidate
			if section.is_empty():
				continue
			var offset: Array = field.offsets[section]
			var u := float(offset[0]) / texture.get_width()
			var v := float(offset[1]) / texture.get_height()
			if water:
				count += _lit_effect(mesh, WATER, texture, Vector4(bounds.z, bounds.w, u, v))
			else:
				count += _detail(mesh, texture, scale, Vector3(u, 0, v))
		elif town and (key.begins_with("Part_") or key.begins_with("Build_")) \
				and (key.ends_with("lime_plaster") or key.ends_with("soot_brick") or key.ends_with("ashlar_wall")):
			if walls == null:
				walls = _wall_light()
			count += _detail(mesh, walls, Vector3(0.001, 0.125, 0.001), Vector3(0.2, 0, 0.18))
	return count


static func _detail(mesh: MeshInstance3D, light: Texture2D, scale: Vector3, origin: Vector3) -> int:
	if mesh.mesh == null or mesh.mesh.get_surface_count() != 1:
		return 0
	var source := mesh.get_active_material(0) as StandardMaterial3D
	if source == null or source.detail_enabled or source.ao_on_uv2 or source.emission_on_uv2:
		return 0
	var tint := source.duplicate() as StandardMaterial3D
	tint.detail_enabled = true
	tint.detail_uv_layer = BaseMaterial3D.DETAIL_UV_2
	tint.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MUL
	tint.detail_albedo = light
	tint.uv2_triplanar = true
	tint.uv2_scale = scale
	tint.uv2_offset = origin
	return _install(mesh, source, tint)


static func _install(mesh: MeshInstance3D, source: Material, tint: Material) -> int:
	# A scenery tint is already a material_override. Keep it distinct
	# from ordinary per-surface overrides so both revert exactly.
	if mesh.material_override != null:
		tint.set_meta(OVERRIDE, source)
		mesh.material_override = tint
	else:
		tint.set_meta(LookProfile.SOURCE_META, source)
		mesh.set_surface_override_material(0, tint)
	return 1


## Preserve the per-section colours applied by UndergroundScenery, including
## any omitted parameters whose values come from the original shader.
static func _lit_effect(mesh: MeshInstance3D, shader: Shader, texture: Texture2D = null,
		uv := Vector4.ZERO) -> int:
	var source := mesh.material_override as ShaderMaterial
	if source == null or source.shader != shader or source.has_meta(OVERRIDE):
		return 0
	var lit := source.duplicate() as ShaderMaterial
	lit.set_shader_parameter(&"painted", true)
	if texture != null:
		lit.set_shader_parameter(&"basin", texture)
		lit.set_shader_parameter(&"basin_uv", uv)
	return _install(mesh, source, lit)


## The banks face inward and get very little direct light. Pick up the
## colour of the water below on their existing rock and snow textures.
static func _bank(mesh: MeshInstance3D, key: String) -> int:
	if mesh.mesh == null or mesh.mesh.get_surface_count() != 1:
		return 0
	var source := mesh.get_active_material(0) as StandardMaterial3D
	if source == null or source.has_meta(OVERRIDE) or source.has_meta(LookProfile.SOURCE_META):
		return 0
	var lit := source.duplicate() as StandardMaterial3D
	var bounce := Color(1.72, 2.24, 2.07)
	if key.begins_with("Bank_resin_hollow_"):
		bounce = Color(2.33, 1.94, 1.54)
	elif key.ends_with("_snow_pack"):
		bounce = Color(1.03, 1.10, 1.15)
	lit.albedo_color = source.albedo_color * bounce
	return _install(mesh, source, lit)


## Cool contact at the plinth, clear at eye height, a softer band under
## the beams. The profile is symmetric for either face of a partition.
static func _wall_light() -> GradientTexture2D:
	var falloff := Gradient.new()
	falloff.offsets = PackedFloat32Array([0.0, .044, .16, .26, .42, .50, .58, .74, .84, .956, 1.0])
	var base := Color("70657b")
	var foot := Color("a7a2b4")
	var hip := Color("e9e2e5")
	var mid := Color("fffdfd")
	var beam := Color("d4cdd9")
	falloff.colors = PackedColorArray([base, foot, hip, mid, beam, beam, beam, mid, hip, foot, base])
	var light := GradientTexture2D.new()
	light.gradient = falloff
	light.width = 2
	light.height = 128
	light.fill_from = Vector2.ZERO
	light.fill_to = Vector2.DOWN
	return light
