extends RefCounted
## Fold the neck ahead of the rider's guard, then follow the effort of a
## strike. Angles are distributed from the first joint clear of the forelegs.
## A stationary mount can strike at a low target or help an unarmed rider.
## Keep the saddle frame and the load-bearing limbs on the sampled gait.
const CHAINS := {
	"moor_pony": [["spine_5", "spine_6", "head"], [5.0, 4.0, -4.0]],
	"golden_plains_horse": [["spine_5", "spine_6", "head"], [9.0, 6.0, -6.0]],
	"crystalback_tortoise": [["Bone_005", "Bone_004", "Bone_003"], [1.2, 1.6, -.8]],
	"rabbit": [["neck_01", "neck_02", "head"], [12.0, 11.0, 8.0]],
	"jadefeather_raptor": [["RL_Raptor_neck_base", "RL_Raptor_neck_upper"], [25.0, 7.0]],
	"giant_rat": [["neck", "head"], [9.0, 7.5]],
	"cave_salamander": [["Bone_036"], [12.0]],
	"lantern_stag": [["spine_5", "spine_6", "head"], [18.0, 16.0, 12.0]],
	"cheetah": [["neck_01", "neck_02", "head"], [6.0, 4.0, -5.0]],
}
# With no weapon in reach the rider cues the mount. The two pairs are
# pitch and yaw in the windup and at contact, in degrees. The stag drops
# its crown and sweeps, the tortoise stretches and the cat snaps forward.
const HEAD := {
	"moor_pony": Vector4(-12, -6, 11, 4),
	"golden_plains_horse": Vector4(-15, -7, 14, 4),
	"crystalback_tortoise": Vector4(-25, -12, 12, 9),
	"rabbit": Vector4(-13, -10, 7, 8),
	"jadefeather_raptor": Vector4(-19, -16, 18, 12),
	"giant_rat": Vector4(-14, -3, -22, 2.5),
	"cave_salamander": Vector4(-11, -18, 9, 14),
	"lantern_stag": Vector4(-16, -11, 13, 8),
	"cheetah": Vector4(-14, -13, 16, 7),
}
# Shoulder through hoof, paw or claw. Each hinge has its own angle as the
# foot lifts, extends, then folds back underneath the body to plant.
# Horses also flex the lower leg through lift-off and touchdown so the
# front of the hoof clears the ground before it starts to swing.
const REACH := {
	"moor_pony": [["front_humerus_%s", "front_leg_upper_%s", "front_leg_lower_%s", "front_leg_ankle_%s"],
		[Vector3(-51, -89, -45), Vector3(68, 14, 59), Vector3(2, -6, -2), Vector3(-7, -9, -1)],
		Vector4(1, 7, -21, 10)],
	"golden_plains_horse": [["front_humerus_%s", "front_leg_upper_%s", "front_leg_lower_%s"],
		[Vector3(-50, -76, -46), Vector3(66, 18, 56), Vector3(-1, -8, 5)], Vector4(-4.2, 2.8, -.8, 0)],
	"rabbit": [["leg_a_%s_01", "leg_a_%s_02", "leg_a_%s_03"],
		[Vector3(9, -42, 6), Vector3(-54, -30, -45), Vector3(22, 6, 24)]],
	"cheetah": [["leg_a_%s_01", "leg_a_%s_02", "leg_a_%s_03"],
		[Vector3(16, -51, 12), Vector3(-67, -31, -51), Vector3(18, 11, 21)]],
	"giant_rat": [["front_%s_upper", "front_%s_lower", "front_%s_paw"],
		[Vector3(12, -59, 10), Vector3(-41, 10, -36), Vector3(27, 3, 25)],
		Vector4.ZERO, Vector3(-5.2, 20.5, -1.8)],
	"jadefeather_raptor": [["RL_Raptor_fore_0_%s", "RL_Raptor_fore_1_%s", "RL_Raptor_fore_2_%s"],
		[Vector3(12, -86, 14), Vector3(-34, 52, -16), Vector3(19, 5, 14)]],
}
# Approach in metres along the player's existing heading. A long-bodied
# animal needs space to plant its hind feet and extend the front paw.
const APPROACH := {
	"moor_pony": 0.455, "golden_plains_horse": 0.022, "giant_rat": -0.238,
	"crystalback_tortoise": 0.155, "jadefeather_raptor": 0.274, "rabbit": -0.227,
	"cave_salamander": -0.315, "lantern_stag": -0.013, "cheetah": -0.383,
}
# Lateral sweep followed by one row per joint. The first three angles
# are the lift, impact and recovery. The fourth flexes the toe clear of
# the ground on takeoff and landing. All values are in degrees.
const GROUND := {
	"moor_pony": [Vector3(-12.1, 8.7, -1.7),
		Vector4(-77.4, -64.5, -65.6, 12.8), Vector4(85.2, 14.5, 73, 7.7),
		Vector4(-30.6, 16.5, -35, -43), Vector4(-8.8, 18.0, -0.5, 30.6)],
	"golden_plains_horse": [Vector3(-24.3, 14.1, -13.9),
		Vector4(-78.4, -60.6, -69, -26), Vector4(98.8, 40.2, 86.2, 24.1),
		Vector4(1.5, 0.7, 2.2, 4.2)],
	"lantern_stag": [Vector3(-8.9, 17.5, -9.4),
		Vector4(-70.2, -56.3, -57.6, 9.8), Vector4(88.9, 37, 71.9, -6.5),
		Vector4(-18, 9.3, -15, -31), Vector4(-30.9, 12.1, -19, 6.5)],
	"cheetah": [Vector3(-5.7, 34, -2.3),
		Vector4(31.3, -16.4, 25.8, 3.5), Vector4(-78.9, -21.6, -63, -3.2),
		Vector4(15.9, -9, 22.7, 6.8)],
	"giant_rat": [Vector3(-5.2, 27.3, -1.8),
		Vector4(16.8, -43, 16.1, 0.6), Vector4(-46.7, 13, -36.7, 0.2),
		Vector4(26.6, 26.5, 25.5, 0)],
	"rabbit": [Vector3(-5.7, 19.7, -1.9),
		Vector4(11.2, -26.7, 6.9, 6.9), Vector4(-66.9, -7.6, -51.8, -4.2),
		Vector4(22.2, 8.4, 26.7, 6.3)],
	"jadefeather_raptor": [Vector3(-2.5, -6.6, -2.4),
		Vector4(-48.1, -46.7, -46.5, 4.1), Vector4(17.9, -47.2, 15.2, 8.8),
		Vector4(5.9, 54.4, 9.6, -2.2), Vector4(3.7, 37.4, 4.6, -2.8),
		Vector4(3.3, 9.8, 6.5, -2.1)],
}
# Passive compression under a low, armed strike, in metres. The small
# bodies have less room between the belly, hocks and ground.
const GIVE := {
	"golden_plains_horse": .098, "moor_pony": .042, "lantern_stag": .09,
	"giant_rat": .023, "jadefeather_raptor": .061, "cheetah": .032,
	"rabbit": .04, "crystalback_tortoise": .025, "cave_salamander": .014,
}
var _approach := 0.0
var _ground_track: Array = []
var _feet: Array[PackedInt32Array] = []
var _low_attack := false
var _tortoise := false
var _pony := false
var _hoof := Vector4.ZERO
var _steps := preload("res://src/mounts/mount_turn_step.gd").new()
var _rig: Skeleton3D
var _bones := PackedInt32Array()
var _bend := PackedFloat32Array()
var _original: Array[Quaternion] = []
var _saved := PackedInt32Array()
var _head := Vector4.ZERO
var _yield_angle := 0.0
var _hook := 0.0
var _limbs: Array[PackedInt32Array] = []
var _poses: Array = []
var _lift := Vector4.ZERO
var _sweep := Vector3(-7, 9, -3)
var _wind := 0.0
var _extend := 0.0
var _fold := 0.0
var _side := 0
var _low := 0.0
var _turn_from := Vector2.ZERO
var _turn_to := Vector2.ZERO
var _turn_length := .0
var _turn_clock := .0
var _brace := 0.0
var _give := 0.0
var _load := 0.0
var _effort := 0.0

