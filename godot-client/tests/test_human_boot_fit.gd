extends "res://tests/test_human_wardrobe.gd"
## Swapping boots refits long legwear and the active lining independently.
## Exercise live equipment nodes, the shared mesh cache and both body rigs.

const Boots := preload("res://src/actors/human_boot_fit.gd")
const Hem := preload("res://src/actors/human_cape_hem.gd")
const Lods := preload("res://src/actors/wardrobe_shirt_fit.gd")


func _check_outfit(actor: ReplicatedActor3D, sex: String) -> void:
	actor.apply_equipment_visuals({4: 237})
	var outer := _piece(actor, false)
	var sleeve := _piece(actor, true)
	var original := outer.mesh as ArrayMesh
	var original_skin := sleeve.skin
	var untouched := original.surface_get_arrays(0)
	var state := original.get("_surfaces") as Array
	var base := outer.get_active_material(0)
	var source_pose := _bind(original_skin, &"calf_r")
	var authored := outer.get_meta(CharacterProportions.BODY_SOURCE_META, original) as Mesh
	actor.apply_equipment_visuals({4: 237, 6: 243})
	actor.apply_equipment_visuals({4: 237, 6: 224})
	_expect(outer.mesh == original and sleeve.skin == original_skin, sex + " immediate reuse")
	var plate: Mesh
	for id: int in range(107, 115) + range(192, 256):
		var label := "%s boots %d " % [sex, id]
		actor.apply_equipment_visuals({4: 237, 6: id})
		_expect(outer.visible and sleeve.visible, label + "keeps the lined garment")
		_expect(_bind(original_skin, &"calf_r") == source_pose, label + "source binding stays immutable")
		_expect(outer.get_active_material(0) == base, label + "keeps the material")
		_expect(Boots._cuts.size() <= Boots.LIMIT, label + "bounded cache")
		if id == 224:
			# A full catalog tour can evict the derived waist mesh. Compare
			# the actual source and every packed surface on a cache miss.
			_expect(outer.get_meta(CharacterProportions.BODY_SOURCE_META, outer.mesh) == authored,
				label + "starts from the authored pants")
			_expect(outer.mesh.get("_surfaces") == state and sleeve.skin == original_skin, label + "low cut")
			_expect(not outer.has_meta(Boots.ORIGINAL) and not sleeve.has_meta(Boots.ORIGINAL),
				label + "both parts are free of the last cuff")
			continue
		_expect(sleeve.skin != original_skin, label + "fits the sleeve")
		_expect(_bind(sleeve.skin, &"calf_r").basis.determinant() < source_pose.basis.determinant() * .4,
			label + "inset lining")
		_expect(_bind(sleeve.skin, &"pelvis") == _bind(original_skin, &"pelvis"), label + "keeps the waist")
		_expect(outer.mesh != original, label + "fits the calf")
		if id == 107:
			plate = outer.mesh
		elif id < 115:
			_expect(outer.mesh == plate, label + "same rolled opening")
		if id in [107, 195, 211, 225, 239, 243, 247, 255]:
			_check_cut(outer.mesh, original, untouched, label)
		if id % 8 == 0:
			await process_frame
	var held := outer.mesh
	var held_skin := sleeve.skin
	actor.apply_equipment_visuals({4: 237})
	_expect(outer.get_meta(CharacterProportions.BODY_SOURCE_META, outer.mesh) == authored,
		sex + " original uncut garment")
	_expect(outer.mesh.get("_surfaces") == state and sleeve.skin == original_skin,
		sex + " removal restores both sources")
	actor.apply_equipment_visuals({6: 255, 4: 237})
	_expect(outer.mesh == held and sleeve.skin == held_skin, sex + " reuses both cuts")
	actor.apply_equipment_visuals({6: 255, 4: 195})
	for piece: MeshInstance3D in actor._equipment_nodes[4]:
		_expect(not piece.has_meta(Boots.ORIGINAL), sex + " leaves knee-length plates alone")
	actor.apply_equipment_visuals({6: 255, 4: 237})
	_expect(_piece(actor, false).mesh == held, sex + " same fit when the boots go on first")
	_expect(state == original.get("_surfaces"), sex + " original vertex data and materials survived")
	_check_quality(actor, sex)
	for kit: Dictionary in [{4: 200}, {4: 200, 6: 112, 5: 197}, {4: 200, 6: 242}]:
		actor.apply_equipment_visuals(kit)
		for bone: StringName in [&"thigh_l", &"thigh_r"]:
			var thigh := _bind(_piece(actor, true).skin, bone)
			var reference := _bind(original_skin, bone)
			var inset := reference.affine_inverse() * thigh
			_expect(inset.basis.determinant() < .25 and inset.basis.y.is_equal_approx(Vector3.UP),
				sex + " Amethyst lining tucks under the inseams without shortening either thigh")
	actor.apply_equipment_visuals({4: 237})
	_expect(_piece(actor, true).skin == original_skin, sex + " Amethyst leaves other linings alone")
	actor.apply_equipment_visuals({})
	Boots.clear()
	_expect(Boots._cuts.is_empty(), sex + " session cleanup")


