extends "res://tests/test_mounted_actions.gd"
## Exercise the game packet path, plus visual-only equipment and gait changes.
const Profiles := preload("res://src/mounts/mount_profiles.gd")
const Grip := preload("res://src/actors/human_grip.gd")
const Arms := preload("res://src/actors/human_two_hand_pose.gd")
const STEP := 1.0 / 60.0
var worst_slip := 0.0

func run() -> void:
	var models: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json")).models
	var ids := ["moor_pony", "lantern_stag"]
	if "--all" in OS.get_cmdline_user_args():
		ids = Profiles.PATHS.keys()
	for index in ids.size():
		var id: String = ids[index]
		var body: String = ["luminous_female", "ssarathi_male", "luminous_male", "votary_female"][index % 4]
		var actor := make_rider(body, models)
		var baseline := make_rider(body, models)
		var state := {"mode": "mounted", "mount_id": id, "gait": "cruise", "step_us": 200000}
		for rider: ReplicatedActor3D in [actor, baseline]:
			rider.apply_equipment_visuals({0: 115, 1: 111})
			rider.set_mount_state(state, models)
			rider._mount_visual.set_process(false)
		_turn_steps(actor, baseline, id)
		_compare_seat(actor, baseline, id)
		_low_targets(actor, baseline, id)
		_daggers(actor, id)
		_mount_attacks(actor, id)
		_broad_targets(actor, baseline, id)
		_buffered_approach(actor, baseline, id)
		_slow_frames(actor)
		_packets(actor, baseline)
		if index == 0:
			await _technique_packets(actor, {0: 114, 1: 161}, -1.0)
			await _technique_packets(actor, {0: 119, 1: 166}, 1.21)
			await _observed_lunge(actor)
		if index == 0 or id == "giant_rat":
			_approaching_flurry(actor)
		_techniques(actor)
		_shield_elbow(actor, id)
		actor.set_mount_state({}, models)
		expect(actor.animation_player.is_playing() and actor._weapon_carry.active, "walking pose resumes")
		actor.set_mount_state(state, models)
		actor._mount_visual.set_process(false)
		actor.play_action(&"attack_primary", true)
		_tick(actor, 8)
		actor.play_action(&"death")
		expect(not is_instance_valid(actor._mount_visual) and actor.current_action == &"death",
			"death interrupts the swing and releases the mount")
		baseline.set_mount_state({}, models)
		await _retire_fixtures([actor, baseline])
	print("MOUNTED_MELEE_CHECKS ", checks, " failures=", failures, " mounts=", ids.size(),
		" max_lower_error=", max_lower_error, " worst_support_slip=", worst_slip)
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	await _drain()
	quit(1 if failures else 0)

func _tick(actor: ReplicatedActor3D, count: int) -> void:
	for i in count:
		actor._mount_visual._process(STEP)

func _turn_steps(actor: ReplicatedActor3D, baseline: ReplicatedActor3D, id: String) -> void:
	var ride = actor._mount_visual
	var mount: Skeleton3D = ride.pony.get_skeleton()
	var rest: Skeleton3D = baseline._mount_visual.pony.get_skeleton()
	var anchors: Array = ride.combat_pose._steps.ANCHORS[id]
	var raised := PackedFloat32Array()
	raised.resize(anchors.size())
	var previous := {}
	actor._in_combat = true
	actor.play_action(&"combat_idle", true)
	# Change direction with a leg off the floor, then interrupt the new
	# step. Reversing must not teleport an ankle back to the base gait.
	for frame in 67:
		if frame == 12:
			actor.apply_equipment_visuals({0: 114})
		if frame == 24:
			actor._in_combat = false
			actor.play_action(&"idle")
		_tick(actor, 1)
		_tick(baseline, 1)
		var support := false
		for i in anchors.size():
			var end := mount.find_bone(anchors[i])
			var point := mount.get_bone_global_pose(end).origin
			var diff := mount.global_basis * (point - rest.get_bone_global_pose(end).origin)
			raised[i] = maxf(raised[i], diff.y)
			support = support or diff.y < .012
			if previous.has(i):
				expect(diff.distance_to(previous[i]) < .155, id + " continuous turn step")
			previous[i] = diff
		if frame < 12:
			expect(support, id + " a supporting foot during the first turn")
	for height in raised:
		expect(height > .012, id + " every leg steps through a reversal")
	for name: String in anchors:
		var joint := mount.find_bone(name)
		expect(mount.get_bone_global_pose(joint).is_equal_approx(rest.get_bone_global_pose(joint)),
			id + " idle leg restored after interruption")

