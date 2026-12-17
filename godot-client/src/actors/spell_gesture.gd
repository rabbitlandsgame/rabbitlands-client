extends RefCounted
## Poses expressed in the Universal library's character space. The actor's
## skeleton faces +Z before its model transform. Wrist coordinates run out
## from each shoulder in arm lengths (outwards, up, forwards). The last two
## columns are the chest angles in degrees and the bend of the palms.
##
## Each phrase has a preparation, a release and a follow-through. The keys
## are baked once, not solved on every frame. The donor owns the stance,
## clavicles, finger anatomy, clip length and both endpoint poses.
const CUP := [Vector3(-0.10, -0.49, 0.46), Vector3(-0.08, -0.54, 0.48), Vector3(5, -16, 2), 6]
const OPEN := [Vector3(0.54, -0.22, 0.46), Vector3(0.52, -0.28, 0.48), Vector3(-4, -16, 0), 8]
const DRAW := [Vector3(0.06, -0.05, 0.48), Vector3(0.21, -0.13, 0.43), Vector3(-7, -22, 3), 18]
const LIFT := [Vector3(0.32, 0.60, 0.65), Vector3(0.30, 0.50, 0.66), Vector3(-7, -12, 0), 15]
const PRESS := [Vector3(-0.06, -0.18, 0.98), Vector3(-0.12, -0.20, 0.97), Vector3(16, -10, 0), 30]
const SWEEP := [Vector3(0.65, 0.18, 0.70), Vector3(0.70, 0.12, 0.65), Vector3(2, -12, -4), 20]
const EMBRACE := [Vector3(-0.16, -0.20, 0.39), Vector3(-0.19, -0.32, 0.47), Vector3(10, -10, -2), 0]
const PHRASES := {
	"fire": [DRAW, PRESS,
		[Vector3(0.22, -0.08, 0.83), Vector3(0.18, -0.16, 0.82), Vector3(6, -12, -2), 21]],
	"frost": [
		[Vector3(0.25, 0.74, 0.43), Vector3(-0.06, -0.50, 0.54), Vector3(-5, -33, -6), 7],
		[Vector3(-0.06, 0.23, 0.96), Vector3(0.01, -0.44, 0.77), Vector3(9, -25, -5), 27],
		[Vector3(-0.15, -0.24, 0.88), Vector3(0.36, -0.58, 0.48), Vector3(12, -34, 5), 11]],
	"magic": [CUP,
		[Vector3(-0.12, -0.05, 0.98), Vector3(-0.13, -0.28, 0.64), Vector3(8, -27, 0), 25],
		[Vector3(0.10, 0.21, 0.86), Vector3(-0.04, -0.35, 0.50), Vector3(-4, -19, 2), 16]],
	"radiation": [LIFT,
		[Vector3(0.24, 0.07, 0.95), Vector3(0.24, 0.06, 0.95), Vector3(13, -9, 0), 24], SWEEP],
	"poison": [
		[Vector3(0.46, -0.57, 0.24), Vector3(0.58, -0.20, 0.31), Vector3(10, -36, 9), -6],
		[Vector3(0.08, -0.55, 0.55), Vector3(-0.05, -0.37, 0.91), Vector3(17, 4, 6), 3],
		[Vector3(0.48, -0.58, 0.28), Vector3(-0.29, 0.08, 0.77), Vector3(4, 7, -7), 15]],
	"drain": [OPEN,
		[Vector3(0.12, 0.02, 0.84), Vector3(0.10, -0.22, 0.92), Vector3(13, -7, 4), -8], EMBRACE],
	"ether": [CUP,
		[Vector3(0.15, 0.35, 0.89), Vector3(0.05, 0.14, 0.91), Vector3(5, -18, -4), 23], DRAW],
	"bind": [SWEEP,
		[Vector3(-0.16, -0.13, 0.81), Vector3(-0.09, -0.24, 0.90), Vector3(14, -15, 2), -7], CUP],
	"heal": [CUP,
		[Vector3(0.08, 0.32, 0.91), Vector3(0.26, 0.10, 0.79), Vector3(-4, -23, -3), 17], LIFT],
	"renew": [EMBRACE, LIFT, OPEN],
	"dispel": [EMBRACE, SWEEP, OPEN],
	"transmute": [OPEN,
		[Vector3(-0.10, 0.01, 0.57), Vector3(-0.11, -0.29, 0.62), Vector3(5, -11, 4), -6], CUP],
	"recall": [CUP,
		[Vector3(0.02, 0.90, 0.36), Vector3(0.08, 0.78, 0.45), Vector3(-9, -18, 0), 10], SWEEP],
	# Draw the veil down over the face. Reveal breaks the same
	# silhouette in reverse, from a low gather to an overhead fan.
	"conceal": [LIFT,
		[Vector3(-0.15, 0.22, 0.46), Vector3(-0.15, -0.26, 0.42), Vector3(11, -18, 5), 8],
		[Vector3(0.09, -0.54, 0.32), Vector3(0.37, -0.66, 0.27), Vector3(14, -24, 2), -6]],
	"reveal": [CUP,
		[Vector3(-0.06, 0.50, 0.73), Vector3(0.20, 0.75, 0.50), Vector3(-9, -5, -6), 18],
		[Vector3(0.82, 0.31, 0.42), Vector3(0.83, 0.40, 0.33), Vector3(-4, -8, -2), 23]],
	# Haste throws one arm forward like the start of a sprint. Accuracy
	# sights along the extended index finger. Imbue runs the left palm
	# up beside the weapon hand, then peels it away.
	"haste": [
		[Vector3(0.31, -0.62, 0.18), Vector3(0.03, -0.11, 0.70), Vector3(13, 4, 4), 6],
		[Vector3(0.03, -0.44, 0.87), Vector3(0.35, -0.71, 0.07), Vector3(19, -36, -4), 3],
		[Vector3(0.29, -0.68, 0.45), Vector3(0.40, -0.46, 0.36), Vector3(7, -26, 0), 14]],
	"focus": [
		[Vector3(-0.06, 0.10, 0.54), Vector3(0.10, 0.27, 0.58), Vector3(-3, -31, 2), 5],
		[Vector3(-0.11, 0.15, 0.97), Vector3(0.12, 0.23, 0.59), Vector3(4, -33, 0), 11],
		[Vector3(-0.10, 0.12, 0.94), Vector3(0.17, -0.18, 0.44), Vector3(3, -28, 0), 9]],
	"imbue": [
		[Vector3(-0.31, -0.43, 0.52), Vector3(0.04, -0.15, 0.61), Vector3(4, 8, 3), 10],
		[Vector3(-0.29, 0.17, 0.60), Vector3(0.06, 0.32, 0.77), Vector3(-6, 5, 7), 3],
		[Vector3(0.29, 0.14, 0.45), Vector3(0.34, 0.49, 0.74), Vector3(-3, -7, 0), 18]],
	"shield": [DRAW,
		[Vector3(-0.04, 0.02, 0.98), Vector3(-0.25, -0.39, 0.69), Vector3(12, -20, -4), 30],
		[Vector3(0.13, 0.10, 0.90), Vector3(0.08, -0.32, 0.61), Vector3(4, -25, -3), 24]],
	"disrupt": [
		[Vector3(0.17, -0.42, 0.48), Vector3(0.34, 0.55, 0.57), Vector3(-6, -28, 4), -8],
		[Vector3(0.24, -0.47, 0.45), Vector3(-0.10, -0.14, 0.95), Vector3(15, 9, -2), 3],
		[Vector3(0.57, -0.40, 0.27), Vector3(-0.43, -0.56, 0.48), Vector3(16, 14, -8), 8]],
	"weaken": [EMBRACE,
		[Vector3(-0.04, 0.04, 0.89), Vector3(-0.17, -0.26, 0.89), Vector3(12, -22, 3), -6],
		[Vector3(0.62, -0.46, 0.59), Vector3(0.65, -0.51, 0.50), Vector3(13, -6, -2), 9]],
	"ward": [EMBRACE,
		[Vector3(0.19, 0.08, 0.82), Vector3(0.18, 0.06, 0.81), Vector3(5, -10, 0), 33],
		[Vector3(0.44, 0.17, 0.68), Vector3(0.44, 0.14, 0.69), Vector3(-3, -14, 0), 24]],
}

