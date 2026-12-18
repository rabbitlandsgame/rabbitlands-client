extends RefCounted
## On-foot archery. Solve to the wood and the nock, including the hand's
## offset from the wrist in the length of the forearm. Turn the eyes towards
## the target. The clip owns the wrists, feet and shot time.

const GRIP := preload("res://src/actors/human_grip.gd")
const ACTIONS: Array[StringName] = [&"ranged_draw", &"ranged_hold", &"ranged_attack"]
const DRAW := 0.68

var _head: int
var _left: Vector3i
var _right: Vector3i
var _valid: bool
var weight := 0.0
var _raise := 0.0
var _pull := 0.0
var _follow := 0.0
var _lower := 0.0


func _init(rig: Skeleton3D) -> void:
	_head = rig.find_bone("Head")
	_left = _arm(rig, "l")
	_right = _arm(rig, "r")
	_valid = _head >= 0 and _complete(_left) and _complete(_right)


static func _complete(arm: Vector3i) -> bool:
	return arm.x >= 0 and arm.y >= 0 and arm.z >= 0


static func _arm(rig: Skeleton3D, side: String) -> Vector3i:
	return Vector3i(rig.find_bone("upperarm_" + side), rig.find_bone("lowerarm_" + side),
		rig.find_bone("hand_" + side))


func apply(actor: ReplicatedActor3D, rig: Skeleton3D, delta: float) -> void:
	var player := actor.animation_player
	if player == null or not _valid or is_instance_valid(actor._mount_visual) \
			or actor.combat_presentation == null or not is_instance_valid(actor.combat_presentation.bow):
		weight = 0.0
		return
	var action := actor.current_action
	var aiming := action in ACTIONS
	var target := 1.0 if aiming else 0.0
	var fade := actor.action_crossfade_seconds
	if not aiming and fade > 0.0 and action in [&"walk", &"run", &"idle", &"combat_idle"]:
		# High stride playback rates can give the arms just three frames to
		# return to swinging. Let them lower independently of the feet.
		fade = maxf(fade, 0.20)
	weight = move_toward(weight, target, maxf(delta, 0.0) / fade) if fade > 0.0 else target
	if weight <= 0.0:
		return
	if aiming:
		var phase := player.current_animation_position / maxf(player.current_animation_length, 0.001)
		_raise = smoothstep(0.03, 0.72, phase) if action == &"ranged_draw" else 1.0
		_pull = smoothstep(0.25, 0.97, phase) if action == &"ranged_draw" else 1.0
		_follow = smoothstep(0.0, 0.35, phase) if action == &"ranged_attack" else 0.0
		_lower = smoothstep(0.32, 1.0, phase) if action == &"ranged_attack" else 0.0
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
	var anchor := head - left * 0.133 + forward * 0.024 - Vector3.UP * 0.035
	var ready := head + left * 0.025 + forward * 0.42 - Vector3.UP * 0.36
	var bow := actor.combat_presentation.bow
	var shelf := bow.arrow_rest() * actor.rig_fit_scale()
	# Align the shaft with the shot. The hand sits below the shelf and
	# slightly to one side. Keep both halves of the string equally taut.
	var pitch := atan2(shelf.y, DRAW)
	var yaw := atan2(shelf.x, Vector2(DRAW, shelf.y).length())
	var line := (forward * cos(yaw) + left * sin(yaw)) * cos(pitch) - Vector3.UP * sin(pitch)
	var grip := ready.lerp(anchor + line * DRAW, _raise)
	var nock := grip - line * lerpf(bow.brace_height() * actor.rig_fit_scale(), DRAW, _pull)
	nock -= (forward * 0.105 + left * 0.036 + Vector3.UP * 0.035) * _follow
	grip = grip.lerp(ready + left * 0.18 - Vector3.UP * 0.07, _lower)
	nock = nock.lerp(head - left * 0.27 + forward * 0.18 - Vector3.UP * 0.36, _lower)
	var bow_up := Vector3.UP.slide(line).normalized()
	_place_arm(rig, _left, GRIP.LEFT_PALM, grip, left - Vector3.UP * 0.65, bow_up)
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
	var bend := pole.slide(axis)
	if axis.is_zero_approx() or bend.is_zero_approx():
		return
	# Intersect the upper-arm and forearm spheres in the elbow plane.
	var span := clampf(reach.length(), absf(upper.length() - lower.length()) + .01,
		upper.length() + lower.length() - .004)
	var along := (upper.length_squared() - lower.length_squared() + span * span) / (2.0 * span)
	var height := sqrt(maxf(0.0, upper.length_squared() - along * along))
	var bent := axis * along + bend.normalized() * height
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
