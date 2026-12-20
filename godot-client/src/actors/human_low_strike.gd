extends SkeletonModifier3D
## Replace the two unarmed swings against low opponents with a snapping
## instep kick and a heel stomp. The original clip is still the attack clock.
## The Human guard faces +Z in skeleton space, with the right foot forward.
var actor: ReplicatedActor3D
var opponent: ReplicatedActor3D
var contact_sequence := -2
var _last_contact := Vector3.ZERO
var _guard := {}
var _strength := 0.0
var _phase := 0.0
var _aim := Vector3.ZERO
var _stomp := false
var _secondary := false

const PLANT := Vector3(-.101, .099, .173)
const BACK := Vector3(.089, .099, -.403)
const PELVIS := Vector3(.005, .785, -.069)
const BONES := [
	"pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "Head",
	"clavicle_l", "upperarm_l", "lowerarm_l", "hand_l",
	"clavicle_r", "upperarm_r", "lowerarm_r", "hand_r",
	"thigh_l", "calf_l", "foot_l", "ball_l", "thigh_r", "calf_r", "foot_r", "ball_r",
]


## Retain a world point, never a reference to a despawned body.
func remember_contact(sequence: int) -> void:
	if not is_instance_valid(opponent) or not opponent.is_inside_tree() or sequence == contact_sequence:
		return
	var point := _contact()
	if get_skeleton().to_local(point).y < 1.02:
		contact_sequence = sequence
		_last_contact = point
		active = true


func rebase_world(frame: Transform3D) -> void:
	if contact_sequence >= 0:
		_last_contact = frame * _last_contact


func clear_contact() -> void:
	opponent = null
	contact_sequence = -2
	_strength = 0.0
	active = false


func _contact() -> Vector3:
	return opponent.global_position + Vector3.UP * (.78 * opponent.head_height())


func _process_modification_with_delta(delta: float) -> void:
	var rig := get_skeleton()
	var player := actor.animation_player
	var action := actor.current_action
	var swinging := false
	var live := is_instance_valid(opponent) and opponent.is_inside_tree()
	var has_contact := contact_sequence >= 0 and actor._last_command_sequence in [contact_sequence, contact_sequence + 1]
	if player != null and action in [&"attack_primary", &"attack_secondary"] \
			and not is_instance_valid(actor._mount_visual) and not actor._cinematic_active \
			and actor._charge_leap == null and (live or has_contact):
		var clip := actor.resolver.clip_for_action(action)
		if clip in [&"Fighting_Left_Jab", &"Fighting_Right_Jab"]:
			var point := rig.to_local(_last_contact if has_contact else _contact())
			if point.y < 1.02:
				_aim = point
				_secondary = clip == &"Fighting_Right_Jab"
				_stomp = _secondary and point.y < .70
				_phase = clampf(player.current_animation_position / maxf(.001, player.current_animation_length), 0., 1.)
				_strength = smoothstep(.01, .105, _phase) * (1.0 - smoothstep(.83, .985, _phase))
				swinging = true
	if not swinging:
		# Come out of an interrupted swing over the incoming clip's blend.
		_strength = move_toward(_strength, 0.0, maxf(delta, 0.0) * 11.0)
	if _strength <= 0.0:
		if not swinging and actor._last_command_sequence >= contact_sequence:
			contact_sequence = -2
		if not live and contact_sequence < 0:
			active = false
		return
	if _guard.is_empty():
		_read_guard(rig, player.get_animation(&"Fighting_Right_Jab"))
	_pose(rig)


func _read_guard(rig: Skeleton3D, clip: Animation) -> void:
	# Use the source's closed guard so a glove never punches above the boot.
	for track in clip.get_track_count():
		if clip.track_get_type(track) != Animation.TYPE_ROTATION_3D:
			continue
		var bone := str(clip.track_get_path(track).get_concatenated_subnames())
		if bone in BONES:
			_guard[rig.find_bone(bone)] = clip.rotation_track_interpolate(track, 0.0).normalized()