func _check_quality(actor: ReplicatedActor3D, sex: String) -> void:
	const LOW := ActorRenderQuality.Quality.LOW
	const HIGH := ActorRenderQuality.Quality.HIGH
	actor.apply_render_quality(HIGH, true)
	actor.apply_equipment_visuals({2: 5, 4: 237, 6: 243})
	var full := _piece(actor, false).mesh
	var inner := _piece(actor, true).skin
	var hem := actor._cape_cloth.get("_hem") as Hem
	for local: bool in [false, true, false]:
		actor.apply_render_quality(LOW, local)
		var outer := _piece(actor, false)
		var label := "%s low, local %s " % [sex, local]
		_expect(outer.has_meta(Boots.ORIGINAL) and _piece(actor, true).skin == inner,
			label + "keeps both layers tucked")
		_expect((outer.mesh == full) == local, label + "uses the correct waist fit")
		_expect(hem.guards == Hem._measure(actor.get_skeleton(), actor._equipment_nodes[4], false),
			label + "measures the finished cuff")
		_expect(hem.shoes == Hem._measure(actor.get_skeleton(), actor._equipment_nodes[6], true),
			label + "retains the heel profile")
	actor.apply_equipment_visuals({2: 5, 4: 237})
	_expect(not _piece(actor, false).has_meta(Boots.ORIGINAL) and hem.guards != null and hem.shoes == null,
		sex + " removing the boots releases the heel")
	actor.apply_equipment_visuals({2: 5, 6: 243})
	_expect(hem.guards == null and hem.shoes != null, sex + " removing the pants releases the cuff")
	actor.apply_equipment_visuals({2: 5})
	_expect(hem.guards == null and hem.shoes == null, sex + " base outfit releases both layers")
	actor.apply_render_quality(HIGH, true)


func _piece(actor: ReplicatedActor3D, lining: bool) -> MeshInstance3D:
	# Rapid re-equips can temporarily give the new node a generated name
	# while the previous one is waiting for the end of the frame.
	for node: MeshInstance3D in actor._equipment_nodes[4]:
		if lining and node.get_meta("leg_backing_with_boots", false):
			return node
		if not lining and not node.has_meta("leg_backing_with_boots"):
			return node
	push_error("Missing legwear")
	return null


func _bind(skin: Skin, bone: StringName) -> Transform3D:
	for i: int in skin.get_bind_count():
		if skin.get_bind_name(i) == bone:
			return skin.get_bind_pose(i)
	push_error("Missing bind " + bone)
	return Transform3D.IDENTITY


func _check_cut(mesh: ArrayMesh, original: ArrayMesh, before: Array, label: String) -> void:
	var arrays := mesh.surface_get_arrays(0)
	for channel: int in [Mesh.ARRAY_INDEX, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]:
		_expect(arrays[channel] == before[channel], label + "preserves channel " + str(channel))
	_expect(Lods._surface_lods(mesh, 0) == Lods._surface_lods(original, 0), label + "preserves LODs")
	var p: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var q: PackedVector3Array = before[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var stable := true
	var moved := 0
	var valid := true
	for i: int in p.size():
		if q[i].y > .61 and p[i].distance_to(q[i]) > .0001:
			stable = false
		if q[i].y < .2 and p[i].distance_to(q[i]) > .005:
			moved += 1
		if not p[i].is_finite() or not normals[i].is_finite() or absf(normals[i].length() - 1.) > .001:
			valid = false
	_expect(valid and stable and moved > 12, label + "changes the lower cuff only and keeps unit normals")
