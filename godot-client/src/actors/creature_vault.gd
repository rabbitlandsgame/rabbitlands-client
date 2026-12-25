extends RefCounted
## Shape the silhouette while the feet are off the ground. The supporting
## foot leaves last and leads on the return. The imp opens its small wings
## for lift and folds them on landing. This rig has no free flight cycle.
const Pounce := preload("res://src/actors/creature_pounce.gd")

# Local pitch in degrees, on the approach and on the return respectively.
const TUCK := {
	"coal_kobold": {
		"back_leg_upper_l": Vector2(-29, 10), "back_leg_lower_l": Vector2(35, 6),
		"back_leg_upper_r": Vector2(11, -26), "back_leg_upper_r_2": Vector2(10, 32),
		"tail_1_2": Vector2(5, 8), "tail_3_2": Vector2(-4, -6),
		"spine_3": Vector2(-9, 8),
	},
	"gremlin": {
		"leg_a_l_01": Vector2(-26, 12), "leg_a_l_02": Vector2(27, 7),
		"leg_a_r_01": Vector2(12, -25), "leg_a_r_02": Vector2(7, 29),
		"spine_02": Vector2(7, -8),
	},
	"imp": {
		"leg_a_l_01": Vector2(11, -24), "leg_a_l_02": Vector2(18, 35),
		"leg_a_r_01": Vector2(-28, 12), "leg_a_r_02": Vector2(36, 18),
		"tail_03": Vector2(-11, 6),
		"wing_1_l_01": Vector2(16, 13), "wing_1_r_01": Vector2(16, 13),
		"wing_1_l_02": Vector2(-9, -6), "wing_1_r_02": Vector2(-9, -6),
	},
	"plains_griffin": {
		"RL_Plains_Folded_Mantle_Tips": Vector2(17, 14),
	},
}

# The faun keeps both feet planted. Counter-rotate at
# the elbow to keep the hand on the strike line as the shoulders turn.
const REACH := {
	"russet_faun": {
		"spine_3": Vector2(19, 25), "arm_upper_r": Vector2(-24, -24),
		"arm_lower_r": Vector2(3, -9), "head": Vector2(-14, -21),
	},
}

static func build(id: String, source: Animation, clip: Animation, rig: Skeleton3D,
		tracks: Dictionary, base: String) -> void:
	var fold := id in TUCK
	var links: Dictionary = TUCK[id] if fold else REACH[id]
	var interval: Vector4i = Pounce.BOUNDS[id][0] if fold else Vector4i.ZERO
	for joint: String in links:
		var bone := rig.find_bone(joint)
		if bone < 0:
			continue
		var rest := rig.get_bone_rest(bone).basis.get_rotation_quaternion()
		var parent := rig.get_bone_parent(bone)
		var frame := rig.get_bone_global_rest(parent).basis.orthonormalized().transposed()
		var weight: Vector2 = links[joint]
		var existing := tracks.has(joint)
		var track: int = tracks.get(joint, -1)
		if not existing:
			track = clip.add_track(Animation.TYPE_ROTATION_3D)
			clip.track_set_path(track, NodePath(base + ":" + joint))
		var count := source.track_get_key_count(track) if existing else 49
		for key in count:
			var time := source.track_get_key_time(track, key) if existing else clip.length * key / 48.
			var tick := 120.0 * time / clip.length
			var pitch := .0
			var yaw := .0
			if fold:
				var up := _lift(interval.x, interval.y, tick)
				var back := _lift(interval.z, interval.w, tick)
				pitch = weight.dot(Vector2(up, back))
				if joint.begins_with("wing_1_"):
					var side := -1.0 if "_l_" in joint else 1.0
					var spread := -22.0 if joint.ends_with("01") else 10.0
					yaw = side * spread * (up + back)
			else:
				var extend := smoothstep(24., 36., tick) - smoothstep(43., 59., tick)
				pitch = weight.x * extend
				yaw = weight.y * extend
			var turn := Quaternion(frame.y, deg_to_rad(yaw)) * Quaternion(frame.x, deg_to_rad(pitch))
			var pose := source.rotation_track_interpolate(track, time) if existing else rest
			clip.rotation_track_insert_key(track, time, (turn * pose).normalized())

static func _lift(start: float, end: float, tick: float) -> float:
	var u := clampf((tick - start) / (end - start), .0, 1.)
	return 4.0 * u * (1.0 - u)
