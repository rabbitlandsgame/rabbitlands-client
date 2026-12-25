extends "res://tests/integration/character_fidelity.gd"
## Exercise the live face bindings at all quality levels and inspect every
## ancestry hair surface, including the independent lengths on tied styles.
const HAIR := preload("res://src/actors/ancestry_hair.gd")
const FACE := preload("res://src/actors/ancestry_finish.gd")
var checks := 0
var triangles := 0
var styles := 0


func _verify(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		if errors <= 10:
			push_error(message)


func _face(actor: ReplicatedActor3D, slug: String, tag: String) -> void:
	var model := actor.get_node("NativeModel")
	var material := actor._face_material
	_verify(material != null, tag + " face material")
	if material == null:
		return
	var profile: Array = FACE.PROFILES[slug]
	_verify(material.get_shader_parameter("orbit_negative") == profile[0], tag + " left eye")
	_verify(material.get_shader_parameter("orbit_positive") == profile[1], tag + " right eye")
	_verify(material.get_shader_parameter("pupil_shape") == profile[3], tag + " pupil")
	_verify(material.get_shader_parameter("crystal_eye") == slug.begins_with("glasswarden_"), tag + " crystal")
	for name: String in ["body", "eyes", "scalp"]:
		var node := model.find_child(name, true, false) as MeshInstance3D
		_verify(node != null and node.mesh != null, tag + " " + name)
		if node == null or node.mesh == null:
			continue
		var bound := false
		for index in node.mesh.get_surface_count():
			if node.get_active_material(index) != material:
				continue
			bound = true
			var arrays := node.mesh.surface_get_arrays(index)
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var rest: Variant = arrays[Mesh.ARRAY_CUSTOM0]
			_verify(rest is PackedFloat32Array and rest.size() == points.size() * 3,
				tag + " " + name + " bind coordinates")
		_verify(bound, tag + " " + name + " dye and highlights")
	for piece in model.find_children("race_feature_*", "MeshInstance3D", true, false):
		_verify(piece.get_active_material(0) != material, tag + " natural crest")


func _cap(source: Array, actual: Array, tag: String) -> void:
	var rest: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
	var vertices: PackedVector3Array = actual[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = source[Mesh.ARRAY_INDEX]
	var bind: Variant = actual[Mesh.ARRAY_CUSTOM0]
	_verify(bind is PackedByteArray and bind.size() == 8 * vertices.size(), tag + " strand coordinates")
	var seen := {}
	var moved := 0
	var peak := 0.0
	var splits := 0
	for i in rest.size():
		var delta := vertices[i].distance_to(rest[i])
		if delta > .00001:
			moved += 1
		peak = maxf(peak, delta)
		if seen.has(rest[i]) and seen[rest[i]] != vertices[i]:
			splits += 1
		seen[rest[i]] = vertices[i]
	_verify(splits == 0 and moved > 20 and peak < .040, tag + " fitted without seam splits")
	var reversed := 0
	for i in range(0, indices.size(), 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		var before := (rest[b] - rest[a]).cross(rest[c] - rest[a])
		if before.length_squared() < 1.0e-22:
			continue
		var after := (vertices[b] - vertices[a]).cross(vertices[c] - vertices[a])
		if not after.is_finite() or before.dot(after) <= 0:
			reversed += 1
		triangles += 1
	_verify(reversed == 0, tag + " %d reversed faces" % reversed)


func _style(config: Dictionary, slot: int, tag: String) -> void:
	var raw := GlbSceneCache.instantiate(config.hairStyles[slot])
	var mesh := raw.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var source := mesh.mesh
	var original := source.surface_get_arrays(0)
	var ok := HAIR.apply(mesh, config, slot, Color.WHITE)
	_verify(ok, tag + " source and contact record match")
	if not ok:
		raw.free()
		return
	var result := mesh.mesh
	_verify((result == source) == (slot == 9), tag + " closed mohawk")
	_verify(result.get_surface_count() == source.get_surface_count(), tag + " surfaces")
	for i in result.get_surface_count():
		var before := source.surface_get_arrays(i)
		var after := result.surface_get_arrays(i)
		var paint := source.surface_get_material(i) as StandardMaterial3D
		var finish := mesh.get_active_material(i) as ShaderMaterial
		_verify(finish != null and finish.shader == HAIR.FINISH, tag + " material")
		if finish:
			_verify(finish.get_shader_parameter("paint") == paint.albedo_texture, tag + " imported paint")
		for channel in [Mesh.ARRAY_INDEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_TEX_UV,
				Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]:
			_verify(before[channel] == after[channel], tag + " original channel %d" % channel)
		if i == 0 and slot != 9:
			_cap(before, after, tag)
		else:
			_verify(before[Mesh.ARRAY_VERTEX] == after[Mesh.ARRAY_VERTEX], tag + " loose lock")
	_verify(original == source.surface_get_arrays(0), tag + " immutable original")
	var other := MeshInstance3D.new()
	other.mesh = source
	_verify(HAIR.apply(other, config, slot, Color.BLACK) and other.mesh == result,
		tag + " share geometry across dyes")
	_verify(other.get_active_material(0) != mesh.get_active_material(0), tag + " independent dyes")
	other.free()
	raw.free()
	styles += 1


func _run() -> void:
	stage = Node3D.new()
	root.add_child(stage)
	var main := _registry()
	var models: Dictionary = Stage.data("models").models
	var seen := {}
	for key: String in main.portraits:
		var person: Dictionary = main.portraits[key]
		var slug: String = person.model
		if seen.has(slug) or slug.begins_with("luminous_"):
			continue
		seen[slug] = true
		var source := {"kind": 2, "actor_id": 642, "actor_type": int(person.actorType),
			"x": 0, "y": 0, "rotation": 0, "name": key}
		var shown := _present(main, source)
		shown.equipment_visuals.erase(3)
		shown.appearance.hair = AppearanceVariants.pack_hair(7, 3)
		var actor := _spawn_npc(shown, slug, 2)
		for tier in [2, 0, 1, 2]:
			actor.apply_render_quality(tier, true)
			_face(actor, slug, slug + " " + QUALITY[tier])
		var braid := actor.find_child("AppearanceHair_7", true, false)
		_verify(braid != null, slug + " production braid")
		if braid:
			var part := braid.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
			_verify(part.get_active_material(0) is ShaderMaterial, slug + " active finish")
		actor.free()
		for i in range(1, 10):
			_style(models[slug], i, slug + " style " + str(i))
		await process_frame
	_verify(seen.size() == FACE.PROFILES.size() and seen.size() == 2 * (Looks.ANCESTRIES.size() - 1),
		"all ancestry faces")
	_verify(styles == seen.size() * 9, "all imported styles")
	stage.free()
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	await process_frame
	print("ANCESTRY FINISH ", seen.size(), " heads, ", styles, " styles, ", triangles,
		" triangles, ", checks, " checks, ", errors, " errors")
	quit(int(errors > 0))
