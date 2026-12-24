extends SceneTree
## Check waist seams and cuffs against the loose shipping meshes for both bodies.
const Fitted := preload("res://src/actors/fitted_human_wardrobe.gd")
const Wardrobe := preload("res://src/actors/npc_wardrobe_fit.gd")
const Worn := preload("res://src/actors/worn_garment.gd")
const Lods := preload("res://src/actors/mesh_lods.gd")
var failures := 0
var checked := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func _run() -> void:
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/equipment.json"))
	for sex: String in ["male", "female"]:
		_check_packed_wardrobe(sex)
		_check_upper_lining(registry, sex, 210, 221)
		_check_upper_lining(registry, sex, 227, 246)
		for legs: int in Wardrobe.PLACKETS:
			var entry: Dictionary = registry.models["4:%d" % legs].variants["canonical_human_" + sex]
			var before := checked
			for piece: Dictionary in ReplicatedActor3D._equipment_pieces(entry.scene):
				if piece.name.begins_with("Generated") or piece.name == "ReconstructedInseams":
					continue
				var node := MeshInstance3D.new()
				node.mesh = piece.mesh
				node.skin = Skin.new()
				Worn.dress(node, 4, legs, sex, entry.scene, piece.name)
				_check_seam(node, legs, sex)
				node.free()
			_check(checked == before + 1, "%s %d has one trouser shell" % [sex, legs])
	_check_native_belt()
	_check_cuffs("glasswarden_female", false)
	_check_cuffs("ssarathi_male", true)
	_check_wrists("greyhaven_female", "female")
	_check_wrists("ssarathi_male", "male")
	ReplicatedActor3D.clear_static_caches()
	GlbSceneCache.clear()
	print("NPC wardrobe checked ", checked, " shells, 4 linings, 1 belt, 4 cuff fits and 4 wrists, ", failures, " failures")
	quit(1 if failures else 0)


## A PCK can resolve res:// to an empty root. In that case the native
## loader hands the wardrobe a relative file name, even on Windows.
func _check_packed_wardrobe(sex: String) -> void:
	var scene: String = Fitted.FEMALE if sex == "female" else Fitted.MALE
	var model := GlbSceneCache.instantiate(scene)
	var fitted := Fitted.apply(model, scene.trim_prefix("res://"))
	var belt := model.find_child("wardrobe_belt", true, false) as MeshInstance3D
	var pants := model.find_child("wardrobe_pants", true, false) as MeshInstance3D
	_check(fitted != null and belt != null and belt.has_meta(Fitted.DYE_READY),
		sex + " packed actor receives the fitted skin and belt")
	_check(pants != null and pants.mesh.get_blend_shape_count() == 2,
		sex + " packed trousers keep both boot cuts")
	model.free()


