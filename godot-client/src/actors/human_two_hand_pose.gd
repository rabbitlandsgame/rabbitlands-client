extends RefCounted
## Two hands on one weapon. The right hand carries the socket, the left
## closes around a second point on the same shaft. Keep the clip's stance,
## shoulder turn and contact markers. Only the arms and left fingers change.

const GRIP := preload("res://src/actors/human_grip.gd")
const GROUND := [&"sit", &"seated_idle", &"stand"]
const CARRY := [&"idle", &"alternate_idle", &"turn", &"walk", &"run"] + GROUND
const RIGHT_PALM := Vector3(-.032, .081, 0.0)

# Keys give the right grip relative to the shoulder midpoint in meters,
# then shaft yaw, pitch and right and left elbow swivels in degrees.
# Load above the shoulder and follow across the far hip. Keep the
# contact poses and reach unchanged so the visual hit stays on the mark.
const SWORD_READY := [Vector3(.030, -.255, .430), Vector4(-12, 55, 40, 43)]
const SWORD_RAISE := [Vector3(-.111, -.025, .397), Vector4(-76, 60, 37, 74)]
const SWORD_HIGH := [Vector3(-.186, .164, .364), Vector4(-122, 53, 25, 90)]
const SWORD_FALL := [Vector3(-.107, -.087, .401), Vector4(-65, 43, 29, 108)]
const SWORD_CONTACT := [Vector3(.010, -.303, .394), Vector4(-3, 18, 65, 87)]
const SWORD_PASS := [Vector3(.125, -.333, .377), Vector4(34, 15, 108, 69)]
const SWORD_LOW := [Vector3(.190, -.321, .353), Vector4(56, 13, 123, 66)]
const SWORD := {
	"gap": .113,
	"ready": SWORD_READY,
	"rest": [Vector3(0.071, -0.352, 0.420), Vector4(-46, 26, 39, 98)],
	"travel": [Vector3(0.014, -0.238, 0.421), Vector4(-39, 52, 50, 69)],
	"lift": [[0.0, SWORD_READY], [.55, SWORD_RAISE], [1.0, SWORD_HIGH]],
	"lower": [[0.0, SWORD_READY], [1.0, SWORD_LOW]],
	"stroke": [[-.145, SWORD_HIGH], [-.062, SWORD_FALL], [0.0, SWORD_CONTACT], [.055, SWORD_PASS], [.143, SWORD_LOW]],
}

const MAUL_READY := [Vector3(.05, -.21, .50), Vector4(-22, 56, 50, 49)]
const MAUL_RAISE := [Vector3(-.064, -.014, .435), Vector4(-69, 57, 39, 70)]
const MAUL_HIGH := [Vector3(-.130, .182, .379), Vector4(-118, 53, 26, 80)]
const MAUL_FALL := [Vector3(-.048, -.102, .445), Vector4(-57, 40, 30, 103)]
const MAUL_CONTACT := [Vector3(.079, -.192, .495), Vector4(-6, 24, 57, 105)]
const MAUL_PASS := [Vector3(.155, -.237, .456), Vector4(26, 21, 89, 79)]
const MAUL_LOW := [Vector3(.194, -.264, .421), Vector4(49, 17, 104, 71)]
const MAUL := {
	"gap": .131,
	"ready": MAUL_READY,
	"rest": [Vector3(0.091, -0.332, 0.469), Vector4(-43, 25, 42, 97)],
	"travel": [Vector3(0.051, -0.212, 0.455), Vector4(-38, 51, 54, 76)],
	"lift": [[0.0, MAUL_READY], [.55, MAUL_RAISE], [1.0, MAUL_HIGH]],
	"lower": [[0.0, MAUL_READY], [1.0, MAUL_LOW]],
	"stroke": [[-.145, MAUL_HIGH], [-.062, MAUL_FALL], [0.0, MAUL_CONTACT], [.055, MAUL_PASS], [.143, MAUL_LOW]],
}

