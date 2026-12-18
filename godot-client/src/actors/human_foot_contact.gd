extends SkeletonModifier3D
## Support the soles against the actor's local floor, before the cape samples
## the legs. Evaluate the mixed pose, including the first and last step of a
## blend. Preserve stride, hip motion, toe curl and the animation clocks.

const TRAVEL: Array[StringName] = [&"walk", &"run"]
const SWING_BLEND := 0.060

var actor: ReplicatedActor3D
var _legs: Array[Leg] = []
var _entry := 0.0
var _from := 0.0
var _landing := 0.0
var _release := 0.0


func setup(wearer: ReplicatedActor3D) -> void:
	actor = wearer
	var rig := wearer.get_skeleton()
	for side: String in ["l", "r"]:
		_legs.append(Leg.new(rig, side))


func set_gait(action: StringName, blend: float) -> void:
	# Use incoming clip time throughout. Pausing or seeking a preview
	# should keep a planted boot in place as long as the frame is held.
	var speed := absf(actor.animation_player.speed_scale)
	_from = influence if active else 0.0
	if action in TRAVEL:
		_entry = minf(SWING_BLEND, blend) * speed if _from < .999 else 0.0
		_landing = 0.0
		influence = 1.0
		active = true
	elif active:
		_landing = blend * speed
		_release = SWING_BLEND * speed
		active = _landing > 0.0


func _process_modification_with_delta(_delta: float) -> void:
	if is_instance_valid(actor._mount_visual) or actor._charge_leap != null or actor._cinematic_active:
		active = false
		return
	if actor.animation_tier() == AnimationGate.Tier.PAUSED:
		return
	var swing := 1.0
	if actor.current_action in TRAVEL:
		# Start supporting the sole immediately. Ease in only the extra
		# flex on the lifted foot, which may still be leaving an attack.
		if _entry > 0.0:
			var time := actor.animation_player.current_animation_position
			swing = lerpf(_from, 1.0, smoothstep(0.0, _entry, time))
			if time >= _entry:
				_entry = 0.0
	else:
		var time := actor.animation_player.current_animation_position
		if _landing <= 0.0 or time >= _landing + _release:
			active = false
			return
		influence = _from * (1.0 - smoothstep(_landing, _landing + _release, time))
	var rig := get_skeleton()
	for leg: Leg in _legs:
		leg.pose(rig, swing)


