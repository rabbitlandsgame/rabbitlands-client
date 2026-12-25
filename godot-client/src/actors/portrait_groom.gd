class_name PortraitGroom
extends RefCounted
## Once-on-change grooming of imported geometry. No rest pose, animation,
## equipment asset or source Mesh is modified. Bounded caches share derivatives.
##
## The hair finish is continuous (colour model spec revision 3, 2.9 and 4.7):
## a saved finish (hair_finish 0, typed on its own slider position, or
## guarded) runs develop's code exactly; any other slider position s blends
## the Swept and Tousled offsets by HairFinish.weights(s), gathers the female
## Buns updo by min(w_swept, 1), and draws portrait_hair.gdshader with its
## finish uniforms between the GLB material's Classic shading and Tousled /
## Swept's. Custom colours (AppearanceColours) give each draw path its dye.

const PROPORTIONS := preload("res://src/actors/character_proportions.gd")
const HAIR_SHADER := preload("res://src/actors/portrait_hair.gdshader")
const BEARD_SHADER := preload("res://src/actors/portrait_beard.gdshader")
const HAIR_FINISH := preload("res://src/actors/hair_finish.gd")
const COLOURS := preload("res://src/actors/appearance_colours.gd")
const AGE := preload("res://src/actors/character_age.gd")
const MESH_LODS := preload("res://src/actors/mesh_lods.gd")
## A face triangle is beard when any corner's coverage exceeds this.
const BEARD_TRIANGLE_COVERAGE := 0.15
## Tousled / Swept's portrait_hair.gdshader shading (the uniforms' defaults).
const FINISH_ROUGHNESS := 0.76
const FINISH_SPECULAR := 0.24
const FINISH_GRAIN := 0.05
const HAIR_CACHE_LIMIT := 40
const BEARD_CACHE_LIMIT := 32
const SOURCE_META := "portrait_groom_source"
static var _hair_meshes: Dictionary = {}
static var _beard_meshes: Dictionary = {}
static var _hair_materials: Dictionary = {}
static var _beard_materials: Dictionary = {}
static var _beard_base_material: ShaderMaterial

static func clear() -> void:
	_hair_meshes.clear()
	_beard_meshes.clear()
	_hair_materials.clear()
	_beard_materials.clear()
	_beard_base_material = null
	# Session teardown also forgets the LOD chains the beard, neck skin and
	# capes were derived through.
	MESH_LODS.clear()

static func cache_metrics() -> Dictionary:
	var bytes := 0
	for cache: Dictionary in [_hair_meshes, _beard_meshes]:
		for mesh: Mesh in cache.values():
			for surface: int in mesh.get_surface_count():
				for attribute: Variant in mesh.surface_get_arrays(surface):
					if attribute != null:
						bytes += attribute.to_byte_array().size()
	return {"hair_meshes": _hair_meshes.size(), "beard_meshes": _beard_meshes.size(), "array_bytes": bytes}

