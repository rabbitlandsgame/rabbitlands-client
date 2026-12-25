extends RefCounted
## Crossbows and hand cannons keep their native prop in the right hand.
## Work in a frame along the rail or barrel. The rear hand curls around
## the stock and the open palm supports the fore-end, even during recoil.

const HANDS := preload("res://src/actors/human_hand_frames.gd")
const ARMS := preload("res://src/actors/human_two_hand_pose.gd")
const RANGED := [&"ranged_draw", &"ranged_hold", &"ranged_attack"]
const STANCE := 7.0
const SCALE := .980429
# The projectile starts at the loaded point. Measure back to the nock
# on the rail. The two cannons fire a short bolt through the barrel.
const LENGTHS := {139: .520, 166: .210, 167: .239, 168: .240, 185: .240}
# Each model has its own up vector and elevation relative to the handle
# (degrees), then the end of the loaded bolt or muzzle (meters).
# Per wrist: position, orientation, four finger curls, thumb curl and roll.
# On the right, an extra pair gives the index finger its own middle
# and tip curls so the fingertip hooks back toward the trigger.
const STOCKS := {
	# Frontier Hand Crossbow
	139: [Vector2(-135, -38), Vector3(.0003, .0894, .6203),
		[Vector3(-.09024, -.02296, -.06281), Quaternion(.173849, .573972, .751064, -.276108),
		Vector4(.014, .7517, .8099, .8624), 0.2091, Quaternion(.04152, .04883, -.06695, .9957), Vector2(.445, .298)],
		[Vector3(.06874, -.09619, .16372), Quaternion(.155656, .355288, .566851, .726788),
		Vector4(.1527, .3319, .4822, .6987), 0.1714, Quaternion(.09769, .01611, .01285, .995)],
	],
	# Siege Great Crossbow
	166: [Vector2(180, 0), Vector3(-.001, .0005, .588),
		[Vector3(-.09482, -.0216, -.09836), Quaternion(.125888, .40119, .81029, -.408201),
		Vector4(-.050, .7448, .806, 1.02), 0.272, Quaternion(.03532, .04172, -.05236, .99713), Vector2(.340, .260)],
		[Vector3(.06202, -.09842, .13641), Quaternion(.138767, .347078, .576682, .726442),
		Vector4(.1513, .318, .3832, .557), 0.0526, Quaternion(.00112, .00697, .0195, .99979)],
	],
	# Clockwork Repeating Arbalest
	167: [Vector2(-90, -2), Vector3(-.0005, -.0002, .6001),
		[Vector3(-.09702, -.0219, -.09836), Quaternion(.144071, .411983, .800613, -.410527),
		Vector4(.026, .7487, .7807, 1.0181), 0.2949, Quaternion(.04215, .05465, -.0708, .9951), Vector2(.502, .260)],
		[Vector3(.06047, -.15271, .14203), Quaternion(.152265, .365805, .558169, .729006),
		Vector4(.2684, .404, .5017, .4373), -0.0008, Quaternion(-.01868, -.02002, -.0211, .9994)],
	],
	# Alchemical Hand Cannon
	168: [Vector2(0, 11), Vector3(.0002, -.031, .6406),
		[Vector3(-.09192, -.00958, -.09832), Quaternion(.02658, .342514, .828552, -.44213),
		Vector4(-.060, .7328, .8003, 1.0136), 0.2591, Quaternion(.05061, .03121, -.04171, .99736), Vector2(.030, .154)],
		[Vector3(.06105, -.13931, .13728), Quaternion(.140496, .299592, .571256, .751114),
		Vector4(.1169, .3617, .5049, .6453), 0.0513, Quaternion(.00465, .01676, -.0183, .99968)],
	],
	# Alchemist Cannon
	185: [Vector2(0, 34), Vector3(.0014, -.1832, .559),
		[Vector3(-.10039, -.04516, -.05597), Quaternion(.302686, .686494, .655296, -.087716),
		Vector4(-.033, 1.02, .6552, .547), 0.0943, Quaternion(.0292, -.04188, .06853, .99634), Vector2(.424, .262)],
		[Vector3(.08057, -.33553, .1814), Quaternion(.180683, .35338, .591986, .701447),
		Vector4(.1291, .2478, .3959, .5771), 0.053, Quaternion(.01817, .00358, .00691, .9998)],
	],
}

var visual: int
var weight := 0.0
var prop: Node3D
var _base: Transform3D
var _socket: Transform3D
var _right: Vector3i
var _left: Vector3i
var _head: int
var _primary: Transform3D
var _support: Transform3D
var _tip: Vector3
var _muzzle: Variant
var _spring: MeshInstance3D
var _fingers: Array = []
var _position: Vector3
var _angles: Vector3
var _raise := 0.0
var _press := 0.0
var _action: StringName
var _start_position: Vector3
var _start_angles: Vector3
var _start_raise := 0.0
var _mix := 1.0


