extends SceneTree
## --headless --script res://tools/sample_sapling_skin.gd -- OUTPUT_DIR
## Sample the clip generator without requiring a previously fitted mesh.
const Motion := preload("res://src/actors/sapling_strike.gd")
const Rig := Motion.Rig
const Model := "res://data/actors/models.json"

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or DirAccess.make_dir_recursive_absolute(args[0]) != OK:
		push_error("Pass one writable output directory")
		quit(1)
		return
	var file := FileAccess.open(args[0].path_join("sapling.poses"), FileAccess.WRITE)
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Model))
	var size := float(config.models.sapling_sprite.import.scale) * 2.0
	for action: StringName in Motion.ACTIONS:
		var clip := Motion.motion(action, Rig.TAG, 1., Animation.LOOP_NONE)
		for frame in 121:
			var time := frame / 120.0
			var joints: Array[Transform3D] = []
			var transforms := PackedVector3Array()
			for i in Rig.P.size():
				var turn := clip.rotation_track_interpolate(i, time)
				var parent: int = Rig.PARENT[i]
				var pose := Transform3D(Basis(turn), clip.position_track_interpolate(Rig.P.size(), time))
				if parent >= 0:
					pose.origin = Rig.P[i] - Rig.P[parent]
					pose = joints[parent] * pose
				joints.append(pose)
				var matrix := pose.translated_local(-Rig.P[i]).scaled(Vector3.ONE * size)
				transforms.append(matrix.basis.x)
				transforms.append(matrix.basis.y)
				transforms.append(matrix.basis.z)
				transforms.append(matrix.origin)
			file.store_buffer(transforms.to_byte_array())
	file.close()
	var index := FileAccess.open(args[0].path_join("sapling.json"), FileAccess.WRITE)
	index.store_string(JSON.stringify({"actions": Motion.ACTIONS, "names": Rig.JOINTS}))
	index.close()
	quit()
