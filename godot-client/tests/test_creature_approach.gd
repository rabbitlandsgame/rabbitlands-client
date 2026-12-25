extends "res://tests/test_creature_motion.gd"
## Two instances share their imported clip. Only the one fighting a rider
## shortens its advance. Include an early, late, repeated and stale cue.
const Approach := preload("res://src/actors/creature_approach.gd")
const DEMO := ["armadillo", "river_otter", "red_fox", "chameleon", "giant_centipede",
	"glacier_crab", "bronze_tide_crab", "giant_snail", "amberwood_owl", "crystalback_tortoise"]

const LARGE := {
	"amethyst_scorpion": Vector2(2, 8.121009),
	"crystal_cave_spider": Vector2(2, 3.75),
	"manymouth_crab": Vector2(3, 5.82031),
	"nightweave_spider": Vector2(2, 2.0),
	"giant_centipede": Vector2(4, 4.666678),
}

func _run() -> void:
	_models = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json")).models
	var rider := ReplicatedActor3D.new()
	root.add_child(rider)
	var cfg: Dictionary = _models.luminous_male
	var eq: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/equipment.json"))
	var dto := _snapshot(340)
	dto.kind = 1
	dto.y += 1
	dto.equipment_visuals = {0: 115}
	var map: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(cfg.animationMap))
	_check(rider.configure(dto, _adapter, cfg, map, eq).is_empty(), "rider loads")
	rider.set_process(false)
	rider.set_physics_process(false)
	rider.rotation.y = PI
	_saddle(rider, "golden_plains_horse")
	var all := "--all" in OS.get_cmdline_user_args()
	var total := 0
	var candidates := Approach.CONTACT.duplicate()
	candidates.merge(Approach.Punch.REACH)
	candidates.merge(Approach.Heron.PECK)
	for species: String in candidates:
		if not all and species not in DEMO and species not in LARGE and species not in Approach.Punch.REACH and species not in Approach.Heron.PECK:
			continue
		var enemy := _create(species, 33)
		var control := _create(species, 35)
		for actor in [enemy, control]:
			actor.rotation.y = 0.0
			actor._in_combat = true
			actor.animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
			actor.get_skeleton().modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
		if species == "mire_goblin":
			# The fist passes under a tall horse's chest. Take the
			# lower, turned flank of a rat as the obstruction instead.
			_saddle(rider, "giant_rat")
			rider._mount_visual.rotation.y = deg_to_rad(45)
			rider._mount_visual.position.z = .26
		# The hand clears a horse after the approach is shortened.
		# At the same range the rat's lower chest also needs an elbow bend.
		if species == "baboon":
			_shorten(species, enemy, control, rider, 71, false, false)
			_shorten(species, enemy, control, rider, 72, true, false)
			_saddle(rider, "giant_rat")
		var initial := enemy.global_transform
		_shorten(species, enemy, control, rider, 73, false)
		_shorten(species, enemy, control, rider, 74, true)
		_check(initial.is_equal_approx(enemy.global_transform), "%s keeps its tile" % species)
		if species in ["mire_goblin", "baboon"]:
			_saddle(rider, "golden_plains_horse")
		if species == "gnoll":
			_gnoll_guard(enemy, control, rider, "giant_rat", -25, .213, .5, 76)
			_gnoll_guard(enemy, control, rider, "jadefeather_raptor", -100, -.096, -.5, 77)
			_saddle(rider, "golden_plains_horse")
		if species == "highland_orc":
			_guard_release(enemy, rider)
		if species in LARGE:
			_large(enemy, rider, int(LARGE[species].x), LARGE[species].y)
		enemy.queue_free()
		control.queue_free()
		total += 1
		await process_frame
		if total % 6 == 0:
			NativeAnimationImporter.clear()
			GlbSceneCache.clear()
	rider.set_mount_state({}, _models)
	rider.queue_free()
	await process_frame
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	await process_frame
	print("CREATURE APPROACH ", total, " models, ", _checks, " checks, ", _problems, " failures")
	quit(1 if _problems else 0)