# Keep the butt of the shaft outside the hip through both thrusts.
const LONG_READY := [Vector3(.144, -.219, .492), Vector4(-28, 35, 64, 61)]
const LONG_HIGH := [Vector3(.052, -.018, .344), Vector4(-73, 34, 48, 103)]
const LONG_CONTACT := [Vector3(.185, -.251, .529), Vector4(-12, 13, 67, 111)]
const LONG_DRIVE := [Vector3(.214, -.284, .5), Vector4(-4, 5, 72, 128)]
const LONG_LOW := [Vector3(.249, -.311, .372), Vector4(-9, -8, 76, 145)]
const LONG := {
	"gap": .283,
	"ready": LONG_READY,
	"rest": [Vector3(0.049, -0.305, 0.464), Vector4(-48, 27, 43, 93)],
	"travel": [Vector3(0.057, -0.164, 0.430), Vector4(-50, 38, 51, 81)],
	"lift": [[0.0, LONG_READY], [1.0, LONG_HIGH]],
	"lower": [[0.0, LONG_READY], [1.0, LONG_LOW]],
	"stroke": [[-.145, LONG_HIGH], [0.0, LONG_CONTACT], [.055, LONG_DRIVE], [.143, LONG_LOW]],
}

const SHORT_READY := [Vector3(.132, -.205, .452), Vector4(-30, 45, 67, 63)]
const SHORT_HIGH := [Vector3(.066, -.095, .319), Vector4(-67, 34, 40, 116)]
const SHORT_CONTACT := [Vector3(.184, -.246, .456), Vector4(-12, 19, 71, 112)]
const SHORT_DRIVE := [Vector3(.220, -.27, .445), Vector4(-3, 11, 86, 128)]
const SHORT_LOW := [Vector3(.244, -.307, .376), Vector4(-6, 2, 90, 141)]
const SHORT := {
	"gap": .131,
	"ready": SHORT_READY,
	"rest": [Vector3(0.114, -0.317, 0.445), Vector4(-45, 24, 46, 96)],
	"travel": [Vector3(0.081, -0.196, 0.426), Vector4(-46, 45, 49, 76)],
	"lift": [[0.0, SHORT_READY], [1.0, SHORT_HIGH]],
	"lower": [[0.0, SHORT_READY], [1.0, SHORT_LOW]],
	"stroke": [[-.145, SHORT_HIGH], [0.0, SHORT_CONTACT], [.055, SHORT_DRIVE], [.143, SHORT_LOW]],
}

# Visual ID to path and support grip radii, index through pinky, in mm.
const SUPPORT := {
	132: [MAUL, Vector4(12.4, 13.4, 15.2, 15.8)],
	134: [LONG, Vector4(13.4, 14.0, 16.2, 14.0)],
	135: [LONG, Vector4(14.2, 16.4, 14.2, 12.8)],
	136: [LONG, Vector4(16.4, 16.2, 16.4, 16.4)],
	137: [LONG, Vector4(16.8, 16.4, 16.2, 15.8)],
	138: [LONG, Vector4(15.6, 16.2, 15.4, 16.8)],
	144: [SWORD, Vector4(13.2, 14.0, 15.2, 16.8)],
	145: [SWORD, Vector4(14.6, 13.8, 12.4, 13.4)],
	146: [SWORD, Vector4(13.8, 13.6, 13.8, 16.0)],
	147: [SWORD, Vector4(16.4, 17.2, 16.6, 16.4)],
	148: [SWORD, Vector4(14.6, 16.8, 14.6, 16.8)],
	149: [LONG, Vector4(15.0, 15.2, 15.2, 15.2)],
	150: [LONG, Vector4(13.6, 13.6, 14.0, 14.0)],
	151: [LONG, Vector4(14.6, 14.6, 15.6, 16.0)],
	152: [LONG, Vector4(15.4, 15.0, 15.2, 15.6)],
	153: [LONG, Vector4(15.6, 14.8, 15.2, 14.8)],
	154: [LONG, Vector4(12.4, 14.4, 16.6, 14.4)],
	155: [LONG, Vector4(16.4, 16.6, 16.4, 16.0)],
	156: [LONG, Vector4(13.6, 13.8, 14.0, 13.8)],
	157: [LONG, Vector4(16.2, 16.8, 16.8, 16.8)],
	158: [SHORT, Vector4(12.4, 13.6, 15.8, 13.8)],
	159: [MAUL, Vector4(12.8, 13.8, 15.2, 16.4)],
	160: [LONG, Vector4(15.8, 16.2, 16.2, 16.2)],
	161: [MAUL, Vector4(14.0, 14.6, 15.2, 15.4)],
	163: [LONG, Vector4(15.6, 16.0, 16.0, 15.8)],
	169: [LONG, Vector4(15.0, 14.4, 14.6, 14.2)],
	171: [LONG, Vector4(14.0, 14.8, 14.8, 15.0)],
	172: [LONG, Vector4(12.4, 12.4, 12.4, 12.4)],
	173: [LONG, Vector4(12.4, 12.4, 14.4, 16.6)],
	179: [SHORT, Vector4(15.8, 15.8, 16.4, 16.8)],
	181: [MAUL, Vector4(12.8, 13.4, 14.6, 16.8)],
	182: [MAUL, Vector4(16.8, 17.2, 16.8, 17.0)],
	186: [SHORT, Vector4(13.2, 14.4, 16.6, 14.4)],
	187: [LONG, Vector4(15.4, 15.2, 15.6, 15.6)],
	189: [SHORT, Vector4(12.4, 13.4, 13.8, 13.2)],
	190: [MAUL, Vector4(13.6, 15.6, 15.2, 17.4)],
	192: [MAUL, Vector4(14.8, 17.0, 15.0, 16.8)],
	193: [SHORT, Vector4(14.6, 14.0, 14.0, 14.4)],
}