func _compare_seat(actor: ReplicatedActor3D, baseline: ReplicatedActor3D, id: String) -> void:
	var ride = actor._mount_visual
	var other = baseline._mount_visual
	var rig := actor.get_skeleton()
	var reference := baseline.get_skeleton()
	var right := rig.find_bone("hand_r")
	var left := rig.find_bone("hand_l")
	var authoritative := actor.global_transform
	var mount: Skeleton3D = ride.pony.get_skeleton()
	var rest: Skeleton3D = other.pony.get_skeleton()
	actor._in_combat = true
	actor.play_action(&"combat_idle")
	var kits := [{0: 115, 1: 111}, {0: 144}, {0: 134}, {0: 179}, {0: 115, 1: 161}, {}, {0: 119}]
	for k in kits.size():
		var gear: Dictionary = kits[k]
		var snapshot := gear.duplicate()
		if gear.is_empty() or k in [1, 2, 6]:
			snapshot.merge({0: 0, 1: 11}) # Server login with an empty shield slot.
		actor.apply_equipment_visuals(snapshot)
		var weapon := int(gear.get(0, 0))
		var moving := k == 2
		for rider: ReplicatedActor3D in [actor, baseline]:
			rider._segment_duration = .2 if moving else 0.0
			rider.play_action(&"run" if moving else &"idle")
			_tick(rider, 22)
		var guard := rig.get_bone_global_pose(right).origin
		var action := &"attack_secondary" if k in [1, 4] else &"attack_primary"
		actor.play_action(action, true)
		expect(ride.upper.melee.unarmed() == gear.is_empty(), "only bare hands cue the mount")
		expect(ride.upper.melee._shield == (k == 0), "empty slot is not a shield")
		var impact: float = ride.upper.melee.contact
		expect(impact > .06 and impact < ride.upper.duration(), id + " contact within swing")
		var reach := 0.0
		var mount_motion := 0.0
		var visible_trail := false
		var steps := ceili(ride.upper.duration() / STEP) + 3
		for frame in steps:
			ride._process(STEP)
			other._process(STEP)
			expect(actor.global_transform.is_equal_approx(authoritative), "no actor drift")
			expect(ride.action == ("trot" if moving else "idle"), "attack preserves gait")
			var worst := 0.0
			for bone in rig.get_bone_count():
				if bone in ride.upper.bones:
					continue
				var current := rig.get_bone_global_pose(bone)
				var target := reference.get_bone_global_pose(bone)
				worst = maxf(worst, current.origin.distance_to(target.origin))
				worst = maxf(worst, current.basis.x.distance_to(target.basis.x))
				worst = maxf(worst, current.basis.y.distance_to(target.basis.y))
				worst = maxf(worst, current.basis.z.distance_to(target.basis.z))
			max_lower_error = maxf(max_lower_error, worst)
			expect(worst < .00001, id + " seat and feet match riding control " + str(worst))
			expect(mount.get_bone_global_pose(ride.saddle).is_equal_approx(
				rest.get_bone_global_pose(other.saddle)), "strike preserves the saddle transform")
			if gear.is_empty():
				for bone in mount.get_bone_count():
					var twist := mount.get_bone_pose_rotation(bone).angle_to(rest.get_bone_pose_rotation(bone))
					mount_motion = maxf(mount_motion, twist)
			if ride.upper.action != action:
				continue
			var hand := rig.get_bone_global_pose(right)
			reach = maxf(reach, guard.distance_to(hand.origin))
			visible_trail = visible_trail or actor.combat_presentation._trail.size() >= 2
			if Arms.SUPPORT.has(weapon):
				var gap: float = Arms.SUPPORT[weapon][0].gap
				var palm := rig.get_bone_global_pose(left) * Grip.LEFT_PALM
				var slip := palm.distance_to(hand * Arms.RIGHT_PALM - hand.basis.z * gap)
				worst_slip = maxf(worst_slip, slip)
				expect(slip < .002, id + " two hands on shaft " + str(slip))
			if absf(ride.upper.time - impact) <= STEP * .51:
				var angle: float = ride.upper.melee.stance(action)
				expect(absf(ride.rotation.y - angle) < .01, id + " aligned at impact, including last stride")
				for part: int in gear:
					expect(actor._equipment_nodes[part][0].is_visible_in_tree(), "held equipment at impact")
				expect(actor.weapon_trail_from_left() == (k == 4), "correct striking hand")
				if weapon == 179:
					var tip: Vector3 = actor.weapon_trail_tip()
					expect((rig.to_local(tip) - hand.origin).dot(hand.basis.z) > .5, "front twin blade leads")
		expect(ride.upper.action == &"combat_idle", "returns to mounted guard")
		expect(visible_trail != gear.is_empty(), "a held weapon draws the trail")
		if gear.is_empty():
			expect(mount_motion > .15, "mount responds to an unarmed cue")
		elif k != 4:
			expect(reach > .12, "wrist traverses a visible arc")
	actor._in_combat = false
	actor.play_action(&"idle")
	for rider: ReplicatedActor3D in [actor, baseline]:
		_tick(rider, 40)
	expect(ride.upper.action.is_empty() and ride.upper.grip_weight == 0.0, "reins recover")
	expect(ride.transform.is_equal_approx(Transform3D.IDENTITY), "no residual turn or forward step")
	for bone in rig.get_bone_count():
		expect(rig.get_bone_global_pose(bone).is_equal_approx(reference.get_bone_global_pose(bone)),
			"all rider joints return to the control")
	for bone in mount.get_bone_count():
		expect(mount.get_bone_global_pose(bone).is_equal_approx(rest.get_bone_global_pose(bone)),
			"release restores the mount, including constant animation tracks")