func _saddle(rider: ReplicatedActor3D, mount: String) -> void:
	rider.set_mount_state({"mode": "mounted", "mount_id": mount, "gait": "cruise"}, _models)
	rider._mount_visual.set_process(false)
	rider._mount_visual._process(0.0)

func _shorten(id: String, enemy: ReplicatedActor3D, control: ReplicatedActor3D,
		rider: ReplicatedActor3D, sequence: int, late: bool, expect_bend := true) -> void:
	var tag := "%s %s" % [id, "late" if late else "early"]
	var rig := enemy.get_skeleton()
	var clock := enemy.animation_player
	var dto := {"command": 46, "command_sequence": sequence}
	for actor in [enemy, control]:
		actor.play_action(&"combat_idle", true)
		actor.animation_player.advance(.5)
	var toes := PackedInt32Array()
	var reference := control.get_skeleton()
	# Record ankle heights in guard, before either pair of legs lifts.
	var ankle_y := {}
	if id in Approach.Foothold.SHELLS:
		for name in Approach.Foothold.SHELLS[id][2]:
			var joint := rig.find_bone(name)
			toes.append(joint)
			var node := reference.global_transform * reference.get_bone_global_pose(joint).origin
			ankle_y[joint] = node.y - control.global_position.y
	if not late:
		enemy.remember_low_contact(dto, rider)
	for actor in [enemy, control]:
		actor._last_command_sequence = sequence
		actor.play_action(&"attack_primary", true)
		actor.animation_player.advance(.15)
	if late:
		enemy.remember_low_contact(dto, rider)
	var approach := enemy._creature_approach
	_check(approach != null and control._creature_approach == null, tag + " per-creature cue")
	if approach == null:
		return
	var shared := clock.get_animation(clock.assigned_animation)
	_check(shared == control.animation_player.get_animation(control.animation_player.assigned_animation),
		tag + " shared strike")
	var at := clock.current_animation_position
	enemy.remember_low_contact(dto, rider)
	enemy.remember_low_contact({"command": 46, "command_sequence": sequence - 1}, rider)
	_check(approach == enemy._creature_approach and at == clock.current_animation_position,
		tag + " no restart or double offset")
	var wrist := -1
	var forearm := -1
	if id in Approach.Punch.REACH:
		_check(approach._punch != null, tag + " fitted strike")
		if approach._punch == null:
			return
		var arm: Vector3i = approach._punch._arms[0]
		forearm = arm.y
		wrist = arm.z
	elif id in Approach.Heron.PECK:
		_check(approach._peck != null, tag + " fitted bill")
		forearm = rig.find_bone("spine_3")
		wrist = rig.find_bone("head")
	var bend := .0
	var stretch := .0
	var furthest := .0
	if id == "giant_centipede":
		for i in rig.get_bone_count():
			if str(rig.get_bone_name(i)).begins_with("RL_Centipede_pair_") and str(rig.get_bone_name(i)).ends_with("_3"):
				toes.append(i)
	var support := 0
	var min_support := 4
	var previous := {}
	var slide := .0
	var step := .0
	for frame in 23:
		for actor in [enemy, control]:
			actor.animation_player.advance(1.0 / 30.0)
		if wrist >= 0:
			var q := rig.get_bone_global_pose(wrist)
			var other := reference.get_bone_global_pose(wrist)
			var x := q.origin - rig.get_bone_global_pose(forearm).origin
			var y := other.origin - reference.get_bone_global_pose(forearm).origin
			bend = maxf(bend, x.distance_to(y))
			stretch = maxf(stretch, absf(x.length() - y.length()))
		for bone in approach._roots:
			var p := rig.global_transform * rig.get_bone_global_pose(bone).origin
			var other := control.get_skeleton()
			var q := other.global_transform * other.get_bone_global_pose(bone).origin
			furthest = maxf(furthest, p.z - q.z)
			step = maxf(step, absf(p.y - q.y))
		support = 0
		for toe in toes:
			var p := rig.global_transform * rig.get_bone_global_pose(toe).origin
			if p.y - enemy.global_position.y <= float(ankle_y.get(toe, 0.0)) + .002:
				support += 1
				if previous.has(toe):
					slide = maxf(slide, p.distance_to(previous[toe]))
				previous[toe] = p
			else:
				previous.erase(toe)
		min_support = mini(min_support, support)
	if wrist >= 0:
		if expect_bend:
			_check(bend > .01 and stretch < .0001, tag + " bends without stretching " + str(Vector2(bend, stretch)))
		else:
			_check(bend < .0001 and stretch < .0001, tag + " leaves a clear arm alone")
	if id in Approach.Foothold.SHELLS:
		_check(furthest > .02 and step < .011, tag + " shell follows the shortened steps " + str(Vector2(furthest, step)))
		_check(min_support >= 2 and slide < .015, tag + " diagonal support " + str(Vector2(min_support, slide)))
	elif id in Approach.CONTACT:
		_check(furthest > .02 and step < .001, tag + " adjusts reach while preserving lift " + str(Vector2(furthest, step)))
	if id == "giant_centipede":
		_check(toes.size() == 24 and slide < .011, tag + " planted toe slip " + str(slide))
	_check(is_equal_approx(clock.current_animation_position, control.animation_player.current_animation_position),
		tag + " attack clock")
	var bone := wrist if wrist >= 0 else int(approach._roots[0])
	var before := rig.get_bone_global_pose(bone)
	enemy.play_action(&"pain", true)
	clock.advance(.0)
	_check(enemy._creature_approach == null and not clock.mixer_applied.is_connected(approach._apply),
		tag + " interruption releases the contact")
	_check(before.origin.distance_to(rig.get_bone_global_pose(bone).origin) < .001,
		tag + " flinch keeps the last displayed position")
	enemy.remember_low_contact(dto, rider)
	_check(enemy._creature_approach == null, tag + " cue after pain is ignored")