var visual: int
var weight := 0.0
var _path: Dictionary
var _position: Vector3
var _angles: Vector4
var _last_clip := &""
var _from: Vector3
var _from_angles: Vector4
var _mix := 1.0
var _right: Vector3i
var _left: Vector3i
var _fingers: Array = []


func _init(rig: Skeleton3D, item: int, male: bool) -> void:
	visual = item
	_path = SUPPORT[item][0]
	_ready_pose()
	_right = arm_indices(rig, "r")
	_left = arm_indices(rig, "l")
	var grip := GRIP.pose_for_opening(male, "l", SUPPORT[item][1])
	for name: String in grip:
		var bone := rig.find_bone(name)
		if bone >= 0:
			_fingers.append([bone, grip[name]])


static func arm_indices(rig: Skeleton3D, side: String) -> Vector3i:
	return Vector3i(rig.find_bone("upperarm_" + side), rig.find_bone("lowerarm_" + side),
		rig.find_bone("hand_" + side))


func engaged(actor: ReplicatedActor3D, guard: bool) -> bool:
	return (guard or actor.current_action in CARRY) and actor.animation_player != null \
			and not is_instance_valid(actor._mount_visual) and _left[_left.min_axis_index()] >= 0 \
			and _right[_right.min_axis_index()] >= 0


func resume(active: bool) -> void:
	weight = 1.0 if active else 0.0
	_last_clip = &""


func apply(actor: ReplicatedActor3D, rig: Skeleton3D, delta: float, engage: bool) -> void:
	var player := actor.animation_player
	if player == null or is_instance_valid(actor._mount_visual):
		resume(false)
		return
	var fade := actor.action_crossfade_seconds
	var target := 1.0 if engage else 0.0
	weight = move_toward(weight, target, maxf(delta, 0.0) / fade) if fade > 0.0 else target
	if weight <= 0.0:
		_last_clip = &""
		_mix = 1.0
		return
	if engage:
		# A second strike can interrupt the first halfway through a cut.
		# Blend one shared path so neither fist slips off the weapon.
		if _last_clip != player.assigned_animation:
			_mix = 0.0 if not _last_clip.is_empty() and fade > 0.0 else 1.0
			_from = _position
			_from_angles = _angles
			_last_clip = player.assigned_animation
		var phase := player.current_animation_position / maxf(.001, player.current_animation_length)
		_sample(actor.current_action, phase)
		if actor.current_action in GROUND:
			# Lift both hands over the knees, then rest the haft across the lap.
			var seated := smoothstep(.06, .46, actor.ground_sit_phase())
			_position = _position.lerp(Vector3(-.45 * float(_path.gap), -.203, .481), seated)
			_angles = _angles.lerp(Vector4(-94, 5, 14, 12), seated)
		# Sweep the second blade outside the arm.
		if visual == 171:
			_angles.x -= 10.0
			_position += Vector3(.020, .010, -.008)
		elif visual == 179:
			_angles.x -= 5.0
			_position.x += .023
		if _mix < 1.0:
			_mix = minf(1.0, _mix + maxf(0.0, delta) / fade) if fade > 0.0 else 1.0
			var u := smoothstep(0.0, 1.0, _mix)
			_position = _from.lerp(_position, u)
			# Carry the pommel around the breastplate when returning across
			# the body instead of pulling it through the chest.
			var across := smoothstep(19.0, 47.0, absf(_from_angles.x - _angles.x))
			_angles = _from_angles.lerp(_angles, u)
			_position.z += .038 * 4.0 * u * (1.0 - u) * across
	var amount := smoothstep(0.0, 1.0, weight)
	var right := rig.get_bone_global_pose(_right.x).origin
	var left := rig.get_bone_global_pose(_left.x).origin
	var yaw := deg_to_rad(_angles.x)
	var pitch := deg_to_rad(_angles.y)
	var shaft := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	var grip := (right + left) * .5 + _position
	place(rig, _right, right, RIGHT_PALM, grip, shaft, deg_to_rad(_angles.z), amount)
	place(rig, _left, left, GRIP.LEFT_PALM, grip - shaft * float(_path.gap), shaft, deg_to_rad(_angles.w), amount)
	if actor.hand_detail_full():
		for pair: Array in _fingers:
			var bone: int = pair[0]
			rig.set_bone_pose_rotation(bone, pair[1] if amount >= 1.0 else
				rig.get_bone_pose_rotation(bone).slerp(pair[1], amount))