func _low_targets(actor: ReplicatedActor3D, baseline: ReplicatedActor3D, id: String) -> void:
	var ride = actor._mount_visual
	var mount: Skeleton3D = ride.pony.get_skeleton()
	var rest: Skeleton3D = baseline._mount_visual.pony.get_skeleton()
	var authoritative := actor.global_transform
	var equipment := [{0: 134, 1: 11}, {0: 144, 1: 11}, {0: 114, 1: 106}, {0: 114, 1: 161}]
	for gear: Dictionary in equipment:
		actor.apply_equipment_visuals(gear)
		var high := 0.0
		for height: float in [1.75, .5 if gear[0] == 134 else .64]:
			ride.upper.opponent_height = height
			actor._in_combat = true
			actor.play_action(&"combat_idle", true)
			_tick(actor, 30)
			_tick(baseline, 30)
			actor.play_action(&"attack_primary", true)
			var frames := roundi(ride.upper.melee.contact / STEP)
			_tick(actor, frames)
			_tick(baseline, frames)
			var world_tip = actor.weapon_trail_tip()
			expect(world_tip is Vector3, id + " visible weapon tip at contact")
			if world_tip == null:
				ride.upper.opponent_height = -1.0
				return
			var tip := actor.to_local(world_tip)
			var offset := Vector2(tip.x, tip.z + 1).length()
			expect(actor.global_transform.is_equal_approx(authoritative), id + " stationary attacker stays on tile")
			if height > 1:
				high = tip.y
			else:
				expect(tip.y < high - .05 and tip.y < .9 and tip.y > .1, id + " low weapon contact")
				expect(absf(ride.position.z) <= .386 and ride.position.y < 0, id + " bounded step and brace")
				if gear[0] == 134:
					expect(tip.y <= .69 and offset < .27, id + " spear reaches adjacent short opponent")
				var worst := 0.0
				for name: String in ride.combat_pose._steps.ANCHORS[id]:
					var joint := mount.find_bone(name)
					var point := mount.get_bone_global_pose(joint).origin
					var diff := mount.global_basis * (point - rest.get_bone_global_pose(joint).origin)
					worst = maxf(worst, absf(diff.y + ride.position.y))
				expect(worst < .002, id + " load-bearing feet stay planted at contact")
			actor._in_combat = false
			actor.play_action(&"idle")
			_tick(actor, 85)
			_tick(baseline, 85)
			expect(ride.transform.is_equal_approx(Transform3D.IDENTITY), "low guard fully recovers")
	ride.upper.opponent_height = -1.0

func _daggers(actor: ReplicatedActor3D, id: String) -> void:
	var ride = actor._mount_visual
	var origin := actor.global_transform
	var off := ReplicatedActor3D.FIRST_OFFHAND_WEAPON + 120 - 114
	actor._in_combat = true
	for gear: Dictionary in [{0: 119, 1: 106}, {0: 120}, {0: 119, 1: off}]:
		actor.apply_equipment_visuals(gear)
		for height: float in [1.21, 1.80]:
			ride.upper.opponent_height = height
			actor.play_action(&"combat_idle", true)
			_tick(actor, 30)
			for action: StringName in [&"attack_primary", &"attack_secondary"]:
				var left: bool = gear.get(1) == off and action == &"attack_secondary"
				var label := "%s %s %s %.2f" % [id, gear, action, height]
				actor.play_action(action, true)
				_tick(actor, roundi(ride.upper.melee.contact / STEP))
				expect(actor.weapon_trail_from_left() == left, label + " active hand")
				var hit = actor.weapon_trail_tip()
				expect(hit is Vector3, label + " visible short blade")
				if hit is Vector3:
					var tip := actor.to_local(hit)
					var gap := Vector2(tip.x, tip.z + 1.0).length()
					expect(gap < .37 and absf(tip.y - height * .74) < .26,
						label + " point reaches torso, tip " + str(tip))
				expect(actor.global_transform.is_equal_approx(origin), label + " rider stays on tile")
				var footing: float = ride.position.z
				_tick(actor, 72)
				expect(absf(ride.position.z - footing) < .002, label + " holds the step into guard")
	actor._in_combat = false
	ride.upper.opponent_height = -1.0
	actor.play_action(&"idle", true)
	_tick(actor, 60)
	expect(ride.transform.is_equal_approx(Transform3D.IDENTITY), id + " daggers return to rest")

func _mount_attacks(actor: ReplicatedActor3D, id: String) -> void:
	var ride = actor._mount_visual
	var rig := actor.get_skeleton()
	var sk: Skeleton3D = ride.pony.get_skeleton()
	var cue = ride.combat_pose
	var origin := actor.global_transform
	var kits := [{0: 115, 1: 111}, {0: 119}, {0: 144, 1: 11}, {0: 134, 1: 11}, {0: 115, 1: 161}, {}]
	for i in kits.size():
		var gear: Dictionary = kits[i]
		actor.apply_equipment_visuals(gear)
		ride.upper.opponent_height = .34 if i == 3 else .5
		ride.upper._diagonal = i in [1, 4]
		actor._in_combat = true
		actor.play_action(&"combat_idle", true)
		_tick(actor, 32)
		var secondary := i % 2 == 1
		var act := &"attack_secondary" if secondary else &"attack_primary"
		var part: int = cue._bones[-1]
		if id in cue.GROUND:
			var legs: Array = cue._limbs if cue._feet.is_empty() else cue._feet
			part = legs[1 if secondary and legs.size() > 1 else 0][0]
		var guard := sk.get_bone_global_pose(part)
		actor.play_action(act, true)
		var fps: int = [60, 12, 5, 4, 30, 60][i]
		var dt := 1.0 / float(fps)
		var frames := maxi(1, roundi(ride.upper.melee.contact / dt))
		for frame in frames:
			ride._process(dt)
		var melee = ride.upper.melee
		var rotation := sk.get_bone_global_pose(part).basis.get_rotation_quaternion()
		var turn := guard.basis.get_rotation_quaternion().angle_to(rotation)
		expect(ride.upper.action == act and melee.ground_strike(), id + " low target cues the mount")
		expect(cue._low_attack and cue._extend > .93 and turn > .08, id + " hoof, talon or head reaches contact")
		expect(cue._side == int(secondary), id + " alternate stance")
		expect(actor.weapon_trail_tip() == null, id + " no trail on the braced weapon")
		expect(absf(ride.position.z) <= (.701 if ride.upper._diagonal else .5), id + " committed approach stays in tile")
		expect(actor.global_transform.is_equal_approx(origin), id + " presentation leaves server tile fixed")
		if melee._two_handed:
			var hand := rig.get_bone_global_pose(rig.find_bone("hand_r"))
			var palm := rig.get_bone_global_pose(rig.find_bone("hand_l")) * Grip.LEFT_PALM
			var gap: float = Arms.SUPPORT[gear[0]][0].gap
			expect(palm.distance_to(hand * Arms.RIGHT_PALM - hand.basis.z * gap) < .002,
				id + " both hands stay on braced shaft")
		_tick(actor, 96)
		expect(ride.upper.action == &"combat_idle" and cue._wind + cue._extend + cue._fold < .001,
			id + " returns to guard between low targets")
	actor.apply_equipment_visuals({0: 115, 1: 111})
	ride.upper._diagonal = false
	actor._segment_duration = .4
	actor.play_action(&"run")
	actor.play_action(&"attack_primary", true)
	_tick(actor, roundi(ride.upper.melee.contact / STEP))
	expect(ride.action == "trot" and not ride.upper.melee.ground_strike() and actor.weapon_trail_tip() is Vector3,
		id + " rider delivers a moving stroke")
	expect(cue._wind + cue._extend + cue._fold < .001, id + " moving attack keeps the gait")
	actor._segment_duration = 0.0
	_tick(actor, 3)
	expect(not ride.upper.melee.ground_strike(), id + " finishing a step cannot restart contact")
	ride.upper.opponent_height = -1.0
	actor._in_combat = false
	actor.play_action(&"idle")
	_tick(actor, 100)
	expect(ride.transform.is_equal_approx(Transform3D.IDENTITY), id + " clears the last brace")

