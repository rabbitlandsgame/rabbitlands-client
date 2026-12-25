extends RefCounted
## An outstretched claw can go through a mount's chest even with the
## creature's feet planted on its own tile. Let the elbow give way, while
## keeping the windup, torso, grip and recovery on the original clock.

const SkeletonLunge := preload("res://src/actors/skeleton_lunge.gd")

const MUZZLE_LIFT := .46 # maximum neck rotation in radians

# Distances from the wrist to the striking surface at gameplay scale.
const REACH := {
	"gnoll": .147, "hobgoblin": .200, "mire_goblin": .162, "highland_orc": .173,
	"moss_bugbear": .36, "crag_ogre": .372,
	"vampire": .12, "zombie": .12, "mummy": .135,
	"ghoul": .158, "gargoyle": .118, "living_armor": .15, "skeleton": .089,
	"russet_faun": .13, "imp": .132, "coal_kobold": .09, "sapling_sprite": .235,
	"orangutan": .188, "baboon": .112,
}
# Chest, flank and neck in the mount's own frame. Entries are height,
# distance forward and radius in metres. Only measure where a hand can land.
const BODY := {
	"moor_pony": [Vector3(.79, -.42, .36), Vector3(1.03, -.11, .24), Vector3(1.12, .21, .18)],
	"golden_plains_horse": [Vector3(1.12, -.31, .40), Vector3(1.09, .33, .39), Vector3(1.56, .7, .27)],
	"giant_rat": [Vector3(.82, -.38, .55), Vector3(.84, .16, .47), Vector3(.88, .65, .55), Vector3(1.03, 1.19, .43)],
	"crystalback_tortoise": [Vector3(.66, -.36, .60), Vector3(.57, .02, .50), Vector3(.59, .61, .17)],
	"jadefeather_raptor": [Vector3(1.03, -.25, .46), Vector3(1.01, .19, .43), Vector3(1.5, .42, .23)],
	"rabbit": [Vector3(.75, -.18, .45), Vector3(1.06, .36, .33), Vector3(1.19, .68, .28)],
	"cave_salamander": [Vector3(.47, -.16, .41), Vector3(.49, .49, .49), Vector3(.46, 1.09, .32)],
	"lantern_stag": [Vector3(.99, -.33, .47), Vector3(.93, .08, .41), Vector3(1.34, .34, .30)],
	"cheetah": [Vector3(1.0, -.29, .34), Vector3(1.03, .30, .30), Vector3(1.09, .82, .34), Vector3(1.41, 1.33, .25)],
}
var _volumes := PackedVector4Array()
var _away: Vector3
var _arms: Array[Vector3i] = []
var _spine := -1
var _head := -1
var _nape := -1
var _spur: Vector3
var _clearance := .0
var _brow: Vector3
var _wing := -1
var _unwind := .0
var _lean := .0
var _bones: SkeletonLunge
var _hand := false
var _sapling := false
var _knuckles := false
var _start := .0
var _last := .0
var _duration := .0
var _rate := .0
var _turn: Array[Quaternion] = []
var _pull: Array[Quaternion] = []

func configure(id: String, target: String, mount: Node3D, away: Vector3) -> void:
	# Freeze the pose for this command. A coat change or dismount may
	# destroy the target rig before the end of the creature's swing.
	_away = away
	# The raptor's raised talon and the salamander's outer gill
	# project above the body, in the path of a gnoll's nose.
	if id == "gnoll" and target == "jadefeather_raptor":
		_spur = mount.to_global(Vector3(-.71, 1.055, -.42))
	elif id == "gnoll" and target == "cave_salamander":
		var side := signf(mount.global_basis.x.dot(away))
		_spur = mount.to_global(Vector3(side * .46, 1.16, -.49))
	var padding := .076 if id == "sapling_sprite" and target in ["crystalback_tortoise", "cave_salamander"] else .0
	var offset := -.365 if target == "jadefeather_raptor" else 0.
	for section: Vector3 in BODY[target]:
		var p := mount.to_global(Vector3(offset, section.x, -section.y))
		_volumes.append(Vector4(p.x, p.y, p.z, section.z + float(REACH[id]) + padding))