func configure(rig: Skeleton3D, mount: String) -> void:
	_rig = rig
	_steps.configure(rig, mount)
	_approach = APPROACH.get(mount, 0.0)
	_tortoise = mount == "crystalback_tortoise"
	_pony = mount == "moor_pony"
	_give = GIVE.get(mount, 0.0) if _steps.supports_brace() else 0.0
	if not CHAINS.has(mount):
		return
	for name: String in CHAINS[mount][0]:
		var index := rig.find_bone(name)
		if index < 0:
			_bones.clear()
			return
		_bones.append(index)
	_bend = PackedFloat32Array(CHAINS[mount][1])
	_head = HEAD[mount]
	_yield_angle = {"giant_rat": 14.0, "golden_plains_horse": 11.0, "cheetah": 12.0}.get(mount, 0.0)
	_hook = {"giant_rat": 25.0, "cheetah": 16.0, "cave_salamander": 8.0}.get(mount, 0.0)
	if REACH.has(mount):
		_poses = REACH[mount][1]
		if REACH[mount].size() > 2:
			_lift = REACH[mount][2]
		if REACH[mount].size() > 3:
			_sweep = REACH[mount][3]
		for side: String in (["R", "L"] if mount == "jadefeather_raptor" else ["r", "l"]):
			var chain := _chain(REACH[mount][0], side)
			if chain.is_empty():
				_limbs.clear()
				return
			_limbs.append(chain)
	_ground_track = GROUND.get(mount, [])
	if mount == "lantern_stag":
		for side: String in ["r", "l"]:
			_feet.append(_chain(REACH.moor_pony[0], side))
	elif mount == "jadefeather_raptor":
		# Its foreclaws are above a low target. The left hind foot stays
		# planted while the right talons lift, rake and fold back under.
		_feet.append(_chain(["RL_Raptor_hind_0_%s", "RL_Raptor_hind_1_%s",
			"RL_Raptor_hind_2_%s", "RL_Raptor_hind_3_%s", "RL_Raptor_hind_4_%s"], "R"))

