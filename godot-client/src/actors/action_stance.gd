extends RefCounted
## Baked weight transfer. Solve each knee in its original bend plane and
## restore the authored ankle orientation. Never move the actor root.
# The Universal importer strips constant channels, then restores them
# *after* it builds recipes. Only the baked combat recipes need this
# fallback. Spell variants use the actor's completed position tracks.
const ROOT_REST := Quaternion(-0.70710678, 0.0, 0.0, 0.70710678)
const GUARD_REST := {
	&"thigh_l": Vector3(0.089, 0.027771, 0.046024),
	&"thigh_r": Vector3(-0.089, 0.027771, 0.046024),
	&"calf_l": Vector3(0.0, 0.406626, 0.0), &"calf_r": Vector3(0.0, 0.406626, 0.0),
	&"foot_l": Vector3(0.0, 0.433194, 0.0), &"foot_r": Vector3(0.0, 0.433194, 0.0),
}
const LEGS := [[&"thigh_l", &"calf_l", &"foot_l"], [&"thigh_r", &"calf_r", &"foot_r"]]
const SPINE := [&"spine_01", &"spine_02", &"spine_03"]
const GUARDS := [&"Technique_Retreat", &"Technique_Brace", &"Technique_Shield_Bash"]

# Lead foot and pelvis displacement in metres, in skeleton space at
# contact. Keep the support foot down. Flurry and Riposte need no step
# so another hit can interrupt the recovery without switching feet.
const STRIDES := {
	&"Combat_Slash_A": [Vector3(-0.042, 0, 0.105), Vector3(-0.036, -0.102, 0.090)],
	&"Combat_Slash_B": [Vector3(-0.035, 0, 0.08), Vector3(-0.034, -0.108, 0.070)],
	&"Technique_Heavy": [Vector3(-0.07, 0, 0.21), Vector3(-0.03, -0.25, 0.10)],
	&"Technique_Executioner": [Vector3(-0.14, 0, 0.28), Vector3(-0.16, -0.18, 0.13)],
	&"Technique_Sunder": [Vector3(-0.11, 0, 0.09), Vector3(-0.07, -0.23, 0.05)],
	&"Technique_Charge_Land": [Vector3.ZERO, Vector3(0.0, -0.19, -0.02)],
	&"Technique_Charge_Strike": [Vector3.ZERO, Vector3(-0.08, -0.12, 0.12)],
	&"Technique_Precise": [Vector3(-0.07, 0, 0.14), Vector3(-0.09, -0.13, 0.15)],
	&"Technique_Cleave": [Vector3(-0.13, 0, 0.08), Vector3(-0.07, -0.25, 0.04)],
	&"Technique_Flurry": [Vector3.ZERO, Vector3(-0.03, -0.15, 0.06)],
	&"Technique_Low_Cut": [Vector3(-0.14, 0, 0.16), Vector3(-0.18, -0.25, 0.08)],
	&"Technique_Thrust": [Vector3(-0.05, 0, 0.35), Vector3(-0.09, -0.16, 0.17)],
	&"Technique_Riposte": [Vector3.ZERO, Vector3(-0.03, -0.17, 0.07)],
}

static func _stride(at: float, marker: float, duration: float, action: StringName) -> Vector3:
	var end: Vector3 = STRIDES[action][0]
	if end.is_zero_approx(): return Vector3.ZERO
	var step := smoothstep(0.025, marker - 0.035, at)
	step *= 1.0 - smoothstep(marker + 0.11, duration - 0.045, at)
	return end * step + Vector3.UP * sin(step * PI) * minf(end.length() * 0.35, 0.072)