# A two-tile gnoll can counter beside either end of the mount. Its nose
# still needs room when the claw has already landed.
func _gnoll_guard(enemy: ReplicatedActor3D, control: ReplicatedActor3D, rider: ReplicatedActor3D,
		mount: String, yaw: float, step_back: float, side: float, sequence: int) -> void:
	_saddle(rider, mount)
	rider._mount_visual.rotation.y = deg_to_rad(yaw)
	rider._mount_visual.position.z = step_back
	var rig := enemy.get_skeleton()
	var reference := control.get_skeleton()
	var head := rig.find_bone("head")
	var neck := rig.find_bone("neck_01")
	var base := rig.find_bone("spine_01")
	for actor in [enemy, control]:
		actor.position = rider.position + Vector3(side, .0, 1.5)
		actor.set_footprint(Vector2i(2, 2))
		actor.play_action(&"combat_idle", true)
		actor.animation_player.advance(.55)
		actor._last_command_sequence = sequence
		actor.play_action(&"attack_primary", true)
	enemy.remember_low_contact({"command": 46, "command_sequence": sequence}, rider)
	var clock := enemy.animation_player
	var lift := .0
	var last := Quaternion.IDENTITY
	var change := .0
	var drift := .0
	var carry := PI
	var offset := Vector3(.0, .296, .149)
	var step := 1.0 / 60.0
	for frame in 110:
		clock.advance(step)
		control.animation_player.advance(step)
		if enemy.current_action != &"attack_primary":
			break
		var a := rig.global_transform * rig.get_bone_global_pose(head) * offset
		var b := reference.global_transform * reference.get_bone_global_pose(head) * offset
		lift = maxf(lift, a.distance_to(b))
		# The spine turns during the rake. Measure the added rotation
		# in the same skeleton space on both sides of the comparison.
		var displayed := rig.get_bone_global_pose(neck).basis.orthonormalized()
		var original := reference.get_bone_global_pose(neck).basis.orthonormalized()
		var extra := (displayed * original.transposed()).get_rotation_quaternion()
		change = maxf(change, last.angle_to(extra))
		last = extra
		var back := rig.get_bone_global_pose(base).origin
		drift = maxf(drift, back.distance_to(reference.get_bone_global_pose(base).origin))
		if frame >= 16 and frame <= 48:
			carry = minf(carry, extra.angle_to(Quaternion.IDENTITY))
	_check(lift > .095 and lift < .55, "gnoll clears %s, muzzle offset %f" % [mount, lift])
	_check(change < .067 and last.angle_to(Quaternion.IDENTITY) < .01,
		"gnoll raises its nose smoothly and settles against " + mount)
	_check(drift < .0001 and enemy._creature_approach == null, "gnoll keeps the torso on its original arc")
	if mount == "jadefeather_raptor":
		_check(carry > .20 and carry < .5, "gnoll clears the talon in one motion")