func _check_seam(node: MeshInstance3D, legs: int, sex: String) -> void:
	checked += 1
	var top := 0
	for shirt: int in Wardrobe.PAIRS:
		if legs in Wardrobe.PAIRS[shirt]:
			top = shirt
			break
	var label := "%s %d " % [sex, legs]
	var original := node.mesh
	var start := original.surface_get_arrays(0)
	Wardrobe.fit_legs([node], top, legs, {})
	var joined := node.mesh
	var end := joined.surface_get_arrays(0)
	var count: int = start[Mesh.ARRAY_VERTEX].size()
	var faces: PackedInt32Array = end[Mesh.ARRAY_INDEX].slice(start[Mesh.ARRAY_INDEX].size())
	_check(not faces.is_empty() and faces.size() % 3 == 0, label + "all UV anchors resolve")
	for slot: int in [Mesh.ARRAY_INDEX, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_BONES]:
		_check(end[slot].slice(0, start[slot].size()) == start[slot], label + "preserve original channels")
	var points: PackedVector3Array = end[Mesh.ARRAY_VERTEX]
	_check(Lods.in_range(faces, points.size()), label + "indices in bounds")
	for i in range(0, faces.size(), 3):
		var a := points[faces[i]]
		var b := points[faces[i+1]]
		var c := points[faces[i+2]]
		_check((b - a).cross(c - a).length_squared() > 1e-14, label + "no collapsed faces")
	var source_lods := Lods.read(original, 0)
	var levels := Lods.read(joined, 0)
	_check(source_lods.size() == levels.size(), label + "same LOD count")
	for distance: float in source_lods:
		_check(levels.get(distance) == source_lods[distance] + faces, label + "closed at every LOD")
	for i in range(count, points.size()):
		var anchor := points.find(points[i])
		var bones: PackedInt32Array = end[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = end[Mesh.ARRAY_WEIGHTS]
		@warning_ignore("integer_division")
		var stride := bones.size() / points.size()
		_check(anchor < count and bones.slice(i*stride, (i+1)*stride) == bones.slice(anchor*stride, (anchor+1)*stride)
			and weights.slice(i*stride, (i+1)*stride) == weights.slice(anchor*stride, (anchor+1)*stride),
			label + "panel stays attached during animation")
	Wardrobe.fit_legs([node], 0, legs, {})
	_check(node.mesh == original and not node.has_meta(Wardrobe.SOURCE), label + "shirt swap restores the shell")
	Wardrobe.fit_legs([node], top, legs, {})
	_check(node.mesh == joined, label + "redressing reuses the same fit")
	# A new atlas may lose or duplicate a landmark. Never sew half a panel.
	var changed := start.duplicate(true)
	var uv: PackedVector2Array = changed[Mesh.ARRAY_TEX_UV]
	uv.fill(Vector2.ZERO)
	changed[Mesh.ARRAY_TEX_UV] = uv
	Wardrobe._join(changed, {}, Wardrobe.PLACKETS[legs])
	_check(changed[Mesh.ARRAY_INDEX] == start[Mesh.ARRAY_INDEX]
		and changed[Mesh.ARRAY_VERTEX].size() == count, label + "skips an unknown atlas")


func _check_upper_lining(registry: Dictionary, sex: String, top: int, legs: int) -> void:
	var entry: Dictionary = registry.models["4:%d" % legs].variants["canonical_human_" + sex]
	var label := "%s %d lining " % [sex, top]
	for piece: Dictionary in ReplicatedActor3D._equipment_pieces(entry.scene):
		if piece.name != "GeneratedLegBackingWithBoots":
			continue
		var node := MeshInstance3D.new()
		node.mesh = piece.mesh
		node.skin = Skin.new()
		node.set_meta("leg_backing_with_boots", true)
		Worn.dress(node, 4, legs, sex, entry.scene, piece.name)
		var original := node.mesh
		var start := original.surface_get_arrays(0)
		Wardrobe.fit_legs([node], top, legs, {})
		var end := node.mesh.surface_get_arrays(0)
		_check(node.mesh.get_aabb().end.y > 1.16, label + "overlaps the coat on the move")
		for channel: int in [Mesh.ARRAY_INDEX, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]:
			_check(start[channel] == end[channel], label + "keeps its topology and bindings")
		var low := true
		var points: PackedVector3Array = start[Mesh.ARRAY_VERTEX]
		for i in points.size():
			if points[i].y < .63 and not points[i].is_equal_approx(end[Mesh.ARRAY_VERTEX][i]):
				low = false
		_check(low, label + "does not move the lower leg")
		Wardrobe.fit_legs([node], 0, legs, {})
		_check(node.mesh == original, label + "restores on a torso swap")
		node.free()
		return
	_check(false, label + "missing backing")


func _check_native_belt() -> void:
	var model := GlbSceneCache.instantiate("res://assets/actors/native/races/mycelari_female.glb")
	_check(model != null, "Mycelari belt model loads")
	if model == null:
		return
	var belt := model.find_child("wardrobe_boots", true, false) as MeshInstance3D
	_check(belt != null and belt.skin != null, "Mycelari boots share their surface with the belt")
	if belt == null or belt.skin == null:
		model.free()
		return
	var original := belt.mesh
	var start := original.surface_get_arrays(0)
	Wardrobe.line_belt(belt)
	var end := belt.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = start[Mesh.ARRAY_VERTEX]
	var fitted: PackedVector3Array = end[Mesh.ARRAY_VERTEX]
	_check(fitted.slice(0, points.size()) == points, "The belt keeps its shared shirt and trouser edges")
	var rear := .0
	var front := .0
	for i in range(points.size(), fitted.size()):
		front = maxf(front, fitted[i].z)
		_check(fitted[i].y >= 1. and fitted[i].y <= 1.126, "Lining stays within the covered height")
		if fitted[i].y > 1.115:
			rear = minf(rear, fitted[i].z)
	_check(rear < -.06 and front > .089 and fitted.size() == points.size() + 32, "Lining reaches inside the rear hem")
	for channel: int in [Mesh.ARRAY_INDEX, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]:
		_check(end[channel].slice(0, start[channel].size()) == start[channel], "Preserve native belt channel " + str(channel))
	Wardrobe.restore(belt)
	_check(belt.mesh == original, "Restores original boots and belt")
	var body := model.find_child("body", true, false) as MeshInstance3D
	_check(body != null and body.skin == belt.skin, "The native belt and body have a common skin")
	if body != null:
		var bare := body.mesh as ArrayMesh
		var before: Array = bare.get("_surfaces")
		Wardrobe.line_belt(belt, body)
		_check(belt.mesh.get_surface_count() == 1, "Use the same leather surface")
		_check(body.mesh.surface_get_array_index_len(0) == bare.surface_get_array_index_len(0) - 66,
			"Retire only the 22 skin triangles that belong to the belt")
		var after: Array = body.mesh.get("_surfaces")
		_check(before.slice(1) == after.slice(1), "Keep the head and both neck surfaces byte-identical")
		for key: String in before[0]:
			if key not in ["index_count", "index_data"]:
				_check(after[0][key] == before[0][key], "Preserve the original body " + key)
		var trimmed := belt.mesh.surface_get_arrays(0)
		var complete: PackedVector3Array = trimmed[Mesh.ARRAY_VERTEX]
		_check(complete.size() == fitted.size() + 37 and complete.slice(0, fitted.size()) == fitted,
			"Reassign the seam without stretching the garment or its lining")
		var skin := bare.surface_get_arrays(0)
		var indices: PackedInt32Array = skin[Mesh.ARRAY_INDEX]
		var used: PackedInt32Array = trimmed[Mesh.ARRAY_INDEX].slice(end[Mesh.ARRAY_INDEX].size())
		var kept := PackedInt32Array()
		var expected := PackedInt32Array()
		var positions: PackedVector3Array = skin[Mesh.ARRAY_VERTEX]
		for i in range(0, indices.size(), 3):
			var p := (positions[indices[i]] + positions[indices[i+1]] + positions[indices[i+2]]) / 3.
			if TorsoBodyCover.covers(p, [Wardrobe.BELT_EDGE]):
				expected.append_array(indices.slice(i, i+3))
			else:
				kept.append_array(indices.slice(i, i+3))
		_check(kept == body.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX], "All other skin faces stay in order")
		_check(used.size() == 66 and expected.size() == used.size() and Lods.in_range(used, complete.size()),
			"Reuse every triangle in the belt edge")
		for i in mini(used.size(), expected.size()):
			_check(positions[expected[i]] == complete[used[i]], "Keep the edge sewn to the shirt")
			for slot: int in [Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]:
				var offset := expected[i] * 4
				var copied := used[i] * 4
				_check(skin[slot].slice(offset, offset+4) == trimmed[slot].slice(copied, copied+4),
					"The sewn edge keeps its original bone weights")
		Wardrobe.restore(belt)
		Wardrobe.restore(body)
		_check(belt.mesh == original and body.mesh == bare, "Restore both halves on a costume change")
	model.free()