const ROTATIONS := [&"spine_01", &"spine_02", &"spine_03", &"neck_01",
	&"upperarm_l", &"lowerarm_l", &"hand_l", &"upperarm_r", &"lowerarm_r", &"hand_r"]

const Arm := preload("res://src/actors/action_arm.gd")

static func _pose(clip: Animation, tracks: Dictionary, at: float, key: Array) -> Array[Quaternion]:
	var pelvis := clip.rotation_track_interpolate(tracks.root, at) * clip.rotation_track_interpolate(tracks.pelvis, at)
	var angles: Vector3 = key[2] * (PI / 180.0)
	var chest := Quaternion.from_euler(angles)
	# Divide the wind-up across the back. Keep the gaze on the exchange.
	var lower := pelvis.slerp(chest, 0.40)
	var middle := pelvis.slerp(chest, 0.71)
	var neck := Quaternion.from_euler(Vector3(0.51 + angles.x * 0.25, angles.y * 0.35, angles.z * 0.24))
	var pose: Array[Quaternion] = [pelvis.inverse() * lower, lower.inverse() * middle,
		middle.inverse() * chest, chest.inverse() * neck]
	pose.append_array(Arm.solve(chest * clip.rotation_track_interpolate(tracks.clavicle_l, at), key[0], 1.0, key[3]))
	pose.append_array(Arm.solve(chest * clip.rotation_track_interpolate(tracks.clavicle_r, at), key[1], -1.0, key[3]))
	return pose

