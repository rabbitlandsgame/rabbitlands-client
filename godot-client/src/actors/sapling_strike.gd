extends RefCounted
## The sapling winds up with its crown turned, bends through the trunk,
## reaches with the left claw and settles back onto both feet. Use
## the same short leg chains during travel, support and collapse.
const Rig := preload("res://src/actors/sapling_rig.gd")
const P := Rig.P
const ACTIONS := Rig.Articulation.ACTIONS

static func build(player: AnimationPlayer, resolver: AnimationResolver, library: AnimationLibrary) -> void:
	Rig.Articulation.build(player, resolver, library, Rig.TAG, motion)

static func motion(action: StringName, prefix: String, length: float, loop: Animation.LoopMode) -> Animation:
	var clip := Animation.new()
	clip.length = length
	clip.loop_mode = loop
	for name: String in Rig.JOINTS:
		var n := clip.add_track(Animation.TYPE_ROTATION_3D)
		clip.track_set_path(n, NodePath(prefix + name))
	var at := clip.add_track(Animation.TYPE_POSITION_3D)
	clip.track_set_path(at, NodePath(prefix + "stem"))
	var samples := 80 if action in [&"walk", &"run"] else 56
	for frame in samples + 1:
		_key(clip, at, action, float(frame) / samples)
	return clip

static func _key(clip: Animation, at: int, action: StringName, t: float) -> void:
	var time := clip.length * t
	var travel := action in [&"walk", &"run"]
	var running := action == &"run"
	var guard := action in [&"combat_idle", &"attack_primary", &"pain"]
	var strike := action == &"attack_primary"
	var wind := smoothstep(.02, .165, t) - smoothstep(.17, .33, t) if strike else .0
	var cut := smoothstep(.175, .34, t) - smoothstep(.46, .64, t) if strike else .0
	var trail := smoothstep(.43, .63, t) - smoothstep(.64, .9, t) if strike else .0
	var hit := smoothstep(.0, .21, t) - smoothstep(.22, .84, t) if action == &"pain" else .0
	var drop := smoothstep(.10, .62, t) if action == &"death" else .0
	var fall := smoothstep(.23, .77, t) if action == &"death" else .0
	var step := t * 2.
	var pace := cos(TAU * step) if travel else .0
	var bounce := sin(TAU * step) if travel else .0
	var sway := sin(TAU * t) if action in [&"idle", &"combat_idle"] else .0
	var dip := .025 if guard else .008
	if travel:
		dip = .026 + .022 * pace * pace
	dip += .006 * sway + .024 * wind + .035 * cut + .012 * trail + .024 * hit + .139 * drop
	var drive := .079 * cut - .034 * wind + .029 * trail - .04 * hit + .068 * fall
	var shift := Vector3(.015 * bounce - .013 * wind + .01 * cut, -dip, drive)
	clip.position_track_insert_key(at, time, P[0] + Vector3.UP * Rig.HEIGHT + shift)
	clip.rotation_track_insert_key(0, time, Quaternion.IDENTITY)
	var lean := (7.0 if guard else .0) + 28. * cut - 12. * wind + 15. * trail - 22. * hit + 77.5 * fall
	if travel:
		lean = (19. if running else 9.) + 3. * bounce
	var twist := (15.0 if guard else .0) - 33. * wind + 23. * cut + 38. * trail + 14. * hit + 7. * pace
	if guard:
		twist *= -1.
	var roll := -5. * bounce + 4. * wind - 5. * trail + 9. * hit + 8. * drop
	var body := _angle(.65 * lean, .52 * twist, .58 * roll)
	var chest := _angle(.35 * lean, .48 * twist, .42 * roll)
	var look := _angle(-.58 * lean + 39. * fall + .8 * sway, -.82 * twist + 8. * trail, -.52 * roll)
	clip.rotation_track_insert_key(1, time, body)
	clip.rotation_track_insert_key(2, time, chest)
	clip.rotation_track_insert_key(3, time, look.slerp(Quaternion.IDENTITY, .5))
	clip.rotation_track_insert_key(4, time, look.slerp(Quaternion.IDENTITY, .5))
	clip.rotation_track_insert_key(5, time, _angle(4. * wind - 8. * cut + 6. * trail + 4. * bounce, 3. * sway, 1.5 * pace))
	for side in 2:
		var sign := 1.0 if side else -1.0
		var offset := _foot(fposmod(step + side * .5, 1.0), running) if travel else Vector3.ZERO
		# The left sole is five millimetres higher in bind space.
		if side:
			offset.y -= .0051
		_leg(clip, time, 12 + side * 3, offset - shift)
		var arm := 6 + side * 3
		var fold := 12. if guard else 0.
		var swing := sign * (31. if running else 22.) * pace
		var reach := _angle(-fold + swing + 15. * hit - 18. * drop, -sign * (5. + .5 * fold), sign * (2. + 14. * hit))
		var elbow := _angle(-fold - 9. * hit - 12. * drop, .0, .0)
		var palm := Quaternion.IDENTITY
		if action == &"death":
			var fall_hand := smoothstep(.11, .36, t)
			var settle := smoothstep(.54, .765, t)
			var angle := lerpf(59., 34.7, settle) if side == 0 else lerpf(26., 10., settle)
			reach = _angle(angle * fall_hand, -sign * 5., sign * 2.)
		elif strike and side == 1:
			reach = reach.slerp(_angle(-54., 35., 52.), wind)
			elbow = elbow.slerp(_angle(-38., -5., -21.), wind)
			var sweep := smoothstep(.313, .54, t)
			var target := Vector3(.12 - .185 * sweep, .16, 1.0)
			var turn := Quaternion((P[10] - P[9]).normalized(), target.normalized())
			var jab := Quaternion((P[11] - P[10]).normalized(), Vector3(-.195 - .28 * sweep, .15, 1.).normalized())
			var claw := Quaternion(Vector3(.016, -.144, .031).normalized(), Vector3(-.18 - .35 * sweep, -.18, 1.).normalized())
			reach = reach.slerp((chest.inverse() * body.inverse() * turn).normalized(), cut)
			elbow = elbow.slerp((turn.inverse() * jab).normalized(), cut)
			palm = palm.slerp((jab.inverse() * claw).normalized(), cut)
			reach = reach.slerp(_angle(-53., -21., 28.), trail)
			elbow = elbow.slerp(_angle(8., -33., 0.), trail)
		elif strike:
			reach = reach.slerp(_angle(-23., 12., -12.), wind)
			reach = reach.slerp(_angle(12., -5., -8.), cut)
		clip.rotation_track_insert_key(arm, time, reach)
		clip.rotation_track_insert_key(arm + 1, time, elbow)
		clip.rotation_track_insert_key(arm + 2, time, palm)