static func _shift(at: float, marker: float, duration: float, action: StringName) -> Vector3:
	if action in STRIDES:
		var drive := smoothstep(0.02, marker + 0.012, at) * (1.0 - smoothstep(marker + 0.075, duration, at))
		# The step starts slightly after the hands. Loading the hips with
		# the stepping foot keeps the support knee steady out of guard.
		var begin := 0.03 if action == &"Combat_Slash_A" or action == &"Combat_Slash_B" else 0.0
		var load := smoothstep(begin, marker * 0.5, at) * (1.0 - smoothstep(marker * 0.5, marker, at))
		return Vector3(0.014, -0.052, -0.036) * load + STRIDES[action][1] * drive
	if action in GUARDS:
		var brace := smoothstep(0.02, 0.20, at) * (1.0 - smoothstep(duration - 0.30, duration, at))
		if action == &"Technique_Retreat":
			return Vector3(0.02, -0.18, -0.05) * brace
		if action == &"Technique_Brace":
			return Vector3(0.0, -0.19, -0.04) * brace
		var shove := smoothstep(0.15, 0.30, at) * (1.0 - smoothstep(0.30, 0.48, at))
		return Vector3(0.0, -0.053, -0.05) * brace + Vector3(0.0, -0.023, 0.095) * shove
	var weight := smoothstep(0.0, marker * 0.55, at) * (1.0 - smoothstep(marker * 0.55, marker, at))
	var push := smoothstep(marker * 0.54, marker + 0.035, at) * (1.0 - smoothstep(marker + 0.035, duration * 0.89, at))
	match action:
		&"heal":
			return Vector3(-0.012, -0.064, -0.022) * weight + Vector3(0.018, -0.009, 0.020) * push
		&"cast_defensive":
			return Vector3(-0.024, -0.044, -0.038) * weight + Vector3(0.024, -0.057, 0.048) * push
	return Vector3(-0.024, -0.050, -0.052) * weight + Vector3(0.030, -0.097, 0.115) * push

# These actions begin in Fighting_Idle. Preserve the guard's foot order
# even when the upper-body donor leads with the other leg. Redistribute the
# pelvis turn through the spine so the shoulders and grip keep their aim.
static func _center_guard(clip: Animation, tracks: Dictionary, i: int, pelvis: Quaternion,
		lift := Quaternion.IDENTITY) -> void:
	var donor: Quaternion = lift * clip.track_get_key_value(tracks.pelvis, i)
	var parent := pelvis
	clip.track_set_key_value(tracks.pelvis, i, pelvis)
	var prefix := Quaternion.IDENTITY
	for j in SPINE.size():
		var track: int = tracks[SPINE[j]]
		prefix = (prefix * clip.track_get_key_value(track, i)).normalized()
		var goal := pelvis.slerp(donor, float(j + 1) / SPINE.size()) * prefix
		clip.track_set_key_value(track, i, (parent.inverse() * goal).normalized())
		parent = goal

# Use the pose the standing player will return to. Sample only the
# support joints and ease the hands and clavicles into both boundaries.
# The gesture pass replaces the intermediate arm and spine rotations.
static func _bookends(clip: Animation, support: Animation, fixed: bool) -> void:
	for track in clip.get_track_count():
		var kind := clip.track_get_type(track)
		var path := clip.track_get_path(track)
		var joint := path.get_concatenated_subnames()
		if kind != Animation.TYPE_ROTATION_3D and not (kind == Animation.TYPE_POSITION_3D and joint == &"pelvis"): continue
		var source := support.find_track(path, kind)
		if source < 0 or clip.track_get_key_count(track) == 0: continue
		if kind == Animation.TYPE_POSITION_3D:
			var rest := support.position_track_interpolate(source, 0.0)
			for i in (clip.track_get_key_count(track) if fixed else 1):
				clip.track_set_key_value(track, i, rest)
			continue
		var origin := support.rotation_track_interpolate(source, 0.0)
		if joint == &"pelvis" or joint in LEGS[0] or joint in LEGS[1]:
			for i in (clip.track_get_key_count(track) if fixed else 1):
				clip.track_set_key_value(track, i, origin)
			continue
		var last := clip.track_get_key_count(track) - 1
		if joint in [&"ball_l", &"ball_r"]:
			for i in last + 1: clip.track_set_key_value(track, i, origin)
			continue
		clip.track_set_key_value(track, 0, origin)
		if last > 0: clip.track_set_key_value(track, last, origin)
		if joint in SPINE or joint in [&"upperarm_l", &"upperarm_r", &"lowerarm_l", &"lowerarm_r", &"hand_l", &"hand_r"]: continue
		for i in range(1, last):
			var t := clip.track_get_key_time(track, i)
			var weight := smoothstep(0.0, 0.22, t) * smoothstep(0.0, 0.26, clip.length - t)
			if weight >= 1.0: continue
			var q: Quaternion = clip.track_get_key_value(track, i)
			clip.track_set_key_value(track, i, origin.slerp(q, weight).normalized())

