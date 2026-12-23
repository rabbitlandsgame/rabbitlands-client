extends SceneTree
## Offline fitter input. Export the real animation player and rebound skin
## in rig space, with no changes to the actor, clips, binds or source assets.
const Stage := preload("res://prototypes/rl_heads/rl_head_stage.gd")
const SAMPLES := {
	"Idle_Subtle": [0.0, 0.25, 0.5, 0.75],
	"Walk": [0.10, 0.36, 0.62, 0.88],
	"Run_Female": [0.05, 0.30, 0.55, 0.80],
	"Combat_Slash_A": [0.10, 0.28, 0.45, 0.61, 0.81],
	"Combat_Bow_Draw": [0.12, 0.60, 0.93],
}


func _init() -> void:
	call_deferred("_sample")


static func matrix(t: Transform3D) -> Array:
	return [t.basis.x.x, t.basis.y.x, t.basis.z.x, t.origin.x,
		t.basis.x.y, t.basis.y.y, t.basis.z.y, t.origin.y,
		t.basis.x.z, t.basis.y.z, t.basis.z.z, t.origin.z]


func _sample() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		push_error("Pass an absolute, local output JSON path after --")
		quit(1)
		return
	var stage := Node3D.new()
	root.add_child(stage)
	var result := {}
	var problems := 0
	for sex: String in ["female", "male"]:
		var actor := Stage.spawn(stage, sex, {}, {5: 209}, 1)
		var mesh := actor.find_child("EquipmentSkin_5_Visual_209_Studded*", true, false) as MeshInstance3D
		if mesh == null or mesh.skin == null or actor.animation_player == null:
			push_error("Missing calibrated torso on " + sex)
			problems += 1
			continue
		var skeleton := mesh.get_parent() as Skeleton3D
		var ids := PackedInt32Array()
		var names := PackedStringArray()
		var binds := []
		var clips := {}
		for i in mesh.skin.get_bind_count():
			var bone := mesh.skin.get_bind_name(i)
			var index := skeleton.find_bone(bone)
			assert(index >= 0)
			ids.append(index)
			names.append(bone)
			binds.append(matrix(mesh.skin.get_bind_pose(i)))
		for label: String in SAMPLES:
			if not actor.animation_player.has_animation(label):
				push_error("Missing animation " + label)
				problems += 1
				continue
			var duration := actor.animation_player.get_animation(label).length
			var frames := []
			for fraction: float in SAMPLES[label]:
				Stage.pose(actor, label, fraction * duration)
				skeleton.force_update_all_bone_transforms()
				var transforms := []
				var joints := []
				for i in ids.size():
					var pose := skeleton.get_bone_global_pose(ids[i])
					transforms.append(matrix(pose * mesh.skin.get_bind_pose(i)))
					joints.append([pose.origin.x, pose.origin.y, pose.origin.z])
				frames.append({"seconds": fraction * duration, "skin": transforms, "joints": joints})
			clips[label] = frames
		print("Sampled ", sex, " poses ", clips.size(), ", binds ", ids.size(),
			", vertices ", mesh.mesh.surface_get_array_len(0), ", transform ", mesh.transform)
		result[sex] = {"bones": names, "binds": binds, "clips": clips}
		actor.queue_free()
		await process_frame
	if problems == 0:
		var destination := FileAccess.open(args[0], FileAccess.WRITE)
		if destination == null:
			push_error("Cannot create pose file")
			problems += 1
		else:
			destination.store_string(JSON.stringify(result, "", false, true))
			destination.close()
	stage.queue_free()
	await process_frame
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	RLHeadLibrary.clear()
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	quit(0 if problems == 0 else 1)
