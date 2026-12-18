extends SceneTree
## Both ways of selecting the Mohawk must draw only the crest. Check the
## controls after changing detail and after actually equipping a helmet.
const Stage := preload("res://prototypes/rl_heads/rl_head_stage.gd")
var checks := 0
var failures := 0


func _initialize() -> void:
	OS.set_environment("RL_HEAD_BAKE", "0")
	OS.set_environment("RL_HEAD_STILL", "0")
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	for mode: String in ["all", "classic"]:
		OS.set_environment("RL_HEADS", mode)
		ReplicatedActor3D.reload_rl_heads_switch()
		for sex: String in ["female", "male"]:
			await exercise(world, sex, mode == "classic")
	world.queue_free()
	await process_frame
	check(RLHeadLibrary.users() == 0, "Releasing the actor also releases the crest")
	RLHeadLibrary.clear()
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	print("Mohawk fit: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func exercise(world: Node3D, sex: String, classic: bool) -> void:
	var look := {"skin": 3, "hair": AppearanceVariants.pack_hair(9, 2), "hair_module": 23}
	var actor := Stage.spawn(world, sex, look)
	var name := "AppearanceHair_9" if classic else RLHeadRig.HAIR_NODE_NAME
	for quality: int in [2, 1, 0, 2]:
		actor.apply_render_quality(quality, true)
		for size: int in [0, 25, 50, 75, 100]:
			var fields := look.merged({"hair_length": size, "hair_volume": 100 - size,
				"hair_module": 23 if size > 25 else 0}, true)
			actor.apply_appearance_variants(fields)
			await process_frame
			var rig := actor.hair_module_rig()
			var holder := actor.get_skeleton().get_node_or_null(name) as Node3D
			check(holder != null and holder.is_visible_in_tree(), "Only the chosen crest is active")
			if holder == null:
				continue
			var active: Array[MeshInstance3D] = []
			for node: MeshInstance3D in holder.find_children("*", "MeshInstance3D", true, false):
				if node.is_visible_in_tree():
					active.append(node)
			check(active.size() == 1 and active[0].mesh.get_surface_count() == 1,
				"Exactly one crest with no cap or buzzed sides")
			if active.is_empty():
				continue
			var hair := active[0]
			if classic:
				check(rig == null and hair.mesh.get_blend_shape_count() == 6,
					"Classic draws the eight fitted locks with their own shape keys")
			else:
				check(rig != null and rig.appearance.hair == "feathered_mohawk_" + sex,
					"Both saved options use the fitted module")
				check(is_equal_approx(weight(hair, "hl_native_fit"), 1.0 if quality < 2 else 0.0),
					"Low and Medium use the native scalp correction")
			var amount := float(size - 50) / 50.0
			check(is_equal_approx(weight(hair, "hl_length_p") - weight(hair, "hl_length_n"), amount),
				"The full length slider reaches the crest")
			check(is_equal_approx(weight(hair, "hl_volume_p") - weight(hair, "hl_volume_n"), -amount),
				"Width is independent of length")
		var origin := actor.get_skeleton().get_node_or_null(name) as Node3D
		if origin == null:
			continue
		var rest := crest_rest(origin, classic)
		for headwear: int in [111, 112, 119, 111, 0, 170, 134, 159, 119, 0]:
			actor.apply_equipment_visuals({3: headwear} if headwear > 0 else {})
			await process_frame
			var holder := actor.get_skeleton().get_node_or_null(name) as Node3D
			var visible := holder != null and holder.is_visible_in_tree()
			check(visible == (headwear in [111, 112, 119, 0]), "Circlet, helmet and removal visibility %s/%s/%d/%d"
				% [sex, classic, quality, headwear])
			check(actor.preview_has_crest() == visible, "Preview frames the visible crest")
			check(int(actor._appearance.hair_length) == 100 and int(actor._appearance.hair_volume) == 0,
				"Gear changes preserve height and width")
			if not visible:
				continue
			var correction := rest.affine_inverse() * crest_rest(holder, classic)
			if headwear == 0:
				check(correction.is_equal_approx(Transform3D.IDENTITY), "Removing headwear restores the bare fit")
			else:
				check(correction.basis.z.z < .99 and correction.basis.z.z > .45,
					"Ends clear the circlet %s/%s/%d/%d" % [sex, classic, quality, headwear])
				check(correction.basis.x.is_equal_approx(Vector3.RIGHT) and correction.basis.y.is_equal_approx(Vector3.UP),
					"The selected crest height and width are unchanged under a band")
	actor.queue_free()
	await process_frame
	await process_frame


func crest_rest(holder: Node3D, classic: bool) -> Transform3D:
	if classic:
		var locks := holder.get_child(0) as MeshInstance3D
		return locks.skin.get_bind_pose(0)
	return (holder.get_node(^"RLHairFrame") as Node3D).transform


func weight(mesh: MeshInstance3D, key: StringName) -> float:
	var index := mesh.find_blend_shape_by_name(key)
	return mesh.get_blend_shape_value(index) if index >= 0 else -10.0