static func apply(native_root: Node3D, skeleton: Skeleton3D,
		appearance: Dictionary, model_config: Dictionary) -> void:
	if not is_instance_valid(native_root) or not is_instance_valid(skeleton):
		return
	# The first art pass is deliberately scoped to the two Human source bodies.
	if str(model_config.get("culture", "")) != "luminous" or str(model_config.get("bodyTemplate", "")) not in ["luminous_male", "luminous_female"]:
		return
	var head := skeleton.find_bone("Head")
	if head < 0:
		return
	var frame := skeleton.get_bone_global_rest(head)
	var body := native_root.find_child("body", true, false) as MeshInstance3D
	if body == null or body.mesh == null:
		return
	var eyes := native_root.find_child("eyes", true, false) as MeshInstance3D
	var eye_height := _eye_height(eyes, skeleton, frame, native_root)
	var color := AppearanceVariants.hair_color(int(appearance.get("hair", 0)))
	var detail := clampi(int(appearance.get("hair_detail", 0)), 0, 2)
	var hair_length := roundi(PROPORTIONS.value(appearance,"hair_length"))
	var hair_volume := roundi(PROPORTIONS.value(appearance,"hair_volume"))
	var updo := str(model_config.get("gender", "")) == "female" and AppearanceVariants.hair_style(int(appearance.get("hair", 0))) == 3
	var finish := HAIR_FINISH.resolve(appearance)
	var finish_s := int(finish.s) if bool(finish.custom) else -1
	var custom_colour := bool(COLOURS.hair(appearance, model_config).custom)
	var style_slot := AppearanceVariants.hair_style(int(appearance.get("hair", 0)))
	var hair_color := color
	if custom_colour:
		# P1 Classic at length and volume 50, P2 Classic shaped, P3 a finish.
		var path := "P3" if finish_s >= 0 or detail != 0 else ("P1" if hair_length == 50 and hair_volume == 50 else "P2")
		hair_color = COLOURS.hair_dye(appearance, model_config, path, style_slot,
			float(finish_s if finish_s >= 0 else HAIR_FINISH.enum_slider(detail)))
	hair_color = AGE.grey_colour(hair_color, AGE.amount(appearance, "hair_grey"))
	for node: Node in native_root.find_children("*", "MeshInstance3D", true, false):
		var hair := node as MeshInstance3D
		if hair.has_meta("rl_concept_hair"):
			continue
		if hair.get_parent() != null and str(hair.get_parent().name).begins_with("AppearanceHair_"):
			if style_slot == 9 and hair.mesh != null and hair.find_blend_shape_by_name(&"hl_length_p") >= 0:
				_groom_crest(hair, hair_length, hair_volume, int(finish.s), hair_color)
			elif finish_s >= 0:
				_groom_hair_finish(hair, skeleton, frame, eye_height, finish_s, hair_color, native_root, updo, hair_length, hair_volume)
			else:
				_groom_hair(hair, skeleton, frame, eye_height, detail, hair_color, native_root, updo, hair_length, hair_volume)
	var old := native_root.get_node_or_null("PortraitFacialHair")
	if old != null:
		native_root.remove_child(old)
		old.queue_free()
	var style := clampi(int(appearance.get("facial_hair", 0)), 0, 5)
	# Short stubble is opaque pigment on the existing skin material. Keeping a
	# sub-millimetre shell and high-frequency alpha scissor made it shimmer.
	if style in [0, 1]:
		return
	var transform := _to_root(skeleton, native_root).affine_inverse() * _to_root(body, native_root)
	var key := "%d:%d:%s" % [body.mesh.get_instance_id(), style, transform]
	var beard_mesh := _beard_meshes.get(key) as ArrayMesh
	var canonical_frame := PROPORTIONS.face_frame(native_root, skeleton)
	if beard_mesh == null:
		beard_mesh = _build_beard(body.mesh, transform, frame, eye_height, style, canonical_frame, PROPORTIONS.face_shape(appearance))
		if beard_mesh.get_surface_count() == 0:
			return
		_cache(_beard_meshes, key, beard_mesh, BEARD_CACHE_LIMIT)
	var beard := MeshInstance3D.new()
	beard.name = "PortraitFacialHair"
	var mouth_y:float=canonical_frame.get("mouth_y",eye_height-0.063)
	if custom_colour:
		# B1: a custom beard shows the hair's apparent colour (owner Q-N4).
		color = COLOURS.hair_dye(appearance, model_config, "B1", style)
	color = AGE.grey_colour(color, AGE.amount(appearance, "hair_grey"))
	var material_key := "%s:%d:%.5f:%.5f" % [COLOURS.colour_key(color), style, eye_height,mouth_y]
	var material := _beard_materials.get(material_key) as ShaderMaterial
	if material == null:
		material = ShaderMaterial.new()
		material.shader = BEARD_SHADER
		material.set_shader_parameter("hair_color", color)
		material.set_shader_parameter("eye_height", eye_height)
		material.set_shader_parameter("mouth_height",mouth_y)
		material.set_shader_parameter("style", style)
		_cache(_beard_materials, material_key, material, 128)
	beard.material_override = material
	beard.mesh = beard_mesh
	beard.skin = body.skin
	beard.layers = body.layers
	beard.cast_shadow = body.cast_shadow
	beard.extra_cull_margin = 0.04
	beard.set_meta("portrait_groom", true)
	beard.set_meta("uncovered_head_visible", true)
	native_root.add_child(beard)
	beard.transform = _to_root(body, native_root)
	beard.skeleton = beard.get_path_to(skeleton)

static func _eye_height(eyes: MeshInstance3D, skeleton: Skeleton3D,
		frame: Transform3D, native_root: Node3D) -> float:
	if eyes == null or eyes.mesh == null:
		return 0.075
	var to_head := frame.affine_inverse() * _to_root(skeleton, native_root).affine_inverse() * _to_root(eyes, native_root)
	var total := 0.0
	var count := 0
	var eye_source := eyes.get_meta(PROPORTIONS.SOURCE_META,eyes.mesh) as Mesh
	for surface: int in eye_source.get_surface_count():
		var arrays := eye_source.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for index: int in indices:
			total += (to_head * points[index]).y
			count += 1
	return total / float(count) if count > 0 else 0.075

## The eight classic locks have their own scalp-relative shapes. Applying
## the whole-head sizing field a second time would lift the short roots.
static func _groom_crest(hair: MeshInstance3D, length: int, width: int, finish: int, dye: Color) -> void:
	var source := hair.mesh
	hair.set_meta(SOURCE_META, source)
	hair.material_override = null
	var size := Vector2(length - 50, width - 50) / 50.0
	var weights := HAIR_FINISH.weights(finish) / HAIR_FINISH.E_MAX
	var values := {
		&"hl_length_p": maxf(0.0, size.x), &"hl_length_n": maxf(0.0, -size.x),
		&"hl_volume_p": maxf(0.0, size.y), &"hl_volume_n": maxf(0.0, -size.y),
		&"hl_swept": weights.x, &"hl_tousled": weights.y,
	}
	for key: StringName in values:
		var index := hair.find_blend_shape_by_name(key)
		if index >= 0:
			hair.set_blend_shape_value(index, values[key])
	if finish != 50:
		_finish_materials(hair, source, finish, dye)
	else:
		_classic_materials(hair, source, dye)


static func _classic_materials(hair: MeshInstance3D, source: Mesh, color: Color) -> void:
	for surface: int in source.get_surface_count():
		var original := source.surface_get_material(surface) as StandardMaterial3D
		if original != null:
			var tinted := original.duplicate() as StandardMaterial3D
			tinted.albedo_color = original.albedo_color * color
			hair.set_surface_override_material(surface, tinted)