func bind(id: String, rig: Skeleton3D, clip: Animation, start: float) -> bool:
	if not _arms.is_empty() or start > .34:
		return false
	_start = start
	_last = start
	_duration = clip.length
	# A long arm sweeps a wider arc per degree. Give those elbows
	# more time to fold back, especially after a glancing hit.
	_rate = clampf(3.5 / float(REACH[id]), 11.0, 17.0)
	if id == "skeleton":
		_bones = SkeletonLunge.new()
		var strike := _bones.bind(rig)
		if strike.x < 0:
			return false
		_arms.append(strike)
		_turn.append(Quaternion.IDENTITY)
		_pull.append(Quaternion.IDENTITY)
		return true
	var lead := ["arm_1_r_01", "arm_1_r_02", "arm_1_r_03"] if rig.find_bone("arm_1_r_01") >= 0 else [
		"arm_upper_r", "arm_lower_r", "hand_r"]
	_knuckles = id in ["orangutan", "baboon"]
	if _knuckles:
		lead = ["RL_fore_right_socket", "RL_fore_right_hinge", "RL_fore_right_distal"]
	_sapling = id == "sapling_sprite"
	if _sapling:
		lead = ["RL_Sapling_arm_l", "RL_Sapling_elbow_l", "RL_Sapling_hand_l"]
	var arm := Vector3i.ZERO
	for i in 3:
		arm[i] = rig.find_bone(lead[i])
		if arm[i] < 0:
			return false
	_arms.append(arm)
	if _sapling:
		_arms.append(Vector3i(rig.find_bone("RL_Sapling_arm_r"), rig.find_bone("RL_Sapling_elbow_r"),
			rig.find_bone("RL_Sapling_hand_r")))
	elif id in ["highland_orc", "mire_goblin"]:
		_arms.append(Vector3i(rig.find_bone("arm_upper_l"), rig.find_bone("arm_lower_l"), rig.find_bone("hand_l")))
	elif id in ["ghoul", "mummy", "imp"]:
		_arms.append(Vector3i(rig.find_bone("arm_1_l_01"), rig.find_bone("arm_1_l_02"), rig.find_bone("arm_1_l_03")))
	var driven := PackedInt32Array()
	for track in clip.get_track_count():
		if clip.track_get_type(track) == Animation.TYPE_ROTATION_3D and clip.track_is_enabled(track):
			driven.append(rig.find_bone(clip.track_get_path(track).get_concatenated_subnames()))
	if id == "gnoll":
		_head = rig.find_bone("head")
		_nape = rig.find_bone("neck_01")
		if _head not in driven or _nape not in driven:
			return false
		if _spur != Vector3.ZERO:
			# The jaw crosses the same talon or gill twice during the
			# rake. Anticipate the sweep and clear it in one motion.
			var arc := Geometry3D.get_closest_point_to_segment(_spur,
				rig.to_global(Vector3(.24, .55, .39)), rig.to_global(Vector3(-.065, .59, .367)))
			_clearance = MUZZLE_LIFT * (1. - smoothstep(.196, .34, arc.distance_to(_spur)))
	if id in ["ghoul", "gargoyle"]:
		_head = rig.find_bone("head")
		_spine = rig.find_bone("spine_01")
		if _head not in driven or _spine not in driven:
			return false
		if id == "gargoyle":
			_wing = rig.find_bone("wing_1_r_01")
		_brow = Vector3(.0, .288, .163) if id == "ghoul" else Vector3(.0, .185, .082)
	if _sapling:
		_head = rig.find_bone("RL_Sapling_head")
		_spine = rig.find_bone("RL_Sapling_trunk")
		_brow = Vector3(0., .103, .176)
	_hand = arm.z in driven
	for bones in _arms:
		_turn.append(Quaternion.IDENTITY)
		_pull.append(Quaternion.IDENTITY)
		if bones.x < 0 or bones.y < 0 or bones.z < 0 or bones.x not in driven or bones.y not in driven or (_hand and bones.z not in driven):
			return false
	return true