func _chain(patterns: Array, side: String) -> PackedInt32Array:
	var result := PackedInt32Array()
	for pattern: String in patterns:
		var index := _rig.find_bone(pattern % side)
		if index < 0:
			return PackedInt32Array()
		result.append(index)
	return result

## Step into the guard independently of the actor's network heading. The
## solved seat, tack and reins all follow this same presentation frame.
func align(visual: Node3D, upper: RefCounted, delta: float, stationary: bool) -> void:
	var target := Vector2.ZERO
	# A commanded strike can start before the last stride has blended out.
	# Angle the saddle during the windup so the weapon is on line at contact.
	var striking: bool = upper.melee_active() and upper.action in upper.melee.ATTACKS
	# Lower the loaded seat before computing tack, the rider and reins.
	# A paw or hoof strike already has its own support and recovery.
	var press := 0.0
	if stationary and striking and not upper._returning and not upper.melee.mount_strike():
		var hit: float = upper.melee.contact
		var clock: float = upper.pose_time - hit
		press = upper.melee.low_cue() * smoothstep(-hit, -.013, clock) \
			* (1.0 - smoothstep(.05, maxf(.20, (upper.duration() - hit) * .67), clock))
	_load = move_toward(_load, press, delta * 6.5)
	visual.position.y = -_give * smoothstep(0.0, 1.0, _load)
	var brace: bool = stationary or (striking and upper.actor._charge_leap == null)
	var duration := .42 if brace else .18
	if brace and upper.melee_active() and not upper._returning and not upper.actor._holds_bolt_weapon() \
			and not upper.actor._hand_prop_uses_ranged_animation():
		target.x = upper.melee.stance(upper.action)
		target.y = upper.melee.close_distance(_approach)
		if striking and upper.time <= upper.melee.contact + delta:
			# Finish by the nearest rendered sample, even at a reduced tier.
			duration = clampf(upper.melee.contact - upper.time + delta * .5, .08, duration)
	elif upper.melee != null:
		upper.melee.release_stance()
	if target != _turn_to:
		_steps.interrupt()
		_turn_from = Vector2(visual.rotation.y, -visual.position.z)
		_turn_to = target
		_turn_clock = 0.0
		_turn_length = duration
	if _turn_clock >= _turn_length:
		return
	_turn_clock += delta
	var pose := _turn_from.lerp(_turn_to, smoothstep(0.0, _turn_length, _turn_clock))
	visual.rotation.y = pose.x
	visual.position.z = -pose.y

func begin_sample() -> void:
	# Some clips omit constant tracks. Undo just this layer before taking
	# a gait transition snapshot or seeking the next imported pose.
	for i in _original.size():
		_rig.set_bone_pose_rotation(_saved[i], _original[i])
	_original.clear()
	_saved.clear()
	_steps.begin_sample()