func _check_cuffs(race: String, male: bool) -> void:
	var model := GlbSceneCache.instantiate("res://assets/actors/native/races/%s.glb" % race)
	_check(model != null, race + " loads")
	if model == null:
		return
	var pants := model.find_child("wardrobe_pants", true, false) as MeshInstance3D
	_check(pants != null and pants.skin != null, race + " has skinned trousers")
	if pants == null or pants.skin == null:
		model.free()
		return
	var original := pants.mesh
	var before := original.surface_get_arrays(0)
	var points: PackedVector3Array = before[Mesh.ARRAY_VERTEX]
	_check(original.get_aabb().position.y > .35, race + " starts at the tall boot")
	for shoes: bool in [true, false]:
		Wardrobe.lengthen(pants, male, shoes)
		var fitted := pants.mesh
		var after := fitted.surface_get_arrays(0)
		var end: PackedVector3Array = after[Mesh.ARRAY_VERTEX]
		var low := Vector2(1., 1.)
		var upper := true
		for i in points.size():
			var side := int(points[i].x > 0.)
			low[side] = minf(low[side], end[i].y)
			if points[i].y >= .515 and not points[i].is_equal_approx(end[i]):
				upper = false
		_check(upper, race + " waist and knee vertices stay in place")
		_check(maxf(low.x, low.y) < (.12 if shoes else .18), race + " both hems reach the shoes")
		_check(minf(low.x, low.y) > .05, race + " both hems stay above the sole")
		for channel: int in [Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_INDEX]:
			_check(after[channel] == before[channel], race + " preserves cuff channel " + str(channel))
		_check(Lods.read(fitted, 0) == Lods.read(original, 0), race + " identical cuff LODs")
		Wardrobe.restore(pants)
		_check(pants.mesh == original, race + " restores the native hem")
	model.free()