static func apply(clip: Animation, action: StringName, marker := 0.0, support: Animation = null) -> void:
	var positions := {}
	var rotations := {}
	for i in clip.get_track_count():
		var bone := clip.track_get_path(i).get_concatenated_subnames()
		match clip.track_get_type(i):
			Animation.TYPE_POSITION_3D: positions[bone] = i
			Animation.TYPE_ROTATION_3D: rotations[bone] = i
	if not positions.has(&"pelvis") or not rotations.has_all([&"pelvis", &"thigh_l"]): return
	var strike := action in STRIDES
	var idle := action == &"Fighting_Idle"
	var technique := action in GUARDS or strike or idle
	var planted := technique or support != null
	if not technique and not rotations.has(&"root"): return
	var first: int = rotations.thigh_l
	var count := clip.track_get_key_count(first)
	if count < 2: return
	if technique:
		if not rotations.has_all(SPINE): return
		for joint in SPINE + [&"pelvis"]:
			if clip.track_get_key_count(rotations[joint]) != count: return
	var rest := GUARD_REST.duplicate() if technique else {}
	for leg: Array in LEGS:
		if not rotations.has_all(leg): return
		for joint in leg:
			if clip.track_get_key_count(rotations[joint]) != count: return
			if positions.has(joint): rest[joint] = clip.position_track_interpolate(positions[joint], 0.0)
			if not rest.has(joint) or rest[joint].is_zero_approx(): return
	if support != null:
		_bookends(clip, support, action == &"channel")
		if action == &"channel": return
	# The moving joints share the sample times of the recipe. Record
	# the pelvis offsets before changing the leg and position tracks.
	var pelvis: int = positions.pelvis
	var offsets := PackedVector3Array()
	var origins := PackedVector3Array()
	var turns: Array[Quaternion] = []
	var steps := PackedVector3Array()
	for i in count:
		var at := clip.track_get_key_time(first, i)
		var shift := Vector3.ZERO if idle else _shift(at, marker, clip.length, action)
		var root := clip.rotation_track_interpolate(rotations.root, at) if rotations.has(&"root") else ROOT_REST
		var base := 0.0 if planted else at
		var hips := clip.rotation_track_interpolate(rotations.pelvis, base)
		if planted:
			var turn: Quaternion
			if strike or idle:
				# Keep the swing in the shoulders while the hips turn
				# through a smaller arc over the supporting knee.
				var target := clip.rotation_track_interpolate(rotations.pelvis, at)
				var weight := 0.245 if idle else 0.54
				turn = Quaternion.IDENTITY.slerp(hips.inverse() * target, weight)
				if idle:
					# The raw guard shifts almost nine centimetres. Keep a
					# smaller sway over the planted boots so the blend into
					# an attack works from any point in the breathing cycle.
					var current := clip.position_track_interpolate(pelvis, at)
					shift = root * (current - clip.position_track_interpolate(pelvis, 0.0)) * weight
				else:
					steps.append((root * hips * turn).inverse() * _stride(at, marker, clip.length, action))
			else:
				var wind := smoothstep(0.0, 0.16, at) * (1.0 - smoothstep(clip.length - 0.27, clip.length, at))
				var yaw := 0.0 if action == &"Technique_Retreat" else -0.52 * wind
				if not technique:
					# Turn into the gesture, then unwind over the planted boots.
					yaw = -clampf((root * hips).get_euler().y + 0.21, 0.0, 0.65) * wind
					# Sink into the turn to leave room for the rear knee to
					# flex as the leading hip comes forward.
					shift.y -= 0.050 * absf(yaw)
				turn = Quaternion((root * hips).inverse() * Vector3.UP, yaw)
			turns.append(turn.inverse())
			hips = (hips * turn).normalized()
			if technique:
				# Carry the backhand above the shield rim rather than folding
				# over the leading knee. Distribute the lift through the spine.
				var lift := Quaternion.IDENTITY
				if action == &"Combat_Slash_B":
					var rise := smoothstep(0.025, marker * 0.54, at) * (1.0 - smoothstep(marker + 0.085, clip.length, at))
					lift = Quaternion(root.inverse() * Vector3.RIGHT, -0.30 * rise)
				_center_guard(clip, rotations, i, hips, lift)
			else: clip.track_set_key_value(rotations.pelvis, i, hips)
		var delta := root.inverse() * shift
		origins.append(clip.position_track_interpolate(pelvis, base) + delta)
		offsets.append(hips.inverse() * delta)
	_plant_legs(clip, rotations, rest, offsets, turns, steps)
	for i in count:
		clip.position_track_insert_key(pelvis, clip.track_get_key_time(first, i), origins[i])