func _init(skeleton: Skeleton3D, id: int, model: Node3D, male: bool) -> void:
	visual = id
	prop = model
	_right = ARMS.arm_indices(skeleton, "r")
	_left = ARMS.arm_indices(skeleton, "l")
	_head = skeleton.find_bone("Head")
	_base = model.get_meta(&"fighting_grip", model.transform)
	var profile: Array = STOCKS[id]
	var tilt: Vector2 = profile[0]
	var across := Vector3(cos(deg_to_rad(tilt.x)), 0, sin(deg_to_rad(tilt.x)))
	var angle := deg_to_rad(tilt.y)
	var up := across * cos(angle) - Vector3.UP * sin(angle)
	var line := Vector3.UP * cos(angle) + across * sin(angle)
	var basis := Basis(up.cross(line), up, line).transposed()
	_tip = basis.transposed() * (profile[1] as Vector3) / SCALE
	var size := _base.basis.get_scale().y
	_primary = _wrist(skeleton, "r", profile[2], male, size / SCALE)
	_support = _wrist(skeleton, "l", profile[3], male, size / SCALE)
	_socket = _primary.inverse() * Transform3D(basis.scaled(Vector3.ONE * size), Vector3.ZERO)
	for piece: Node in prop.get_children():
		var mesh := piece as MeshInstance3D
		if mesh != null and mesh.get_blend_shape_count() == 2 and \
				mesh.find_blend_shape_by_name(&"Empty") == 0 and mesh.find_blend_shape_by_name(&"Fired") == 1:
			_spring = mesh
			break


func _wrist(skeleton: Skeleton3D, side: String, data: Array, male: bool, scale: float) -> Transform3D:
	var closed := HANDS.MALE_BRACED if male else HANDS.FEMALE_BRACED
	for j: int in 15:
		var digit: String = HANDS.DIGITS[j / 3]
		var bone := skeleton.find_bone("%s_%02d_%s" % [digit, j % 3 + 1, side])
		if bone < 0:
			continue
		var amount: float = data[3] if j >= 12 else data[2][j / 3]
		var trigger := side == "r" and (j == 1 or j == 2)
		if trigger:
			amount = data[5][j - 1]
		var q := (HANDS.OPEN[j] as Quaternion).slerp(closed[j], amount)
		if j == 12:
			q = q * (data[4] as Quaternion)
		q = q.normalized()
		var joint := [bone, HANDS.mirror(q) if side == "r" else q]
		if trigger:
			# Flex the two end joints through a 10 mm pull.
			var pull := amount + (.175 if j == 1 else .105)
			joint.append(HANDS.mirror((HANDS.OPEN[j] as Quaternion).slerp(closed[j], pull)))
		_fingers.append(joint)
	return Transform3D(Basis((data[1] as Quaternion).normalized()), data[0] * scale)


func engaged(actor: ReplicatedActor3D, guard: bool) -> bool:
	return (guard or actor.current_action in RANGED or actor.current_action in ARMS.CARRY) \
			and not is_instance_valid(actor._mount_visual) and is_instance_valid(prop) \
			and actor.animation_player != null and _right[_right.min_axis_index()] >= 0 \
			and _left[_left.min_axis_index()] >= 0


func resume(active: bool) -> void:
	weight = 1.0 if active else 0.0
	_action = &""
	_muzzle = null
	_press = 0.0
	_mix = 1.0
	if is_instance_valid(prop):
		prop.transform = _socket if active else _base
		_cycle(false, 0.0)


func fit_stock() -> void:
	var amount := smoothstep(0.0, 1.0, weight)
	prop.transform = _socket if weight == 1.0 else _base.interpolate_with(_socket, amount)


func release_origin(rig: Skeleton3D, mounted := false) -> Variant:
	if weight <= 0.0 or _muzzle == null or not is_instance_valid(prop) or not prop.is_visible_in_tree():
		return null
	# The rider blends into its grip after solving the stock. Its bones
	# keep the composed pose, unlike a transient walking modifier.
	if mounted:
		return rig.global_transform * (rig.get_bone_global_pose(_right.z) * (prop.transform * _tip))
	return rig.global_transform * (_muzzle as Vector3)


func projectile_length(rig: Skeleton3D) -> float:
	return float(LENGTHS[visual]) * (_base.basis.get_scale().y / SCALE) * rig.global_basis.get_scale().y


