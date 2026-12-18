extends RefCounted
## Retarget the shared gestures once while copying a Human animation.
## The original hand has a single pad across several fingers. Its rotation
## keys still tell us when to point, curl or let go, but those same joint
## angles would push our individual fingertips into the palm.
const FRAMES := preload("res://src/actors/human_hand_frames.gd")
const ARCHERY := preload("res://src/actors/human_bow_gesture.gd")
const CURL := [FRAMES.OPEN, FRAMES.IDLE, FRAMES.WALK, FRAMES.SOFT, FRAMES.FOLD, FRAMES.MALE_FIST]

static func fit(clip: Animation, name: StringName, skeleton: Skeleton3D) -> void:
	if name in [&"RESET", &"Rest_Pose", &"Meditate", &"Head_Nod", &"Dizzy", &"Sitting_Idle"]:
		return
	var tracks := {}
	for i: int in clip.get_track_count():
		if clip.track_get_type(i) == Animation.TYPE_ROTATION_3D:
			tracks[str(clip.track_get_path(i).get_concatenated_subnames())] = i
	for side: String in ["l", "r"]:
		var wrist := "hand_" + side
		if not tracks.has(wrist):
			continue
		if name in [&"Death_A", &"Throw_Object", &"Bow", &"Victory_Fist_Pump", &"Jumping_Jacks",
				&"Tired_Hunched", &"Power_Up", &"Angry", &"Greeting", &"Reject", &"Confused",
				&"Backflip", &"Sitting_Exit"]:
			var rest := skeleton.get_bone_rest(skeleton.find_bone(wrist)).basis.get_rotation_quaternion()
			_limit_wrist(clip, tracks[wrist], rest)
		var fingers := []
		for digit: String in FRAMES.DIGITS:
			for n: int in range(1, 4):
				fingers.append(tracks.get("%s_0%d_%s" % [digit, n, side], -1))
		if fingers.has(-1):
			continue
		if name in [ARCHERY.DRAW, ARCHERY.HOLD, ARCHERY.RELEASE]:
			var rest := skeleton.get_bone_rest(skeleton.find_bone(wrist)).basis.get_rotation_quaternion()
			ARCHERY.fit(clip, name, tracks[wrist], rest, fingers, side == "l")
		else:
			_fit_hand(clip, name, side, fingers)

## Ease out the end of an extreme wrist bend. Keep smaller motions exact,
## including the start of the gesture as it leaves idle.
static func _limit_wrist(clip: Animation, track: int, rest: Quaternion) -> void:
	for key: int in clip.track_get_key_count(track):
		var original: Quaternion = clip.track_get_key_value(track, key)
		var angle := rad_to_deg(rest.angle_to(original))
		if angle > 47.0:
			var reach := 47.0 + 14.0 * tanh((angle - 47.0) / 14.0)
			clip.track_set_key_value(track, key, rest.slerp(original, reach / angle).normalized())

static func _fit_hand(clip: Animation, name: StringName, side: String, tracks: Array) -> void:
	# A shared resting shape still lets the last two fingers lead the curl.
	# On the walk, the hand softens a little on the forward swing.
	var level := -1.0
	match name:
		&"Idle_Subtle", &"Combat_Recoil_Idle":
			level = 1.14
		&"Idle_A":
			level = 1.35 if side == "l" else 1.6
		&"Walk":
			level = 2.0
		&"Run_Female":
			level = 3.8
		&"Power_Up", &"Shivering", &"Defend", &"Backflip":
			level = 4.65
		&"Yes":
			level = 4.6 if side == "l" else 1.6
		&"Dance_Simple":
			level = 2.15
		_:
			if name.begins_with("Fighting_") or name == &"Combat_Recoil":
				level = 5.0
	# Read the original flexion before writing any of the three joints.
	var curves := []
	if level < 0.0:
		for digit: int in 4:
			curves.append(_flexion(clip, tracks[3 * digit], tracks[3 * digit + 1], side == "l"))
		curves.append(curves[0])
	for i: int in tracks.size():
		if i >= 12 and name == &"Yes" and side == "l":
			# Keep the animated thumbs-up. Open the base by five degrees
			# to clear the curled index finger at either end of the gesture.
			if i == 12:
				var turn := Quaternion(Vector3.FORWARD, deg_to_rad(5.0))
				for key: int in clip.track_get_key_count(tracks[i]):
					var q: Quaternion = clip.track_get_key_value(tracks[i], key)
					clip.track_set_key_value(tracks[i], key, (turn * q).normalized())
			continue
		var track: int = tracks[i]
		var keys := clip.track_get_key_count(track)
		var previous := -1.0
		var pose := Quaternion.IDENTITY
		for key: int in keys:
			var amount := level
			if name == &"Idle_Subtle":
				# A light squeeze and release, with the little finger leading.
				# The equipment grip still takes over on either occupied hand.
				var phase := clip.track_get_key_time(track, key) * TAU / clip.length
				amount += 0.14 * cos(phase + float(i / 3) * 0.23 + (0.0 if side == "l" else 0.7))
			elif name == &"Walk":
				var phase := clip.track_get_key_time(track, key) * TAU / clip.length
				amount += (-0.16 if side == "l" else 0.16) * cos(phase)
			elif level < 0.0:
				var curve: PackedFloat32Array = curves[i / 3]
				var sample := key if curve.size() == keys else roundi(key * (curve.size() - 1.0) / maxf(1, keys - 1))
				amount = curve[sample]
			if amount != previous:
				var a := mini(int(amount), 4)
				pose = (CURL[a][i] as Quaternion).slerp(CURL[a + 1][i], amount - a).normalized()
				if side == "r":
					pose = FRAMES.mirror(pose)
				previous = amount
			clip.track_set_key_value(track, key, pose)

static func _flexion(clip: Animation, base: int, hinge: int, left: bool) -> PackedFloat32Array:
	var values := PackedFloat32Array()
	for key: int in clip.track_get_key_count(base):
		var q: Quaternion = clip.track_get_key_value(base, key)
		var direction := q * Vector3.UP
		var bend := atan2(direction.x if left else -direction.x, direction.y)
		var middle := clip.rotation_track_interpolate(hinge, clip.track_get_key_time(base, key))
		var flex := 2.0 * atan2(absf(middle.x), absf(middle.w))
		values.append(clampf(rad_to_deg(lerpf(bend, flex, 0.45)) / 19.5, 0.0, 4.65))
	return values
