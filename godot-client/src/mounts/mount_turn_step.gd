extends RefCounted
## An idle animal steps under the saddle when changing its fighting stance.
## The parent pair of each listed joint can fold to lift the foot. Keep
## everything from that joint down at the sampled orientation so the sole
## arrives flat. Opposite diagonal pairs take turns supporting the rider.
const HORSE := ["front_leg_lower_r", "front_leg_lower_l", "back_leg_ankle_l", "back_leg_ankle_r"]
const PAWS := ["leg_a_r_03", "leg_a_l_03", "leg_b_l_03", "leg_b_r_03"]
const ANCHORS := {
	"moor_pony": HORSE,
	"golden_plains_horse": HORSE,
	"lantern_stag": HORSE,
	"cheetah": PAWS,
	"rabbit": PAWS,
	"giant_rat": ["front_r_paw", "front_l_paw", "hind_l_paw", "hind_r_paw"],
	"jadefeather_raptor": ["RL_Raptor_hind_2_R", "RL_Raptor_hind_2_L"],
	"cave_salamander": ["Bone_043", "Bone_038", "Bone_003", "Bone_008"],
	"crystalback_tortoise": ["Bone_014", "Bone_018", "Bone_007", "Bone_010"],
}

# Vertical distance from each anchor to the lowest point on its sole in
# the idle gait. The imported legs settle at slightly different heights.
# Follow their sway while keeping the paws level, including the supporting
# diagonal when the other two feet are off the ground. Measurements in m.
const SOLES := {
	"moor_pony": Vector4(.229, .218, .134, .135),
	"golden_plains_horse": Vector4(.158, .159, .173, .167),
	"lantern_stag": Vector4(.370, .352, .445, .358),
	"cheetah": Vector4(.048, .046, .046, .046),
	"rabbit": Vector4(.054, .054, .065, .062),
	"giant_rat": Vector4(.115, .115, .109, .109),
}
var _sole := Vector4.ZERO
var _settle := Vector4.ZERO
var _stride := .237
var _lift_curve := 1.16
var _rat := false
var _shell := false
var _movement := PackedVector4Array()
var _blend := PackedVector4Array()
var _fade := 0.0
var _was_active := false
var _rig: Skeleton3D
var _joints := PackedInt32Array()
var _original: Array[Quaternion] = []
var _shoulders := PackedInt32Array()
var _rest := PackedVector3Array()
var _glide := 0.0

func configure(rig: Skeleton3D, mount: String) -> void:
	_rig = rig
	_sole = SOLES.get(mount, Vector4.ZERO)
	_rat = mount == "giant_rat"
	if mount == "golden_plains_horse":
		_lift_curve = 1.7
	elif mount == "moor_pony":
		_lift_curve = 1.44
	_shell = mount == "crystalback_tortoise"
	if _shell:
		_stride = .064
	elif mount == "cave_salamander":
		_stride = .091
	elif mount == "rabbit":
		_stride = .182
		_lift_curve = 1.74
	elif _rat:
		_stride = .174
	for name: String in ANCHORS.get(mount, []):
		var end := rig.find_bone(name)
		var knee := rig.get_bone_parent(end) if end >= 0 else -1
		var root := rig.get_bone_parent(knee) if knee >= 0 else -1
		if root < 0 or rig.get_bone_parent(root) < 0:
			_joints.clear()
			return
		_joints.append(root)
		_joints.append(knee)
		_joints.append(end)
		_movement.append(Vector4.ZERO)
	# The equine foreleg is almost straight in the rest pose. Let the
	# shoulder slide against the ribs before flexing the lower joints.
	if mount in ["moor_pony", "golden_plains_horse", "lantern_stag"]:
		_glide = .54 if mount == "lantern_stag" else .78
		for index in [0, 3]:
			var root := _joints[index]
			_shoulders.append(root if mount == "moor_pony" else rig.get_bone_parent(root))

	if not _joints.is_empty() and _shoulders.is_empty() and _sole != Vector4.ZERO:
		_shoulders.append(_joints[0])
		_shoulders.append(_joints[3])

func supports_brace() -> bool:
	return not _joints.is_empty()

func begin_sample() -> void:
	_was_active = not _original.is_empty()
	for i in _original.size():
		_rig.set_bone_pose_rotation(_joints[i], _original[i])
	_original.clear()
	for i in _rest.size():
		_rig.set_bone_pose_position(_shoulders[i], _rest[i])
	_rest.clear()

## Preserve the step already in progress on an interrupted turn. Blend
## ankle goals rather than rotations so each leg stays the same length.
func interrupt() -> void:
	if not _was_active:
		return
	_blend = _movement.duplicate()
	_fade = .105

