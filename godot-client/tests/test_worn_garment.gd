extends SceneTree
## Run against the imported actors with --headless. Pass -- --all for the
## complete two-body wardrobe, otherwise exercise the four starting kits.
const Stage := preload("res://prototypes/rl_heads/rl_head_stage.gd")
const Waist := preload("res://src/actors/npc_wardrobe_fit.gd")
const Boot := preload("res://src/actors/human_boot_fit.gd")
const Worn := preload("res://src/actors/worn_garment.gd")
const Lods := preload("res://src/actors/mesh_lods.gd")
const Kits := preload("res://src/ui/creation_archetypes.gd")
var problems := 0
var checks := 0
var fitted := 0
var anchors := 0
var matched := 0
var with_chain := 0


func _init() -> void:
	call_deferred("_run")


func _check(valid: bool, detail: String) -> void:
	checks += 1
	if not valid:
		problems += 1
		push_error(detail)


func _run() -> void:
	var stage := Node3D.new()
	root.add_child(stage)
	var ids := []
	for calling in 4:
		ids.append(Kits.loadout_at(calling)[5])
	var full := "--all" in OS.get_cmdline_user_args()
	if full:
		ids = range(184, 248)
	for sex: String in ["female", "male"]:
		var actor := Stage.spawn(stage, sex, {}, {}, 1)
		for id: int in ids:
			actor.apply_equipment_visuals({5: id, 4: 189, 6: 193} if full else {5: id})
			Stage.pose(actor, "Walk", .42)
			await process_frame
			_inspect(actor, sex, id)
			if full:
				_lower_layer(actor, id, sex)
		if full:
			_swap_layers(actor, sex)
		actor.queue_free()
		await process_frame
	print("WORN checked ", fitted, " shells and ", matched, "/", anchors,
		" anchors, ", with_chain, " with LODs, ", checks, " checks, ", problems, " failed")
	stage.queue_free()
	await process_frame
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	quit(1 if problems else 0)


func _inspect(actor: ReplicatedActor3D, sex: String, id: int) -> void:
	var label := "%s %d " % [sex, id]
	var path := str(actor._equipment_model_config(5, id).scene)
	var pieces := ReplicatedActor3D._equipment_pieces(path)
	var count := 0
	for item: MeshInstance3D in actor.find_children("EquipmentSkin_5_Visual_%d_*" % id,
			"MeshInstance3D", true, false):
		if "Generated" in item.name or item.is_queued_for_deletion():
			continue
		if str(item.name).ends_with("EquipmentForearmSkin"):
			_check(item.has_meta(&"equipment_forearm_skin") and item.material_override != null
				and not item.mesh.has_meta(&"worn_fit"), label + "separate forearm skin")
			continue
		count += 1
		var source: Mesh
		for piece: Dictionary in pieces:
			if str(item.name).ends_with(piece.name):
				source = piece.mesh
		_check(source != null, label + "matching import")
		var applied := item.mesh
		if item.has_meta(CharacterProportions.BODY_RESULT_META) \
				and item.get_meta(CharacterProportions.BODY_RESULT_META) == item.mesh:
			applied = item.get_meta(CharacterProportions.BODY_SOURCE_META) as Mesh
		_check(applied != null and applied.has_meta(&"worn_fit"), label + "measured fit")
		if source == null or applied == null or not applied.has_meta(&"worn_fit"):
			continue
		fitted += 1
		var fit: Dictionary = applied.get_meta(&"worn_fit")
		matched += int(fit.adjusted)
		anchors += int(fit.anchors)
		_check(fit.adjusted == fit.anchors and fit.adjusted > 0, label + "valid anchors")
		_check(item.is_visible_in_tree() and item.skin != null and item.skin.get_bind_count() == 77,
			label + "visible with all binds")
		_check(source != applied and not source.has_meta(&"worn_fit"), label + "independent import")
		_check(Worn._meshes.get(source.get_instance_id()) == applied, label + "reusable fit")
		var original := source.surface_get_arrays(0)
		var changed := applied.surface_get_arrays(0)
		var size: int = original[Mesh.ARRAY_VERTEX].size()
		var moved: int = changed[Mesh.ARRAY_VERTEX].size()
		_check(moved >= size and fit.source_vertices == size, label + "seam bands")
		var worst := 0.0
		for index in size:
			var start: Vector3 = original[Mesh.ARRAY_VERTEX][index]
			worst = maxf(worst, start.distance_to(changed[Mesh.ARRAY_VERTEX][index]))
		_check(worst > 0 and worst < .0092, label + "bounded relief")
		for channel: int in [Mesh.ARRAY_INDEX, Mesh.ARRAY_BONES, Mesh.ARRAY_TEX_UV]:
			var old: Variant = original[channel]
			_check(changed[channel].slice(0, old.size()) == old, label + "preserve channel %d" % channel)
		var weight_error := 0.0
		var weights: PackedFloat32Array = original[Mesh.ARRAY_WEIGHTS]
		var final_weights: PackedFloat32Array = changed[Mesh.ARRAY_WEIGHTS]
		for index in weights.size():
			weight_error = maxf(weight_error, absf(weights[index] - final_weights[index]))
		_check(weight_error <= .00002, label + "unchanged skin weights")
		_check(item.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR] != null, label + "edge pigment")
		var parent_lods := Lods.read(source, 0)
		var final_lods := Lods.read(item.mesh, 0)
		if not parent_lods.is_empty():
			with_chain += 1
		_check(parent_lods.size() == final_lods.size(), label + "preserve index LODs")
		for key: Variant in parent_lods:
			_check(final_lods.has(key) and final_lods[key].size() >= parent_lods[key].size(),
				label + "stable LOD threshold")
		var material := item.get_active_material(0) as ShaderMaterial
		_check(material != null and material.shader == Worn.FINISH and material.get_shader_parameter("bound_edges"),
			label + "finish remains after whole-body refinement")
		if material != null:
			# Unset shader parameters read back as null in headless mode.
			var patch: Variant = material.get_shader_parameter("swatch")
			var mended := id in [225, 229, 235, 237, 247]
			_check((patch is Vector3 and patch.x > 0.) == mended, label + "patch remains local to its atlas")
			if mended:
				var marked := 0
				for c: Color in changed[Mesh.ARRAY_COLOR].slice(0, size):
					if c.g > .9:
						marked += 1
				_check(marked >= 3 and marked < size, label + "selective mending")
	_check(count == 1, label + "one worn shell")