static func _sample(clip: Animation, tracks: Dictionary, at: float) -> Array[Quaternion]:
	var values: Array[Quaternion] = []
	for bone: StringName in ROTATIONS:
		values.append(clip.rotation_track_interpolate(tracks[bone], at))
	return values

# Borrow each finger's own closed pose from the start of the cast.
# Point for a bolt, use two fingers for frost and poison, or close both
# hands around returning energy. Leave the thumbs and wrist sockets alone.
static func _fingers(clip: Animation, tracks: Dictionary, family: String, marker: float) -> void:
	var pull := family in ["drain", "ether", "bind", "weaken"]
	if not pull and family not in ["frost", "magic", "poison", "focus"]: return
	for side in ["l", "r"]:
		if not pull and side != ("r" if family == "poison" else "l"): continue
		for digit: String in ["index", "middle", "ring", "pinky"]:
			if not pull and (digit == "index" or (digit == "middle" and family in ["frost", "poison"])): continue
			for joint in 3:
				var id := StringName("%s_0%d_%s" % [digit, joint + 1, side])
				if not tracks.has(id): continue
				var track: int = tracks[id]
				var closed := clip.rotation_track_interpolate(track, 0.0)
				var peak := marker + (0.21 if pull else 0.0) + joint * 0.012
				for i in clip.track_get_key_count(track):
					var t := clip.track_get_key_time(track, i) - peak
					if t < -0.18 or t > 0.25: continue
					var weight := smoothstep(-0.18, 0.0, t) * (1.0 - smoothstep(0.0, 0.25, t))
					var pose: Quaternion = clip.track_get_key_value(track, i)
					clip.track_set_key_value(track, i, pose.slerp(closed, 0.74 * weight).normalized())

# Channel entry and cancellation can restart immediately. Keep the
# same supported hand pose at both seams and breathe through the hold.
const CHANNELS := ["Combat_Channel_Enter", "Combat_Channel", "Combat_Channel_Exit"]
const HOLD := [Vector3(0.05, 0.24, 0.87), Vector3(-0.12, -0.26, 0.56), Vector3(-5, -10, -4), 16]
const INHALE := [Vector3(0.09, 0.31, 0.85), Vector3(-0.08, -0.20, 0.60), Vector3(-7, -12, -3), 19]

static func _channel(clip: Animation, tracks: Dictionary, phase: String) -> void:
	var raised := _pose(clip, tracks, 0.0, HOLD)
	var mid := clip.length * 0.5
	var times := [0.0, mid, clip.length]
	match phase:
		"Combat_Channel_Enter":
			_keys(clip, tracks, times, [_sample(clip, tracks, 0.0), _pose(clip, tracks, mid, DRAW), raised])
		"Combat_Channel_Exit":
			_keys(clip, tracks, times, [raised, _pose(clip, tracks, mid, CUP), _sample(clip, tracks, clip.length)])
		_:
			_keys(clip, tracks, times, [raised, _pose(clip, tracks, mid, INHALE), raised])

static func apply(clip: Animation, family: String, marker: float) -> void:
	var tracks := {}
	for track in clip.get_track_count():
		if clip.track_get_type(track) == Animation.TYPE_ROTATION_3D:
			tracks[clip.track_get_path(track).get_concatenated_subnames()] = track
	if not tracks.has_all(ROTATIONS) or not tracks.has_all([&"root", &"pelvis", &"clavicle_l", &"clavicle_r"]):
		return
	if family in CHANNELS:
		_channel(clip, tracks, family)
		return
	_fingers(clip, tracks, family, marker)
	var phrase: Array = PHRASES[family]
	var gather := marker * (0.48 if family in ["recall", "conceal", "reveal"] else 0.60)
	var follow := marker + (0.20 if family in ["drain", "ether", "focus", "weaken"] else 0.16)
	var settle := lerpf(follow, clip.length, 0.49)
	var times := [0.0, gather, marker, follow, settle, clip.length]
	var poses := [_sample(clip, tracks, 0.0), _pose(clip, tracks, gather, phrase[0]),
		_pose(clip, tracks, marker, phrase[1]), _pose(clip, tracks, follow, phrase[2]),
		_pose(clip, tracks, settle, OPEN if family in ["heal", "ward", "renew", "dispel", "recall", "reveal"] else CUP),
		_sample(clip, tracks, clip.length)]
	_keys(clip, tracks, times, poses)

static func _keys(clip: Animation, tracks: Dictionary, times: Array, poses: Array) -> void:
	for i in ROTATIONS.size():
		var track: int = tracks[ROTATIONS[i]]
		for k in range(clip.track_get_key_count(track) - 1, -1, -1):
			clip.track_remove_key(track, k)
		clip.track_set_interpolation_loop_wrap(track, false)
		clip.track_set_interpolation_type(track, Animation.INTERPOLATION_CUBIC)
		var previous: Quaternion = poses[0][i]
		for j in times.size():
			var value: Quaternion = poses[j][i].normalized()
			if previous.dot(value) < 0.0: value = -value
			clip.rotation_track_insert_key(track, times[j], value)
			previous = value