func apply(visual: Node3D, start: Vector2, finish: Vector2, t: float, delta: float, stationary: bool) -> void:
	_fade = maxf(0.0, _fade - delta)
	var span := finish - start
	var strength := smoothstep(.02, .72, absf(span.x) + 1.7 * absf(span.y)) if t < 1.0 else 0.0
	var drop := -visual.position.y
	if _joints.is_empty():
		return
	# During the last stride a raised hoof can be far above the idle
	# datum. Pulling it down now also drags the planted foot below ground.
	var planting := stationary and _sole != Vector4.ZERO
	var still := strength == 0.0 and _fade <= 0.0 and drop == 0.0
	if still and not planting and _settle == Vector4.ZERO:
		return
	if strength == 0.0:
		span = Vector2.ZERO
	var to_mount := visual.global_transform.affine_inverse() * _rig.global_transform
	var to_rig := to_mount.basis.inverse()
	if planting or _settle != Vector4.ZERO:
		var gait: RefCounted = visual.gait_transition
		for i in 4:
			var goal := 0.0
			if planting:
				var joint := _joints[i * 3 + 2]
				var ankle: float = gait.incoming_height(joint, to_mount) if gait.active() else (
					to_mount * _rig.get_bone_global_pose(joint).origin).y
				goal = clampf(_sole[i] - ankle, -.071, .037)
			if gait.active():
				_settle[i] = lerpf(_settle[i], goal, gait.increment)
			else:
				_settle[i] = goal
	var progress := smoothstep(0.0, 1.0, t)
	var forward := -Basis(Vector3.UP, -visual.rotation.y).z
	for index in _joints:
		_original.append(_rig.get_bone_pose_rotation(index))
	# The outside pair takes two shorter steps around a longer inside one.
	if drop > 0.0 or _settle != Vector4.ZERO:
		for slot in _shoulders.size():
			var joint := _shoulders[slot]
			var parent := _rig.get_bone_global_pose(_rig.get_bone_parent(joint)).basis
			var origin := _rig.get_bone_pose_position(joint)
			_rest.append(origin)
			_rig.set_bone_pose_position(joint, origin + parent.inverse() * to_rig.y * (drop * _glide + _settle[slot]))
	for group in 2:
		var outside := (group == 0) == (span.x >= 0.0)
		var phase := clampf((t - .32) / .36, 0.0, 1.0)
		var planted := smoothstep(0.0, 1.0, phase)
		if outside:
			var later := t > .5
			phase = clampf((t - (.67 if later else 0.0)) / .33, 0.0, 1.0)
			planted = (.5 if later else .0) + .5 * smoothstep(0.0, 1.0, phase)
		var lift := pow(maxf(0.0, sin(PI * phase)), _lift_curve)
		var shift := span * (planted - progress)
		var yaw := Basis(Vector3.UP, shift.x)
		for i in range(group * 3, _joints.size(), 6):
			var anchor := to_mount * _rig.get_bone_global_pose(_joints[i + 2]).origin
			var offset := yaw * anchor - anchor + forward * shift.y
			var sweep := (absf(span.x) * anchor.slide(Vector3.UP).length() + absf(span.y)) * .30
			@warning_ignore("integer_division")
			var compression := drop * (1.0 - _glide) if i < 6 else drop + _settle[i / 3]
			_place(i, to_rig * offset, to_rig.y, sweep, lift * strength, shift.x, compression)

func _place(i: int, offset: Vector3, vertical: Vector3, sweep: float, lift: float, yaw: float, compression: float) -> void:
	var a := _rig.get_bone_global_pose(_joints[i])
	var b := _rig.get_bone_global_pose(_joints[i + 1])
	var c := _rig.get_bone_global_pose(_joints[i + 2])
	var thigh := b.origin - a.origin
	var shin := c.origin - b.origin
	var leg := thigh + shin
	var reach := thigh.length() + shin.length()
	var pole := thigh.slide(leg.normalized())
	if pole.length_squared() < .0000001:
		return
	# Yield at full extension instead of pulling the hip or stretching the
	# bones. Keep the native bend plane even on almost straight legs.
	var up := vertical.normalized()
	var stride := .115 if _rat and i >= 6 else _stride
	var scale := minf(1.0, stride * reach / maxf(.0001, sweep * vertical.length()))
	var shift := offset * scale
	var straight := smoothstep(.94, 1.0, leg.length() / reach)
	var side := leg.slide(up)
	if side.dot(shift) < 0.0:
		shift = shift.lerp(shift.slide(side.normalized()), straight)
	var height := minf(.068 * vertical.length(), reach * lerpf(.112, .042, straight))
	if _shell:
		height = .045 * vertical.length()
	elif _rat and i >= 6:
		height = .045 * vertical.length()
	var movement := Vector4(shift.x, shift.y, shift.z, yaw * .43 * scale)
	var raised := up * (height * lift)
	movement += Vector4(raised.x, raised.y, raised.z, 0.0)
	if _fade > 0.0:
		movement = movement.lerp(_blend[i / 3], smoothstep(0.0, .105, _fade))
	_movement[i / 3] = movement
	var displacement := Vector3(movement.x, movement.y, movement.z) + vertical * compression
	var goal := leg + displacement
	var length := clampf(goal.length(), absf(thigh.length() - shin.length()) + reach * .005,
		maxf(leg.length(), reach * .995))
	# A straight foreleg folds smoothly even when its horizontal target
	# crosses the edge of the reachable sphere during a turn.
	length = lerpf(length, leg.length() - displacement.dot(up), straight)
	var axis := goal.normalized()
	if axis.dot(up) < -.1:
		length = minf(length, (leg.dot(up) + minf(0.0, compression) * vertical.length()) / axis.dot(up))
	var along := (thigh.length_squared() - shin.length_squared() + length * length) / (2.0 * length)
	var bend := sqrt(maxf(0.0, thigh.length_squared() - along * along))
	var upper := axis * along + pole.slide(axis).normalized() * bend
	var lower := axis * length - upper
	var hip := Basis(Quaternion(thigh.normalized(), upper.normalized())) * a.basis.orthonormalized()
	var knee := Basis(Quaternion(shin.normalized(), lower.normalized())) * b.basis.orthonormalized()
	var foot := Basis(up, movement.w) * c.basis.orthonormalized()
	var parent := _rig.get_bone_global_pose(_rig.get_bone_parent(_joints[i])).basis.orthonormalized()
	_rig.set_bone_pose_rotation(_joints[i], (parent.transposed() * hip).get_rotation_quaternion())
	_rig.set_bone_pose_rotation(_joints[i + 1], (hip.transposed() * knee).get_rotation_quaternion())
	_rig.set_bone_pose_rotation(_joints[i + 2], (knee.transposed() * foot).get_rotation_quaternion())