# Work in the pelvis frame. A turn changes the hip socket position,
# so undo that displacement as well as the weight shift. Solve the
# two bone lengths in the knee plane and preserve the foot rotation.
static func _plant_legs(clip: Animation, rotations: Dictionary, rest: Dictionary,
		offsets: PackedVector3Array, turns: Array[Quaternion], steps: PackedVector3Array) -> void:
	var planted := not turns.is_empty()
	for leg: Array in LEGS:
		var thigh: int = rotations[leg[0]]
		var calf: int = rotations[leg[1]]
		var foot: int = rotations[leg[2]]
		var hip: Vector3 = rest[leg[0]]
		var shin: Vector3 = rest[leg[1]]
		var ankle: Vector3 = rest[leg[2]]
		for i in offsets.size():
			if not planted and offsets[i].is_zero_approx(): continue
			var base := 0 if planted else i
			var upper: Quaternion = clip.track_get_key_value(thigh, base)
			var offset := offsets[i]
			if planted:
				upper = turns[i] * upper
				offset += hip - turns[i] * hip
			if not steps.is_empty() and leg[0] == &"thigh_r": offset -= steps[i]
			var lower: Quaternion = upper * clip.track_get_key_value(calf, base)
			var sole: Quaternion = lower * clip.track_get_key_value(foot, base)
			var a := upper * shin
			var b := lower * ankle
			var goal := a + b - offset
			if goal.is_zero_approx(): continue
			var pole := a.slide((a + b).normalized())
			# Idle_Subtle leaves the knees less than 3 mm behind a
			# straight leg. Use the toes to choose the bend direction.
			if pole.length_squared() < 0.0001 and not offset.is_zero_approx():
				pole = sole * Vector3.UP
			var knee := _knee(a, b, goal, pole)
			upper = (Quaternion(a.normalized(), knee.normalized()) * upper).normalized()
			lower = (Quaternion(b.normalized(), (goal - knee).normalized()) * lower).normalized()
			clip.track_set_key_value(thigh, i, upper)
			clip.track_set_key_value(calf, i, upper.inverse() * lower)
			clip.track_set_key_value(foot, i, lower.inverse() * sole)

# Return to a different stance only after the cast finishes. The two idle
# clips have different root rotations. Work in skeleton space so the planted
# foot stays still while the hips turn and the other boot travels.
static func change_guard(source: Animation, target: Animation, entering: bool) -> Animation:
	var clip := Animation.new()
	clip.length = 0.50
	clip.step = 1.0 / 60.0
	var positions := {}
	var rotations := {}
	for i in source.get_track_count():
		var kind := source.track_get_type(i)
		var path := source.track_get_path(i)
		var bone := path.get_concatenated_subnames()
		var other := target.find_track(path, kind)
		if other < 0 or kind not in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D]: continue
		var track := clip.add_track(kind)
		clip.track_set_path(track, path)
		if kind == Animation.TYPE_ROTATION_3D:
			rotations[bone] = track
			var first := source.rotation_track_interpolate(i, 0.0)
			var last := target.rotation_track_interpolate(other, 0.0)
			var divisions := 1 if bone in LEGS[0] or bone in LEGS[1] else 6
			for k in divisions + 1:
				var u := k / float(divisions)
				clip.rotation_track_insert_key(track, u * clip.length, first.slerp(last, smoothstep(0.0, 1.0, u)))
		elif kind == Animation.TYPE_POSITION_3D:
			positions[bone] = track
			clip.position_track_insert_key(track, 0.0, source.position_track_interpolate(i, 0.0))
			if bone == &"pelvis":
				clip.position_track_insert_key(track, clip.length, target.position_track_interpolate(other, 0.0))
		else:
			clip.scale_track_insert_key(track, 0.0, source.scale_track_interpolate(i, 0.0))
	var required := [&"pelvis"] + LEGS[0] + LEGS[1]
	if not positions.has_all(required) or not rotations.has_all(required + [&"root"]): return null
	var start := _support(clip, positions, rotations, 0.0)
	var end := _support(clip, positions, rotations, clip.length)
	var intervals := roundi(clip.length / clip.step)
	for i in range(1, intervals):
		var u := i / float(intervals)
		var time := u * clip.length
		# Step forward with the right boot, then open the rear foot. Reverse
		# that order when standing down. Lean over the grounded side.
		var phase := u if entering else 1.0 - u
		var front := smoothstep(0.06, 0.42, phase)
		var back := smoothstep(0.44, 0.96, phase)
		var root := clip.rotation_track_interpolate(rotations.root, time)
		var hips := root * clip.rotation_track_interpolate(rotations.pelvis, time)
		var center: Vector3 = start.pelvis.origin.lerp(end.pelvis.origin, smoothstep(0.0, 1.0, u))
		center += Vector3(0.036 * (sin(PI * front) - sin(PI * back)), -0.050 * pow(sin(PI * u), 2), 0.0)
		clip.position_track_insert_key(positions.pelvis, time, root.inverse() * center)
		for leg: Array in LEGS:
			var progress := front if leg[0] == &"thigh_r" else back
			if not entering: progress = 1.0 - progress
			var hip := center + hips * clip.position_track_interpolate(positions[leg[0]], 0.0)
			var first: Dictionary = start[leg[0]]
			var last: Dictionary = end[leg[0]]
			var boot: Transform3D = first.boot.interpolate_with(last.boot, progress)
			boot.origin.y += 0.080 * sin(PI * progress)
			var upper: Quaternion = first.upper.slerp(last.upper, progress)
			var lower: Quaternion = first.lower.slerp(last.lower, progress)
			var a := upper * clip.position_track_interpolate(positions[leg[1]], 0.0)
			var b := lower * clip.position_track_interpolate(positions[leg[2]], 0.0)
			var goal := boot.origin - hip
			var pole: Vector3 = first.pole.slerp(last.pole, progress)
			var knee := _knee(a, b, goal, pole)
			upper = (Quaternion(a.normalized(), knee.normalized()) * upper).normalized()
			lower = (Quaternion(b.normalized(), (goal - knee).normalized()) * lower).normalized()
			clip.rotation_track_insert_key(rotations[leg[0]], time, hips.inverse() * upper)
			clip.rotation_track_insert_key(rotations[leg[1]], time, upper.inverse() * lower)
			clip.rotation_track_insert_key(rotations[leg[2]], time, lower.inverse() * boot.basis.get_rotation_quaternion())
	return clip

