extends RefCounted
## Correct local clearances instead of lifting a planted actor because a
## trailing hem or a tail dipped below the soles. Angles are local rotation
## vectors in degrees. Offsets are millimetres on the source skeleton.
## A window starts, reaches full weight, releases and ends over 120 ticks
## of normalized clip time. Travel loops without a window keep a steady fit.
const BENDS := {
	"giant_wasp": {
		&"death": [["RL_Wasp_Abdomen", Vector3(1.27, 0, 0), Vector4(44, 79, 83, 98)]],
	},
	"glacier_titan": {
		&"run": [["Bone_019", Vector3(4.7, -.7, -1.2)]],
	},
	"crimson_duelist": {
		&"run": [["Bone_007", Vector3(-1, 1.3, -2.3)]],
	},
	"drowned_pirate": {
		&"run": [["Bone_017", Vector3(5.5, -2.3, -3.3)]],
	},
	"heartwood_treant": {
		&"death": [["front_leg_lower_l", Vector3(1.85, -.8, .4), Vector4(48, 58, 75, 90)]],
	},
	"thornwood_dryad_queen": {
		&"death": [["foot_l", Vector3(3.7, -1.3, 1.7), Vector4(20, 33, 71, 83)]],
	},
	"moss_bugbear": {
		&"death": [["arm_lower_r", Vector3(5.5, -2.2, 5.4), Vector4(68, 77, 83, 92)]],
	},
}
const OFFSETS := {
	"moors_spectral_knight": {
		&"run": [
			["Bone_011", Vector3(0, 55, 0)],
			["Bone_015", Vector3(0, 50, 0)],
			["Bone_020", Vector3(0, 30, 0)],
		],
	},
	"verdant_treant": {
		&"walk": [["Bone_007", Vector3(18.5, -11.2, -6), Vector4(38, 49, 70, 84)]],
		&"run": [["Bone_007", Vector3(24, -13.6, -8.3), Vector4(39, 50, 71, 85)]],
	},
	"autumn_bark_treant": {
		&"walk": [
			["back_leg_lower_l", Vector3(2.6, -14.6, 1.5)],
			["back_leg_lower_r", Vector3(-3.8, -19.9, 1.4)],
		],
		&"run": [
			["back_leg_lower_l", Vector3(7.2, -22.4, -3.2)],
			["back_leg_lower_r", Vector3(-7.5, -25.8, -2.4)],
		],
	},
	"thornwood_dryad_queen": {
		&"attack_primary": [
			["calf_l", Vector3(3.4, -16.4, -2.7), Vector4(27, 37, 55, 71)],
			["calf_r", Vector3(4.5, -12.8, -3.1), Vector4(27, 37, 55, 71)],
		],
	},
}

static func build(id: String, player: AnimationPlayer, resolver: AnimationResolver,
		library: AnimationLibrary, skeleton: Skeleton3D) -> void:
	if skeleton == null or not player.has_animation(&"RESET"):
		return
	var reset := player.get_animation(&"RESET")
	for rules: Dictionary in [BENDS, OFFSETS]:
		if not rules.has(id):
			continue
		for action: StringName in rules[id]:
			var name := resolver.clip_for_action(action)
			if not player.has_animation(name):
				continue
			var owned := library.has_animation(action)
			var clip := library.get_animation(action) if owned else player.get_animation(name).duplicate() as Animation
			for key: Array in rules[id][action]:
				var path := _path(reset, key[0])
				if path.is_empty():
					continue
				if rules == BENDS:
					_bend(clip, path, key)
				else:
					var bone := skeleton.find_bone(key[0])
					if bone >= 0:
						_shift(clip, path, key, skeleton.get_bone_rest(bone).origin)
			if not owned:
				library.add_animation(action, clip)

static func _path(reset: Animation, joint: StringName) -> NodePath:
	for i in reset.get_track_count():
		var path := reset.track_get_path(i)
		if path.get_subname_count() == 1 and path.get_subname(0) == joint:
			return path
	return NodePath()

static func _weight(key: Array, t: float) -> float:
	if key.size() < 3:
		return 1.0
	var span: Vector4 = key[2]
	return smoothstep(span.x, span.y, t) * (1.0 - smoothstep(span.z, span.w, t))

static func _bend(clip: Animation, path: NodePath, key: Array) -> void:
	var track := clip.find_track(path, Animation.TYPE_ROTATION_3D)
	if track < 0:
		return
	var degrees: Vector3 = key[1]
	for i in clip.track_get_key_count(track):
		var t := clip.track_get_key_time(track, i) * 120.0 / clip.length
		var turn := Quaternion(degrees.normalized(), deg_to_rad(degrees.length()) * _weight(key, t))
		var base: Quaternion = clip.track_get_key_value(track, i)
		clip.track_set_key_value(track, i, (base * turn).normalized())

static func _shift(clip: Animation, path: NodePath, key: Array, rest: Vector3) -> void:
	if clip.find_track(path, Animation.TYPE_POSITION_3D) >= 0:
		return
	var move := clip.add_track(Animation.TYPE_POSITION_3D)
	clip.track_set_path(move, path)
	var shift: Vector3 = key[1] * .001
	for i in range(0, 121 if key.size() > 2 else 1, 3):
		clip.position_track_insert_key(move, clip.length * i / 120.0, rest + shift * _weight(key, i))