func _pose(rig: Skeleton3D) -> void:
	var phase := _phase
	var contact := .42 if _secondary else .52
	var load_up := smoothstep(.055, contact - .12, phase)
	var extension := smoothstep(contact - (.12 if _stomp else .15), contact, phase) \
		* (1.0 - smoothstep(contact + .045, contact + .225, phase))
	var lift := load_up * (1.0 - smoothstep(contact + .16, .92, phase))
	var turn := smoothstep(.025, contact - .015, phase) * (1.0 - smoothstep(contact + .075, .86, phase))
	# Blend contact positions, then solve the legs. Interpolating just
	# the joint angles sinks the toe between two valid poses.
	var stance := {}
	if _strength < 1.0:
		for side: String in ["l", "r"]:
			var foot := rig.find_bone("foot_" + side)
			stance[foot] = [rig.get_bone_global_pose(foot),
				rig.get_bone_global_pose(rig.get_bone_parent(foot)).origin]
	for id: int in _guard:
		rig.set_bone_pose_rotation(id, rig.get_bone_pose_rotation(id).slerp(_guard[id], _strength))

	# Transfer weight to the front boot before the trailing leg drives.
	var pelvis := rig.find_bone("pelvis")
	var start := rig.get_bone_pose_position(pelvis)
	var shift := Vector3(-.08 * lift, .058 * lift, .15 * lift + .12 * turn)
	shift.y -= (.115 if _stomp else .012) * extension
	if not _stomp:
		shift.z -= .123 * extension
	# A diagonal neighbour is about 41 cm farther away. Sink into
	# the planted leg and drive the hips forward to reach its near side.
	var distance := Vector2(_aim.x, _aim.z).length()
	var lunge := smoothstep(1.0, sqrt(2.0), distance) * turn
	shift += Vector3(0, -.05, .20) * lunge
	var root := rig.get_bone_global_pose(rig.get_bone_parent(pelvis))
	rig.set_bone_pose_position(pelvis, start.lerp(root.affine_inverse() * (PELVIS + shift), _strength))
	_turn(rig, "pelvis", Vector3.UP, -.94 * turn)
	_turn(rig, "spine_01", Vector3.UP, .74 * turn)
	_turn(rig, "spine_01", Vector3.RIGHT, -.26 * lift + (.32 if _stomp else -.03) * extension)
	_turn(rig, "neck_01", Vector3.RIGHT, .39 * lift)
	_turn(rig, "Head", Vector3.RIGHT, .21 * lift + (-.16 if _stomp else .23) * extension)
	_turn(rig, "upperarm_l", Vector3.RIGHT, .42 * turn)
	_turn(rig, "upperarm_r", Vector3.RIGHT, -.30 * turn)

	var reach := clampf(distance, .65, 1.29 if _stomp else 1.25)
	var line := clampf(_aim.x, -.04, .18)
	var height := clampf(_aim.y, .085, .94)
	var chamber := Vector3(.22, .50, .18)
	var hit := Vector3(line, height + .122, reach - .155)
	if _stomp:
		chamber = Vector3(.155, minf(height + .47, .86), reach - .33)
		hit = Vector3(line, height + .092, reach - .16)
	# Draw the knee back after impact, then lower the foot to the same stance.
	var recovery := smoothstep(contact, contact + .23, phase)
	chamber.y -= recovery * (.24 if _stomp else .095)
	chamber.z -= recovery * (.24 if _stomp else .06)
	var ankle := BACK.lerp(chamber, lift).lerp(hit, extension)
	var pitch := .53 * lift * (1.0 - extension) + (-.13 if _stomp else .24) * extension
	var direction := 1.15 * (1.0 - lift) * (1.0 - extension)
	_leg(rig, "r", PLANT, Vector3(-.30, 0, 1), Basis(Vector3.UP, .17 - .42 * turn), stance)
	_leg(rig, "l", ankle, Vector3(.18, maxf(0.0, ankle.z), 1),
		Basis(Vector3.UP, direction) * Basis(Vector3.RIGHT, pitch), stance)


func _turn(rig: Skeleton3D, bone: String, axis: Vector3, angle: float) -> void:
	var id := rig.find_bone(bone)
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(id))
	var local_axis := (parent.basis.inverse() * axis).normalized()
	rig.set_bone_pose_rotation(id, Quaternion(local_axis, angle * _strength) * rig.get_bone_pose_rotation(id))


## Solve a two-link leg from the actual bind lengths. Clamp out-of-range
## targets just inside extension so the knee never flips or stretches.
func _leg(rig: Skeleton3D, side: String, ankle: Vector3, pole: Vector3, sole: Basis, stance: Dictionary) -> void:
	var foot := rig.find_bone("foot_" + side)
	var calf := rig.get_bone_parent(foot)
	var thigh := rig.get_bone_parent(calf)
	var hip := rig.get_bone_global_pose(thigh)
	var knee := rig.get_bone_global_pose(calf)
	var femur := knee.origin - hip.origin
	var shin := rig.get_bone_global_pose(foot).origin - knee.origin
	var boot := sole * rig.get_bone_global_rest(foot).basis
	if stance.has(foot):
		var previous: Transform3D = stance[foot][0]
		ankle = previous.origin.lerp(ankle, _strength)
		boot = previous.basis.slerp(boot, _strength)
	var axis := (ankle - hip.origin).normalized()
	if stance.has(foot):
		var before: Vector3 = stance[foot][1] - hip.origin
		pole = before.slide(axis).normalized().lerp(pole.slide(axis).normalized(), _strength)
	var span := clampf(ankle.distance_to(hip.origin), .115, femur.length() + shin.length() - .003)
	var along := (femur.length_squared() - shin.length_squared() + span * span) / (2.0 * span)
	var bend := sqrt(maxf(0.0, femur.length_squared() - along * along))
	var joint := axis * along + pole.slide(axis).normalized() * bend
	var upper := Basis(Quaternion(femur.normalized(), joint.normalized())) * hip.basis
	var lower := Basis(Quaternion(shin.normalized(), (axis * span - joint).normalized())) * knee.basis
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(thigh)).basis
	rig.set_bone_pose_rotation(thigh, (parent.transposed() * upper).orthonormalized().get_rotation_quaternion())
	rig.set_bone_pose_rotation(calf, (upper.transposed() * lower).orthonormalized().get_rotation_quaternion())
	rig.set_bone_pose_rotation(foot, (lower.transposed() * boot).orthonormalized().get_rotation_quaternion())