func _broad_targets(actor: ReplicatedActor3D, target: ReplicatedActor3D, id: String) -> void:
	var ride = actor._mount_visual
	var ground := actor.global_transform
	var origin := actor.server_target
	var saved := target.server_target
	var footprint := target.footprint
	var seq := actor._last_command_sequence
	actor._in_combat = true
	var turn := 0.0
	for side in [1, -1]:
		actor.apply_equipment_visuals({0: 115} if side > 0 else {})
		target.set_footprint(Vector2i(2, 2))
		target.server_target = origin + Vector3(.5 * side, .0, 1.5) * actor._metres_per_tile
		actor.set_melee_opponent(target)
		actor.play_action(&"combat_idle", true)
		_tick(actor, 30)
		var aim: Vector2 = ride.upper._offset
		expect(not ride.upper._diagonal and aim.y > .0 and aim.y < .5, id + " half tile beside the edge")
		expect(is_equal_approx(tan(aim.x), .5 * side / (1.5 - aim.y)),
			id + " faces the centre after stepping in")
		if side > 0:
			turn = aim.x
		else:
			expect(is_equal_approx(aim.x, -turn), id + " mirrored turn")
		actor._last_command_sequence = 101 - side
		actor.play_action(&"attack_primary", true)
		actor.remember_low_contact({"command": 46, "command_sequence": actor._last_command_sequence}, target)
		actor.set_melee_opponent(null)
		target.server_target = origin
		_tick(actor, 12)
		expect(ride.upper.melee._offset.is_equal_approx(aim) and ride.upper.melee.unarmed() == (side < 0),
			id + " armed and unarmed attacks retain the last visible target")
		_tick(actor, 95)
	target.server_target = origin + Vector3(1.5, .0, 1.5) * actor._metres_per_tile
	actor.set_melee_opponent(target)
	expect(is_zero_approx(ride.upper._offset.x) and ride.upper._offset.y > .0 and
		not ride.upper._diagonal, id + " large diagonal uses one approach")
	_short_approach(actor, target, id)
	target.set_footprint(Vector2i.ONE)
	target.server_target = origin + Vector3(1, 0, 1) * actor._metres_per_tile
	actor.set_melee_opponent(target)
	expect(ride.upper._diagonal and ride.upper._offset == Vector2.ZERO,
		id + " single tile diagonal returns to its own step")
	actor.set_melee_opponent(null)
	actor._last_command_sequence = seq
	ride.upper._contact_sequence = -2
	actor._in_combat = false
	actor.play_action(&"idle", true)
	_tick(actor, 50)
	target.set_footprint(footprint)
	target.server_target = saved
	expect(actor.global_transform.is_equal_approx(ground) and actor.server_target == origin and
		ride.transform.is_equal_approx(Transform3D.IDENTITY), id + " keeps the authoritative transform")

# The same short blade needs two different steps at the edge of a
# two-tile opponent and across its far corner. Work in facing space.
func _short_approach(actor: ReplicatedActor3D, target: ReplicatedActor3D, id: String) -> void:
	var ride = actor._mount_visual
	actor.apply_equipment_visuals({0: 119, 1: 106})
	ride.upper._contact_sequence = -2
	for side: float in [-.5, .5, .0]:
		var corner := is_zero_approx(side)
		var tiles := Vector3(1.5 if corner else side, .0, 1.5)
		target.server_target = actor.server_target + tiles * actor._metres_per_tile
		actor.set_melee_opponent(target)
		ride.upper.opponent_height = 2.0
		actor.play_action(&"combat_idle", true)
		_tick(actor, 45)
		var guard: float = ride.position.z
		actor.play_action(&"attack_primary", true)
		_tick(actor, roundi(ride.upper.melee.contact / STEP))
		var tip = actor.weapon_trail_tip()
		var label := "%s broad approach %s" % [id, tiles]
		expect(tip is Vector3 and ride.upper.melee._stab > .95, label + " thrust")
		if tip is Vector3:
			var local := actor.to_local(tip)
			var gap := Vector2(local.x + side, local.z + (tiles.length() if corner else tiles.z))
			expect(absf(gap.x) < .28 and gap.length() < (.75 if corner else .66),
				label + " reaches the near side, gap " + str(gap))
		expect(absf(ride.position.z - guard) < .002, label + " stays planted through contact")
		_tick(actor, 76)
		expect(absf(ride.position.z - guard) < .002, label + " holds through recovery")

