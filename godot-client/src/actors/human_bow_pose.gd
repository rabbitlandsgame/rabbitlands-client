extends RefCounted
## On-foot archery. Solve to the wood and the nock, including the hand's
## offset from the wrist in the length of the forearm. Turn the eyes towards
## the target. The clip owns the wrists, feet and shot time.

const GESTURE := preload("res://src/actors/human_bow_gesture.gd")
const GRIP := preload("res://src/actors/human_grip.gd")
const ACTIONS: Array[StringName] = [&"ranged_draw", &"ranged_hold", &"ranged_attack"]
# Leave a slight bend at full extension. Lift at a comfortable half draw
# and finish extending the lead arm as the rear hand comes to the jaw.
const DRAW := RangerBow3D.DRAW

var _head: int
var _left: Vector3i
var _right: Vector3i
var _valid: bool
var weight := 0.0
var _raise := 0.0
var _pull := 0.0
var _follow := 0.0
var _lower := 0.0
var _action: StringName
var _draw_time := 0.0
var _brace_for := 0.0
var _change_for := 0.0
var _fingers := PackedInt32Array()
var _wrist := Quaternion.IDENTITY
var _bow_wrist := Quaternion.IDENTITY


func _init(rig: Skeleton3D) -> void:
	_head = rig.find_bone("Head")
	_left = _arm(rig, "l")
	_right = _arm(rig, "r")
	_valid = _head >= 0 and _complete(_left) and _complete(_right)
	if _valid:
		_bow_wrist = rig.get_bone_rest(_left.z).basis.get_rotation_quaternion()
		_wrist = rig.get_bone_rest(_right.z).basis.get_rotation_quaternion()
		for digit: String in GESTURE.FRAMES.DIGITS:
			for i: int in range(1, 4):
				_fingers.append(rig.find_bone("%s_0%d_r" % [digit, i]))


static func _complete(arm: Vector3i) -> bool:
	return arm.x >= 0 and arm.y >= 0 and arm.z >= 0


static func _arm(rig: Skeleton3D, side: String) -> Vector3i:
	return Vector3i(rig.find_bone("upperarm_" + side), rig.find_bone("lowerarm_" + side),
		rig.find_bone("hand_" + side))


func nocking(action: StringName) -> bool:
	return _brace_for > 0.0 or (_action == &"ranged_attack" and action != _action)


## Turn about the actual bore of the fist. Keep the lower limb out
## through the recovery, even when the action changes in midair.
func carry_turn(action: StringName) -> float:
	# Relative to HUMAN_CARRY_SOCKET. The carry is already close to full draw.
	var degrees := lerpf(6.0, 31.0, _lower)
	# Preserve the angle of a drawn bow on the first step back into a stride.
	degrees -= 14.0 * _pull * (1.0 - _follow) * smoothstep(.58, 1.0, weight)
	if nocking(action):
		degrees = lerpf(0.0, 23.0, smoothstep(0.01, 0.16, _brace_for)) if _action == action else 23.0
	elif action == &"ranged_hold":
		degrees = -14.0
	elif action == &"ranged_attack":
		degrees = 20.0
	return deg_to_rad(degrees) * weight


