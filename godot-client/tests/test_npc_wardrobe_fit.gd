extends SceneTree
## Check waist seams and cuffs against the loose shipping meshes for both bodies.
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
	_check_cuffs("glasswarden_female", false)
	_check_cuffs("ssarathi_male", true)
	ReplicatedActor3D.clear_static_caches()
	GlbSceneCache.clear()
	print("NPC wardrobe checked ", checked, " shells and 4 cuff fits, ", failures, " failures")
	quit(1 if failures else 0)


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