func _check_wrists(race: String, sex: String) -> void:
	var model := GlbSceneCache.instantiate("res://assets/actors/native/races/%s.glb" % race)
	_check(model != null, race + " loads for wrist test")
	if model == null:
		return
	var body := model.find_child("body", true, false) as MeshInstance3D
	_check(body != null and body.skin != null, race + " has skinned hands")
	if body == null or body.skin == null:
		model.free()
		return
	var original := body.mesh
	var regions := [Vector3(.95, 1.535, .732 if sex == "male" else .724)]
	TorsoBodyCover.apply(body, true, Transform3D.IDENTITY, 1., regions)
	var regular := body.mesh
	TorsoBodyCover.apply(body, true, Transform3D.IDENTITY, 1., regions, false, false, 0., sex)
	var fitted := body.mesh
	var start := regular.surface_get_arrays(0)
	var end := fitted.surface_get_arrays(0)
	var count: int = start[Mesh.ARRAY_VERTEX].size()
	var points: PackedVector3Array = end[Mesh.ARRAY_VERTEX]
	var faces: PackedInt32Array = end[Mesh.ARRAY_INDEX].slice(start[Mesh.ARRAY_INDEX].size())
	var bones: PackedInt32Array = end[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = end[Mesh.ARRAY_WEIGHTS]
	@warning_ignore("integer_division")
	var stride := bones.size() / points.size()
	_check(regular != fitted and count < points.size(), race + " has distinct wrist coverage")
	_check(fitted.get_surface_count() == regular.get_surface_count()
		and fitted.surface_get_material(0) == regular.surface_get_material(0), race + " reuses the skin")
	_check(not faces.is_empty() and Lods.in_range(faces, points.size()), race + " has indexed wrists")
	var sk := body.get_node(body.skeleton) as Skeleton3D
	var low := Vector2.ONE
	var high := Vector2.ZERO
	for i in points.size():
		var x := absf(points[i].x)
		if i < count:
			if x < .700 or x >= .758:
				_check(points[i].is_equal_approx(start[Mesh.ARRAY_VERTEX][i]), race + " keeps face, grip and body")
			continue
		var side := int(points[i].x < 0.)
		low[side] = minf(low[side], x)
		high[side] = maxf(high[side], x)
		for j in 2:
			var bind := bones[i*stride+j]
			var joint := body.skin.get_bind_bone(bind)
			var key := StringName(body.skin.get_bind_name(bind))
			if key == &"" and joint >= 0:
				key = sk.get_bone_name(joint)
			_check(key == TorsoBodyCover.WRIST_JOINTS[2*side+j], race + " follows the correct arm")
		_check(absf(weights[i*stride] + weights[i*stride+1] - 1.) < .0001, race + " has full weights")
	_check(maxf(low.x, low.y) < .67 and minf(high.x, high.y) > .78, race + " overlaps both sleeves and palms")
	var levels := Lods.read(fitted, 0)
	var base_lods := Lods.read(regular, 0)
	_check(levels.size() == base_lods.size(), race + " keeps wrist LODs")
	for distance: float in base_lods:
		_check(levels.get(distance) == base_lods[distance] + faces, race + " both wrists at every LOD")
	TorsoBodyCover.apply(body, true, Transform3D.IDENTITY, 1., regions)
	_check(body.mesh == regular, race + " same top on a player uses the regular cache")
	TorsoBodyCover.apply(body, true, Transform3D.IDENTITY, 1., regions, false, false, 0., sex)
	_check(body.mesh == fitted, race + " same outfit reuses the fitted cache")
	TorsoBodyCover.apply(body, false, Transform3D.IDENTITY, 1.)
	_check(body.mesh == original, race + " native sleeves restore the original body")
	model.free()