static func _support(clip: Animation, pos: Dictionary, rot: Dictionary, t: float) -> Dictionary:
	var pose := {}
	var root := clip.rotation_track_interpolate(rot.root, t)
	pose.pelvis = Transform3D(Basis(root * clip.rotation_track_interpolate(rot.pelvis, t)),
		root * clip.position_track_interpolate(pos.pelvis, t))
	for leg: Array in LEGS:
		var parent: Transform3D = pose.pelvis
		var chain: Array[Transform3D] = []
		for joint in leg:
			var link := Transform3D(Basis(clip.rotation_track_interpolate(rot[joint], t)),
				clip.position_track_interpolate(pos[joint], t))
			parent = parent * link
			chain.append(parent)
		# Blend the two knee planes, including through the almost straight
		# idle pose. A threshold on the moving knee causes a sideways pop.
		var pole := (chain[1].origin - chain[0].origin).slide((chain[2].origin - chain[0].origin).normalized())
		pose[leg[0]] = { "upper": chain[0].basis.get_rotation_quaternion(), "lower": chain[1].basis.get_rotation_quaternion(),
			"boot": chain[2], "pole": chain[2].basis.y if pole.length_squared() < 0.0001 else pole.normalized() }
	return pose

static func _knee(a: Vector3, b: Vector3, goal: Vector3, pole: Vector3) -> Vector3:
	var direction := goal.normalized()
	var along := (a.length_squared() - b.length_squared() + goal.length_squared()) / (2.0 * goal.length())
	return direction * along + pole.slide(direction).normalized() * sqrt(maxf(0.0, a.length_squared() - along * along))

# The dodge leads with the other foot in the source file. Entering and
# leaving it from our guard can put the toe caps below the ground. Restore
# their clearance at push-off and touchdown, with a short airborne phase
# between them. Only the pelvis rises, so network travel stays independent.
static func step_back(clip: Animation) -> void:
	for track in clip.get_track_count():
		if clip.track_get_type(track) != Animation.TYPE_POSITION_3D: continue
		if clip.track_get_path(track).get_concatenated_subnames() != &"pelvis": continue
		for i in clip.track_get_key_count(track):
			var t := clip.track_get_key_time(track, i)
			var clearance := 0.051 * smoothstep(0.0, 0.09, t) - 0.026 * smoothstep(0.09, 0.15, t)
			clearance += 0.021 * smoothstep(0.44, 0.57, t)
			clearance *= 1.0 - smoothstep(0.59, 0.78, t)
			var flight := clampf((t - 0.27) / 0.26, 0.0, 1.0)
			var height := clearance + 0.086 * pow(sin(PI * flight), 2)
			var hip: Vector3 = clip.track_get_key_value(track, i)
			clip.track_set_key_value(track, i, hip + ROOT_REST.inverse() * Vector3.UP * height)
		return