func apply(rig: Skeleton3D, t: float) -> void:
	# Keep the guard clear as the arm comes back. The transition
	# to idle captures this last pose as its starting point.
	var weight := smoothstep(_start, _start + .07, t)
	if _knuckles:
		# The hand carries the animal at both ends of its lunge.
		weight *= smoothstep(.24, .40, t) * (1. - smoothstep(.59, .73, t))
	var elapsed := (t - _last) * _duration
	var limit := _rate * elapsed if elapsed >= .0 else PI
	_last = t
	if _nape >= 0:
		_lift_muzzle(rig, weight * (1. - smoothstep(.72, .98, t)), elapsed)
	elif _head >= 0:
		_brace(rig, weight, elapsed)
	var world := rig.global_transform
	var inverse := world.basis.inverse()
	for i in _arms.size():
		var arm := _arms[i]
		var wrist := rig.get_bone_global_pose(arm.z).origin
		var point := world * wrist
		var depth := _depth(point, .0)
		if depth > .001 or _turn[i] != Quaternion.IDENTITY or _pull[i] != Quaternion.IDENTITY:
			var side := 1.0 if (i == 0) != _sapling else -1.0
			var pole := (Vector3.DOWN + Vector3.UP.cross(_away) * .25 * side).normalized()
			_fold(rig, i, wrist, inverse * (_away * depth * weight), (inverse * pole).normalized(), limit)

# A gnoll rakes with a long, low muzzle beside the striking claw. Lift
# the neck as the nose nears the mount, then tuck the chin to keep the
# eyes on the rider. The shoulder and the planted feet keep their arcs.
func _lift_muzzle(rig: Skeleton3D, weight: float, seconds: float) -> void:
	var head := rig.global_transform * rig.get_bone_global_pose(_head)
	var nose := head * Vector3(0., .296, .149)
	var bridge := head * Vector3(0., .214, .03)
	# The volumes already include the length of the claw.
	var reach := float(REACH.gnoll)
	var depth := maxf(_depth(nose, .024 - reach), _depth(bridge, .05 - reach))
	var lift := clampf(depth * 3.35, _clearance, MUZZLE_LIFT) * weight
	_lean = move_toward(_lean, lift, seconds * 3.85) if seconds >= .0 else lift
	if _lean < .0001:
		return
	var away := (rig.global_basis.inverse() * _away).normalized()
	var axis := Vector3.UP.cross(away).normalized()
	var neck := _parent(rig, _head)
	var torso := _parent(rig, _nape)
	var gaze := neck.inverse() * Quaternion(axis, -1.72 * _lean) * neck
	var tilt := torso.inverse() * Quaternion(axis, _lean) * torso
	rig.set_bone_pose_rotation(_head, (gaze * rig.get_bone_pose_rotation(_head)).normalized())
	rig.set_bone_pose_rotation(_nape, (tilt * rig.get_bone_pose_rotation(_nape)).normalized())

# These rigs carry the skull well in front of the neck. Let the
# spine yield before the brow reaches the mount, with the chin tucked
# and each striking arm still pointing along its intended line.
func _brace(rig: Skeleton3D, weight: float, seconds: float) -> void:
	var brow := rig.global_transform * rig.get_bone_global_pose(_head) * _brow
	if _wing >= 0:
		var wing := rig.global_transform * rig.get_bone_global_pose(_wing)
		var span := _depth(wing * Vector3(-.077, .104, .148), .014)
		var unwind := minf(.73, span * 1.9) * weight
		_unwind = move_toward(_unwind, unwind, seconds * 5.5) if seconds >= .0 else unwind
		# Test the skull where the shoulder turn will carry it.
		var pivot := rig.global_transform * rig.get_bone_global_pose(_spine).origin
		brow = pivot + (brow - pivot).rotated(Vector3.DOWN, _unwind)
	var depth := _depth(brow, .052)
	if _sapling:
		# Its branches project past the eyes to each side.
		var head := rig.global_transform * rig.get_bone_global_pose(_head)
		for side: float in [-1., 1.]:
			depth = maxf(depth, _depth(head * Vector3(side * .192, .211, .10), .0))
	var angle := minf(.51, depth * 1.63) * weight
	if _sapling:
		angle = minf(.75, depth * 2.23) * weight
	_lean = move_toward(_lean, angle, seconds * 3.8) if seconds >= .0 else angle
	if maxf(_lean, _unwind) < .0001:
		return
	var away := (rig.global_basis.inverse() * _away).normalized()
	var tilt := Quaternion(Vector3.UP.cross(away).normalized(), _lean)
	# Unwind the right shoulder along with its projecting wing,
	# which is nearly a forearm longer than the gargoyle's chest.
	if _wing >= 0:
		tilt = tilt * Quaternion(Vector3.DOWN, _unwind)
	var neck := _parent(rig, _head)
	var eyes := rig.get_bone_pose_rotation(_head)
	var tuck := tilt.inverse().slerp(Quaternion.IDENTITY, .18)
	rig.set_bone_pose_rotation(_head, (neck.inverse() * tuck * neck * eyes).normalized())
	for bones in _arms:
		var shoulder := _parent(rig, bones.x)
		var arm := rig.get_bone_pose_rotation(bones.x)
		rig.set_bone_pose_rotation(bones.x, (shoulder.inverse() * tilt.inverse() * shoulder * arm).normalized())
	var hips := _parent(rig, _spine)
	var back := rig.get_bone_pose_rotation(_spine)
	rig.set_bone_pose_rotation(_spine, (hips.inverse() * tilt * hips * back).normalized())