## The missile takes the bolt at the release event. Let the limbs spring
## forward and recock the stock before the next bolt slides into place.
## The pose lives on this holder's instance, never on the shared mesh.
func _cycle(shot: bool, phase: float) -> void:
	if not is_instance_valid(_spring):
		return
	var unloaded := 1.0 - smoothstep(.84, .95, phase) if shot else 0.0
	var released := smoothstep(0.0, .10, phase) * (1.0 - smoothstep(.36, .84, phase)) if shot else 0.0
	var empty := unloaded - released
	if not is_equal_approx(_spring.get_blend_shape_value(0), empty):
		_spring.set_blend_shape_value(0, empty)
	if not is_equal_approx(_spring.get_blend_shape_value(1), released):
		_spring.set_blend_shape_value(1, released)


func _sample(action: StringName, phase: float, yaw: float, turn: float) -> void:
	var heavy := visual == 185
	var short_stock := visual == 139
	var hip := Vector3(-.047, -.143, .394)
	var lower := Vector3(27, -5, 14)
	var ready := Vector3(.008, -.026, .396)
	var guard := Vector3(44, 18, 12)
	var aim := Vector3(-.067, .061, .401)
	var sight := Vector3(yaw, 0, 6)
	if short_stock:
		aim = Vector3(-.088, .053, .416)
		sight.z = 1.0
	elif heavy:
		hip = Vector3(-.098, -.051, .352)
		lower = Vector3(28, -1, 30)
		ready = Vector3(-.045, .047, .369)
		guard = Vector3(39, 20, 29)
		aim = Vector3(-.123, .092, .376)
		sight.z = 12.0
	elif visual == 168:
		hip += Vector3(-.01, .035, 0)
		lower += Vector3(-1, -8, 12)
		sight.z = 9
	var raised := clampf((turn + .48) / 1.36, 0.0, 1.0)
	var drop := Vector3(.007, -.064, -.005) if heavy else Vector3(-.008, -.080, .012)
	ready = ready.lerp(aim + drop, raised)
	guard.x = lerpf(guard.x, 4.0, raised)
	guard.y = lerpf(guard.y, 6.0 if heavy else 9.0, raised)
	guard.z = lerpf(guard.z, sight.z, raised)
	_raise = 0.0
	_press = 0.0
	_position = ready
	_angles = guard
	if action in ARMS.CARRY:
		var a := phase * TAU
		var stride := action in [&"walk", &"run"]
		var travel := Vector3(-.054, -.052, .390)
		var lifted := Vector3(30, 4, 10)
		if heavy:
			travel = Vector3(-.103, -.001, .368)
			lifted = Vector3(29, 7, 30)
		var pace := 1.0 if action == &"run" else .52
		lifted.x -= 29.0 * turn
		travel.x -= turn * .047
		_position = hip.lerp(travel, pace if stride else 0.0)
		_angles = lower.lerp(lifted, pace if stride else 0.0)
		if stride:
			_position += Vector3(.007 * sin(a), -.009 * cos(2.0 * a), -.007 * sin(2.0 * a)) * pace
			_angles += Vector3(-2.4 * cos(a), 1.2 * sin(2.0 * a), .84 * sin(a)) * pace
		else:
			_position.y += .003 * cos(a)
			_angles.y += .75 * sin(a)
	elif action in RANGED:
		var shot := action == &"ranged_attack"
		_raise = smoothstep(.06, .93, phase) if action == &"ranged_draw" else 1.0
		if shot:
			_raise = 1.0 - smoothstep(.41, 1.0, phase)
		_position = ready.lerp(aim, _raise)
		_angles = guard.lerp(sight, _raise)
		if shot:
			# Kick at the release marker. Recover the line before
			# lowering the fore-end to reload.
			_press = smoothstep(0, .075, phase) * (1.0 - smoothstep(.18, .62, phase))
			var impulse := smoothstep(0, .13, phase) * (1.0 - smoothstep(.13, .59, phase))
			var mass := 1.0 if visual in [168, 185] else .37
			_position.z -= .048 * impulse * mass
			_position.y += .016 * impulse * mass
			_angles.y += 7.0 * impulse * mass


func apply(actor: ReplicatedActor3D, rig: Skeleton3D, delta: float, active: bool) -> void:
	if not is_instance_valid(prop) or is_instance_valid(actor._mount_visual) or actor.animation_player == null:
		resume(false)
		return
	var fade := actor.action_crossfade_seconds
	var step := maxf(delta, 0.0) / fade if fade > 0.0 else 1.0
	weight = move_toward(weight, 1.0 if active else 0.0, step)
	var amount := smoothstep(0.0, 1.0, weight)
	fit_stock()
	if not active and _action == &"ranged_attack":
		_cycle(false, 0.0)
	if weight <= 0.0:
		_action = &""
		return
	var player := actor.animation_player
	var phase := player.current_animation_position / maxf(.001, player.current_animation_length)
	_solve(actor, rig, actor.current_action, phase, active, step, amount)


