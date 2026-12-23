extends RefCounted
## The original fitted Human cuts lose their self-shadow on Low. Match
## their response to direct light without changing any dye material in place.
## Modern hair has its own shader and LODs. The two crests need no correction.
const SHADER := preload("res://src/actors/low_hair_light.gdshader")
const FINISH := preload("res://src/actors/hair_finish.gd")
const GROOM := preload("res://src/actors/portrait_hair.gdshader")
const PAINT := preload("res://src/actors/oldcraft_actor_style.gd")
const TABLE := "res://data/actors/low_hair_light.json"
const META := &"rl_shadowless_hair"
const INPUTS := [&"base_texture", &"normal_texture", &"use_texture", &"use_normal",
	&"hair_color", &"normal_scale", &"finish_specular", &"finish_roughness", &"grain_amount"]
static var _table := {}


static func _pair(values: Array) -> Vector2:
	return Vector2(float(values[0]), float(values[1]))


static func _length_delta(row: Array, length: float) -> Vector2:
	var x := clampf(length, 0.0, 100.0) / 25.0
	var i := mini(floori(x), 3)
	return _pair(row[i]).lerp(_pair(row[i + 1]), x - i)


## Each pair describes diffuse light and highlights, in that order.
## Interpolate the measured finish at default length. The length correction
## varies more slowly with finish and uses the same 5x5 grid for every cut.
static func response(sex: String, style: int, finish: int, length: float) -> Vector2:
	if _table.is_empty() and FileAccess.file_exists(TABLE):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(TABLE))
		if data is Dictionary:
			_table = data
	var key := "%s/%d" % [sex, style]
	var fit: Dictionary = _table.get("fits", {}).get(key, {})
	if fit.is_empty():
		return Vector2.ONE
	var levels: Array = _table.levels
	var s := clampi(finish, 0, 100)
	var i := clampi(levels.bsearch(s), 1, levels.size() - 1)
	var blend := inverse_lerp(float(levels[i - 1]), float(levels[i]), float(s))
	var value := _pair(fit.center[i - 1]).lerp(_pair(fit.center[i]), blend)
	if length != 50.0:
		var y := s / 25.0
		var j := mini(floori(y), 3)
		value += _length_delta(fit.delta[j], length).lerp(_length_delta(fit.delta[j + 1], length), y - j)
	return value.clamp(Vector2.ZERO, Vector2.ONE)


## A separate material keeps the per-surface dye, paint and normal scale.
## Both the classic and the slider finishes can be shared with another actor.
static func material(source: Material, light: Vector2) -> ShaderMaterial:
	if source == null:
		return null
	var result := ShaderMaterial.new()
	result.shader = SHADER
	if source is StandardMaterial3D:
		var base := source as StandardMaterial3D
		result.set_shader_parameter("base_texture", base.albedo_texture)
		result.set_shader_parameter("normal_texture", base.normal_texture)
		result.set_shader_parameter("use_texture", base.albedo_texture != null)
		result.set_shader_parameter("use_normal", base.normal_enabled and base.normal_texture != null)
		result.set_shader_parameter("normal_scale", base.normal_scale)
		result.set_shader_parameter("finish_roughness", base.roughness)
		result.set_shader_parameter("finish_specular", base.metallic_specular)
		result.set_shader_parameter("hair_color", base.albedo_color)
		result.set_shader_parameter("grain_amount", 0.0)
	elif source is ShaderMaterial and (source as ShaderMaterial).shader == GROOM:
		for name: StringName in INPUTS:
			var value: Variant = (source as ShaderMaterial).get_shader_parameter(name)
			if value != null:
				result.set_shader_parameter(name, value)
	else:
		return null
	result.set_shader_parameter("visibility", light)
	return result


static func apply(native_root: Node3D, skeleton: Skeleton3D, sex: String, look: Dictionary) -> void:
	var style := AppearanceVariants.hair_style(int(look.get("hair", 0)))
	if style < 1 or style > 8:
		return
	var holder := skeleton.get_node_or_null("AppearanceHair_%d" % style) as Node3D
	if holder == null or not holder.visible:
		return
	var light := response(sex, style, int(FINISH.resolve(look).s), CharacterProportions.value(look, "hair_length"))
	if light == Vector2.ONE:
		return
	var entries := []
	for child: Node in holder.get_children():
		var hair := child as MeshInstance3D
		if hair == null or hair.mesh == null or hair.material_override != null or hair.has_meta("rl_concept_hair"):
			continue
		# A newly groomed Classic surface normally gets the painted finish
		# after the quality pass. Read it first so the highlight and normal
		# limits agree both on creation and on a later quality switch.
		PAINT.apply_mesh_finish(hair)
		for index in hair.mesh.get_surface_count():
			var original := hair.get_surface_override_material(index)
			var adjusted := material(original, light)
			if adjusted != null:
				entries.append([weakref(hair), index, original, adjusted])
				hair.set_surface_override_material(index, adjusted)
	if not entries.is_empty():
		native_root.set_meta(META, entries)


static func restore(native_root: Node3D) -> void:
	if not native_root.has_meta(META):
		return
	for entry: Array in native_root.get_meta(META):
		var hair := (entry[0] as WeakRef).get_ref() as MeshInstance3D
		var index: int = entry[1]
		if hair != null and hair.mesh != null and index < hair.mesh.get_surface_count() \
				and hair.get_surface_override_material(index) == entry[3]:
			hair.set_surface_override_material(index, entry[2])
	native_root.remove_meta(META)
