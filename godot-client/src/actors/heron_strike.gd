extends RefCounted
## Plant the wading feet and lower the hips into the thrust. The head on
## these rigs is attached directly to the neck base, alongside a parallel
## chain shaping the S curve. Turn both, then bring the bill level last.

const Foothold := preload("res://src/actors/creature_foothold.gd")

# Neck yaw and pitch and final bill pitch in degrees. Crouch offsets
# are in local millimetres at the native asset's scale.
const PECK := {
	"moor_heron": [Vector3(-19, 11, -43), Vector3(-17, -55, 142)],
	"swamp_heron": [Vector3(0, 30, -39), Vector3(0, -57, 130)],
	"coralcrest_heron": [Vector3(-9, 2, -51), Vector3(0, -96, 209)],
	"suncrest_heron": [Vector3(0, 25, -36), Vector3(0, -66, 146)],
}

static func build(id: String, source: Animation, clip: Animation, rig: Skeleton3D, tracks: Dictionary) -> void:
	for name: StringName in [&"hips", &"spine_2", &"spine_3", &"head"]:
		if not tracks.has(name):
			return
	var root := source.find_track(source.track_get_path(tracks[&"hips"]), Animation.TYPE_POSITION_3D)
	if root < 0:
		return
	var neck: int = tracks[&"spine_3"]
	var head: int = tracks[&"head"]
	var path := PackedInt32Array()
	var parent := rig.get_bone_parent(rig.find_bone("spine_3"))
	while parent >= 0:
		path.insert(0, parent)
		parent = rig.get_bone_parent(parent)
	var legs: Array[Vector3i] = []
	for side: String in ["L", "R"]:
		var foot := rig.find_bone("AnkleLeg_" + side if id == "swamp_heron" else "HeronPhysical_" + side + "_Foot")
		if foot < 0:
			return
		var ankle := rig.get_bone_parent(foot)
		var knee := rig.get_bone_parent(ankle)
		if not tracks.has(rig.get_bone_name(knee)) or not tracks.has(rig.get_bone_name(ankle)) \
				or not tracks.has(rig.get_bone_name(foot)):
			return
		legs.append(Vector3i(knee, ankle, foot))
	var angles: Vector3 = PECK[id][0]
	var reach: Vector3 = PECK[id][1] * .001
	for key in source.track_get_key_count(root):
		var time := source.track_get_key_time(root, key)
		var t := 120.0 * time / source.length
		var weight := smoothstep(15., 39., t) - smoothstep(56., 83., t)
		if weight <= 0.:
			continue
		var pos: Vector3 = source.track_get_key_value(root, key)
		var shift := reach * weight
		clip.track_set_key_value(root, key, pos + shift)
		var hips := source.rotation_track_interpolate(tracks[&"hips"], time)
		# The long tail feathers sweep close to the ground. Raise the
		# fan in counterbalance as the bird sinks onto its hocks.
		if tracks.has(&"tail_1"):
			var tail: int = tracks[&"tail_1"]
			var lift := Quaternion(hips.inverse() * Vector3.RIGHT, atan2(-shift.y, .41))
			var spread := source.rotation_track_interpolate(tail, time)
			clip.rotation_track_insert_key(tail, time, (lift * spread).normalized())
		for leg in legs:
			Foothold.plant(source, clip, rig, tracks, leg, time, hips, shift)
		var chest := Quaternion.IDENTITY
		for bone in path:
			var idx: int = tracks.get(rig.get_bone_name(bone), -1)
			chest *= source.rotation_track_interpolate(idx, time) if idx >= 0 \
				else rig.get_bone_rest(bone).basis.get_rotation_quaternion()
		var swivel := Quaternion(Vector3.UP, deg_to_rad(weight * angles.x))
		var thrust := swivel * Quaternion(Vector3.RIGHT, deg_to_rad(weight * angles.y))
		var point := smoothstep(19., 40., t) - smoothstep(56., 81., t)
		var bill := swivel * Quaternion(Vector3.RIGHT, deg_to_rad(point * angles.z))
		var bend := chest * source.rotation_track_interpolate(neck, time)
		var look := bend * source.rotation_track_interpolate(head, time)
		clip.rotation_track_insert_key(neck, time, (chest.inverse() * thrust * bend).normalized())
		clip.rotation_track_insert_key(head, time, ((thrust * bend).inverse() * bill * look).normalized())

# A rider presenting a flank is closer than the centre of the next
# tile. Fold the neck back and steepen the jab as one movement. The
# extension is greatest near the middle of the peck.
var _neck := -1
var _bill := -1
var _angle := 0.
var _up := 0.

func bind(id: String, rig: Skeleton3D, mount: String, room: float) -> bool:
	_neck = rig.find_bone("spine_3")
	_bill = rig.find_bone("head")
	if _neck < 0 or _bill < 0:
		return false
	# The bill passes between a tall animal's legs at its normal
	# height. Aim for the leading edge of the chest or the saddle.
	var low := id == "coralcrest_heron"
	if mount == "cheetah":
		_up = deg_to_rad(30. if low else 17.)
	else:
		match mount:
			"moor_pony":
				room += .16
				_up = .23 if low else .10
			"crystalback_tortoise":
				room += .12 if low else .21
				_up = .0 if low else -.19
			"cave_salamander":
				if not low:
					room += .21
					_up = -.36
			"rabbit", "golden_plains_horse":
				room += .14 if mount == "golden_plains_horse" else .06
				_up = .21 if low else .08
			"jadefeather_raptor":
				room += .20 if room < .60 else .04
				_up = .42 if low else .11
			"lantern_stag":
				room -= .11
		# Treat the neck and bill as two links of a folded arm.
		var span := clampf((room + .04 - .14) / .86, .32, 1.)
		_angle = clampf(acos(span) - .23, .0, 1.02)
	return absf(_up) + _angle > .001

func adjust(rig: Skeleton3D, t: float, start: float) -> void:
	var tick := t * 120.
	var weight := smoothstep(start, start + .09, t) * (smoothstep(14., 39., tick) - smoothstep(56., 84., tick))
	if weight < .0001:
		return
	var lift := Quaternion(Vector3.LEFT, weight * (_angle + _up))
	var point := Quaternion(Vector3.RIGHT, weight * (_angle - _up))
	var chest := rig.get_bone_global_pose(rig.get_bone_parent(_neck)).basis.orthonormalized().get_rotation_quaternion()
	var bend := chest * rig.get_bone_pose_rotation(_neck)
	var look := bend * rig.get_bone_pose_rotation(_bill)
	rig.set_bone_pose_rotation(_neck, (chest.inverse() * lift * bend).normalized())
	rig.set_bone_pose_rotation(_bill, ((lift * bend).inverse() * point * look).normalized())
