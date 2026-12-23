extends SceneTree
## Check actual equipped meshes and the derivative passed into boot tucking.
## --all covers every measured shaft. --out <folder> exports only the four
## Ranger reference meshes for independent cross-section measurement.
const Stage := preload("res://prototypes/rl_heads/rl_head_stage.gd")
const Worn := preload("res://src/actors/worn_garment.gd")
const Shaft := preload("res://src/actors/worn_shaft.gd")
const Lods := preload("res://src/actors/mesh_lods.gd")
var failures := 0
var checked := 0
var pieces := 0
var directory := ""


func _init() -> void:
	_run.call_deferred()


func _check(valid: bool, label: String) -> void:
	checked += 1
	if not valid:
		failures += 1
		push_error(label)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var full := "--all" in args
	if "--out" in args:
		directory = args[args.find("--out") + 1]
		_check(DirAccess.make_dir_recursive_absolute(directory) == OK, "Evidence directory")
	var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Shaft.TABLE))
	var stage := Node3D.new()
	root.add_child(stage)
	for sex: String in ["female", "male"]:
		var actor := Stage.spawn(stage, sex, {}, {}, 1)
		for key: String in table:
			if not key.begins_with(sex):
				continue
			var part := int(key.get_slice("_", 1))
			var id := int(key.get_slice("_", 2))
			var sample := (part == 4 and id == 230) or (part == 6 and id == 226)
			if not full and not sample:
				continue
			actor.apply_equipment_visuals({part: id})
			Stage.pose(actor, "Walk", .38)
			await process_frame
			_inspect(actor, part, id, key, sample)
		actor.apply_equipment_visuals({4: 230, 6: 226})
		await process_frame
		for tier: int in [2, 1, 0, 2]:
			actor.apply_render_quality(tier, false)
			for part: int in [4, 6]:
				var worn := false
				for piece: MeshInstance3D in actor._equipment_nodes[part]:
					if piece.has_meta(Shaft.AXIS):
						worn = piece.is_visible_in_tree() and piece.skin != null
				_check(worn, "%s equipped shaft %d at tier %d" % [sex, part, tier])
		actor.queue_free()
		await process_frame
	_check(pieces == (table.size() if full else 4), "Exactly one fit per selected garment")
	print("WORN SHAFT ", pieces, " garments, ", checked, " checks, ", failures, " failures")
	stage.queue_free()
	await process_frame
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	quit(1 if failures else 0)


func _inspect(actor: ReplicatedActor3D, part: int, id: int, key: String, sample: bool) -> void:
	var path := str(actor._equipment_model_config(part, id).scene)
	var source: Mesh = ReplicatedActor3D._equipment_pieces(path)[0].mesh
	var count := 0
	for member: MeshInstance3D in actor._equipment_nodes[part]:
		if not member.has_meta(Shaft.AXIS):
			continue
		count += 1
		pieces += 1
		var target := member.get_meta(CharacterProportions.BODY_SOURCE_META, member.mesh) as Mesh
		_check(target != source and not source.has_meta(Shaft.AXIS), key + " immutable source")
		_check(Worn._meshes.get(source.get_instance_id()) == target, key + " shared fitted copy")
		_check(member.skin.get_bind_count() == 77 and member.is_visible_in_tree(), key + " bound and visible")
		var axes: PackedVector2Array = member.get_meta(Shaft.AXIS)
		_check(axes.size() == 2 * Shaft.SAMPLES and target.get_meta(Shaft.AXIS) == axes, key + " matching curve")
		var original := source.surface_get_arrays(0)
		var result := target.surface_get_arrays(0)
		var before: PackedVector3Array = original[Mesh.ARRAY_VERTEX]
		var after: PackedVector3Array = result[Mesh.ARRAY_VERTEX]
		_check(before.size() == after.size(), key + " matching vertex count")
		if before.size() != after.size():
			continue
		var worst := 0.0
		var drift := 0.0
		var min_normal := 1.0
		for i in before.size():
			var old := before[i]
			var offset := Shaft.shift(axes, old.x, old.y)
			worst = maxf(worst, after[i].distance_to(old))
			drift = maxf(drift, after[i].distance_to(old + Vector3(offset.x, 0, offset.y)))
			min_normal = minf(min_normal, result[Mesh.ARRAY_NORMAL][i].length())
		_check(worst > .0005 and worst <= .01351 and drift < .00001, key + " correct rest offsets")
		_check(min_normal > .99, key + " normal transport")
		for channel: int in [Mesh.ARRAY_INDEX, Mesh.ARRAY_BONES, Mesh.ARRAY_TEX_UV]:
			_check(original[channel] == result[channel], key + " original channel " + str(channel))
		var weight_error := 0.0
		for i in original[Mesh.ARRAY_WEIGHTS].size():
			weight_error = maxf(weight_error, absf(original[Mesh.ARRAY_WEIGHTS][i] - result[Mesh.ARRAY_WEIGHTS][i]))
		_check(weight_error < .00002, key + " skin weights")
		var chain := Lods.read(source, 0)
		_check(not chain.is_empty() and chain == Lods.read(member.mesh, 0), key + " preserved index LODs")
		if sample and not directory.is_empty():
			var file := FileAccess.open(directory.path_join(key + ".bin"), FileAccess.WRITE)
			var active := member.mesh.surface_get_arrays(0)
			file.store_32(active[Mesh.ARRAY_VERTEX].size())
			file.store_buffer(active[Mesh.ARRAY_VERTEX].to_byte_array())
			file.store_buffer(active[Mesh.ARRAY_INDEX].to_byte_array())
			file.close()
	_check(count == 1, key + " single shell")