func _parent(rig: Skeleton3D, index: int) -> Quaternion:
	return rig.get_bone_global_pose(rig.get_bone_parent(index)).basis.orthonormalized().get_rotation_quaternion()

func _depth(point: Vector3, padding: float) -> float:
	var depth := 0.0
	for ball in _volumes:
		var offset := point - Vector3(ball.x, ball.y, ball.z)
		var radius := ball.w + padding
		var slice := radius * radius - offset.slide(_away).length_squared()
		if slice > 0:
			var span := sqrt(slice)
			var intrusion := (span - offset.dot(_away)) * smoothstep(0.0, .58 * radius, span)
			depth = maxf(depth, intrusion)
	return depth

# Limit just the added turn when a fast hand passes between two parts
# of the body. The original swing retains its own timing.
func _follow(from: Quaternion, to: Quaternion, limit: float) -> Quaternion:
	var angle := from.angle_to(to)
	return to if angle <= limit or angle < .001 else from.slerp(to, limit / angle).normalized()

func _fold(rig: Skeleton3D, index: int, wrist: Vector3, shift: Vector3, pole: Vector3, limit: float) -> void:
	var arm := _arms[index]
	var shoulder := rig.get_bone_global_pose(arm.x)
	var elbow := rig.get_bone_global_pose(arm.y)
	if _bones != null:
		shoulder.origin = shoulder * SkeletonLunge.SHOULDER
		elbow.origin = elbow * SkeletonLunge.ELBOW
	var first := elbow.origin - shoulder.origin
	var last := wrist - elbow.origin
	var a := first.length()
	var b := last.length()
	var rest := first + last
	# Fold as the fist advances. Once it draws level with the
	# shoulder again it can pass beside the body without folding.
	var front := -rest.dot(shift.normalized())
	var turn := Quaternion.IDENTITY
	var pull := Quaternion.IDENTITY
	if front > .0 and a * b > .0001:
		var size := minf(shift.length(), front * .87)
		var goal := rest + shift.normalized() * size + Vector3.UP * (size * .12)
		var axis := goal.normalized()
		var reach := clampf(goal.length(), sqrt(a * a + b * b - 1.82 * a * b), a + b)
		var along := (a * a - b * b + reach * reach) / (2.0 * reach)
		var bend := Quaternion(rest.normalized(), axis) * first.slide(rest.normalized())
		# A straightened arm has no unique elbow plane. Guide the joint
		# down and out until the captured bend can take over again.
		bend += pole * minf(a, size * 1.35)
		var upper := along * axis + bend.slide(axis).normalized() * sqrt(maxf(.0, a * a - along * along))
		var lower := reach * axis - upper
		turn = Quaternion(first / a, upper.normalized())
		pull = Quaternion(last / b, lower.normalized())
	turn = _follow(_turn[index], turn, limit)
	pull = _follow(_pull[index], pull, limit)
	_turn[index] = turn
	_pull[index] = pull
	if _bones != null:
		_bones.fold(rig, shoulder.origin, elbow.origin, turn, pull)
		return
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(arm.x)).basis.orthonormalized()
	var top := Basis(turn) * shoulder.basis.orthonormalized()
	var bottom := Basis(pull) * elbow.basis.orthonormalized()
	if _hand:
		# Retain the direction of the knuckles as the forearm folds.
		var align := pull.slerp(Quaternion.IDENTITY, .75)
		var desired := Basis(align) * rig.get_bone_global_pose(arm.z).basis.orthonormalized()
		var forearm := rig.get_bone_global_pose(rig.get_bone_parent(arm.z)).basis.orthonormalized()
		rig.set_bone_pose_rotation(arm.z, ((Basis(pull) * forearm).transposed() * desired).get_rotation_quaternion())
	rig.set_bone_pose_rotation(arm.x, (parent.transposed() * top).get_rotation_quaternion())
	rig.set_bone_pose_rotation(arm.y, (top.transposed() * bottom).get_rotation_quaternion())
