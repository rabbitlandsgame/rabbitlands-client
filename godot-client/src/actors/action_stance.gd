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
		var load := smoothstep(0.0, marker * 0.5, at) * (1.0 - smoothstep(marker * 0.5, marker, at))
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
static func _center_guard(clip: Animation, tracks: Dictionary, i: int, pelvis: Quaternion) -> void:
	var donor: Quaternion = clip.track_get_key_value(tracks.pelvis, i)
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
	var technique := action in GUARDS or strike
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
		var shift := _shift(at, marker, clip.length, action)
		var root := clip.rotation_track_interpolate(rotations.root, at) if rotations.has(&"root") else ROOT_REST
		var base := 0.0 if planted else at
		var hips := clip.rotation_track_interpolate(rotations.pelvis, base)
		if planted:
			var turn: Quaternion
			if strike:
				# Keep the swing in the shoulders while the hips turn
				# through a smaller arc over the supporting knee.
				var target := clip.rotation_track_interpolate(rotations.pelvis, at)
				turn = Quaternion.IDENTITY.slerp(hips.inverse() * target, 0.54)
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
			if technique: _center_guard(clip, rotations, i, hips)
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
			var direction := goal.normalized()
			var pole := a.slide((a + b).normalized())
			# Idle_Subtle leaves the knees less than 3 mm behind a
			# straight leg. Use the toes to choose the bend direction.
			if pole.length_squared() < 0.0001 and not offset.is_zero_approx():
				pole = sole * Vector3.UP
			pole = pole.slide(direction).normalized()
			var along := (a.length_squared() - b.length_squared() + goal.length_squared()) / (2.0 * goal.length())
			var knee := direction * along + pole * sqrt(maxf(0.0, a.length_squared() - along * along))
			upper = (Quaternion(a.normalized(), knee.normalized()) * upper).normalized()
			lower = (Quaternion(b.normalized(), (goal - knee).normalized()) * lower).normalized()
			clip.track_set_key_value(thigh, i, upper)
			clip.track_set_key_value(calf, i, upper.inverse() * lower)
			clip.track_set_key_value(foot, i, lower.inverse() * sole)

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
