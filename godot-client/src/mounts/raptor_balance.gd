extends RefCounted
## Mounted-only weight transfer for the imported Jadefeather rig. The
## qualified clips animate the legs, arms and tail around a stationary spine.
## The legacy saddle parent and the weighted skeleton share one motion frame.
## Move it once, then solve the two thighs back onto the sampled hocks.
var rig: Skeleton3D
var settings: Dictionary
var frame := -1
var body := -1
var neck := -1
var tail := -1
var legs: Array[PackedInt32Array] = []
var restore := PackedInt32Array()
var native: Array[Transform3D] = []


func configure(skeleton: Skeleton3D, profile: Dictionary) -> Array[String]:
	rig = skeleton
	settings = profile
	frame = rig.find_bone("RL_Motion_Frame")
	body = rig.find_bone("RL_Raptor_body")
	neck = rig.find_bone("RL_Raptor_neck_base")
	tail = rig.find_bone("RL_Raptor_tail_1")
	if mini(mini(frame, body), mini(neck, tail)) < 0 or rig.get_bone_parent(frame) != -1 \
			or rig.get_bone_parent(body) != frame:
		return ["Raptor balance frame missing"]
	restore = PackedInt32Array([frame, neck, tail])
	for side: String in ["L", "R"]:
		var chain := PackedInt32Array()
		var parent := body
		for link in 3:
			var joint := rig.find_bone("RL_Raptor_hind_%d_%s" % [link, side])
			if joint < 0 or rig.get_bone_parent(joint) != parent:
				return ["Raptor hind leg missing: " + side]
			restore.append(joint)
			chain.append(joint)
			parent = joint
		legs.append(chain)
	return []


func begin_sample() -> void:
	# Constant tracks can be optimised out of the imported clips. Never
	# accumulate the additive pose, even after a repeated seek or coat swap.
	for i in native.size():
		rig.set_bone_pose(restore[i], native[i])
	native.clear()


func apply(gait: String, seconds: float, duration: float) -> void:
	var tuning: Dictionary = settings[gait]
	var phase := fposmod(seconds / duration - float(tuning.transfer), 1.0)
	var angle := phase * TAU
	var lateral := sin(angle)
	var recovery := gait == "gallop"
	# Walk is tallest over one planted foot. The jog peaks at toe-off.
	var rise := cos(2.0 * angle) if recovery else -cos(2.0 * angle)
	if gait == "idle":
		rise = sin(angle)
	var scale := rig.global_basis.y.length()
	var travel := float(tuning.travelMetres) * .5 / scale
	var sway := float(tuning.swayMetres) * lateral / scale
	var lean := deg_to_rad(float(tuning.rollDegrees))
	var turn := Basis(Vector3.BACK, -lean * lateral) * Basis(Vector3.UP, lean * cos(angle) * .72)
	turn = turn * Basis(Vector3.RIGHT, lean * .37 * sin(2.0 * angle))
	var pivot := rig.get_bone_global_pose(body).origin
	var offset := Vector3(sway, travel * rise, 0.0)
	var motion := Transform3D(turn, pivot - turn * pivot + offset)
	# Ease in and out of the short suspension around each change of support.
	# Move both feet in that interval only. Their relative stride is native.
	var lift := 0.0
	if recovery:
		var t := fposmod(phase + .25, .50) - .25
		var half_span := float(tuning.flightFraction) * .5
		var envelope := maxf(0.0, 1.0 - (t / half_span) ** 2)
		lift = float(tuning.flightMetres) * envelope * envelope / scale
	for joint in restore:
		native.append(rig.get_bone_pose(joint))
	# Evaluate the joints in the unmodified pose. Their parents receive
	# this same frame after the local rotations have been calculated.
	for chain in legs:
		_plant(chain, motion, lift)
	# Stabilise the gaze through the neck and let the tail trail the hips.
	_rotate_in_parent(neck, turn.slerp(Basis.IDENTITY, .30).inverse())
	_rotate_in_parent(tail, Basis(Vector3.UP, lean * 1.38 * sin(angle - .82)))
	rig.set_bone_pose(frame, motion * native[0])


func _rotate_in_parent(joint: int, rotation: Basis) -> void:
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(joint)).basis
	var local := parent.inverse() * rotation * rig.get_bone_global_pose(joint).basis
	rig.set_bone_pose_rotation(joint, local.orthonormalized().get_rotation_quaternion())


func _plant(chain: PackedInt32Array, motion: Transform3D, lift: float) -> void:
	var a := rig.get_bone_global_pose(chain[0])
	var b := rig.get_bone_global_pose(chain[1])
	var c := rig.get_bone_global_pose(chain[2])
	var thigh := b.origin - a.origin
	var shin := c.origin - b.origin
	var hip := motion * a.origin
	var target := c.origin + Vector3.UP * lift
	var axis := (target - hip).normalized()
	var distance := clampf(hip.distance_to(target), absf(thigh.length() - shin.length()) + .00001,
		thigh.length() + shin.length() - .00001)
	var along := (thigh.length_squared() - shin.length_squared() + distance * distance) / (2.0 * distance)
	var pole := thigh.slide(axis).normalized()
	var knee := hip + along * axis + pole * sqrt(maxf(0.0, thigh.length_squared() - along * along))
	var upper := Basis(Quaternion(thigh.normalized(), (knee - hip).normalized())) * a.basis
	var lower := Basis(Quaternion(shin.normalized(), (target - knee).normalized())) * b.basis
	var base := motion.basis * rig.get_bone_global_pose(body).basis
	# Rotate only. Preserve both link lengths and the hock orientation,
	# including the toe pitch and sole patch on the downstream joints.
	rig.set_bone_pose_rotation(chain[0], (base.inverse() * upper).orthonormalized().get_rotation_quaternion())
	rig.set_bone_pose_rotation(chain[1], (upper.inverse() * lower).orthonormalized().get_rotation_quaternion())
	rig.set_bone_pose_rotation(chain[2], (lower.inverse() * c.basis).orthonormalized().get_rotation_quaternion())