func _guard_release(enemy: ReplicatedActor3D, rider: ReplicatedActor3D) -> void:
	_saddle(rider, "giant_rat")
	rider._mount_visual.rotation.y = deg_to_rad(-46)
	rider._mount_visual.position.z = .395
	var player := enemy.animation_player
	var rig := enemy.get_skeleton()
	var wrist := rig.find_bone(&"hand_l")
	enemy.play_action(&"combat_idle", true)
	player.advance(.5)
	enemy._last_command_sequence = 75
	enemy.play_action(&"attack_primary", true)
	enemy.remember_low_contact({"command": 46, "command_sequence": 75}, rider)
	var cue := enemy._creature_approach
	for frame in 140:
		if enemy.current_action != &"attack_primary" or player.current_animation_position >= player.current_animation_length - .02:
			break
		player.advance(1.0 / 60.0)
	var before := rig.global_transform * rig.get_bone_global_pose(wrist).origin
	player.advance(.021)
	var after := rig.global_transform * rig.get_bone_global_pose(wrist).origin
	_check(cue != null and enemy._creature_approach == null and enemy.current_action == &"combat_idle" and
		not player.mixer_applied.is_connected(cue._apply), "release the correction on the last frame")
	_check(before.distance_to(after) < .025, "keep wrist position at the handoff to guard")
	_saddle(rider, "golden_plains_horse")

# Large monsters are configured with a footprint and scale from the
# server. Exercise the automatic reach limit and an in-flight rider cue.
func _large(enemy: ReplicatedActor3D, rider: ReplicatedActor3D, width: int, scale: float) -> void:
	var id := enemy._wild_id
	var rig := enemy.get_skeleton()
	var clock := enemy.animation_player
	enemy.set_server_scale(scale)
	enemy.set_footprint(Vector2i.ONE * width)
	enemy.position = rider.position + Vector3(.5 if width % 2 == 0 else .0, .0, (width + 1) * .5)
	var initial := enemy.global_transform
	enemy.play_action(&"combat_idle", true)
	clock.advance(.5)
	enemy._last_command_sequence = 75
	enemy.play_action(&"attack_primary", true)
	clock.advance(.15 * clock.current_animation_length / clock.speed_scale)
	var baseline := enemy._creature_approach
	_check(baseline != null and baseline.sequence < 0, id + " large reach")
	if baseline == null:
		return
	var bone := baseline._roots[0]
	var visible := rig.get_bone_global_pose(bone)
	var time := clock.current_animation_position
	var world := rig.global_basis.z.length()
	var spare := (float(Approach.CONTACT[id].x) * .001 * scale * enemy._small_creature_scale /
		enemy._creature_boost(1.0) - baseline._shorten * world)
	_check(absf(spare - (width + 1) * .5) < .17, id + " reach follows footprint " + str(spare))
	enemy.remember_low_contact({"command": 46, "command_sequence": 75}, rider)
	var cue := enemy._creature_approach
	_check(cue != null and cue.sequence == 75 and cue != baseline and
		not clock.mixer_applied.is_connected(baseline._apply), id + " refines instead of stacking")
	clock.advance(.0)
	_check(is_equal_approx(time, clock.current_animation_position) and
		visible.origin.distance_to(rig.get_bone_global_pose(bone).origin) * world < .001,
		id + " no mid-step jump")
	clock.advance(.3 * clock.current_animation_length)
	_check(enemy.global_transform.is_equal_approx(initial) and cue._shorten >= baseline._shorten - .001,
		id + " shortens in place")
	enemy.play_action(&"combat_idle", true)
	clock.advance(.3)
	_check(enemy._creature_approach == null, id + " releases correction")
