extends SceneTree
## Check the live catalogs, GLBs and the server-gated second death choice.
const PanelScript := preload("res://src/ui/death_panel.gd")
const AtlasScript := preload("res://src/ui/item_atlas.gd")
var failures := 0

class Fallen extends Node:
	func death_animation_finished() -> bool:
		return true

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _catalog(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://data/" + path + ".json"))

func _model(path: String) -> void:
	var model := GlbSceneCache.instantiate(path)
	_check(is_instance_valid(model), path)
	if is_instance_valid(model):
		_check(not model.find_children("*", "MeshInstance3D", true, false).is_empty(), "mesh " + path)
		model.free()

func _check_loop(placement: Transform3D, spine: Vector3, nape: Vector3, rig: String) -> void:
	var rear := placement * Vector3(0, 0.100, -0.231) - spine
	_check(rear.distance_to(nape) < 0.001, "strap stays at nape " + rig)
	_check(placement.basis.x.cross(placement.basis.y).length() > 0.999,
		"disk stays full size " + rig)

func _check_refit(equipment: Dictionary) -> void:
	var models: Dictionary = _catalog("actors/models").models
	var registry := EquipmentRegistrySnapshotCache.prepare(equipment)
	var adapter := CoordinateAdapter.new({"walkingHeight": 0.0})
	for rig: String in ["orun_female", "luminous_male"]:
		var gender := str(models[rig].gender)
		var model: Dictionary = models[rig]
		var profile: Dictionary = equipment.parts["7"].medallionDepthMm[gender]
		for key: String in equipment.models:
			var piece: Dictionary = equipment.models[key]
			if key.begins_with("5:") and piece.get("attach") == "skinned":
				_check(profile.has(key.get_slice(":", 1)), "chest measurement " + gender + " " + key)
		var wearer := ReplicatedActor3D.new()
		root.add_child(wearer)
		wearer.configure({"actor_id": 9001, "x": 0, "y": 0, "rotation": 0, "kind": 1,
			"name": "fit", "appearance": {}, "equipment_visuals": {7: 20}},
			adapter, model, _catalog("animations/luminous"), registry)
		var mount := wearer._equipment_nodes[7][0] as BoneAttachment3D
		var pendant := mount.get_child(0) as Node3D
		var shirt := pendant.transform
		var rest := wearer._native_skeleton.get_bone_global_rest(mount.bone_idx)
		var nape := Vector3(0, 0.209, -0.084) if gender == "female" else Vector3(0, 0.253, -0.099)
		_check_loop(rest * shirt, rest.origin, nape, rig)
		var disk := rest * shirt * Vector3(0, -0.102, 0) - rest.origin
		_check(disk.y > 0.045 and disk.y < 0.060, "pendant sits higher on chest " + rig)
		for torso: int in [184, 185, 184]:
			wearer.apply_equipment_visuals({7: 20, 5: torso})
			_check_loop(rest * pendant.transform, rest.origin, nape, rig)
			var depth := ((rest * pendant.transform).origin.z - rest.origin.z) * 1000.0
			_check(absf(depth - float(profile[str(torso)])) < 0.1, "refit " + rig + " " + str(torso))
			wearer.apply_equipment_visuals({7: 20})
			_check(pendant.transform.is_equal_approx(shirt), "restore shirt fit " + rig)
		if rig == "orun_female":
			for helm: int in [127, 132]:
				wearer.apply_equipment_visuals({7: 20, 3: helm})
				_check_loop(rest * pendant.transform, rest.origin, nape, rig)
				var shift := ((rest * shirt).origin.y - (rest * pendant.transform).origin.y) * 1000.0
				var expected := float(equipment.parts["7"].gorgetDropMm[str(helm)][rig])
				_check(absf(shift - expected) < 0.1, "clear throat guard " + str(helm))
				wearer.apply_equipment_visuals({7: 20})
				_check(pendant.transform.is_equal_approx(shirt), "restore after helm " + str(helm))
		var skeleton := wearer._native_skeleton
		var neck := skeleton.find_bone("neck_01")
		skeleton.reset_bone_poses()
		var pose := skeleton.get_bone_global_rest(neck)
		pose.basis = Basis(Vector3.RIGHT, deg_to_rad(-30.0)) * pose.basis
		skeleton.set_bone_global_pose(neck, pose)
		skeleton.skeleton_updated.emit()
		_check_loop(rest * pendant.transform, rest.origin, nape + Vector3(0, 0.012, -0.051), rig)
		_check(pendant.transform.origin.is_equal_approx(shirt.origin), "disk stays on chest " + rig)
		skeleton.reset_bone_poses()
		skeleton.skeleton_updated.emit()
		_check(pendant.transform.is_equal_approx(shirt), "restore after idle " + rig)
		wearer.apply_equipment_visuals({})
		_check(not wearer._medallion_pose.is_valid(), "stop fitting when unequipped " + rig)
		wearer.free()

func _check_mixing_catalog() -> void:
	var catalog := ManufacturingCatalog.new()
	catalog.configure(_catalog("manufacturing/recipes"))
	var knowledge: Array = _catalog("knowledge/catalog").entries
	var outputs := {}
	for index in catalog.count():
		var recipe := catalog.recipe(index)
		var image_id := int(recipe.outputImageId)
		if str(recipe.output).ends_with(" Bar") or recipe.output == "Stormglass Ingot":
			var tools := catalog.tool_state(index, {0: {"image_id": 760, "quantity": 1}})
			_check(tools.size() == 1 and tools[0].name == "Bar Mold" and tools[0].held,
				"bar mold for " + str(recipe.output))
		if image_id >= 700 and image_id <= 705:
			var mold := "Ring Mold" if image_id <= 702 else "Medallion Mold"
			var pack := {0: {"image_id": 707, "quantity": 1}}
			var tools := catalog.tool_state(index, pack)
			_check(tools.size() == 2 and tools[0].name == "Jeweler's Pliers" and tools[0].held
				and tools[1].name == mold and not tools[1].held, "missing mold for " + str(recipe.output))
			pack[1] = {"image_id": 761 if image_id <= 702 else 762, "quantity": 1}
			tools = catalog.tool_state(index, pack)
			_check(tools.size() == 2 and tools[1].held, "held mold for " + str(recipe.output))
		if image_id < 700 or image_id > 759:
			continue
		outputs[image_id] = recipe.output
		var book_index := int(recipe.knowledgeIndex)
		if not str(recipe.knowledge).is_empty():
			_check(book_index >= 0 and book_index < knowledge.size() and
				knowledge[book_index] == recipe.knowledge, "research for " + str(recipe.output))
	# Six blanks, eight travel rings, nineteen medallions, six polished
	# gems, eight stones/seals and a copper bar. Tools, books and raw gems have no mix.
	for ids in [range(700, 706), range(712, 739), range(745, 760)]:
		for image_id in ids:
			_check(outputs.has(image_id), "missing mix for item image %d" % image_id)

func _run() -> void:
	_check_mixing_catalog()
	var main: GDScript = load("res://src/app/main.gd")
	_check(main != null and main.can_instantiate(), "client entry point")
	var selection: Control = load("res://src/ui/magic_selection.gd").new()
	var sent := []
	selection.request_sender = func(data: Dictionary) -> int:
		sent.append(data)
		return OK
	root.add_child(selection)
	selection.begin_passage()
	selection._process(0.0)
	selection.confirm_location(Vector2i(13, 17))
	_check(sent.size() == 1 and sent[0].op == "passage" and sent[0].x == 13 and sent[0].y == 17, "stone aiming")
	selection.free()
	var atlas := AtlasScript.new()
	atlas.configure(_catalog("items/atlases"))
	var paths := {}
	for id in range(700, 763):
		var icon := atlas.icon_for(id)
		_check(is_instance_valid(icon) and icon.get_width() == 50, "icon %d" % id)
		if is_instance_valid(icon):
			paths[icon.resource_path] = true
	_check(paths.size() == 63, "distinct icons")
	var equipment := _catalog("actors/equipment")
	for visual in range(20, 39):
		var entry: Dictionary = equipment.models["7:%d" % visual]
		_check(entry.socket.bone == "spine_03" and entry.socket.medallion, entry.name)
		_model(entry.scene)
	_check_refit(equipment)
	var harvest: Dictionary = _catalog("world/objects").harvestables
	for gem: String in ["Ruby", "Sapphire", "Emerald", "Amethyst", "Diamond", "Amber"]:
		var deposit: Dictionary = harvest.models[harvest.resources["Uncut " + gem]]
		_model(deposit.scene)
	for frame in 5:
		await process_frame
	ReplicatedActor3D.clear_static_caches()
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	NativeAnimationImporter.clear()
	EquipmentRegistrySnapshotCache.clear()
	GlbSceneCache.clear()
	var actor := Fallen.new()
	root.add_child(actor)
	var panel := PanelScript.new()
	panel.actor_for_player = func(): return actor
	root.add_child(panel)
	var state := root.get_node("AppState")
	state.authenticated = true
	state.death = {"dead": true, "ready": true}
	panel._process(0)
	_check(panel.respawn.visible and not panel.here.visible, "normal death")
	state.death.phoenix = true
	panel._process(0)
	_check(panel.respawn.visible and panel.here.visible, "Phoenix death")
	state.death.ready = false
	panel._process(0)
	_check(not panel.respawn.visible and not panel.here.visible, "server wait")
	panel.free()
	actor.free()
	print("Jewelry client checks: %d failures" % failures)
	quit(1 if failures else 0)
