extends RefCounted
## This skeleton deliberately falls into separate pieces on death. Each
## rigid bone or group has its own top-level track. Move the rib cage and
## arms about the lumbar joint, then open the striking shoulder. Keep the
## finger bones together and leave the pelvis, feet and collapse alone.
const CHEST := [0, 1, 3, 4, 5, 10, 13, 15, 18, 20, 21, 25]
const FIST := [9, 12, 16, 19, 22, 23, 24]
# Joint centres in the local frame of each separate arm mesh.
const SHOULDER := Vector3(.016, .061, .001)
const ELBOW := Vector3(.004, .060, -.025)
var _pieces := PackedInt32Array()

static func build(source: Animation, clip: Animation, tracks: Dictionary) -> void:
	var parts := {}
	var positions := {}
	for index: int in CHEST + FIST + [2]:
		var piece := StringName("RL_SkeletonIsland_%02d" % index)
		if not tracks.has(piece):
			return
		var rotation: int = tracks[piece]
		var position := source.find_track(source.track_get_path(rotation), Animation.TYPE_POSITION_3D)
		if position < 0:
			return
		parts[index] = rotation
		positions[index] = position
	for key in source.track_get_key_count(positions[0]):
		var time := source.track_get_key_time(positions[0], key)
		var t := 120. * time / source.length
		var weight := smoothstep(23., 47., t) - smoothstep(54., 89., t)
		if weight < .0001:
			continue
		var body := Quaternion(Vector3.UP, deg_to_rad(27. * weight))
		var reach := Quaternion(Vector3.RIGHT, deg_to_rad(31. * weight))
		var tilt := body * reach
		var base := source.position_track_interpolate(positions[2], time) + Vector3.UP * .044
		var link := _pivot(base, tilt)
		# The swing continues across the sternum while the torso comes
		# back up. Keep the knuckles and the gaze level at contact.
		var shoulder := source.position_track_interpolate(positions[9], time) \
			+ source.rotation_track_interpolate(parts[9], time) * SHOULDER
		var lift := smoothstep(25., 45., t) - smoothstep(54., 81., t)
		var direction := body * Quaternion(Vector3.RIGHT, deg_to_rad(31. * weight - 28. * lift))
		var swing := _pivot(link * shoulder, direction * tilt.inverse()) * link
		var jaw := source.position_track_interpolate(positions[5], time)
		var face := _pivot(link * jaw, Quaternion.IDENTITY.slerp(tilt.inverse(), .64)) * link
		for part: int in parts:
			if part == 2:
				continue
			var turn := swing if part in FIST else (face if part == 1 or part == 5 else link)
			var point := source.position_track_interpolate(positions[part], time)
			var rotation := source.rotation_track_interpolate(parts[part], time)
			var next := turn.basis.get_rotation_quaternion() * rotation
			clip.position_track_insert_key(positions[part], time, turn * point)
			clip.rotation_track_insert_key(parts[part], time, next.normalized())

static func _pivot(origin: Vector3, turn: Quaternion) -> Transform3D:
	return Transform3D(Basis(turn), origin - turn * origin)

func bind(rig: Skeleton3D) -> Vector3i:
	for part: int in FIST:
		var bone := rig.find_bone("RL_SkeletonIsland_%02d" % part)
		if bone < 0 or rig.get_bone_parent(bone) >= 0:
			return Vector3i(-1, -1, -1)
		_pieces.append(bone)
	return Vector3i(_pieces[0], _pieces[2], _pieces[1])

# Pivot every finger about the same elbow as the forearm.
func fold(rig: Skeleton3D, top: Vector3, mid: Vector3, turn: Quaternion, pull: Quaternion) -> void:
	var upper := _pivot(top, turn)
	var forearm := _pivot(mid, pull)
	forearm.origin += upper * mid - mid
	for bone in _pieces:
		var link := upper if bone == _pieces[0] else forearm
		rig.set_bone_pose(bone, link * rig.get_bone_pose(bone))