func _ready_pose() -> void:
	_position = _path.ready[0]
	_angles = _path.ready[1]


func _sample(action: StringName, phase: float) -> void:
	if action in CARRY:
		var stride := action in [&"walk", &"run"]
		var a := phase * TAU
		var pace := 1.0 if action == &"run" else .6
		var t := pace if stride else 0.0
		var seat: Vector3 = _path.rest[0]
		var rest: Vector4 = _path.rest[1]
		_position = seat.lerp(_path.travel[0], t)
		_angles = rest.lerp(_path.travel[1], t)
		if stride:
			_position += Vector3(.010 * sin(a), -.012 * cos(2.0 * a), -.009 * sin(2.0 * a)) * t
			_angles += Vector4(-4.0 * cos(a), 1.5 * sin(2.0 * a), 0, 0) * t
		else:
			_position += Vector3(.002 * sin(a), .004 * cos(a), 0.0)
			_angles += Vector4(.52 * cos(a), .78 * sin(a), 0, 0)
		return
	if action == &"combat_idle":
		_ready_pose()
		return
	var reversed := action in [&"attack_secondary", &"attack_flurry_secondary"]
	if action in [&"attack_flurry", &"attack_flurry_secondary"]:
		# Keep the blade moving through both contacts and turn it around
		# only once. Match the markers from HumanAttackLibrary.
		if phase < .45:
			_arc(phase, reversed, .183, .292, .45)
		else:
			_arc(phase, not reversed, .45, .62, .735)
		return
	# Spend longer winding up, then drive through in a shorter interval.
	# The animation and simulation still share the original contact time.
	_arc(phase * HumanAttackLibrary.DURATION, reversed, .236,
		HumanAttackLibrary.CONTACT, .468, HumanAttackLibrary.DURATION)


func _arc(time: float, reversed: bool, start: float, hit: float, finish: float, duration := 1.0) -> void:
	if time < start:
		_curve(_path.lower if reversed else _path.lift, time / start)
	elif time < finish:
		var distance := (time - hit) / (hit - start if time < hit else finish - hit)
		if reversed:
			distance = -distance
		_curve(_path.stroke, distance * (.145 if distance < 0.0 else .143))
	else:
		_curve(_path.lift if reversed else _path.lower, clampf((duration - time) / (duration - finish), 0.0, 1.0))


