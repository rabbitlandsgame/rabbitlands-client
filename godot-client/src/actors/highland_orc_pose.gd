extends RefCounted
## Fit the Highland Orc's imported clips once, before the library is shared.
## The old guard uses the bind pose from the hips down and at both wrists.
## The walk supplies relaxed hands, the attack a flat supporting sole.
const RESTING := [&"Idle_A", &"Fighting_Idle", &"Hit_Chest"]
const MOVING := [&"Walk", &"Jog", &"Sword_Attack"]
const INSET := .041


static func fit(library: AnimationLibrary, rig: Skeleton3D, path: String) -> void:
	if not library.has_animation(&"Walk") or not library.has_animation(&"Sword_Attack"):
		return
	var walk := library.get_animation(&"Walk")
	var strike := library.get_animation(&"Sword_Attack")
	for side: String in ["l", "r"]:
		var chain := PackedInt32Array()
		var bone := rig.find_bone("back_leg_foot_" + side)
		while bone >= 0:
			chain.append(bone)
			bone = rig.get_bone_parent(bone)
		if chain.size() < 4:
			return
		chain.reverse()
		var tracks := _tracks(strike, rig, path, chain)
		var support := _chain_pose(strike, rig, chain, tracks, 0.0).back() as Transform3D
		for name: StringName in RESTING + MOVING:
			if not library.has_animation(name):
				continue
			var clip := library.get_animation(name)
			var still := name in RESTING
			_fit_leg(clip, rig, path, chain, support, still, 1.0 if side == "l" else -1.0)
			if still:
				_relax_hand(clip, walk, path, side, rig)


static func _relax_hand(clip: Animation, walk: Animation, path: String, side: String, rig: Skeleton3D) -> void:
	# One hand is skinned to the wrist, the other articulates individual
	# fingers. Take the local bend of each joint, never a world-space hand.
	for i: int in walk.get_track_count():
		if walk.track_get_type(i) != Animation.TYPE_ROTATION_3D:
			continue
		var bone := String(walk.track_get_path(i).get_concatenated_subnames())
		if bone != "hand_" + side and not (bone.begins_with("finger_") and bone.ends_with("_" + side)):
			continue
		var track := _replace_rotation(clip, NodePath(path + ":" + bone))
		var bend := walk.rotation_track_interpolate(i, 0.0)
		if bone == "hand_r":
			# Roll slightly toward the measured mirror of the left palm.
			# Ease the grasp so the thumb clears the first fingertip.
			bend = bend.slerp(Quaternion(.335, .2037, -.5033, -.7701).normalized(), .18)
		elif side == "r":
			bend = rig.get_bone_rest(rig.find_bone(bone)).basis.get_rotation_quaternion().slerp(bend, .14)
		clip.rotation_track_insert_key(track, 0.0, bend)


static func _tracks(clip: Animation, rig: Skeleton3D, path: String,
		chain: PackedInt32Array) -> Array[Vector2i]:
	var tracks: Array[Vector2i] = []
	for bone: int in chain:
		var key := NodePath(path + ":" + rig.get_bone_name(bone))
		tracks.append(Vector2i(clip.find_track(key, Animation.TYPE_POSITION_3D),
			clip.find_track(key, Animation.TYPE_ROTATION_3D)))
	return tracks


static func _chain_pose(clip: Animation, rig: Skeleton3D, chain: PackedInt32Array,
		tracks: Array[Vector2i], time: float) -> Array[Transform3D]:
	var pose: Array[Transform3D] = []
	var world := Transform3D.IDENTITY
	for i: int in chain.size():
		var local := rig.get_bone_rest(chain[i])
		if tracks[i].x >= 0:
			local.origin = clip.position_track_interpolate(tracks[i].x, time)
		if tracks[i].y >= 0:
			local.basis = Basis(clip.rotation_track_interpolate(tracks[i].y, time))
		world *= local
		pose.append(world)
	return pose


static func _replace_rotation(clip: Animation, key: NodePath) -> int:
	var old := clip.find_track(key, Animation.TYPE_ROTATION_3D)
	if old >= 0:
		clip.remove_track(old)
	var index := clip.add_track(Animation.TYPE_ROTATION_3D)
	clip.track_set_path(index, key)
	return index


static func _fit_leg(clip: Animation, rig: Skeleton3D, path: String, chain: PackedInt32Array,
		support: Transform3D, still: bool, side: float) -> void:
	# Keep stride length, lift and ankle articulation. Bring the feet under
	# the shoulders and point the knees ahead instead of out past the toes.
	var steps := 0 if still else maxi(1, roundi(clip.length * 30.0))
	var frames: Array[Quaternion] = []
	var tracks := _tracks(clip, rig, path, chain)
	for k: int in steps + 1:
		var pose := _chain_pose(clip, rig, chain, tracks, clip.length * k / maxi(1, steps))
		var hip := pose[-3].origin
		var old_knee := pose[-2].origin
		var foot := support if still else pose[-1]
		foot.origin.x -= side * INSET
		var axis := foot.origin - hip
		var length := axis.length()
		var upper := old_knee.distance_to(hip)
		var lower := pose[-1].origin.distance_to(old_knee)
		if length < .001 or length >= upper + lower:
			return
		axis /= length
		var pole := Vector3(side * .13, 0, 1).slide(axis).normalized()
		var along := (upper * upper - lower * lower + length * length) / (2.0 * length)
		var knee := hip + axis * along + pole * sqrt(maxf(0, upper * upper - along * along))
		var top := _aim(pose[-3], old_knee, knee - hip)
		var bottom := _aim(pose[-2], pose[-1].origin, foot.origin - knee)
		frames.append((pose[-4].basis.inverse() * top).get_rotation_quaternion())
		frames.append((top.inverse() * bottom).get_rotation_quaternion())
		frames.append((bottom.inverse() * foot.basis).get_rotation_quaternion())
	for joint: int in 3:
		var key := NodePath(path + ":" + rig.get_bone_name(chain[joint - 3]))
		var index := _replace_rotation(clip, key)
		for k: int in steps + 1:
			clip.rotation_track_insert_key(index, clip.length * k / maxi(1, steps), frames[3 * k + joint])


static func _aim(joint: Transform3D, child: Vector3, direction: Vector3) -> Basis:
	return Basis(Quaternion((child - joint.origin).normalized(), direction.normalized())) * joint.basis