## The same pair of cuisses stays equipped for the entire tour of tops.
## Read the waist before the independent whole-body and boot adjustments.
func _lower_layer(actor: ReplicatedActor3D, top: int, sex: String) -> Mesh:
	var label := "%s %d " % [sex, top]
	var active := top != 0 and top != 238
	var outer: Mesh
	for part: MeshInstance3D in actor._equipment_nodes.get(4, []):
		_check(part.has_meta(Waist.SOURCE) == (active and part.visible), label + "visible layers")
		if not part.visible or part.has_meta("leg_backing_with_boots") \
				or String(part.name).ends_with("ReconstructedInseams"):
			continue
		outer = part.mesh
		if part.has_meta(Boot.ORIGINAL):
			outer = part.get_meta(Boot.ORIGINAL) as Mesh
		if part.has_meta(CharacterProportions.BODY_RESULT_META) \
				and part.get_meta(CharacterProportions.BODY_RESULT_META) == outer:
			outer = part.get_meta(CharacterProportions.BODY_SOURCE_META) as Mesh
		if active and part.has_meta(Waist.SOURCE):
			var source: Mesh = part.get_meta(Waist.SOURCE)[0]
			_check(source != outer and outer != null, label + "separate fitted waist")
			_check(Lods.read(source, 0).keys() == Lods.read(outer, 0).keys(), label + "leg LODs")
	_check(outer != null, label + "leg shell")
	return outer


func _swap_layers(actor: ReplicatedActor3D, sex: String) -> void:
	actor.apply_equipment_visuals({4: 189})
	var original := _lower_layer(actor, 0, sex)
	actor.apply_equipment_visuals({5: 190, 4: 189})
	var coat := _lower_layer(actor, 190, sex)
	actor.apply_equipment_visuals({5: 237, 4: 189, 6: 193})
	var shirt := _lower_layer(actor, 237, sex)
	if not original or not coat or not shirt:
		return
	_check(coat != shirt and original != shirt and original != coat, sex + "two hem lengths")
	var a := original.surface_get_arrays(0)
	var b := coat.surface_get_arrays(0)
	var c := shirt.surface_get_arrays(0)
	for field: int in [Mesh.ARRAY_INDEX, Mesh.ARRAY_BONES, Mesh.ARRAY_TEX_UV]:
		_check(a[field] == b[field] and a[field] == c[field], sex + "preserve leg channel %d" % field)
	var moved := 0
	var stable := true
	for i in a[Mesh.ARRAY_VERTEX].size():
		var p: Vector3 = a[Mesh.ARRAY_VERTEX][i]
		var q: Vector3 = b[Mesh.ARRAY_VERTEX][i]
		var r: Vector3 = c[Mesh.ARRAY_VERTEX][i]
		if p.y < .55:
			stable = stable and p.is_equal_approx(q) and p.is_equal_approx(r)
		elif p.y > .84 and p.distance_to(q) > .016 and p.distance_to(r) > .010:
			moved += 1
	_check(stable and moved > 10, sex + "tuck at hips and leave shins in place")
	actor.apply_equipment_visuals({4: 189, 5: 238})
	_check(_lower_layer(actor, 238, sex) == original, sex + "capelet exposes waistband")
	actor.apply_equipment_visuals({6: 193, 5: 190, 4: 189})
	_check(_lower_layer(actor, 190, sex) == coat, sex + "reuse after boot swap")
	actor.apply_equipment_visuals({4: 189, 6: 193})
	_check(_lower_layer(actor, 0, sex) == original, sex + "shirt removed")