## On horseback the AnimationPlayer is parked in Rest_Pose. Use the seat's
## draw and release clock and let the seat crossfade the whole upper body.
func apply_mounted(actor: ReplicatedActor3D, rig: Skeleton3D, action: StringName, phase: float) -> void:
	if not is_instance_valid(prop):
		return
	weight = 1.0
	prop.transform = _socket
	_solve(actor, rig, action, phase, true, 1.0, 1.0)


func _solve(actor: ReplicatedActor3D, rig: Skeleton3D, action: StringName, phase: float,
		active: bool, step: float, amount: float) -> void:
	var forward := (rig.global_basis.inverse() * -actor.global_basis.z).normalized()
	var right := rig.get_bone_global_pose(_right.x).origin
	var left := rig.get_bone_global_pose(_left.x).origin
	if active:
		if _action != action:
			_mix = 1.0 if _action == &"" else 0.0
			_start_position = _position
			_start_angles = _angles
			_start_raise = _raise
			_action = action
		_cycle(action == &"ranged_attack", phase)
		_sample(action, phase, rad_to_deg(atan2(forward.x, forward.z)), (left - right).normalized().z)
		if _mix < 1.0:
			_mix = minf(1.0, _mix + step)
			var u := smoothstep(0.0, 1.0, _mix)
			_position = _start_position.lerp(_position, u)
			_angles = _start_angles.lerp(_angles, u)
			_raise = lerpf(_start_raise, _raise, u)
	var basis := Basis.from_euler(Vector3(-_angles.y, _angles.x, _angles.z) * (PI / 180.0))
	var pose := Transform3D(basis, (right + left) * .5 + _position)
	# Keep both wrists on the stock. A long step or an interrupted turn can
	# put the fore-end beyond elbow extension. Bring the whole prop back in.
	for side: int in 2:
		var bones := _left if side == 0 else _right
		var arm := left if side == 0 else right
		var reach := pose * (_support.origin if side == 0 else _primary.origin) - arm
		var span := rig.get_bone_rest(bones.y).origin.length() + rig.get_bone_rest(bones.z).origin.length()
		pose.origin += reach.limit_length(span - .017) - reach
	_place(rig, _right, right, pose * _primary, -1.0, amount)
	_place(rig, _left, left, pose * _support, 1.0, amount)
	# Store the posed tip in rig space. Combat effects can run before the
	# attachment updates, and projectiles can spawn after pose restoration.
	_muzzle = rig.get_bone_global_pose(_right.z) * (prop.transform * _tip)
	if _head >= 0 and _raise > 0.0:
		var head := rig.get_bone_global_pose(_head)
		var parent := rig.get_bone_global_pose(rig.get_bone_parent(_head)).basis
		var look := Basis(Quaternion(head.basis.z.normalized(), forward))
		ARMS.turn(rig, _head, parent.inverse() * look * head.basis, .9 * _raise * amount)
	if actor.hand_detail_full():
		for pair: Array in _fingers:
			var bone: int = pair[0]
			var turn: Quaternion = pair[1]
			if _press > 0.0 and pair.size() > 2:
				turn = turn.slerp(pair[2], _press)
			rig.set_bone_pose_rotation(bone, turn if amount == 1.0 else
				rig.get_bone_pose_rotation(bone).slerp(turn, amount))


static func _place(rig: Skeleton3D, arm: Vector3i, shoulder: Vector3, target: Transform3D,
		side: float, amount: float) -> void:
	var upper := rig.get_bone_rest(arm.y).origin.length()
	var lower := rig.get_bone_rest(arm.z).origin.length()
	var reach := target.origin - shoulder
	var axis := reach.normalized()
	var span := reach.length()
	# Project the relaxed forearm onto the elbow circle. Keep enough
	# outward bias to give the sleeve room on the way past the ribs.
	var drop := .43 if side > 0.0 else .31
	var pole := (-target.basis.y + Vector3(side * .24, -drop, -.07)).slide(axis).normalized()
	if span < .01 or pole.is_zero_approx():
		return
	var along := (span * span + upper * upper - lower * lower) / (2.0 * span)
	var height := sqrt(maxf(0.0, upper * upper - along * along))
	var elbow := shoulder + axis * along + pole * height
	ARMS.orient_arm(rig, arm, shoulder, elbow, target.origin, target.basis, amount)
