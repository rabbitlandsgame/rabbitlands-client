extends RefCounted
## Change the line of a close-range arm swing without moving the feet.
## The hips supply the weight shift. The waist leads, the elbow opens,
## then the wrist cuts across the target as the shoulder comes back.
##
## Normalized beats out of 120, then pitch, turn, and the vertical slope
## of the forearm. A negative turn leads with the left arm.
const SWEEPS := {
	"vampire": [[Vector4(29, 47, 61, 83), Vector3(18, 23, .08)]],
	"zombie": [[Vector4(43, 59, 72, 93), Vector3(20, 21, -.24)]],
	"mummy": [[Vector4(42, 58, 74, 96), Vector3(18, 18, -.09)]],
	"gargoyle": [[Vector4(40, 58, 76, 96), Vector3(22, 24, -.08)]],
	"ghoul": [
		[Vector4(5, 21, 33, 54), Vector3(13, -17, -.19)],
		[Vector4(25, 53, 63, 84), Vector3(13, 17, .05)],
	],
	"living_armor": [[Vector4(42, 57, 74, 92), Vector3(1, 6, -.08)]],
}

static func build(id: String, source: Animation, clip: Animation, rig: Skeleton3D, tracks: Dictionary) -> void:
	for joint: StringName in [&"hips", &"spine_01", &"spine_02", &"arm_1_l_01", &"arm_1_l_02",
			&"arm_1_r_01", &"arm_1_r_02", &"head"]:
		if not tracks.has(joint):
			return
	var root := rig.find_bone(&"root")
	var neck := rig.find_bone(&"neck_01")
	var nape := rig.find_bone(&"neck_02")
	if root < 0 or neck < 0 or nape < 0:
		return
	var rest := rig.get_bone_rest(root).basis.get_rotation_quaternion()
	var cervical := rig.get_bone_rest(neck).basis.get_rotation_quaternion() \
		* rig.get_bone_rest(nape).basis.get_rotation_quaternion()
	var lower: int = tracks[&"spine_01"]
	for key in source.track_get_key_count(lower):
		var time := source.track_get_key_time(lower, key)
		var tick := 120.0 * time / source.length
		var effort := Vector2.ZERO
		for mark: Array in SWEEPS[id]:
			var drive: Vector3 = mark[1]
			effort += Vector2(drive.x, drive.y) * _drive(mark[0], tick)
		if effort.is_zero_approx():
			continue
		var hips_turn := rest * source.rotation_track_interpolate(tracks[&"hips"], time)
		var bend := Quaternion(Vector3.RIGHT, deg_to_rad(effort.x))
		var turn := Quaternion(Vector3.UP, deg_to_rad(effort.y))
		var shift := (bend * turn).normalized()
		var spine := source.rotation_track_interpolate(lower, time)
		spine = (hips_turn.inverse() * shift * hips_turn * spine).normalized()
		clip.rotation_track_insert_key(lower, time, spine)
		var chest := (hips_turn * spine * source.rotation_track_interpolate(tracks[&"spine_02"], time)).normalized()
		for mark: Array in SWEEPS[id]:
			var beat: Vector4 = mark[0]
			var drive: Vector3 = mark[1]
			var weight := _drive(beat, tick)
			if weight < .0001:
				continue
			var phase := smoothstep(beat.y - 3.0, beat.z + 4.0, tick)
			var side := "r" if drive.y > .0 else "l"
			var direction := signf(drive.y)
			var elbow := rig.find_bone("arm_1_%s_02" % side)
			var wrist := rig.find_bone("arm_1_%s_03" % side)
			if elbow < 0 or wrist < 0:
				return
			# Leave a bend at full extension. Keep the forearm a little
			# behind the shoulder on the way in and lead on the way out.
			var upper := Vector3(direction * lerpf(-.05, .22, phase), -.27, 1.0)
			var aim := Vector3(direction * lerpf(.15, .60, phase), drive.z - phase * .12, 1.0)
			var arm := _guide(source, clip, tracks["arm_1_%s_01" % side], time, chest,
				rig.get_bone_rest(elbow).origin, upper, weight)
			_guide(source, clip, tracks["arm_1_%s_02" % side], time, arm,
				rig.get_bone_rest(wrist).origin, aim, weight)
		# Keep the eyes on the target instead of following the elbow.
		var head: int = tracks[&"head"]
		var base := chest * cervical
		var look := shift.inverse().slerp(Quaternion.IDENTITY, .24)
		var face := source.rotation_track_interpolate(head, time)
		clip.rotation_track_insert_key(head, time, (base.inverse() * look * base * face).normalized())

static func _drive(beat: Vector4, tick: float) -> float:
	return smoothstep(beat.x, beat.y, tick) - smoothstep(beat.z, beat.w, tick)

static func _guide(source: Animation, clip: Animation, track: int, time: float, parent: Quaternion,
		offset: Vector3, aim: Vector3, weight: float) -> Quaternion:
	var bone := (parent * source.rotation_track_interpolate(track, time)).normalized()
	var turn := Quaternion((bone * offset).normalized(), aim.normalized())
	var next := (Quaternion.IDENTITY.slerp(turn, weight) * bone).normalized()
	clip.rotation_track_insert_key(track, time, (parent.inverse() * next).normalized())
	return next
