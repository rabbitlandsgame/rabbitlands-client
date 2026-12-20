extends RefCounted
## Floor sitting uses the two real resting poses. The library's chair clips
## leave the hips a half metre above the floor. Solve the supporting leg and
## the tucking leg once per rig, then play ordinary one-shot animations.

const HANDS := preload("res://src/actors/human_hand_frames.gd")
const SIT := &"Human_Ground_Sit"
const STAND := &"Human_Ground_Stand"
const IDLE := &"Human_Ground_Idle"
const PADDED_SIT := &"Human_Ground_Sit_Padded"
const PADDED_STAND := &"Human_Ground_Stand_Padded"
const PADDED_IDLE := &"Human_Ground_Idle_Padded"
const TRANSITIONS := [SIT, STAND, PADDED_SIT, PADDED_STAND]
const SAMPLES := 36
const DOWN_SECONDS := 1.32
const UP_SECONDS := 1.14


static func descent(phase: float) -> float:
	return smoothstep(.08, .81, phase)


static func append(library: AnimationLibrary, rig: Skeleton3D, up: Dictionary, resting: Array[Dictionary],
		source: Animation, male: bool, padded: bool) -> void:
	var down: Dictionary = resting[0].duplicate(true)
	for bone in ["pelvis", "neck_01", "upperarm_l", "lowerarm_l", "hand_l", "upperarm_r", "lowerarm_r", "hand_r",
			"thigh_l", "calf_l", "foot_l", "thigh_r", "calf_r", "foot_r"]:
		if rig.find_bone(bone) < 0:
			return
	var sit := Animation.new()
	var stand := Animation.new()
	sit.length = DOWN_SECONDS
	stand.length = UP_SECONDS
	var rotations := {}
	var tracks := {}
	var pelvis := rig.find_bone("pelvis")
	var translation := -1
	for i in source.get_track_count():
		var path := source.track_get_path(i)
		var bone := rig.find_bone(path.get_concatenated_subnames())
		if bone < 0 or not source.track_is_enabled(i):
			continue
		var kind := source.track_get_type(i)
		if kind == Animation.TYPE_ROTATION_3D:
			rotations[bone] = sit.get_track_count()
			tracks[bone] = i
		elif bone == pelvis and kind == Animation.TYPE_POSITION_3D:
			translation = sit.get_track_count()
		else:
			# Non-root positions and scales are constant in the native rig.
			source.copy_track(i, sit)
			source.copy_track(i, stand)
			continue
		for clip in [sit, stand]:
			clip.track_set_path(clip.add_track(kind), path)
	if translation < 0:
		return
	for side: String in ["l", "r"]:
		for name: String in ["upperarm_", "lowerarm_", "hand_"]:
			if not tracks.has(rig.find_bone(name + side)):
				return
	# Roll the outer boot onto its side. The imported meditation has
	# the outer edge of the toes below the sole of the inner foot.
	var foot := rig.find_bone("foot_r")
	if tracks.has(foot):
		var parent: Basis = down.global[rig.get_bone_parent(foot)].basis
		var tilt := Basis(Vector3.BACK, .132 if male else .026)
		var delta := (parent.inverse() * tilt * parent).get_rotation_quaternion()
		down.global[foot].basis = tilt * down.global[foot].basis
		var track: int = tracks[foot]
		for key in source.track_get_key_count(track):
			var value: Quaternion = source.track_get_key_value(track, key)
			source.track_set_key_value(track, key, (delta * value).normalized())
	# Adjust the private sitting clip before sampling both transitions.
	# A held item still takes over just its own hand after animation.
	var fingers := HANDS.pose(HANDS.OPEN, HANDS.IDLE, .64)
	for name: String in fingers:
		var bone := rig.find_bone(name)
		if not tracks.has(bone):
			continue
		var local: Basis = down.local[bone].basis
		var target: Quaternion = fingers[name]
		var shift := target * local.get_rotation_quaternion().inverse()
		down.local[bone].basis = Basis(target)
		var track: int = tracks[bone]
		for key in source.track_get_key_count(track):
			var value: Quaternion = source.track_get_key_value(track, key)
			source.track_set_key_value(track, key, (shift * value).normalized())
	# Hold contact through the breathing loop. Both variants are baked
	# once per rig, with no additional work per visible character.
	for i in resting.size() + 1:
		var time := source.length * i / resting.size()
		var pose: Dictionary = down if i == 0 else resting[i % resting.size()]
		for side: String in ["l", "r"]:
			_rest_on_knee(rig, pose, side, source, tracks, time, male, padded)
	var frames: Array[Array] = []
	for i in SAMPLES + 1:
		frames.append(_pose(rig, up, down, float(i) / SAMPLES))
	for i in SAMPLES + 1:
		var phase := float(i) / SAMPLES
		var lower := frames[i]
		var rise := frames[SAMPLES - i]
		sit.position_track_insert_key(translation, phase * sit.length, lower[pelvis].origin)
		stand.position_track_insert_key(translation, phase * stand.length, rise[pelvis].origin)
		for bone: int in rotations:
			var track: int = rotations[bone]
			sit.rotation_track_insert_key(track, phase * sit.length, lower[bone].basis.get_rotation_quaternion())
			stand.rotation_track_insert_key(track, phase * stand.length, rise[bone].basis.get_rotation_quaternion())
	library.add_animation(PADDED_IDLE if padded else IDLE, source)
	library.add_animation(PADDED_SIT if padded else SIT, sit)
	library.add_animation(PADDED_STAND if padded else STAND, stand)


