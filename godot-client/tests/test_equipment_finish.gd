extends SceneTree
## Live attachments, including the off-hand copies, both pack and quiver
## skeletons, and the bow the combat presentation installs while drawing.
const Stage := preload("res://prototypes/rl_heads/rl_head_stage.gd")
const Gear := preload("res://src/actors/equipment_finish.gd")
const Worn := preload("res://src/actors/worn_garment.gd")
const Bow := preload("res://src/actors/ranger_bow_3d.gd")
var checks := 0
var problems := 0
var hand := 0
var back := 0


func _init() -> void:
	call_deferred("_run")


func _check(ok: bool, detail: String) -> void:
	checks += 1
	if not ok:
		problems += 1
		push_error(detail)


func _run() -> void:
	var stage := Node3D.new()
	root.add_child(stage)
	var catalog: Dictionary = Stage.data("equipment").models
	var actor := Stage.spawn(stage, "male", {}, {}, 1)
	var carried := {}
	for key: String in catalog:
		var part := key.get_slice(":", 0).to_int()
		if part not in [0, 1]: continue
		var visual := key.get_slice(":", 1).to_int()
		var path := str(catalog[key].scene)
		actor.apply_equipment_visuals({part: visual})
		var material := _inspect(actor, part, key, Gear.FINISH)
		if material != null:
			hand += 1
			_check(material.get_shader_parameter("pickaxe") == (key in ["0:194", "1:240"]),
				key + " only the two fitted picks use the wooden handle and iron head")
			if carried.has(path):
				_check(carried[path] == material, key + " shares the main-hand finish")
			carried[path] = material
		await process_frame
	_check(hand >= 134, "all current hand items")
	_check_rim()
	var bow := Bow.new()
	stage.add_child(bow)
	for path: String in Bow.CURRENT_BOWS:
		bow.set_asset(path)
		var limbs := bow._limbs
		_check(limbs != null and limbs.get_blend_shape_count() == 3, path + " draw shapes")
		if limbs != null:
			_check(limbs.get_active_material(0) == carried.get(path), path + " carries its finish into draw")
		var string := bow.bow.find_child("RestString", true, false) as Node3D
		_check(string == null or not string.visible, path + " retains a single string")
		await process_frame
	bow.free()
	actor.free()
	for sex: String in ["male", "female"]:
		actor = Stage.spawn(stage, sex, {}, {}, 1)
		for part: int in [2, 8]:
			var ids := [151, 152] if part == 2 else range(1, 9)
			for visual: int in ids:
				actor.apply_equipment_visuals({part: visual})
				if _inspect(actor, part, sex + " " + str(visual), Worn.FINISH) != null:
					back += 1
				await process_frame
		actor.free()
		await process_frame
	_check(back == 20, "both bodies and every current pack and quiver")
	_check(Gear._materials.size() <= Gear.MAX_CACHED, "bounded hand cache")
	var sample := carried.values().front() as ShaderMaterial
	_specialty(sample)
	stage.free()
	carried.clear()
	ReplicatedActor3D.clear_static_caches()
	_check(Gear._materials.is_empty() and Worn._materials.is_empty() and Gear.Thorns._rim == null, "session shutdown releases both caches")
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	print("EQUIPMENT_FINISH ", checks, " checks, ", hand, " hand, ", back, " back, failures=", problems)
	quit(int(problems > 0))


func _inspect(actor: ReplicatedActor3D, part: int, label: String, expected: Shader) -> ShaderMaterial:
	var result: ShaderMaterial
	for member: Node in actor._equipment_nodes.get(part, []):
		var meshes := member.find_children("*", "MeshInstance3D", true, false)
		if member is MeshInstance3D: meshes.append(member)
		for node: MeshInstance3D in meshes:
			if node.mesh == null or node.name in ["Shield_GeneratedGrip", "RestString"]: continue
			for i in node.mesh.get_surface_count():
				var source := node.mesh.surface_get_material(i) as StandardMaterial3D
				if source == null or source.albedo_texture == null: continue
				var finish := node.get_active_material(i) as ShaderMaterial
				_check(finish != null and finish.shader == expected, label + " finish")
				if finish == null: continue
				result = finish
				_check(finish.get_shader_parameter("paint") == source.albedo_texture, label + " original paint")
				_check(finish.get_shader_parameter("dye") == source.albedo_color, label + " original tint")
				_check(node.mesh.surface_get_material(i) == source, label + " unmodified source mesh")
				if part in [2, 8]: _check(node.skin != null, label + " retains its skin")
	_check(result != null, label + " visible painted surface")
	return result


func _check_rim() -> void:
	var rim := Gear.Thorns._rim
	_check(rim != null, "thorned shield gets a fitted rim")
	if rim == null: return
	var source := instance_from_id(Gear.Thorns._source_id) as Mesh
	_check(source != null and source != rim and Gear.Thorns.fitted(source) == rim,
		"shield copies share a separate fitted mesh")
	if source == null: return
	var before := source.surface_get_arrays(0)
	var after := rim.surface_get_arrays(0)
	_check(before[Mesh.ARRAY_INDEX].size() - after[Mesh.ARRAY_INDEX].size() == 60,
		"remove the four detached wood chips")
	_check(before[Mesh.ARRAY_TEX_UV] == after[Mesh.ARRAY_TEX_UV] and
		source.surface_get_material(0) == rim.surface_get_material(0), "original shield paint and UVs")
	var moved := 0
	for index: int in after[Mesh.ARRAY_INDEX]:
		var point: Vector3 = after[Mesh.ARRAY_VERTEX][index]
		if point == before[Mesh.ARRAY_VERTEX][index]: continue
		moved += 1
		var normal: Vector3 = after[Mesh.ARRAY_NORMAL][index]
		_check(point.is_finite() and normal.is_normalized() and
			point.distance_to(before[Mesh.ARRAY_VERTEX][index]) < .04, "finite local thorn adjustment")
	_check(moved >= 300 and moved < 900, "only the outer sprigs turn out")


func _specialty(sample: ShaderMaterial) -> void:
	var source := StandardMaterial3D.new()
	source.roughness = .72
	source.albedo_texture = sample.get_shader_parameter("paint")
	_check(Gear._painted(source), "flat painted steel")
	source.emission_enabled = true
	_check(not Gear._painted(source), "emissive")
	source.emission_enabled = false
	source.normal_enabled = true
	_check(not Gear._painted(source), "normal map")
	source.normal_enabled = false
	source.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	_check(not Gear._painted(source), "cut-out")
	source.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	source.next_pass = StandardMaterial3D.new()
	_check(not Gear._painted(source), "second pass")