func apply(actor: ReplicatedActor3D, rig: Skeleton3D, delta: float) -> void:
	var player := actor.animation_player
	if player == null or not _valid or is_instance_valid(actor._mount_visual) \
			or actor.combat_presentation == null or not is_instance_valid(actor.combat_presentation.bow):
		weight = 0.0
		_action = &""
		return
	var action := actor.current_action
	var aiming := action in ACTIONS
	var target := 1.0 if aiming else 0.0
	var fade := actor.action_crossfade_seconds
	if aiming and weight < 1.0 and fade > 0.0:
		fade = maxf(fade, 0.15)
	if not aiming and fade > 0.0 and action in [&"walk", &"run", &"idle", &"combat_idle"]:
		# High stride playback rates can give the arms just three frames to
		# return to swinging. Let them lower independently of the feet.
		fade = maxf(fade, 0.20)
	var transferring := weight > 0.0 and aiming and _action in ACTIONS
	var previous := _action
	_action = action
	_brace_for = maxf(0.0, _brace_for - delta)
	_change_for = maxf(0.0, _change_for - delta)
	weight = move_toward(weight, target, maxf(delta, 0.0) / fade) if fade > 0.0 else target
	if weight <= 0.0:
		return
	if aiming:
		var phase := player.current_animation_position / maxf(player.current_animation_length, 0.001)
		# A shot may be interrupted or a second draw started without
		# passing through idle. Limit the change to the motion of each
		# individual clip so neither hand jumps to the new anchor.
		var step := maxf(delta, 0.0) if transferring else 1.0
		if action != &"ranged_attack":
			var goal := phase if action == &"ranged_draw" else 1.0
			if action != previous and transferring:
				if previous == &"ranged_attack":
					_brace_for = maxf(0.0, .19 - step)
				elif absf(_draw_time - goal) > .06:
					_change_for = maxf(0.0, fade - step)
			_draw_time = move_toward(_draw_time, goal, (5.25 if goal < _draw_time else 2.9) * step)
			if _brace_for <= 0.0 and (_change_for > 0.0 or _draw_time != goal):
				# Match the wrist and the two hooking fingers to the same
				# intermediate draw, even when the clips are played out of order.
				rig.set_bone_pose_rotation(_left.z, GESTURE.wrist_pose(GESTURE.DRAW, true, _draw_time, _bow_wrist))
				rig.set_bone_pose_rotation(_right.z, GESTURE.wrist_pose(GESTURE.DRAW, false, _draw_time, _wrist))
				if actor.hand_detail_full():
					for k: int in _fingers.size():
						if _fingers[k] >= 0:
							rig.set_bone_pose_rotation(_fingers[k], GESTURE.hook(_draw_time, k))
		else:
			_draw_time = 1.0
			_brace_for = 0.0
			_change_for = 0.0
		var follow := smoothstep(0.0, 0.35, phase) if action == &"ranged_attack" else 0.0
		var lower := smoothstep(0.32, 1.0, phase) if action == &"ranged_attack" else 0.0
		var rate := 4.4 * step if action == &"ranged_attack" else 1.0
		_raise = move_toward(_raise, smoothstep(0.03, 0.72, _draw_time), rate)
		_pull = move_toward(_pull, smoothstep(0.25, 0.97, _draw_time), rate)
		_follow = move_toward(_follow, follow, 11.0 * step)
		_lower = move_toward(_lower, lower, 5.5 * step)
	var forward := (rig.global_basis.inverse() * -actor.global_basis.z).normalized()
	var left := Vector3.UP.cross(forward).normalized()
	var head_pose := rig.get_bone_global_pose(_head)
	var head := head_pose.origin
	var sight := Quaternion(head_pose.basis.z.normalized(), forward)
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(_head)).basis
	var gaze := Basis(Quaternion.IDENTITY.slerp(sight, 0.88 * _raise * (1.0 - _lower)))
	_blend(rig, _head, parent.inverse() * gaze * head_pose.basis)
	# Bring the hands together below the chest, raise the bow then pull to
	# the drawing side of the jaw. Keep the sight line through the release.
	var anchor := head - left * 0.139 + forward * 0.050 - Vector3.UP * 0.011
	var ready := head + left * 0.025 + forward * 0.42 - Vector3.UP * 0.36
	var bow := actor.combat_presentation.bow
	var line := bow.shot_line(forward, Vector3.UP, actor.rig_fit_scale())
	var reach := lerpf(0.625, DRAW, _pull)
	var grip := ready.lerp(anchor + line * reach, _raise)
	var nock := grip - line * lerpf(0.222, DRAW, _pull)
	nock -= (forward * 0.105 + left * 0.036 + Vector3.UP * 0.035) * _follow
	grip = grip.lerp(ready + left * 0.18 - Vector3.UP * 0.07, _lower)
	nock = nock.lerp(head - left * 0.27 + forward * 0.18 - Vector3.UP * 0.36, _lower)
	var bow_up := Vector3.UP.slide(line).normalized()
	_place_arm(rig, _left, GRIP.LEFT_PALM, grip, left - Vector3.UP * 0.65, bow_up)
	if weight < 1.0:
		# Sweep the low limb around the hip on the way up and down.
		var pivot := rig.get_bone_global_pose(_left.x)
		var palm := rig.get_bone_global_pose(_left.z) * GRIP.LEFT_PALM
		var axis := (palm - pivot.origin).cross(left).normalized()
		var step := 4.0 * weight * (1.0 - weight)
		var spread := deg_to_rad(17.0) * step * (1.0 - smoothstep(.37, .60, palm.dot(left)))
		if not axis.is_zero_approx():
			var root := rig.get_bone_parent(_left.x)
			var turn := Basis(axis, spread)
			var local := rig.get_bone_global_pose(root).basis.inverse() * turn * pivot.basis
			rig.set_bone_pose_rotation(_left.x, local.orthonormalized().get_rotation_quaternion())
	var lift := lerpf(-1.0, 0.18, _pull * (1.0 - _lower))
	_place_arm(rig, _right, GRIP.NOCK, nock, -left - forward * 0.62 + Vector3.UP * lift)


