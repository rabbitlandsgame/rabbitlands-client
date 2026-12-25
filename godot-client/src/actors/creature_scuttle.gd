extends RefCounted
## The centipede uses a travelling wave of running steps. For other ground attacks,
## use the walking chains for alternating steps and the original
## jaws or pincers at contact. Find each tip's planted position on the native
## running cycle. As the shell advances, sample the stance arc at the
## matching distance behind that hip. On release, use the raised pose of
## that same leg, then step down into a fresh support position.
##
## Forward and stride lengths in native mm. Each walking limb owns its
## time at the centre of stance (out of 120) and a release group. The
## forked tip on the bronze crab counts as one chain.
const STEPS := {
	"delta_mud_crab": [405, 680, {
		"fore_left": Vector2i(52, 0), "mid_fore_right": Vector2i(69, 0), "mid_hind_left": Vector2i(86, 0),
		"hind_right": Vector2i(103, 1), "mid_fore_left": Vector2i(0, 1), "mid_hind_right": Vector2i(17, 1),
		"hind_left": Vector2i(34, 1),
	}],
	"lobster": [181, 132, {
		"fore_left": Vector2i(49, 0), "mid_fore_right": Vector2i(64, 0), "mid_hind_left": Vector2i(79, 0),
		"hind_right": Vector2i(94, 0), "fore_right": Vector2i(109, 1), "mid_fore_left": Vector2i(4, 1),
		"mid_hind_right": Vector2i(19, 1), "hind_left": Vector2i(34, 1),
	}],
	"bronze_tide_crab": [1232, 714, {
		"fore_fork_right": Vector2i(73, 1), "mid_right": Vector2i(1, 0), "hind_right": Vector2i(25, 1),
		"fore_left": Vector2i(49, 0), "hind_left": Vector2i(97, 0),
	}],
	"crystal_shore_crab": [1322, 578, {
		"fore_right": Vector2i(63, 1), "mid_fore_right": Vector2i(93, 0), "mid_hind_right": Vector2i(3, 1),
		"hind_right": Vector2i(33, 0), "fore_left": Vector2i(3, 0), "mid_fore_left": Vector2i(33, 1),
		"mid_hind_left": Vector2i(63, 0), "hind_left": Vector2i(93, 1),
	}],
	"glacier_crab": [1008, 612, {
		"fore_left": Vector2i(40, 0), "mid_right": Vector2i(40, 0), "hind_left": Vector2i(40, 0),
		"fore_right": Vector2i(100, 1), "mid_left": Vector2i(100, 1), "hind_right": Vector2i(100, 1),
	}],
	"manymouth_crab": [936, 680, {
		"fore_left": Vector2i(52, 0), "mid_right": Vector2i(69, 0), "mid_hind_left": Vector2i(86, 0),
		"hind_right": Vector2i(103, 1), "mid_fore_left": Vector2i(0, 1), "fore_right": Vector2i(17, 1),
		"hind_left": Vector2i(34, 1),
	}],
	"crystal_carapace_beetle": [808, 1054, {
		"fore_left": Vector2i(40, 0), "mid_right": Vector2i(40, 0), "hind_left": Vector2i(40, 0),
		"fore_right": Vector2i(100, 1), "mid_left": Vector2i(100, 1), "hind_right": Vector2i(100, 1),
	}],
	"bronze_diving_beetle": [494, 1120, {
		"fore_left": Vector2i(43, 0), "mid_fore_right": Vector2i(58, 0), "mid_hind_left": Vector2i(73, 0),
		"hind_right": Vector2i(88, 0), "fore_right": Vector2i(103, 1), "mid_fore_left": Vector2i(118, 1),
		"mid_hind_right": Vector2i(13, 1), "hind_left": Vector2i(28, 1),
	}],
}
const COUNT := 6

static func chain(id: String, joint: String) -> String:
	var limb := joint.rsplit("_", true, 1)[0]
	match id:
		"lobster":
			return limb.trim_prefix("RL_Lobster_")
		"crystal_carapace_beetle":
			return limb.trim_prefix("RL_Crystal_Beetle_legs_")
		"bronze_diving_beetle":
			return limb.trim_prefix("RL_Beetle_")
		_:
			return limb.trim_prefix("RL_Crab_")

static func build(id: String, player: AnimationPlayer, resolver: AnimationResolver,
		library: AnimationLibrary) -> void:
	if id == "giant_centipede" and not library.has_animation(&"attack_primary"):
		_centipede(player, resolver, library)
	if not STEPS.has(id) or library.has_animation(&"attack_primary"):
		return
	var attack := resolver.clip_for_action(&"attack_primary")
	var run := resolver.clip_for_action(&"run")
	if not player.has_animation(attack) or not player.has_animation(run):
		return
	var spec: Array = STEPS[id]
	var gait := player.get_animation(run)
	var clip := player.get_animation(attack).duplicate() as Animation
	for track in clip.get_track_count():
		var path := clip.track_get_path(track)
		var type := clip.track_get_type(track)
		if path.get_subname_count() != 1 or type not in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D]:
			continue
		var joint := String(path.get_subname(0))
		var limb := chain(id, joint)
		if id == "crystal_shore_crab" and joint == "RL_Crab_claw_left_0" and type == Animation.TYPE_ROTATION_3D:
			# The blade rests on the sand after the second cut. Start
			# lifting it just before the first backwards step.
			var closed := clip.track_get_key_count(track) - 1
			for i in range(closed - 16, closed - 6):
				var lift := (1.0 - smoothstep(13, 16, closed - i)) * smoothstep(6, 12, closed - i)
				var pose: Quaternion = clip.track_get_key_value(track, i)
				var turn := Quaternion(Vector3.LEFT, .047 * lift)
				clip.track_set_key_value(track, i, (turn * pose).normalized())
			continue
		var root := joint == "RL_Motion_Frame"
		if type == Animation.TYPE_POSITION_3D:
			if not root and joint != "body":
				continue
		elif not spec[2].has(limb):
			continue
		var moving := gait.find_track(path, type)
		if moving < 0:
			continue
		var last := clip.track_get_key_count(track) - 1
		for i in range(2, last - 1):
			var step := mini(i, last - i) - 1
			var distance := float(spec[0]) * minf(1.0, step / (2.0 * COUNT))
			if step >= 2 * COUNT:
				if root:
					var pos: Vector3 = clip.track_get_key_value(track, i)
					pos.z += distance * .001
					clip.track_set_key_value(track, i, pos)
				continue
			if type == Animation.TYPE_POSITION_3D:
				var phase := fposmod(distance / spec[1], 1.0)
				var pos := gait.position_track_interpolate(moving, phase * gait.length)
				if root:
					pos.z += distance * .001
					if id == "crystal_shore_crab":
						pos.y += .005
				clip.track_set_key_value(track, i, pos)
			else:
				var phase := _phase(step, spec[2][limb], float(spec[0]) / spec[1])
				var turn := gait.rotation_track_interpolate(moving, phase * gait.length)
				clip.track_set_key_value(track, i, turn.normalized())
	library.add_animation(&"attack_primary", clip)