func _buffered_approach(actor: ReplicatedActor3D, target: ReplicatedActor3D, id: String) -> void:
	var ride = actor._mount_visual
	var upper = ride.upper
	var origin := actor.server_target
	var saved := target.server_target
	var height: float = target._mount_visual.banner_head_height
	var footprint := target.footprint
	var seq := actor._last_command_sequence
	actor.set_melee_opponent(null)
	actor.apply_equipment_visuals({0: 115, 1: 111})
	actor._in_combat = true
	actor._last_command_sequence = 140
	for fps: int in [60, 12, 5, 4]:
		var dt := 1.0 / fps
		for mode: String in ["corner", "broad", "moving"]:
			var broad := mode == "broad"
			var label := "%s %s %d fps" % [id, mode, fps]
			target.set_footprint(Vector2i(2, 2) if broad else Vector2i.ONE)
			target._mount_visual.banner_head_height = 2.0 if broad else .38
			actor.server_target = origin - Vector3.BACK * actor._metres_per_tile
			var gap := Vector3(.5, .0, 1.5) if broad else Vector3(1, 0, 1)
			target.server_target = origin + gap * actor._metres_per_tile
			actor._segment_duration = .2
			actor.play_action(&"run")
			_tick(actor, 10)
			# The observer receives the target first, then the rider's last tile.
			var sequence := actor._last_command_sequence + 1
			actor.remember_low_contact({"command": 46, "command_sequence": sequence}, target)
			actor.server_target = origin
			actor._last_command_sequence = sequence
			actor.play_action(&"attack_primary", true)
			var hit: float = upper.melee.contact
			for frame in roundi(fps * 5.0 / 12.0):
				ride._process(dt)
			expect(upper.time > 0.0 and upper.time < hit and ride.combat_pose._extend < .001,
				label + " prepares while completing the approach")
			expect(upper._pending_contact == null and upper.melee._corner == (not broad),
				label + " measures the turn from the last tile")
			if broad:
				var aim: Vector2 = upper.melee._offset
				expect(aim.y > .0 and aim.y < .3 and is_equal_approx(tan(aim.x), .5 / (1.5 - aim.y)),
					label + " steps from the settled position")
			var paw := mode == "corner"
			if mode != "moving":
				actor._segment_duration = 0.0
			for frame in fps:
				ride._process(dt)
				if upper.pose_time >= hit - .012:
					break
			expect(absf(upper.pose_time - hit) < .026 and upper.melee.ground_strike() == paw,
				label + " reaches the contact beat in bounded time")
			expect((ride.combat_pose._extend > .9) == paw and (actor.weapon_trail_tip() == null) == paw,
				label + " matches the attacking limb to the final gait")
			var sampled: float = upper.pose_time
			_tick(actor, 1)
			expect(upper.pose_time >= sampled, label + " no rewind on a faster frame")
			actor._segment_duration = 0.0
			_tick(actor, 92)
	_departed_target(actor, id)
	actor._last_command_sequence = seq
	upper._contact_sequence = -2
	actor._in_combat = false
	actor.play_action(&"idle", true)
	target.set_footprint(footprint)
	target.server_target = saved
	target._mount_visual.banner_head_height = height
	_tick(actor, 62)

func _departed_target(actor: ReplicatedActor3D, id: String) -> void:
	var upper = actor._mount_visual.upper
	for recycled in [false, true]:
		var target := ReplicatedActor3D.new()
		target.actor_id = 57
		target._wild_height = .38
		target.server_target = actor.server_target + Vector3(1, 0, 1) * actor._metres_per_tile
		var sequence := actor._last_command_sequence + 1
		actor.remember_low_contact({"command": 46, "command_sequence": sequence}, target)
		if recycled:
			target.actor_id = 58
			target.server_target = actor.server_target
		else:
			target.free()
		# The attack and combat exit share a frame after the enemy leaves.
		actor._last_command_sequence = sequence + 1
		actor._in_combat = false
		actor.play_action(&"attack_primary", true)
		_tick(actor, roundi(upper.melee.contact / STEP))
		expect(upper._pending_contact == null and upper.melee.ground_strike() and upper.melee._corner,
			id + " retains the last measurements for a departed target")
		if recycled:
			target.free()
		_tick(actor, 94)

func _slow_frames(actor: ReplicatedActor3D) -> void:
	var ride = actor._mount_visual
	actor.apply_equipment_visuals({0: 115, 1: 111})
	for fps in [4, 5, 9, 12]:
		actor.play_action(&"attack_primary", true)
		var step := 1.0 / float(fps)
		var hit: float = ride.upper.melee.contact
		var frames := maxi(1, roundi(hit / step))
		for i in frames:
			ride._process(step)
		expect(is_equal_approx(ride.upper.time, frames * step), "presentation clock stays in sync")
		expect(is_equal_approx(ride.upper.pose_time, hit), "impact survives sparse samples")
		ride._process(step)
		expect(ride.upper.pose_time > hit, "sparse attack follows through")
		_tick(actor, 110)