# The ankles cross so each knee has a different height and reach. Rest
# the heel of each palm on its knee with the fingers over the front edge.
static func _rest_on_knee(rig: Skeleton3D, down: Dictionary, side: String, source: Animation,
		tracks: Dictionary, time: float, male: bool, padded: bool) -> void:
	var arm := rig.find_bone("upperarm_" + side)
	var forearm := rig.find_bone("lowerarm_" + side)
	var hand := rig.find_bone("hand_" + side)
	var sign := 1.0 if side == "l" else -1.0
	var shoulder: Vector3 = down.global[arm].origin
	var knee: Vector3 = down.global[rig.find_bone("calf_" + side)].origin
	var wrist := knee + Vector3(.008 * sign, .081 if male else .087, -.031 if male else -.025)
	if padded:
		wrist = knee + Vector3(.026 * sign, .093 if male else .100, -.003 if male else .001)
	var reach := wrist - shoulder
	var axis := reach.normalized()
	var upper: float = down.local[forearm].origin.length()
	var lower: float = down.local[hand].origin.length()
	var pole := Vector3(.36 * sign, -.90, -.34).slide(axis).normalized()
	var along := (upper * upper - lower * lower + reach.length_squared()) / (2. * reach.length())
	var elbow := shoulder + axis * along + pole * sqrt(maxf(0., upper * upper - along * along))
	var bicep := (elbow - shoulder).normalized()
	var fore := (wrist - elbow).normalized()
	var hinge := bicep.cross(fore).normalized()
	var fingers := Vector3(-.045 * sign, -.56, 1.).normalized()
	var across := Vector3(-.14, -sign, 0.).slide(fingers).normalized()
	var palm := Basis(across, fingers, across.cross(fingers))
	# Spread the palm-down rotation along the forearm and sleeve.
	var roll := hinge.signed_angle_to(across, fore)
	var top := Basis(bicep, .15 * roll) * Basis(hinge, bicep, hinge.cross(bicep))
	var bottom := Basis(fore, .79 * roll) * Basis(hinge, fore, hinge.cross(fore))
	var parent: Basis = down.global[rig.get_bone_parent(arm)].basis
	_key_arm(down, arm, top, parent, source, tracks, time)
	_key_arm(down, forearm, bottom, top, source, tracks, time)
	_key_arm(down, hand, palm, bottom, source, tracks, time)


static func _key_arm(pose: Dictionary, bone: int, target: Basis, parent: Basis, clip: Animation,
		tracks: Dictionary, time: float) -> void:
	var rotation := (parent.inverse() * target).orthonormalized().get_rotation_quaternion()
	var track: int = tracks[bone]
	if time == 0.0:
		pose.global[bone].basis = target
		pose.local[bone].basis = Basis(rotation)
		for i in range(clip.track_get_key_count(track) - 1, -1, -1):
			clip.track_remove_key(track, i)
	clip.rotation_track_insert_key(track, time, rotation)


static func _pose(rig: Skeleton3D, up: Dictionary, down: Dictionary, t: float) -> Array[Transform3D]:
	var pose: Array[Transform3D] = []
	var drop := descent(t)
	var fold := smoothstep(.0, .49, t) * (1. - smoothstep(.60, 1., t))
	for bone in rig.get_bone_count():
		var start: Transform3D = up.local[bone]
		pose.append(start.interpolate_with(down.local[bone], drop))
	var pelvis := rig.find_bone("pelvis")
	var root := pose[rig.get_bone_parent(pelvis)]
	var standing: Transform3D = up.global[pelvis]
	var seated: Transform3D = down.global[pelvis]
	# Shift over the right sole, hinge forward and lower onto the hips.
	# Interpolate in skeleton space because the roots use different headings.
	var hips := standing.interpolate_with(seated, drop)
	hips.origin.z = lerpf(standing.origin.z, seated.origin.z, smoothstep(.10, .72, t))
	hips.origin.x += .026 * sin(PI * smoothstep(.0, .25, t))
	hips.origin.x -= .068 * smoothstep(.16, .36, t) * (1. - smoothstep(.48, .84, t))
	hips.basis = Basis(Vector3.RIGHT, .54 * fold) * hips.basis
	pose[pelvis] = root.affine_inverse() * hips
	var neck := rig.find_bone("neck_01")
	pose[neck].basis = Basis(Vector3.RIGHT, -.32 * fold) * pose[neck].basis
	for side: String in ["l", "r"]:
		_balance(rig, up.global, down.global, pose, side, t)
		_fold_leg(rig, up.global, down.global, pose, hips, side, t)
	return pose