func _place_arm(rig: Skeleton3D, arm: Vector3i, palm: Vector3, target: Vector3, pole: Vector3,
		up := Vector3.UP) -> void:
	var shoulder := rig.get_bone_global_pose(arm.x)
	var elbow := rig.get_bone_global_pose(arm.y)
	var hand := rig.get_bone_global_pose(arm.z)
	var upper := elbow.origin - shoulder.origin
	var lower := hand * palm - elbow.origin
	var reach := target - shoulder.origin
	var axis := reach.normalized()
	if axis.is_zero_approx():
		return
	var bend := pole.slide(axis)
	if bend.is_zero_approx():
		return
	# Intersect the upper-arm and forearm spheres in the elbow plane.
	var span := clampf(reach.length(), absf(upper.length() - lower.length()) + .01,
		upper.length() + lower.length() - .004)
	var along := (upper.length_squared() - lower.length_squared() + span * span) / (2.0 * span)
	var height := sqrt(maxf(0.0, upper.length_squared() - along * along))
	bend = bend.normalized()
	if arm.x == _left.x:
		# The wrist comes from the clip. Rotate the elbow around the line
		# of reach to keep the bore of the fist parallel to the bow.
		var vertical := up.slide(axis)
		if vertical.is_zero_approx():
			return
		var side := bend.slide(vertical.normalized()).normalized()
		var height_up := (span - along) * axis.dot(up) - lower.dot(hand.basis.z.normalized())
		var tilt := clampf(height_up / maxf(height * vertical.length(), 0.001), -0.92, 0.92)
		bend = vertical.normalized() * tilt + side * sqrt(1.0 - tilt * tilt)
	var bent := axis * along + bend * height
	var upper_basis := Basis(Quaternion(upper.normalized(), bent.normalized())) * shoulder.basis
	# Roll about the forearm to bring the thumb up, keeping the wrist in
	# line with the cuff. Both desired orientations are in skeleton space.
	var lower_basis := _frame(axis * span - bent, up) * _frame(lower, hand.basis.z).inverse() * elbow.basis
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(arm.x)).basis
	_blend(rig, arm.x, parent.inverse() * upper_basis)
	_blend(rig, arm.y, upper_basis.inverse() * lower_basis)


static func _frame(direction: Vector3, up: Vector3) -> Basis:
	var z := direction.normalized()
	var x := up.cross(z).normalized()
	if x.is_zero_approx():
		x = Vector3.RIGHT.cross(z).normalized()
	return Basis(x, z.cross(x), z)


func _blend(rig: Skeleton3D, bone: int, local: Basis) -> void:
	var target := local.orthonormalized().get_rotation_quaternion()
	rig.set_bone_pose_rotation(bone, rig.get_bone_pose_rotation(bone).slerp(target, weight))