static func _phase(tick: int, limb: Vector2i, strides: float) -> float:
	var center := limb.x / 120.0
	# At mid-step, the releasing set uses the top of its own swing.
	if tick % 4 == 1 + 2 * limb.y:
		return fposmod(center + .5, 1.0)
	# Otherwise find the most recent completed step for this group.
	# A foot planted for two steps supports the shell at their midpoint.
	var at := .5 * tick
	var last := floori((at - 1.0 - limb.y) * .5) * 2 + limb.y
	var planted := .0 if last < 0 else last + 1.5
	if last >= COUNT - 2:
		planted = COUNT
	var travel := (at - planted) * strides / COUNT
	# The longest stride meets the edge of the stance arc. Toe off
	# into the neighbouring raised key before crossing the whole span.
	if absf(travel) > .37:
		travel = .42 * signf(travel)
	return fposmod(center + travel, 1.0)


# Twelve pairs of walking legs. Each releases a quarter stride after
# its neighbour along the shell, with the opposite side half a cycle
# away. Sample the existing running pose at the foot's position behind
# its hip. Keep the bite, mouth hooks, antennae and posterior fork.
const CENTRES := [42, 56, 70, 83, 97, 111, 5, 19, 32, 46, 60, 74]

static func _centipede(player: AnimationPlayer, resolver: AnimationResolver, library: AnimationLibrary) -> void:
	var attack := resolver.clip_for_action(&"attack_primary")
	var run := resolver.clip_for_action(&"run")
	if not player.has_animation(attack) or not player.has_animation(run):
		return
	var gait := player.get_animation(run)
	var clip := player.get_animation(attack).duplicate() as Animation
	var legs := 0
	var moved := false
	for track in clip.get_track_count():
		var path := clip.track_get_path(track)
		if path.get_subname_count() != 1:
			continue
		var joint := String(path.get_subname(0))
		var type := clip.track_get_type(track)
		if joint == "RL_Centipede_Head" and type == Animation.TYPE_ROTATION_3D:
			# Read the bite from above too. Raise the hooks on the
			# approach, tip down as they close, then flick free.
			for i in clip.track_get_key_count(track):
				var phase := clip.track_get_key_time(track, i) / clip.length
				var take := smoothstep(.05, .29, phase) * (1.0 - smoothstep(.32, .445, phase))
				var bite := smoothstep(.32, .445, phase) * (1.0 - smoothstep(.50, .59, phase))
				var free := smoothstep(.50, .61, phase) * (1.0 - smoothstep(.61, .87, phase))
				var angle := -15.0 * take + 14.0 * bite - 14.0 * free
				var pose: Quaternion = clip.track_get_key_value(track, i)
				clip.track_set_key_value(track, i, pose * Quaternion(Vector3.RIGHT, deg_to_rad(angle)))
			continue
		var body := joint == "body" and type == Animation.TYPE_POSITION_3D
		if not body and (type != Animation.TYPE_ROTATION_3D or not joint.begins_with("RL_Centipede_pair_")):
			continue
		var moving := gait.find_track(path, type)
		if moving < 0 or clip.track_get_key_count(track) != 40:
			return
		var pair := 0
		var right := false
		if body:
			moved = true
		else:
			pair = joint.get_slice("_", 3).to_int() - 1
			if pair < 0 or pair >= CENTRES.size():
				return
			right = joint.get_slice("_", 4) == "right"
			legs += 1
		for i in range(1, 39):
			var step := mini(i, 39 - i) - 2
			if body:
				var position: Vector3 = clip.track_get_key_value(track, i)
				position.z += .0227 * clampi(step, 0, 16)
				clip.track_set_key_value(track, i, position)
			else:
				var phase := _wave(step, pair, right)
				var rotation := gait.rotation_track_interpolate(moving, phase * gait.length)
				clip.track_set_key_value(track, i, rotation.normalized())
	if moved and legs == 72:
		library.add_animation(&"attack_primary", clip)

static func _wave(step: int, pair: int, right: bool) -> float:
	var centre := float(CENTRES[pair]) / 120.0 + (.5 if right else .0)
	var cycle := posmod(step + pair + (2 if right else 0), 4)
	if cycle == 0:
		return fposmod(centre + .5, 1.0)
	var foot := clampi(step - cycle + 2, 0, 16)
	var delta := clampi(step, 0, 16) - foot
	return fposmod(centre + .336 * delta, 1.0)