static func _angle(pitch: float, yaw: float, roll: float) -> Quaternion:
	return Quaternion.from_euler(Vector3(pitch, yaw, roll) * (PI / 180.0))

static func _foot(phase: float, running: bool) -> Vector3:
	var extent := .107 if running else .079
	if phase < .5:
		return Vector3(0., 0., extent * (1. - 4. * phase))
	var swing := 2. * phase - 1.
	var lift := (.081 if running else .048) * sin(PI * swing)
	return Vector3(.0, lift, extent * (2. * smoothstep(.0, 1., swing) - 1.))

static func _leg(clip: Animation, time: float, index: int, offset: Vector3) -> void:
	var first: Vector3 = P[index + 1] - P[index]
	var last: Vector3 = P[index + 2] - P[index + 1]
	var target := first + last + offset
	var length := clampf(target.length(), .04, first.length() + last.length())
	var axis := target.normalized()
	var along := (first.length_squared() - last.length_squared() + length * length) / (2. * length)
	var pole := Vector3(-.28 if index == 12 else .28, 0., 1.).slide(axis).normalized()
	var knee := axis * along + pole * sqrt(maxf(.0, first.length_squared() - along * along))
	var upper := Quaternion(first.normalized(), knee.normalized())
	var lower := Quaternion(last.normalized(), (axis * length - knee).normalized())
	clip.rotation_track_insert_key(index, time, upper)
	clip.rotation_track_insert_key(index + 1, time, (upper.inverse() * lower).normalized())
	clip.rotation_track_insert_key(index + 2, time, lower.inverse())