func _packets(actor: ReplicatedActor3D, target: ReplicatedActor3D) -> void:
	var ride = actor._mount_visual
	var app: Node = root.get_node("AppState")
	var adapter := CoordinateAdapter.new({"walkingHeight": 0.0})
	app.local_actor_id = 42
	app.actors = {42: {"actor_id": 42, "kind": 1, "x": 0, "y": 0, "health": 60, "max_health": 60,
		"rotation": 0, "appearance": {}, "equipment_visuals": {0: 114, 1: 111}}}
	app._on_packet(2, PackedByteArray([42, 0, 18, 42, 0, 46]))
	app.flush_actor_commands()
	actor.apply_server_state(app.actors[42], adapter)
	var saved_height: float = target._mount_visual.banner_head_height
	target._mount_visual.banner_head_height = .38
	actor.set_melee_opponent(target)
	expect(actor._low_strike == null, "mounted targeting leaves the on-foot kick disabled")
	actor.remember_low_contact(app.actors[42], target)
	actor.set_melee_opponent(null)
	target._mount_visual.banner_head_height = saved_height
	_tick(actor, 11)
	expect(ride.upper.melee.ground_strike() and ride.combat_pose._wind > .1 and ride.combat_pose._low_attack,
		"observer cues the mount even after the target disappears")
	var first := actor.current_action
	expect(actor._in_combat and first in [&"attack_primary", &"attack_secondary"], "enter and strike in one batch")
	var time: float = ride.upper.time
	actor.apply_server_state(app.actors[42], adapter)
	expect(is_equal_approx(time, ride.upper.time), "same snapshot cannot restart an attack")
	expect(not actor.receive_damage_reaction(2), "incoming damage preserves a committed attack")
	app._on_packet(2, PackedByteArray([42, 0, 46]))
	app.flush_actor_commands()
	actor.apply_server_state(app.actors[42], adapter)
	expect(actor.current_action != first and ride.upper.time == 0.0, "new command starts the other cut")
	_tick(actor, 12)
	expect(not ride.upper.melee.ground_strike() and ride.upper.melee._lean == 0.0,
		"previous target cue cannot leak to a later command")
	var elapsed: float = ride.upper.time
	app._on_packet(2, PackedByteArray([42, 0, 19]))
	app.flush_actor_commands()
	actor.apply_server_state(app.actors[42], adapter)
	expect(not actor._in_combat and actor.current_action in [&"attack_primary", &"attack_secondary"],
		"exit releases controls and keeps the last stroke")
	expect(is_equal_approx(ride.upper.time, elapsed), "a split finish does not rewind")
	_tick(actor, 112)
	expect(actor._mount_visual == ride and ride.upper.action.is_empty(), "end combat on the same mount")
	for local in [true, false]:
		app.local_actor_id = 42 if local else 1
		var swings := actor._swing_index
		app._on_packet(2, PackedByteArray([42, 0, 18, 42, 0, 46, 42, 0, 19]))
		app.flush_actor_commands()
		actor.apply_server_state(app.actors[42], adapter)
		_tick(actor, 12)
		expect(not actor._in_combat and ride.upper.action in [&"attack_primary", &"attack_secondary"],
			"one-frame melee knockout plays without locking the controls")
		actor.apply_server_state(app.actors[42], adapter)
		expect(actor._swing_index == swings + 1 and ride.upper.time > .1, "exactly one stroke")
		_tick(actor, 112)
		app._on_packet(2, PackedByteArray([42, 0, 18, 42, 0, 19]))
		app.flush_actor_commands()
		actor.apply_server_state(app.actors[42], adapter)
		expect(ride.upper.action.is_empty() and actor._swing_index == swings + 1, "no stale strike")
	app.local_actor_id = 42
	expect(actor.receive_damage_reaction(2) and actor.current_action == &"pain", "mounted hit reaction")
	_tick(actor, 70)
	app.actors = {}

# In play, magic states arrive synchronously but actor snapshots are
# presented at the end of the batch. Reproduce that order with effects off.
func _technique_packets(actor: ReplicatedActor3D, kit: Dictionary, height: float) -> void:
	var app: Node = root.get_node("AppState")
	var main: Control = load("res://src/app/main.gd").new()
	main._effects_enabled = false
	main.actor_nodes = {42: actor}
	app.magic_state_received.connect(main._on_magic_state)
	app.actors = {42: {"actor_id": 42, "kind": 1, "x": 0, "y": 0, "health": 60, "max_health": 60,
		"rotation": 0, "appearance": {}, "equipment_visuals": kit,
		"command_sequence": actor._last_command_sequence}}
	var adapter := CoordinateAdapter.new({"walkingHeight": 0.0})
	var ride = actor._mount_visual
	app._on_packet(2, PackedByteArray([42, 0, 18]))
	app.flush_actor_commands()
	actor.apply_server_state(app.actors[42], adapter)
	ride.upper.opponent_height = height
	_tick(actor, 27)
	var stance: float = ride.rotation.y
	var planted := Vector2.ZERO
	var cue := {"kind": "technique_effect", "key": "flurry", "actor_id": 42, "target_id": 2,
		"phase": "strike", "hit": true}
	var left := false
	for blow in 3:
		app._on_packet(2, PackedByteArray([42, 0, 46]))
		app._on_packet(212, JSON.stringify(cue).to_utf8_buffer())
		app.flush_actor_commands()
		actor.apply_server_state(app.actors[42], adapter)
		actor.set_process(false)
		actor.set_physics_process(false)
		await process_frame
		expect(ride.upper.melee.clip_name == &"Technique_Flurry", "technique survives the actor update")
		if blow:
			expect(ride.upper.melee.left_strike != left, "each resolved flurry blow switches hands")
		left = ride.upper.melee.left_strike
		var contact_frame := roundi(ride.upper.melee.contact / STEP) - 1
		for frame in 21:
			_tick(actor, 1)
			expect(is_equal_approx(ride.rotation.y, stance), "paired blows keep the same flank")
			# The seat compresses vertically under a blow. Its footing is fixed.
			var ground := Vector2(ride.position.x, ride.position.z)
			if blow == 0 and frame == contact_frame:
				planted = ground
			if blow > 0 or frame >= contact_frame:
				expect(ground.distance_to(planted) < .002, "no extra step between flurry impacts")
	ride.upper.opponent_height = -1.0
	app.actors[42].equipment_visuals = {0: 114, 1: 111}
	cue.key = "shield_bash"
	app._on_packet(2, PackedByteArray([42, 0, 46]))
	app._on_packet(212, JSON.stringify(cue).to_utf8_buffer())
	app._on_packet(2, PackedByteArray([42, 0, 19]))
	app.flush_actor_commands()
	actor.apply_server_state(app.actors[42], adapter)
	actor.set_process(false)
	actor.set_physics_process(false)
	await process_frame
	_tick(actor, 18)
	expect(not actor._in_combat and ride.upper.melee.shield_strike() and ride.upper.melee._bash > .98,
		"the finishing technique replaces the default swing")
	_tick(actor, 90)
	app.magic_state_received.disconnect(main._on_magic_state)
	main.free()
	app.actors = {}