class Leg:
	# Meter measurements in the shared Human rest pose. The support points
	# span the heel, ball and pointed metal toe. Both bodies share the same ankle binds.
	const BACK := .081
	const FRONT := .168
	const HALF_WIDTH := .062
	const ROLL := .044

	var thigh: int
	var calf: int
	var foot: int
	var toe: int
	var rest_shin: Basis
	var rest_foot: Basis
	var toe_tip: Vector3
	var toe_side: Vector3
	var sole_drop: float

	func _init(rig: Skeleton3D, side: String) -> void:
		toe = rig.find_bone("ball_" + side)
		foot = rig.get_bone_parent(toe)
		calf = rig.get_bone_parent(foot)
		thigh = rig.get_bone_parent(calf)
		rest_shin = rig.get_bone_global_rest(calf).basis.inverse()
		var ankle := rig.get_bone_global_rest(foot)
		rest_foot = ankle.basis.inverse()
		sole_drop = ankle.origin.y + .001
		var front := rig.get_bone_global_rest(toe).affine_inverse()
		toe_tip = front * Vector3(ankle.origin.x, .012, .190)
		toe_side = front.basis.x * .042

	func pose(rig: Skeleton3D, swing: float) -> void:
		var ankle := rig.get_bone_global_pose(foot)
		var shin := rig.get_bone_global_pose(calf)
		var joint := rig.get_bone_global_pose(toe)
		var at := ankle.origin
		if at.y < .030:
			return
		if at.y < .122:
			var solved := _lift(rig, shin, at)
			at = solved.origin
			shin.basis = solved.basis
		var shoe := ankle.basis * rest_foot
		# Follow the shin as the heel comes up, instead of pointing the
		# toes straight down for the entire recovery.
		var heading := (shin.basis * rest_shin).transposed() * shoe.z
		var flex := clampf(.24 + .55 * atan2(-heading.y, heading.z), 0.0, .82)
		var turn := Basis(-shoe.x.normalized(), flex * swing * smoothstep(.112, .216, at.y))
		var sole := turn * shoe
		if at.y < .32 and sole.y.y > .01:
			turn = _rock(sole, at.y) * turn
			var point := turn * (joint.origin - ankle.origin + joint.basis * toe_tip)
			var clearance := at.y - absf((turn * (joint.basis * toe_side)).y) + .001
			if clearance + point.y < 0.0:
				var advance := turn * shoe.z
				advance.y = 0.0
				advance = advance.normalized()
				var run := advance.dot(point)
				if run > .001:
					var angle := asin(clampf(-clearance / Vector2(run, point.y).length(), -1.0, 1.0)) - atan2(point.y, run)
					turn = Basis(advance.cross(Vector3.UP), clampf(angle, 0.0, .32)) * turn
		var local := shin.basis.transposed() * turn * ankle.basis
		rig.set_bone_pose_rotation(foot, local.orthonormalized().get_rotation_quaternion())

	# Shorten the hip-to-ankle distance only where the leg already bends.
	# Keep the knee on its original side of the line, with both bone lengths
	# unchanged. A straight leg at full reach has no stable bend direction.
	func _lift(rig: Skeleton3D, shin: Transform3D, ankle: Vector3) -> Transform3D:
		var hip := rig.get_bone_global_pose(thigh)
		var femur := shin.origin - hip.origin
		var tibia := ankle - shin.origin
		var chord := ankle - hip.origin
		var pole := femur.slide(chord.normalized())
		# Round off the height threshold over the last 20 mm. Otherwise
		# the knee starts bending abruptly as the sole reaches the floor.
		var gap := .102 - ankle.y
		var margin := maxf(0.0, .020 - absf(gap))
		var lift := maxf(0.0, gap) + margin * margin / .080
		var rise := minf(.035, lift) * smoothstep(.005, .031, pole.length())
		if rise < .00001:
			return Transform3D(shin.basis, ankle)
		chord.y += rise
		var distance := chord.length()
		var along := (femur.length_squared() - tibia.length_squared() + chord.length_squared()) / (2.0 * distance)
		var height := sqrt(maxf(0.0, femur.length_squared() - along * along))
		var axis := chord / distance
		var bent := along * axis + height * pole.slide(axis).normalized()
		var upper := Basis(Quaternion(femur.normalized(), bent.normalized())) * hip.basis
		var lower := Basis(Quaternion(tibia.normalized(), (chord - bent).normalized())) * shin.basis
		var parent := rig.get_bone_global_pose(rig.get_bone_parent(thigh)).basis
		rig.set_bone_pose_rotation(thigh, (parent.transposed() * upper).orthonormalized().get_rotation_quaternion())
		rig.set_bone_pose_rotation(calf, (upper.transposed() * lower).orthonormalized().get_rotation_quaternion())
		return Transform3D(lower, ankle + Vector3.UP * rise)

	# Solve the vertical component of the forward axis at which each
	# support point just touches the floor. Keep the authored pitch inside
	# that interval. The shortest arc to the required up vector keeps yaw.
	func _rock(sole: Basis, height: float) -> Basis:
		var landing := maxf(smoothstep(.032, .112, absf(sole.z.y)), 1.0 - smoothstep(.103, .113, height))
		landing *= 1.0 - smoothstep(.110, .210, height)
		if landing < 0.0002:
			return Basis.IDENTITY
		var roll := lerpf(sole.x.y, clampf(sole.x.y, -ROLL, ROLL), landing)
		var clearance := height - HALF_WIDTH * absf(roll)
		var span := maxf(0.0, 1.0 - roll * roll)
		var low := _limit(clearance, span, FRONT)
		var high := -_limit(clearance, span, BACK)
		var pitch := clampf(sole.z.y, low, high) if low <= high else (low * FRONT + high * BACK) / (FRONT + BACK)
		var up := Vector3(roll, sqrt(maxf(0.0, span - pitch * pitch)), pitch)
		var change := Quaternion((sole * up).normalized(), Vector3.UP)
		return Basis(change) if change.w >= .965926 else Basis(change.get_axis(), PI / 6.)

	func _limit(clearance: float, span: float, reach: float) -> float:
		var radius := reach * reach + sole_drop * sole_drop
		var margin := span * radius - clearance * clearance
		return -1.0 if margin <= 0.0 else (sole_drop * sqrt(margin) - reach * clearance) / radius