func _curve(keys: Array, time: float) -> void:
	var i := 0
	while i < keys.size() - 2 and time > keys[i + 1][0]:
		i += 1
	var span: float = keys[i + 1][0] - keys[i][0]
	var t := clampf((time - keys[i][0]) / span, 0.0, 1.0)
	var u := 1.0 - t
	var h := t * t * (3.0 - 2.0 * t)
	var p: Vector3 = keys[i][1][0]
	var a: Vector4 = keys[i][1][1]
	_position = p.lerp(keys[i + 1][1][0], h)
	_angles = a.lerp(keys[i + 1][1][1], h)
	# Match velocity through a strike. Come to rest at a reversal.
	for k: int in range(i, i + 2):
		if k == 0 or k == keys.size() - 1:
			continue
		var factor: float = span * (t * u * u if k == i else -t * t * u) / (keys[k + 1][0] - keys[k - 1][0])
		var before: Array = keys[k - 1][1]
		var here: Array = keys[k][1]
		var after: Array = keys[k + 1][1]
		for j: int in 4:
			if j < 3:
				_position[j] += factor * _slope(before[0][j], here[0][j], after[0][j])
			_angles[j] += factor * _slope(before[1][j], here[1][j], after[1][j])


static func _slope(before: float, here: float, after: float) -> float:
	return after - before if (here - before) * (after - here) > 0.0 else 0.0


## Intersect the upper arm and grip reach spheres. The hand is offset
## from the wrist, so its reach depends on the angle to the shaft. Resolve
## that short offset without stretching either bone or sliding the grip.
static func place(rig: Skeleton3D, arm: Vector3i, shoulder: Vector3, palm: Vector3,
		grip: Vector3, shaft: Vector3, swivel: float, amount: float) -> void:
	var upper := rig.get_bone_rest(arm.y).origin.length()
	var lower := rig.get_bone_rest(arm.z).origin.length()
	var reach := grip - shoulder
	var distance := reach.length()
	var axis := reach.normalized()
	var pole := Vector3(signf(palm.x) * sin(swivel), -cos(swivel), -.32).slide(axis).normalized()
	if pole.is_zero_approx() or distance < .01:
		return
	var radius_sq := lower * lower + palm.length_squared()
	var span_sq := radius_sq + 2.0 * palm.y * lower
	var elbow := shoulder
	# Steep follow-through angles can need more iterations. Stop early
	# when the projected wrist has settled, including at the ready pose.
	for i: int in 10:
		var previous := span_sq
		var along := clampf((distance * distance + upper * upper - span_sq) / (2.0 * distance), -upper, upper)
		elbow = shoulder + axis * along + pole * sqrt(maxf(0.0, upper * upper - along * along))
		var projected := (grip - elbow).dot(shaft)
		span_sq = radius_sq + 2.0 * palm.y * sqrt(maxf(0.0, lower * lower - projected * projected))
		if absf(span_sq - previous) < .0000001:
			break
	var across := (grip - elbow).slide(shaft)
	var offset := asin(clampf(palm.x / maxf(.001, across.length()), -1.0, 1.0))
	var fingers := across.normalized().rotated(shaft, offset)
	var hand := Basis(fingers.cross(shaft), fingers, shaft)
	var wrist := grip - hand * palm
	orient_arm(rig, arm, shoulder, elbow, wrist, hand, amount)


static func orient_arm(rig: Skeleton3D, arm: Vector3i, shoulder: Vector3, elbow: Vector3,
		wrist: Vector3, hand: Basis, amount: float) -> void:
	var bicep := (elbow - shoulder).normalized()
	var forearm := (wrist - elbow).normalized()
	var hinge := bicep.cross(forearm).normalized()
	if hinge.is_zero_approx() or hand.y.is_zero_approx():
		return
	# Distribute pronation along the sleeves, keeping the elbow hinge
	# stable while the fingers turn all the way around the hilt.
	var roll := hinge.signed_angle_to(hand.x, forearm)
	var top := Basis(bicep, .15 * roll) * Basis(hinge, bicep, hinge.cross(bicep))
	var bottom := Basis(forearm, .79 * roll) * Basis(hinge, forearm, hinge.cross(forearm))
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(arm.x)).basis.orthonormalized()
	turn(rig, arm.x, parent.transposed() * top, amount)
	turn(rig, arm.y, top.transposed() * bottom, amount)
	turn(rig, arm.z, bottom.transposed() * hand, amount)


static func turn(rig: Skeleton3D, bone: int, orientation: Basis, amount: float) -> void:
	var target := orientation.orthonormalized().get_rotation_quaternion()
	if amount < 1.0:
		target = rig.get_bone_pose_rotation(bone).slerp(target, amount)
	rig.set_bone_pose_rotation(bone, target)