# The step from spear range can share a network batch with the technique,
# or follow it after the animation has already started. The spectator has
# no local combat target and must also get the height with effects off.
func _observed_lunge(actor: ReplicatedActor3D) -> void:
	var app: Node = root.get_node("AppState")
	var main: Control = load("res://src/app/main.gd").new()
	main._effects_enabled = false
	app.local_actor_id = 1
	var upper = actor._mount_visual.upper
	var target := ReplicatedActor3D.new()
	target.actor_id = 17
	target._wild_height = 1.21
	main.actor_nodes = {42: actor, 17: target}
	app.magic_state_received.connect(main._on_magic_state)
	var adapter := CoordinateAdapter.new({"walkingHeight": 0.0})
	target.server_target = adapter.footprint_center(2, 0, Vector2i.ONE)
	var cue := {"kind": "technique_effect", "key": "lunge", "actor_id": 42,
		"target_id": 17, "phase": "strike", "hit": true}
	actor.set_melee_opponent(null)
	for split in [true, false]:
		app.actors = {42: {"actor_id": 42, "kind": 1, "x": 0, "y": 0, "health": 60, "max_health": 60,
			"rotation": 0, "appearance": {}, "equipment_visuals": {0: 134}, "in_combat": false,
			"command_sequence": actor._last_command_sequence}}
		actor.apply_server_state(app.actors[42], adapter, true)
		app._on_packet(2, PackedByteArray([42, 0, 40, 42, 0, 46]))
		app._on_packet(212, JSON.stringify(cue).to_utf8_buffer())
		if split:
			app.flush_actor_commands()
			actor.apply_server_state(app.actors[42], adapter)
			actor.set_physics_process(false)
			await process_frame
			_tick(actor, 2)
		app._on_packet(2, PackedByteArray([42, 0, 32, 42, 0, 18]))
		app.flush_actor_commands()
		actor.apply_server_state(app.actors[42], adapter)
		actor.set_physics_process(false)
		await process_frame
		for frame in 30:
			actor._physics_process(STEP)
			_tick(actor, 1)
			if upper.pose_time >= .25 - .001:
				break
		expect(upper.melee.clip_name == &"Technique_Thrust" and is_equal_approx(upper.melee._target_height, 1.21),
			"observed lunge keeps the target when combat starts, split=%s" % split)
		expect(actor.global_position.distance_to(actor.server_target) < .10,
			"the observer sees the rider step into reach before the spear lands")
		expect(upper.opponent_height < .0, "a technique never sets a spectator's combat target")
		_tick(actor, 80)
		actor._physics_process(2.)
		app._on_packet(2, PackedByteArray([42, 0, 46]))
		app.flush_actor_commands()
		actor.apply_server_state(app.actors[42], adapter)
		_tick(actor, 12)
		expect(upper.melee._target_height <= .0, "technique aim ends at the next playback")
		app._on_packet(2, PackedByteArray([42, 0, 19]))
		app.flush_actor_commands()
		actor.apply_server_state(app.actors[42], adapter)
		_tick(actor, 112)
	target._wild_height = .38
	actor.apply_equipment_visuals({0: 114, 1: 161})
	cue.key = "flurry"
	main._on_technique_effect(cue)
	target.free()
	_tick(actor, 11)
	expect(upper.melee.ground_strike() and upper.melee.mount_strike() and actor.weapon_trail_tip() == null,
		"a spectator sees the mount deliver a low finishing strike when the target leaves")
	_tick(actor, 105)
	app.magic_state_received.disconnect(main._on_magic_state)
	app.actors = {}
	app.local_actor_id = 42
	main.free()
	actor.apply_equipment_visuals({0: 114, 1: 111})