static func _groom_hair(hair: MeshInstance3D, skeleton: Skeleton3D,
		frame: Transform3D, eye_height: float, detail: int, color: Color, native_root: Node3D, updo: bool, hair_length: int = 50, hair_volume: int = 50) -> void:
	if hair.mesh == null:
		return
	if not hair.has_meta(SOURCE_META):
		hair.set_meta(SOURCE_META, hair.mesh)
	var source := hair.get_meta(SOURCE_META) as Mesh
	# The production actor's tint pass installs a whole-instance override.
	# Grooming owns the material on each imported surface from here onward.
	hair.material_override = null
	if detail == 0 and hair_length == 50 and hair_volume == 50:
		hair.mesh = source
		_classic_materials(hair, source, color)
		return
	var to_head := frame.affine_inverse() * _to_root(skeleton, native_root).affine_inverse() * _to_root(hair, native_root)
	var from_head := to_head.affine_inverse()
	var key := "%d:%d:%s:%d:%d" % [source.get_instance_id(), detail, to_head,hair_length,hair_volume]
	var groomed := _hair_meshes.get(key) as ArrayMesh
	if groomed == null:
		groomed = ArrayMesh.new()
		for surface: int in source.get_surface_count():
			var arrays := source.surface_get_arrays(surface).duplicate(true)
			var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT] if arrays[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
			var buns := _bun_groups(arrays, to_head) if updo and detail == 2 else {}
			var normal_to_head := to_head.basis.inverse().transposed()
			var normal_from_head := from_head.basis.inverse().transposed()
			for index: int in positions.size():
				var local := to_head * positions[index]
				var moved := _hair_point(local, eye_height, detail) if detail > 0 else local
				var bun := int(buns.vertices[index]) if not buns.is_empty() else 0
				if bun > 0:
					moved = _bun_point(local, bun, buns.centres[bun])
				var groomed_point := moved
				moved = _size_hair_point(moved,eye_height,hair_length,hair_volume)
				positions[index] = from_head * moved
				var epsilon := 0.0001
				var jacobian := Basis(((_hair_point(local + Vector3.RIGHT * epsilon, eye_height, detail) if detail > 0 else local + Vector3.RIGHT * epsilon) - groomed_point) / epsilon,
					((_hair_point(local + Vector3.UP * epsilon, eye_height, detail) if detail > 0 else local + Vector3.UP * epsilon) - groomed_point) / epsilon,
					((_hair_point(local + Vector3.BACK * epsilon, eye_height, detail) if detail > 0 else local + Vector3.BACK * epsilon) - groomed_point) / epsilon)
				if bun > 0:
					jacobian = Basis.from_scale(Vector3(0.82, 0.90, 0.82) if bun == 1 else Vector3(0.64, 0.75, 0.70))
				if hair_length != 50 or hair_volume != 50:
					jacobian = _size_hair_jacobian(groomed_point,eye_height,hair_length,hair_volume) * jacobian
				if normals.size() == positions.size():
					normals[index] = (normal_from_head * jacobian.inverse().transposed() * normal_to_head * normals[index]).normalized()
				if tangents.size() == positions.size() * 4:
					var tangent := Vector3(tangents[index * 4], tangents[index * 4 + 1], tangents[index * 4 + 2])
					tangent = (from_head.basis * jacobian * to_head.basis * tangent).normalized()
					for component: int in 3:
						tangents[index * 4 + component] = tangent[component]
			arrays[Mesh.ARRAY_VERTEX] = positions
			arrays[Mesh.ARRAY_NORMAL] = normals
			if not tangents.is_empty():
				arrays[Mesh.ARRAY_TANGENT] = tangents
			# Imported UV/skin arrays and LODs remain intact. Smooth sculpting
			# transforms the authored shading frame without changing binding.
			groomed.add_surface_from_arrays(source.surface_get_primitive_type(surface), arrays,
				[], _lods(source, surface), source.surface_get_format(surface) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
			groomed.surface_set_material(surface, source.surface_get_material(surface))
		_cache(_hair_meshes, key, groomed, HAIR_CACHE_LIMIT)
	hair.mesh = groomed
	if detail == 0:
		_classic_materials(hair, source, color)
		return
	for surface: int in source.get_surface_count():
		var original := source.surface_get_material(surface) as StandardMaterial3D
		if original == null:
			continue
		var material_key := "%d:%s" % [original.get_instance_id(), COLOURS.colour_key(color)]
		var material := _hair_materials.get(material_key) as ShaderMaterial
		if material == null:
			material = ShaderMaterial.new()
			material.shader = HAIR_SHADER
			if original.albedo_texture != null:
				material.set_shader_parameter("base_texture", original.albedo_texture)
			material.set_shader_parameter("use_texture", original.albedo_texture != null)
			material.set_shader_parameter("hair_color", color * original.albedo_color)
			if original.normal_texture != null:
				material.set_shader_parameter("normal_texture", original.normal_texture)
			material.set_shader_parameter("use_normal", original.normal_enabled and original.normal_texture != null)
			material.set_shader_parameter("normal_scale", minf(original.normal_scale, 0.8))
			_cache(_hair_materials, material_key, material, 128)
		hair.set_surface_override_material(surface, material)

## Cheap shared selection field. The hairline roots stay fixed; extra length
## carries existing nape/temple pieces downward and volume lofts the crown.
static func _size_hair_point(point: Vector3, eye_y: float, length: int, volume: int) -> Vector3:
	if length == 50 and volume == 50: return point
	var amount := float(length-50)/50.0
	var back := 1.0-smoothstep(-0.025,0.055,point.z)
	var sides := smoothstep(0.055,0.090,absf(point.x))
	var low := 1.0-smoothstep(eye_y+0.025,eye_y+0.095,point.y)
	point.y -= amount*maxf(0.0,eye_y+0.075-point.y)*0.40*maxf(back,sides)*low
	var loft := float(volume-50)/50.0
	var crown := smoothstep(eye_y-0.005,eye_y+0.070,point.y)
	var radial := Vector3(point.x,(point.y-eye_y)*0.6,point.z+0.025).normalized()
	point += radial*crown*loft*(0.010 if loft>0.0 else 0.0015)
	return point
static func _size_hair_jacobian(point: Vector3, eye_y: float, length: int, volume: int) -> Basis:
	if length == 50 and volume == 50: return Basis.IDENTITY
	var e:=0.0001
	var p:=_size_hair_point(point,eye_y,length,volume)
	return Basis((_size_hair_point(point+Vector3.RIGHT*e,eye_y,length,volume)-p)/e,
		(_size_hair_point(point+Vector3.UP*e,eye_y,length,volume)-p)/e,
		(_size_hair_point(point+Vector3.BACK*e,eye_y,length,volume)-p)/e)

static func _hair_point(point: Vector3, eye_height: float, detail: int) -> Vector3:
	var crown := smoothstep(eye_height - 0.005, eye_height + 0.07, point.y)
	var fringe := smoothstep(-0.01, 0.065, point.z) * crown
	if detail == 1:
		var lock := 0.5 + 0.5 * sin(point.x * 125.0 + point.z * 78.0)
		var offset := Vector3(sin(point.z * 63.0 + point.x * 31.0) * 0.004,
			0.004 + lock * 0.012, sin(point.x * 107.0) * 0.004) * crown
		offset.y -= fringe * (0.004 + 0.010 * pow(sin(point.x * 120.0 + 0.8), 2.0))
		offset.x += sin(point.y * 44.0) * 0.004 * fringe
		return point + offset
	return point + Vector3(0.012 * fringe, 0.005 * crown, -0.008 * fringe)

## Tousled's offset from the point (develop's _hair_point detail 1, as an offset).
static func _tousled_offset(point: Vector3, eye_height: float) -> Vector3:
	var crown := smoothstep(eye_height - 0.005, eye_height + 0.07, point.y)
	var fringe := smoothstep(-0.01, 0.065, point.z) * crown
	var lock := 0.5 + 0.5 * sin(point.x * 125.0 + point.z * 78.0)
	var offset := Vector3(sin(point.z * 63.0 + point.x * 31.0) * 0.004,
		0.004 + lock * 0.012, sin(point.x * 107.0) * 0.004) * crown
	offset.y -= fringe * (0.004 + 0.010 * pow(sin(point.x * 120.0 + 0.8), 2.0))
	offset.x += sin(point.y * 44.0) * 0.004 * fringe
	return offset

## Swept's offset from the point (develop's _hair_point detail 2, as an offset).
static func _swept_offset(point: Vector3, eye_height: float) -> Vector3:
	var crown := smoothstep(eye_height - 0.005, eye_height + 0.07, point.y)
	var fringe := smoothstep(-0.01, 0.065, point.z) * crown
	return Vector3(0.012 * fringe, 0.005 * crown, -0.008 * fringe)

## A slider position's blended finish: the point plus w_swept Swept offsets and
## w_tousled Tousled offsets (HairFinish.weights).
static func _finish_point(point: Vector3, eye_height: float, weights: Vector2) -> Vector3:
	var moved := point
	if weights.x > 0.0:
		moved += _swept_offset(point, eye_height) * weights.x
	if weights.y > 0.0:
		moved += _tousled_offset(point, eye_height) * weights.y
	return moved

static func _lerp_basis(a: Basis, b: Basis, weight: float) -> Basis:
	return Basis(a.x.lerp(b.x, weight), a.y.lerp(b.y, weight), a.z.lerp(b.z, weight))

## A custom hair finish slider position s (not one of the three saved
## finishes): develop's grooming with the finish blended continuously, the
## female Buns updo gathered by min(w_swept, 1), and portrait_hair.gdshader with
## its finish uniforms between the GLB material's own (Classic) shading and
## Tousled / Swept's by w = min(1, w_swept + w_tousled). Length and volume
## apply after the blend, as for the saved finishes.
static func _groom_hair_finish(hair: MeshInstance3D, skeleton: Skeleton3D, frame: Transform3D,
		eye_height: float, s: int, color: Color, native_root: Node3D, updo: bool,
		hair_length: int = 50, hair_volume: int = 50) -> void:
	if hair.mesh == null:
		return
	if not hair.has_meta(SOURCE_META):
		hair.set_meta(SOURCE_META, hair.mesh)
	var source := hair.get_meta(SOURCE_META) as Mesh
	hair.material_override = null
	var weights := HAIR_FINISH.weights(s)
	var gather := minf(weights.x, 1.0)
	var to_head := frame.affine_inverse() * _to_root(skeleton, native_root).affine_inverse() * _to_root(hair, native_root)
	var from_head := to_head.affine_inverse()
	var key := "%d:s%d:%s:%d:%d:%.5f" % [source.get_instance_id(), s, to_head, hair_length, hair_volume, eye_height]
	var groomed := _hair_meshes.get(key) as ArrayMesh
	if groomed == null:
		groomed = ArrayMesh.new()
		for surface: int in source.get_surface_count():
			var arrays := source.surface_get_arrays(surface).duplicate(true)
			var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT] if arrays[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
			var buns := _bun_groups(arrays, to_head) if updo and gather > 0.0 else {}
			var normal_to_head := to_head.basis.inverse().transposed()
			var normal_from_head := from_head.basis.inverse().transposed()
			var epsilon := 0.0001
			for index: int in positions.size():
				var local := to_head * positions[index]
				var moved := _finish_point(local, eye_height, weights)
				var jacobian := Basis((_finish_point(local + Vector3.RIGHT * epsilon, eye_height, weights) - moved) / epsilon,
					(_finish_point(local + Vector3.UP * epsilon, eye_height, weights) - moved) / epsilon,
					(_finish_point(local + Vector3.BACK * epsilon, eye_height, weights) - moved) / epsilon)
				var bun := int(buns.vertices[index]) if not buns.is_empty() else 0
				if bun > 0:
					moved = moved.lerp(_bun_point(local, bun, buns.centres[bun]), gather)
					jacobian = _lerp_basis(jacobian, Basis.from_scale(Vector3(0.82, 0.90, 0.82) if bun == 1 else Vector3(0.64, 0.75, 0.70)), gather)
				var groomed_point := moved
				moved = _size_hair_point(moved, eye_height, hair_length, hair_volume)
				positions[index] = from_head * moved
				if hair_length != 50 or hair_volume != 50:
					jacobian = _size_hair_jacobian(groomed_point, eye_height, hair_length, hair_volume) * jacobian
				if normals.size() == positions.size():
					normals[index] = (normal_from_head * jacobian.inverse().transposed() * normal_to_head * normals[index]).normalized()
				if tangents.size() == positions.size() * 4:
					var tangent := Vector3(tangents[index * 4], tangents[index * 4 + 1], tangents[index * 4 + 2])
					tangent = (from_head.basis * jacobian * to_head.basis * tangent).normalized()
					for component: int in 3:
						tangents[index * 4 + component] = tangent[component]
			arrays[Mesh.ARRAY_VERTEX] = positions
			arrays[Mesh.ARRAY_NORMAL] = normals
			if not tangents.is_empty():
				arrays[Mesh.ARRAY_TANGENT] = tangents
			groomed.add_surface_from_arrays(source.surface_get_primitive_type(surface), arrays,
				[], _lods(source, surface), source.surface_get_format(surface) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
			groomed.surface_set_material(surface, source.surface_get_material(surface))
		_cache(_hair_meshes, key, groomed, HAIR_CACHE_LIMIT)
	hair.mesh = groomed
	_finish_materials(hair, source, s, color)


static func _finish_materials(hair: MeshInstance3D, source: Mesh, s: int, color: Color) -> void:
	var w := HAIR_FINISH.material_weight(s)
	for surface: int in source.get_surface_count():
		var original := source.surface_get_material(surface) as StandardMaterial3D
		if original == null:
			continue
		var material_key := "%d:%s:s%d" % [original.get_instance_id(), COLOURS.colour_key(color), s]
		var material := _hair_materials.get(material_key) as ShaderMaterial
		if material == null:
			material = ShaderMaterial.new()
			material.shader = HAIR_SHADER
			if original.albedo_texture != null:
				material.set_shader_parameter("base_texture", original.albedo_texture)
			material.set_shader_parameter("use_texture", original.albedo_texture != null)
			material.set_shader_parameter("hair_color", color * original.albedo_color)
			if original.normal_texture != null:
				material.set_shader_parameter("normal_texture", original.normal_texture)
			material.set_shader_parameter("use_normal", original.normal_enabled and original.normal_texture != null)
			material.set_shader_parameter("normal_scale", minf(original.normal_scale, 0.8))
			# Classic is the GLB material's own shading; Tousled / Swept the
			# shader's defaults; between them by the finish weight.
			material.set_shader_parameter("finish_roughness", lerpf(original.roughness, FINISH_ROUGHNESS, w))
			material.set_shader_parameter("finish_specular", lerpf(original.metallic_specular, FINISH_SPECULAR, w))
			material.set_shader_parameter("grain_amount", FINISH_GRAIN * w)
			_cache(_hair_materials, material_key, material, 128)
		hair.set_surface_override_material(surface, material)

static func _build_beard(source: Mesh, mesh_to_skeleton: Transform3D,
		frame: Transform3D, eye_height: float, style: int, face_frame: Dictionary = {}, face_shape: Variant = Vector3.ZERO) -> ArrayMesh:
	var result := ArrayMesh.new()
	var to_head := frame.affine_inverse() * mesh_to_skeleton
	var from_head := to_head.affine_inverse()
	# Each retained triangle and all skin influences come from the imported
	# lower face. Geometry is fitted after face sculpting, including other races.
	for surface: int in source.get_surface_count():
		var input := source.surface_get_arrays(surface)
		var points: PackedVector3Array = input[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = input[Mesh.ARRAY_NORMAL]
		var indices: PackedInt32Array = input[Mesh.ARRAY_INDEX]
		var selected := PackedInt32Array()
		var coverage := PackedFloat32Array()
		var canonical_points := PackedVector3Array()
		_sample_beard(points, to_head, eye_height, style, face_frame, face_shape, canonical_points, coverage)
		for triangle: int in range(0, indices.size() - 2, 3):
			if maxf(coverage[indices[triangle]], maxf(coverage[indices[triangle + 1]], coverage[indices[triangle + 2]])) > BEARD_TRIANGLE_COVERAGE:
				selected.append_array(indices.slice(triangle, triangle + 3))
		if selected.is_empty():
			continue
		# Refine only the retained imported lower-face patch. The original
		# source stays unchanged; all UV-independent attributes and full skin
		# influences interpolate over its existing triangles.
		var refined := _subdivide_patch(input, selected)
		points = refined.points
		normals = refined.normals
		selected = refined.indices
		input[Mesh.ARRAY_BONES] = refined.bones
		input[Mesh.ARRAY_WEIGHTS] = refined.weights
		_sample_beard(points, to_head, eye_height, style, face_frame, face_shape, canonical_points, coverage)
		var remap: Dictionary = {}
		var vertex := PackedVector3Array()
		var normal := PackedVector3Array()
		var uv := PackedVector2Array()
		var canonical_uv := PackedVector2Array()
		var colors := PackedColorArray()
		var bones := PackedInt32Array()
		var weights := PackedFloat32Array()
		var mapped := PackedInt32Array()
		var influences := 0
		if input[Mesh.ARRAY_BONES] != null:
			influences = (input[Mesh.ARRAY_BONES] as PackedInt32Array).size() / points.size()
		for source_index: int in selected:
			if not remap.has(source_index):
				remap[source_index] = vertex.size()
				var local := to_head * points[source_index]
				var original_local := local
				var canonical := canonical_points[source_index]
				var direction := (to_head.basis * normals[source_index]).normalized()
				var lower := 1.0 - smoothstep(eye_height - 0.095, eye_height - 0.045, local.y)
				var length: float = [0.0, 0.0011, 0.0035, 0.005, 0.007, 0.014][style]
				if style == 5:
					# Keep the cheek/sideburn close and carry length at the central
					# chin, instead of expanding the whole jaw as a squared shell.
					length *= 0.22 + 0.78 * (1.0 - smoothstep(0.018, 0.066, absf(local.x)))
				var amount := coverage[source_index]
				local += direction * (0.0008 + length * amount * (0.35 + 0.65 * lower))
				if style in [3, 4, 5]:
					local.y -= lower * length * amount * 0.65
					local.x *= 1.0 - lower * amount * (0.08 if style == 5 else 0.03)
				vertex.append(from_head * local)
				normal.append(normals[source_index])
				uv.append(Vector2(original_local.x, original_local.y))
				canonical_uv.append(Vector2(canonical.x,canonical.y))
				colors.append(Color(amount, original_local.z + 0.2, canonical.z+0.2, 1))
				for influence: int in influences:
					bones.append(input[Mesh.ARRAY_BONES][source_index * influences + influence])
					weights.append(input[Mesh.ARRAY_WEIGHTS][source_index * influences + influence])
			mapped.append(int(remap[source_index]))
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertex
		arrays[Mesh.ARRAY_NORMAL] = normal
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_TEX_UV2] = canonical_uv
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = mapped
		if influences > 0:
			arrays[Mesh.ARRAY_BONES] = bones
			arrays[Mesh.ARRAY_WEIGHTS] = weights
		MESH_LODS.add_surface(result, Mesh.PRIMITIVE_TRIANGLES, arrays, [],
			_beard_lods(source, surface, coverage, remap),
			Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if influences == 8 else 0)
		if _beard_base_material == null:
			_beard_base_material = ShaderMaterial.new()
			_beard_base_material.shader = BEARD_SHADER
		result.surface_set_material(result.get_surface_count() - 1, _beard_base_material)
	return result

## The face's LOD levels cut to the beard (actor LODs C6): a level triangle is
## beard by the base rule (any corner's coverage above the threshold) and only
## when the beard holds all three corners, renumbered onto the beard's
## vertices. The beard then steps down with the face it sits on, and stays on
## it; a face without chains gives a beard without chains, as before.
static func _beard_lods(source: Mesh, surface: int, coverage: PackedFloat32Array,
		remap: Dictionary) -> Dictionary:
	var parent := MESH_LODS.read(source, surface)
	if parent.is_empty():
		return {}
	var map := PackedInt32Array()
	map.resize(coverage.size())
	map.fill(-1)
	for index: int in remap:
		map[index] = int(remap[index])
	var size := coverage.size()
	var selected := {}
	for edge: Variant in parent:
		var chain: PackedInt32Array = parent[edge]
		var kept := PackedInt32Array()
		for triangle: int in range(0, chain.size() - 2, 3):
			var a := chain[triangle]
			var b := chain[triangle + 1]
			var c := chain[triangle + 2]
			if a < 0 or b < 0 or c < 0 or a >= size or b >= size or c >= size:
				continue
			if maxf(coverage[a], maxf(coverage[b], coverage[c])) > BEARD_TRIANGLE_COVERAGE:
				kept.append(a)
				kept.append(b)
				kept.append(c)
		selected[edge] = kept
	return MESH_LODS.remap(selected, map)

# Subdivision appends edge midpoints without moving the original vertices.
# Invert the sculpt once per point, sharing that sample between the triangle
# mask, the refined shell and its canonical texture coordinates.
static func _sample_beard(points: PackedVector3Array, to_head: Transform3D, eye_height: float,
		style: int, face_frame: Dictionary, face_shape: Variant, canonical: PackedVector3Array,
		coverage: PackedFloat32Array) -> void:
	var start := coverage.size()
	var mouth_y := float(face_frame.get("mouth_y", eye_height - 0.063))
	coverage.resize(points.size())
	canonical.resize(points.size())
	for i in range(start, points.size()):
		var point := to_head * points[i]
		if not face_frame.is_empty():
			point = PROPORTIONS.inverse_face_point(point, face_frame, face_shape)
		canonical[i] = point
		coverage[i] = _beard_coverage(point, eye_height, style, mouth_y)

static func _beard_coverage(point: Vector3, eye_height: float, style: int, mouth_y: float = NAN) -> float:
	if is_finite(mouth_y):point.y+=eye_height-0.063-mouth_y
	var y := point.y - eye_height
	var x := absf(point.x)
	if style == 5:
		return _full_beard_coverage(point, eye_height)
	var front := smoothstep(-0.012, 0.014, point.z)
	var edge := 1.0 - smoothstep(0.065, 0.085, x)
	var bottom := smoothstep(-0.123, -0.100, y)
	var cheek_top := -0.060 + 0.028 * smoothstep(0.015, 0.060, x)
	var jaw := 1.0 - smoothstep(cheek_top - 0.005, cheek_top + 0.006, y)
	var mouth := sqrt(pow(point.x / 0.024, 2.0) + pow((y + 0.063) / 0.008, 2.0))
	var lips_clear := smoothstep(0.90, 1.25, mouth)
	var moustache := smoothstep(-0.066, -0.060, y) * (1.0 - smoothstep(-0.047, -0.040, y))
	moustache *= 1.0 - smoothstep(0.030, 0.046, x)
	var mask := maxf(jaw * lips_clear, moustache)
	if style == 2:
		mask = _moustache_coverage(x, y)
	elif style == 3:
		var chin := (1.0 - smoothstep(-0.081, -0.070, y)) * lips_clear
		mask = maxf(chin * (1.0 - smoothstep(0.026, 0.042, x)), _moustache_coverage(x, y))
	return clampf(mask * front * edge * bottom, 0.0, 1.0)

static func _moustache_coverage(x: float, y: float) -> float:
	# Leave enough of the skinned face under the whiskers to give the
	# centre a soft part. The fragment mask tapers the two outer tips.
	var centre := -0.051 - 0.014 * pow(clampf(x / 0.042, 0, 1), 1.65)
	var mask := smoothstep(centre - 0.010, centre - 0.004, y)
	mask *= 1.0 - smoothstep(centre + 0.003, centre + 0.009, y)
	return mask * (1.0 - smoothstep(0.035, 0.047, x))

static func _full_beard_coverage(point: Vector3, eye_height: float) -> float:
	var y := point.y - eye_height
	var x := absf(point.x)
	var front := smoothstep(-0.012, 0.014, point.z)
	# A rising curved cheek edge leaves the mouth and cheek plane readable.
	# The central beard begins below the lower lip; the moustache is separate.
	var cheek_top := -0.073 + 0.033 * smoothstep(0.014, 0.070, x)
	var jaw := 1.0 - smoothstep(cheek_top - 0.003, cheek_top + 0.004, y)
	var mouth := sqrt(pow(point.x / 0.024, 2.0) + pow((y + 0.063) / 0.008, 2.0))
	jaw *= smoothstep(0.95, 1.18, mouth)
	var moustache := _moustache_coverage(x, y)
	var soul := (1.0 - smoothstep(0.007, 0.012, x)) * smoothstep(-0.098, -0.088, y)
	soul *= 1.0 - smoothstep(-0.082, -0.075, y)
	var sideburn := smoothstep(0.056, 0.064, x) * (1.0 - smoothstep(0.075, 0.082, x))
	sideburn *= smoothstep(-0.083, -0.064, y) * (1.0 - smoothstep(0.015, 0.033, y))
	sideburn *= smoothstep(-0.010, -0.002, point.z) * (1.0 - smoothstep(0.010, 0.018, point.z))
	var edge := 1.0 - smoothstep(0.073, 0.086, x)
	var lower_edge := -0.145 + 0.030*smoothstep(0.018,0.070,x)
	var bottom := smoothstep(lower_edge-0.010,lower_edge+0.010,y)
	return clampf(maxf(maxf(jaw, maxf(moustache, soul)) * front, sideburn) * edge * bottom, 0.0, 1.0)

static func _subdivide_patch(input: Array, selected: PackedInt32Array) -> Dictionary:
	var points: PackedVector3Array = input[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = input[Mesh.ARRAY_NORMAL]
	var bones: PackedInt32Array = input[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = input[Mesh.ARRAY_WEIGHTS]
	var influences := bones.size() / points.size()
	var edge_ids: Dictionary = {}
	var edges: Array[Vector2i] = []
	var indices := PackedInt32Array()
	for triangle: int in range(0, selected.size(), 3):
		var a := selected[triangle]
		var b := selected[triangle + 1]
		var c := selected[triangle + 2]
		var mid := PackedInt32Array()
		for pair: Vector2i in [Vector2i(a, b), Vector2i(b, c), Vector2i(c, a)]:
			var edge := Vector2i(mini(pair.x, pair.y), maxi(pair.x, pair.y))
			if not edge_ids.has(edge):
				edge_ids[edge] = points.size() + edges.size()
				edges.append(edge)
			mid.append(edge_ids[edge])
		indices.append_array(PackedInt32Array([a, mid[0], mid[2], mid[0], b, mid[1],
			mid[2], mid[1], c, mid[0], mid[1], mid[2]]))
	var original_size := points.size()
	points.resize(original_size + edges.size())
	normals.resize(points.size())
	bones.resize(points.size() * influences)
	weights.resize(bones.size())
	for edge_index: int in edges.size():
		var edge := edges[edge_index]
		var next := original_size + edge_index
		points[next] = (points[edge.x] + points[edge.y]) * 0.5
		normals[next] = (normals[edge.x] + normals[edge.y]).normalized()
		var combined: Dictionary = {}
		for source_index: int in [edge.x, edge.y]:
			for influence: int in influences:
				var offset := source_index * influences + influence
				var joint := bones[offset]
				combined[joint] = float(combined.get(joint, 0.0)) + weights[offset] * 0.5
		var joint_ids: Array = combined.keys()
		joint_ids.sort_custom(func(first: int, second: int) -> bool: return combined[first] > combined[second])
		var total := 0.0
		for slot: int in mini(influences, joint_ids.size()):
			total += float(combined[joint_ids[slot]])
		for slot: int in influences:
			var offset := next * influences + slot
			bones[offset] = int(joint_ids[slot]) if slot < joint_ids.size() else 0
			weights[offset] = float(combined[joint_ids[slot]]) / maxf(total, 0.00001) if slot < joint_ids.size() else 0.0
	return {"points": points, "normals": normals, "bones": bones, "weights": weights, "indices": indices}

static func _lods(source: Mesh, surface: int) -> Dictionary:
	return preload("res://src/actors/torso_body_cover.gd")._surface_lods(source, surface)

static func _cache(cache: Dictionary, key: String, value: Resource, limit: int) -> void:
	if cache.size() >= limit:
		cache.erase(cache.keys()[0])
	cache[key] = value

static func _to_root(node: Node3D, root: Node3D) -> Transform3D:
	var result := Transform3D.IDENTITY
	var cursor: Node = node
	while cursor != root and cursor != null:
		if cursor is Node3D:
			result = (cursor as Node3D).transform * result
		cursor = cursor.get_parent()
	return result

static func _bun_point(point: Vector3, bun: int, centre: Vector3) -> Vector3:
	# Both imported side coils overlap at the rear crown as one asymmetric
	# loose updo. Their connected cap and face-framing locks stay authored.
	var target := Vector3(-0.012, 0.218, -0.082) if bun == 1 else Vector3(0.015, 0.220, -0.105)
	var scale := Vector3(0.82, 0.90, 0.82) if bun == 1 else Vector3(0.64, 0.75, 0.70)
	return target + (point - centre) * scale

static func _bun_groups(arrays: Array, to_head: Transform3D) -> Dictionary:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var parents := PackedInt32Array()
	parents.resize(points.size())
	var ranks := PackedByteArray()
	ranks.resize(points.size())
	var weld: Dictionary = {}
	for index: int in points.size():
		var key := Vector3i((points[index] * 100000.0).round())
		parents[index] = int(weld.get(key, index))
		weld[key] = parents[index]
	for triangle: int in range(0, indices.size(), 3):
		var first := _component_root(parents, indices[triangle])
		for corner: int in [1, 2]:
			var second := _component_root(parents, indices[triangle + corner])
			if first == second:
				continue
			if ranks[first] < ranks[second]:
				parents[first] = second
				first = second
			else:
				parents[second] = first
				if ranks[first] == ranks[second]:
					ranks[first] += 1
	var bounds: Dictionary = {}
	for index: int in points.size():
		var component := _component_root(parents, index)
		var point := to_head * points[index]
		var box: Dictionary = bounds.get(component, {"low": point, "high": point, "sum": Vector3.ZERO, "count": 0})
		box.low = (box.low as Vector3).min(point)
		box.high = (box.high as Vector3).max(point)
		box.sum += point
		box.count += 1
		bounds[component] = box
	var selected: Dictionary = {}
	var centres: Dictionary = {}
	for component: int in bounds:
		var box: Dictionary = bounds[component]
		if box.count < 500 or box.high.z > -0.035 or box.low.y < 0.075:
			continue
		var side := 1 if box.high.x < -0.055 else (2 if box.low.x > 0.055 else 0)
		if side > 0:
			selected[component] = side
			centres[side] = box.sum / float(box.count)
	var vertices := PackedByteArray()
	vertices.resize(points.size())
	for index: int in points.size():
		vertices[index] = int(selected.get(_component_root(parents, index), 0))
	return {"vertices": vertices, "centres": centres}

static func _component_root(parents: PackedInt32Array, index: int) -> int:
	while parents[index] != index:
		index = parents[index]
	return index