func apply(delta: float, seat: Transform3D, upper: RefCounted, stationary: bool) -> void:
	var step := _turn_clock / _turn_length if stationary and _turn_clock < _turn_length else 1.0
	_steps.apply(upper.actor._mount_visual, _turn_from, _turn_to, step, delta, stationary)
	var ready: bool = upper.fitted_action() and not upper._returning
	if _bones.is_empty() or not ready and _brace == 0.0:
		return
	_brace = move_toward(_brace, 1.0 if ready else 0.0, delta / (.17 if ready else .24))
	var drive := 0.0
	var cue := Vector3.ZERO
	var low := 0.0
	if ready and upper.melee_active():
		if upper.action in upper.melee.ATTACKS:
			var beat: float = upper.pose_time - upper.melee.contact
			drive = smoothstep(-.17, .02, beat) * (1.0 - smoothstep(.04, .34, beat))
			if stationary and upper.melee.mount_strike():
				low = upper.melee.low_cue()
				var contact: float = upper.melee.contact
				var t := beat / maxf(.001, contact if beat < 0 else upper.duration() - contact)
				var side := 1 if upper.melee.leads_left() else 0
				var ground: bool = upper.melee.ground_strike()
				if _wind + _extend + _fold <= .001:
					_side = side
					_low_attack = ground
					if _pony and ground:
						# Its left hoof rests farther forward. Ease that shoulder,
						# then unfold the leg a little further across a corner.
						_hoof = Vector4(7.6, 7.9, -3, -3.6) if side else Vector4.ZERO
						if upper.melee._corner:
							_hoof += Vector4(-7.2, -2.8, 5, 5)
				if side == _side and _low_attack == ground:
					var push := smoothstep(-.45, .0, t)
					var lower := smoothstep(.05, .48, t)
					cue.x = smoothstep(-.98, -.48, t) * (1.0 - push)
					cue.y = push * (1.0 - lower)
					cue.z = lower * (1.0 - smoothstep(.48, .94, t))
		elif upper.melee.clip_name == &"Technique_Charge_Leap":
			drive = 1.0
		elif upper.action == &"pain":
			drive = -.55 * sin(PI * upper.time / upper.duration())
	_effort = move_toward(_effort, drive, delta * 9.0)
	var weight := smoothstep(0.0, 1.0, _brace) * (1.0 + .24 * _effort)
	# Bound the return speed on interruption or a new movement packet.
	var limit := maxf(0.0, delta) * 13.0
	_wind = move_toward(_wind, cue.x, limit)
	_extend = move_toward(_extend, cue.y, limit)
	_fold = move_toward(_fold, cue.z, limit)
	_low = move_toward(_low, low, limit)
	var frame := _rig.global_basis.orthonormalized().transposed() * seat.basis.orthonormalized()
	var side_sign := 1.0 if _side == 0 else -1.0
	var drop := 19.0 if _tortoise and _low_attack else 9.0
	var pitch := (_wind * _head.x + _extend * (_head.z + drop * _low)) / _bones.size()
	var yaw := side_sign * (_wind * _head.y + _extend * _head.w) / _bones.size()
	# When turning broadside keep the muzzle outside the opponent's
	# shoulder. Follow the actual turn through the step and recovery.
	if _yield_angle > 0.0:
		var bearing: float = upper.actor._mount_visual.rotation.y
		yaw += _yield_angle * clampf(bearing / .70, -1.0, 1.0) / _bones.size()
	if not _low_attack:
		yaw -= _hook * _extend / _bones.size()
	for i in _bones.size():
		_turn(_bones[i], frame, _bend[i] * weight + pitch, yaw)
	if _low_attack and not _ground_track.is_empty() and _wind + _extend + _fold > 0.0:
		_ground_limb(frame, side_sign)
	elif not _limbs.is_empty() and _wind + _extend + _fold > 0.0:
		var phases := Vector3(_wind, _extend, _fold)
		var swing := minf(1.0, _wind + _extend + _fold)
		var lift := 4.0 * swing * (1.0 - swing)
		for i in _poses.size():
			var sweep := _sweep.dot(phases) * side_sign if i == 0 else 0.0
			var angle := (_poses[i] as Vector3).dot(phases) + _lift[i] * lift
			if i == 0:
				angle += _extend * _low * 11.0
			_turn(_limbs[_side][i], frame, angle, sweep)
	_rig.force_update_all_bone_transforms()

func _ground_limb(frame: Basis, side_sign: float) -> void:
	var legs := _limbs if _feet.is_empty() else _feet
	if legs.is_empty():
		return
	var chain := legs[0 if legs.size() == 1 else _side]
	var phases := Vector3(_wind, _extend, _fold)
	var swing := minf(1.0, _wind + _extend + _fold)
	var lift := 4.0 * swing * (1.0 - swing)
	var weight := Vector4(_wind, _extend, _fold, lift)
	var sweep := (_ground_track[0] as Vector3).dot(phases)
	if legs.size() > 1:
		sweep *= side_sign
	for i in chain.size():
		var turn: float = _ground_track[i + 1].dot(weight)
		if _pony:
			turn += _hoof[i] * _extend
		_turn(chain[i], frame, turn, sweep if i == 0 else 0.0)

func _turn(bone: int, frame: Basis, pitch: float, yaw: float) -> void:
	var parent := _rig.get_bone_global_pose(_rig.get_bone_parent(bone)).basis.orthonormalized()
	var axes := parent.transposed() * frame
	var turn := Quaternion(axes.x.normalized(), deg_to_rad(pitch))
	if yaw != 0.0:
		turn = Quaternion(axes.y.normalized(), deg_to_rad(yaw)) * turn
	var rotation := _rig.get_bone_pose_rotation(bone)
	_saved.append(bone)
	_original.append(rotation)
	_rig.set_bone_pose_rotation(bone, (turn * rotation).normalized())