# The observer may be over two tiles behind on the first strike. The next
# two Flurry commands are only 350 ms apart. End the approach, hit the
# low target with the mount, then recover in time to switch sides.
func _approaching_flurry(actor: ReplicatedActor3D) -> void:
	var ride = actor._mount_visual
	var upper = ride.upper
	var foe := ReplicatedActor3D.new()
	foe.actor_id = 311
	foe._wild_height = .5
	foe.server_target = actor.server_target + Vector3.RIGHT
	var gear := actor._equipment_visuals.duplicate()
	var initial_step: int = actor.mount_state.step_us
	actor.set_melee_opponent(null)
	actor.apply_equipment_visuals({0: 114, 1: 161})
	actor.mount_state.step_us = 133333
	actor._in_combat = true
	actor.advance_presentation(STEP)
	for fps: int in [60, 20, 18, 11, 8]:
		var dt := 1.0 / fps
		actor.global_position = actor.server_target - Vector3.RIGHT * 2.33
		actor._segment_start = actor.global_position
		actor._segment_duration = .40
		actor._segment_elapsed = .0
		actor.play_action(&"run", true)
		var left := false
		for i in 3:
			var label := "%d fps Flurry strike %d" % [fps, i + 1]
			actor.play_action(actor._next_melee_action(), true)
			actor.play_technique("flurry", "strike", foe)
			var struck := false
			var peak := .0
			for frame in floori(.35 * fps + .0001):
				var before := actor.global_position
				actor.advance_presentation(dt)
				ride._process(dt)
				expect(before.distance_to(actor.global_position) <= 10.0 * dt + .001, label + " bounded last step")
				if absf(upper.pose_time - upper.melee.contact) < .08:
					peak = maxf(peak, ride.combat_pose._extend)
				if struck or upper.pose_time < upper.melee.contact - .001:
					continue
				struck = true
				expect(actor.global_position.distance_to(actor.server_target) < .01,
					label + " finishes the final stride")
				expect(upper.melee.ground_strike() and actor.weapon_trail_tip() == null,
					label + " hands the low attack to the mount")
				expect(i == 0 or ride.combat_pose._side != int(left), label + " alternates sides")
				left = ride.combat_pose._side == 1
			expect(struck, label + " lands before the next command")
			expect(peak > .80, label + " extends the striking limb " + str(peak))
		_tick(actor, 55)
	# A step away from the opponent keeps the moving cut at its usual pace.
	actor.global_position = actor.server_target + Vector3.RIGHT * .25
	actor._segment_start = actor.global_position
	actor._segment_duration = .40
	actor._segment_elapsed = .0
	actor.play_action(&"run", true)
	actor.play_technique("flurry", "strike", foe)
	_tick(actor, 12)
	expect(is_equal_approx(actor._segment_duration, .4) and not upper.melee.ground_strike(),
		"an outgoing stride keeps its timing and moving cut")
	actor.advance_presentation(.5)
	_tick(actor, 55)
	actor.apply_equipment_visuals(gear)
	actor._in_combat = false
	actor.mount_state.step_us = initial_step
	actor.play_action(&"idle", true)
	_tick(actor, 55)
	foe.free()

func _techniques(actor: ReplicatedActor3D) -> void:
	var ride = actor._mount_visual
	actor._in_combat = true
	actor.play_action(&"combat_idle", true)
	_tick(actor, 27)
	var heading: float = ride.rotation.y
	actor.play_technique("shield_bash", "strike")
	_tick(actor, 18)
	expect(ride.upper.melee.shield_strike() and ride.upper.melee._bash > .98, "shield leads at contact")
	expect(actor.weapon_trail_tip() == null, "a shield bash has no phantom sword trail")
	expect(is_equal_approx(ride.rotation.y, heading), "shield leads without spinning the mount")
	actor.play_technique("lunge", "strike")
	_tick(actor, 15)
	expect(is_equal_approx(ride.rotation.y, heading), "sword cuts over the same flank")
	expect(ride.upper.melee.clip_name == &"Technique_Thrust" and
		is_equal_approx(ride.upper.time, ride.upper.melee.contact), "lunge uses the technique's own timing")
	actor.apply_equipment_visuals({0: 164})
	actor.play_action(&"ranged_draw", true)
	_tick(actor, 27)
	expect(actor.current_action == &"ranged_hold" and actor.combat_presentation.bow.visible,
		"swap to a bow without losing aim to guard")
	actor.play_action(&"cast_channel", true)
	_tick(actor, 28)
	expect(actor.current_action == &"cast_channel" and not actor.combat_presentation.bow.visible,
		"switch directly from aim to a channel")
	actor.apply_equipment_visuals({0: 134})
	actor.play_action(&"idle")
	_tick(actor, 36)
	expect(ride.upper.action == &"combat_idle", "guard returns on the new kit")
	var from := actor.global_position
	actor.server_target = from + Vector3(0, 0, -3)
	actor.begin_charge_leap(PackedVector3Array([from, actor.server_target]), .36)
	actor.advance_presentation(.18)
	ride._process(.18)
	expect(actor.global_position.y > from.y + .5 and ride.action == "gallop" and
		ride.upper.melee.clip_name == &"Technique_Charge_Leap", "rider and mount charge together")
	actor.advance_presentation(.18)
	ride._process(.016)
	expect(actor._charge_leap == null and actor.global_position.is_equal_approx(actor.server_target)
		and actor._mount_visual == ride and ride.upper.melee.clip_name == &"Technique_Charge_Land",
		"same rider lands on the confirmed tile")
	actor._in_combat = false

## The shield is carried behind the cut. On both passes through the fold,
## its sleeve must stay outside the curved trim below the shoulder blade.
func _shield_elbow(actor: ReplicatedActor3D, id: String) -> void:
	var rig := actor.get_skeleton()
	var spine := rig.find_bone("spine_03")
	var arm := Arms.arm_indices(rig, "l")
	var ride = actor._mount_visual
	actor.apply_equipment_visuals({0: 194, 1: 106})
	actor._in_combat = true
	for action: StringName in [&"attack_primary", &"attack_secondary"]:
		actor.play_action(&"combat_idle", true)
		_tick(actor, 36)
		actor.play_action(action, true)
		var folded := false
		var rear := 0.0
		for frame in ceili(ride.upper.duration() / STEP):
			ride._process(STEP)
			if ride.upper.action != action:
				continue
			folded = folded or ride.upper.melee._fold > .98
			var frame_to_rest := rig.get_bone_global_rest(spine) * rig.get_bone_global_pose(spine).affine_inverse()
			var elbow := frame_to_rest * rig.get_bone_global_pose(arm.y).origin
			var shoulder := frame_to_rest * rig.get_bone_global_pose(arm.x).origin
			# Check the rearward excursion in the torso frame, allowing
			# extra depth as the sleeve swings outward past the cape.
			rear = maxf(rear, shoulder.z - elbow.z - .25 * (elbow.x - shoulder.x))
		var label := id + " " + str(action)
		expect(folded and ride.upper.melee._shield, label + " lifts the blade beside a folded shield")
		expect(rear < .08, label + " sleeve clears the rider's cape, rear travel " + str(rear))
	actor._in_combat = false