# Reach forward for balance before the knees rise, then lower the
# hands onto them after the ankles have crossed.
static func _balance(rig: Skeleton3D, start: Array, end: Array, pose: Array[Transform3D],
		side: String, t: float) -> void:
	var arm := rig.find_bone("upperarm_" + side)
	var forearm := rig.find_bone("lowerarm_" + side)
	var sign := 1. if side == "l" else -1.
	var swing := smoothstep(.04, .45, t) * (1. - smoothstep(.68, .99, t))
	var w := descent(t)
	var a: Vector3 = start[arm].basis.y.lerp(end[arm].basis.y, w)
	var b: Vector3 = start[forearm].basis.y.lerp(end[forearm].basis.y, w)
	var upper := _along(start[arm], end[arm], w, a.lerp(Vector3(.60 * sign, -.68, .42), swing))
	var lower := _along(start[forearm], end[forearm], w, b.lerp(Vector3(.21 * sign, .04, .98), swing))
	var shoulder := Basis.IDENTITY
	var parent := rig.get_bone_parent(arm)
	while parent >= 0:
		shoulder = pose[parent].basis * shoulder
		parent = rig.get_bone_parent(parent)
	pose[arm].basis = shoulder.inverse() * upper
	pose[forearm].basis = upper.inverse() * lower


static func _fold_leg(rig: Skeleton3D, start: Array, end: Array, pose: Array[Transform3D],
		hips: Transform3D, side: String, t: float) -> void:
	var thigh := rig.find_bone("thigh_" + side)
	var calf := rig.find_bone("calf_" + side)
	var foot := rig.find_bone("foot_" + side)
	var left := side == "l"
	# The inner foot sweeps behind the planted heel before the outer
	# foot turns in. Lift each boot just enough to clear the ground.
	var tuck := smoothstep(.27, .76, t) if left else smoothstep(.64, .97, t)
	var ankle: Transform3D = start[foot].interpolate_with(end[foot], tuck)
	var lift := 4. * tuck * (1. - tuck)
	ankle.origin.y += .065 * lift
	if left:
		ankle.origin.z -= .072 * lift
	else:
		# Step onto the supporting foot first. Leave space for the
		# other boot to pass behind its heel, then tuck this foot last.
		var step := smoothstep(.025, .205, t)
		ankle.origin.z += .138 * step * (1.0 - tuck) + .024 * lift
		ankle.origin.y += .043 * 4. * step * (1. - step)
	var hip := hips * pose[thigh].origin
	var link := ankle.origin - hip
	var a := pose[calf].origin.length()
	var b := pose[foot].origin.length()
	var span := clampf(link.length(), absf(a - b) + .00001, a + b - .000001)
	var axis := link.normalized()
	var along := (a * a - b * b + span * span) / (2. * span)
	var out := sqrt(maxf(0., a * a - along * along))
	var rest: Vector3 = end[calf].origin - end[thigh].origin
	var pole := Vector3(.46 if left else -.33, 0., 1.).lerp(rest.normalized(), smoothstep(.27, .83, t))
	var knee := hip + axis * along + pole.slide(axis).normalized() * out
	# Both segments share the knee hinge. Independent slerps twist the
	# shin while the leg is bearing weight.
	var upper_axis := (knee - hip).normalized()
	var lower_axis := (ankle.origin - knee).normalized()
	var across := upper_axis.cross(lower_axis).normalized()
	var upper := Basis(across, upper_axis, across.cross(upper_axis))
	var lower := Basis(across, lower_axis, across.cross(lower_axis))
	var engage := smoothstep(.0, .17, t)
	upper = _along(start[thigh], Transform3D(upper, hip), engage, upper_axis)
	lower = _along(start[calf], Transform3D(lower, knee), engage, lower_axis)
	pose[thigh].basis = hips.basis.inverse() * upper
	pose[calf].basis = upper.inverse() * lower
	pose[foot].basis = lower.inverse() * ankle.basis


static func _along(a: Transform3D, b: Transform3D, w: float, link: Vector3) -> Basis:
	var frame := a.basis.slerp(b.basis, w).orthonormalized()
	return Basis(Quaternion(frame.y, link.normalized())) * frame
