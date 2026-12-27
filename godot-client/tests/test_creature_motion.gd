extends SceneTree
## Exercise the installed clips, shared meshes and the real animation gate.
## Pass --all to include every profiled native creature.
const Transition := preload("res://src/actors/creature_transition.gd")
const Motion := preload("res://src/actors/creature_motion.gd")
const Stance := preload("res://src/actors/creature_stance.gd")
const Placement := preload("res://src/actors/creature_placement.gd")
const Ornaments := preload("res://src/actors/creature_ornaments.gd")
const SAMPLE := [
	"rabbit", "golden_plains_horse", "dire_wolf", "river_otter", "raven", "sapphire_peafowl",
	"mimic", "four_armed_guardian", "manticore", "tidal_claw_construct", "arachne",
	"thornwood_dryad_queen", "slime", "arcane_core_colossus", "verdant_treant",
	"armadillo", "giant_wasp", "crystal_shore_crab", "skunk", "briarhide_wolf", "spectral_forest_duelist",
	"moss_bearded_giant", "amethyst_stone_golem", "crag_ogre", "coal_kobold", "sapling_sprite", "arcane_crystal_automaton",
	"giant_centipede", "giant_snail", "seahorse", "merfolk", "amber_lantern_moth", "thornbark_wolf",
	"walrus", "burrowing_landshark", "stalactite_maw", "crawling_hand", "cobra",
]
var _adapter := CoordinateAdapter.new({"metresPerTile": 1.0, "walkingHeight": 0.0})
var _checks := 0
var _problems := 0
var _models: Dictionary

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_problems += 1
		push_error(label)

func _run() -> void:
	_models = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json")).models
	var all := "--all" in OS.get_cmdline_user_args()
	var count := 0
	for id: String in Motion.Gestures.RIGS:
		_check(_models.has(id), "%s registered" % id)
		if not _models.has(id):
			continue
		var model: Dictionary = _models[id]
		_check(Placement.wild_id(model, {}) == id and Placement.wild_id(model, {"mount_body": true}).is_empty(),
			"%s rider and wild presentations independent" % id)
		if not all and id not in SAMPLE:
			continue
		var actor := _create(id, 72)
		if actor._wild_motion != null:
			await _verify(id, actor)
		actor.queue_free()
		count += 1
		await process_frame
		if count % 6 == 0:
			NativeAnimationImporter.clear()
			GlbSceneCache.clear()
	_check(count == (Motion.Gestures.RIGS.size() if all else SAMPLE.size()), "all requested models exercised")
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	await process_frame
	print("CREATURE MOTION ", count, " models, ", _checks, " checks, ", _problems, " failures")
	quit(1 if _problems else 0)

func _snapshot(uid: int) -> Dictionary:
	return {"actor_id": uid, "x": 5, "y": 7, "rotation": 0, "kind": 5, "health": 45,
		"max_health": 45, "alive": true, "name": "", "equipment_visuals": {}}

func _create(id: String, uid: int) -> ReplicatedActor3D:
	var actor := ReplicatedActor3D.new()
	root.add_child(actor)
	var cfg: Dictionary = _models[id]
	var actions: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(cfg.animationMap))
	var errors := actor.configure(_snapshot(uid), _adapter, cfg, actions)
	_check(errors.is_empty() and actor._wild_motion != null, "%s load %s" % [id, errors])
	actor.set_process(false)
	actor.set_physics_process(false)
	return actor

func _verify(id: String, actor: ReplicatedActor3D) -> void:
	var motion := actor._wild_motion as Motion
	var profile: Array = Motion.Gestures.RIGS[id]
	if id == "sapling_sprite":
		var sapling := actor.get_skeleton()
		_check(sapling.find_bone("RL_Sapling_stem") >= 0 and sapling.find_bone("head_leaf") >= 0,
			"sapling keeps original joints and has fitted joints")
		for action: StringName in Stance.Sapling.ACTIONS:
			var name := "stance/" + action
			var animator := actor.animation_player
			_check(animator.has_animation(name) and animator.get_animation(name).get_track_count() == 19,
				"sapling drives both feet and both arms in %s" % action)
		_check(motion._head == PackedInt32Array([sapling.find_bone("RL_Sapling_neck"),
			sapling.find_bone("RL_Sapling_head")]), "sapling gaze follows the new head")
		_check(motion._tail.size() == 2 and motion._pair.size() == 2, "sapling trunk and elbows")
	elif id == "arcane_crystal_automaton":
		var machine := actor.get_skeleton()
		_check(machine.find_bone("wing_1_r") >= 0 and machine.find_bone("RL_Automaton_case") >= 0,
			"automaton keeps original joints and has fitted joints")
		for action: StringName in Stance.Automaton.Articulation.ACTIONS:
			var name := "stance/" + action
			var animator := actor.animation_player
			_check(animator.has_animation(name) and animator.get_animation(name).get_track_count() == 27,
				"automaton drives all six legs and the armillary in %s" % action)
		_check(motion._head == PackedInt32Array([machine.find_bone("RL_Automaton_collar"),
			machine.find_bone("RL_Automaton_axis")]), "automaton tracks with the spindle")
		_check(motion._tail.is_empty(), "automaton has no flexible tail")
	else:
		_check(motion._head.size() == profile[1].size() and motion._tail.size() == profile[2].size() \
			and (profile.size() < 4 or motion._pair.size() == profile[3].size()), "%s joints" % id)
	var player := actor.animation_player
	var rig := actor.get_skeleton()
	var gate := AnimationGate.new()
	var point := actor.global_position
	var base := player.get_animation_library(&"")
	var attack := actor.resolver.clip_for_action(&"attack_primary")
	var duration := player.get_animation(attack).length
	var clock := motion._clock
	actor.play_action(&"idle", true)
	if id == "rabbit":
		motion.notice(Vector3(-2, 0, -3))
		motion.notice(Vector3(2, 0, -3))
		_check(motion._notice_at == clock and motion._noticed_yaw == 25.0,
			"nearby footsteps get a bounded glance without a turn every frame")
	actor.set_animation_tier(AnimationGate.Tier.QUARTER, gate)
	# Skeleton3D commits manual advances at the end of the frame.
	var updates := [0]
	var count := func() -> void: updates[0] += 1
	rig.skeleton_updated.connect(count)
	for frame in 24:
		gate.advance(1.0 / 30.0)
		await process_frame
	rig.skeleton_updated.disconnect(count)
	_check(motion.active and updates[0] >= 6 and is_equal_approx(motion._clock - clock, .8 * motion._tempo), "%s reduced rate" % id)
	if id == "rabbit":
		_check(motion._aim.y > 0.0 and motion._aim.x > 0.0, "a nearby rabbit raises its head and looks towards the passer-by")
	actor.pause_for_parking(gate)
	var time := player.current_animation_position
	clock = motion._clock
	for frame in 12:
		gate.advance(1.0 / 30.0)
		await process_frame
	_check(not player.active and motion._clock == clock and player.current_animation_position == time,
		"%s parked" % id)
	actor.set_animation_tier(AnimationGate.Tier.HALF, gate)
	for frame in 6:
		gate.advance(1.0 / 30.0)
		await process_frame
	_check(player.active and motion._clock > clock, "%s resumed" % id)

	var dto := _snapshot(72)
	dto.merge({"in_combat": true, "command_sequence": 1, "command": 18})
	actor.apply_server_state(dto, _adapter)
	for rate: int in [60, 12, 5, 4]:
		for trial in 2:
			dto.command_sequence += 1
			dto.command = 46
			actor.apply_server_state(dto, _adapter)
			_check(actor.current_action == &"attack_primary", "%s attack at %d" % [id, rate])
			if id == "rabbit":
				motion.jolt()
				_check(motion._notice_at < 0 and actor.current_action == &"attack_primary", "contact keeps the strike and cancels foraging")
			actor.set_animation_tier(AnimationGate.Tier.PAUSED, gate)
			_check(player.active, "%s finish a one-shot out of view" % id)
			var frames := 0
			for frame in rate * 2:
				gate.advance(.5 / rate)
				gate.advance(.5 / rate)
				if rate == 4 or (rate == 12 and frame % 3 == 1):
					await process_frame
				if actor.current_action == &"attack_primary":
					frames += 1
				if trial == 0 and frame == 0:
					dto.command_sequence += 1
					actor.apply_server_state(dto, _adapter)
			_check(frames > 0 and actor.current_action == &"combat_idle" and player.is_playing(),
				"%s guard between rounds at %d" % [id, rate])
			if id == "rabbit": motion.brace(.6)
			actor.set_animation_tier(AnimationGate.Tier.HALF, gate)

	_check(base.get_animation(attack).length == duration, "%s native attack retained" % id)
	_check(actor.global_position.is_equal_approx(point), "%s no tile motion" % id)
	if id in Stance.LONG_LUNGE:
		_check(is_equal_approx(duration, 5.0), "%s long lunge uses original clip" % id)
	if id in ["mimic", "four_armed_guardian", "golden_plains_horse", "armadillo", "giant_wasp", "imp", "sapling_sprite", "arcane_crystal_automaton"] or id in Ornaments.PIECES:
		_shared_mesh(id, actor)
	actor.set_animation_tier(AnimationGate.Tier.FULL, gate)
	gate.reset()
	_transitions(id, actor)
	actor.set_cinematic_presentation(point, 0.0, &"idle")
	clock = motion._clock
	player.advance(.1)
	rig.advance(.1)
	await process_frame
	_check(motion._clock == clock and not String(player.assigned_animation).begins_with("stance/"),
		"%s cinematic keeps authored pose" % id)
	actor.end_cinematic_presentation()
	actor.play_action(&"death", true)
	_check(not motion.active, "%s no ambient movement through death" % id)

func _transitions(id: String, actor: ReplicatedActor3D) -> void:
	var player := actor.animation_player
	var rig := actor.get_skeleton()
	var fade := actor._creature_blend
	_check(fade != null, "%s has a transition controller" % id)
	if fade == null:
		return
	var supports: Array = Transition.FEET.get(id, [])
	_check(fade._feet.size() == supports.size(), "%s support chains present" % id)
	var complete := true
	for foot in fade._feet:
		var shin := rig.get_bone_parent(foot)
		for link: int in [shin, rig.get_bone_parent(shin)]:
			for child in rig.get_bone_children(link):
				complete = complete and child in fade._bones
	_check(complete, "%s support preserves adjacent skin joints" % id)
	for name: String in Transition.LANDMARKS.get(id, {}):
		_check(fade._tips.has(rig.find_bone(name)), "%s contact landmark %s" % [id, name])
	var native := player.get_animation(actor.resolver.clip_for_action(&"attack_primary"))
	if id in Stance.Contact.Pounce.BOUNDS or id in Stance.Scuttle.STEPS or id in Stance.Contact.Glide.PATHS \
			or id in ["armadillo", "giant_wasp", "giant_centipede", "sapling_sprite", "arcane_crystal_automaton"]:
		var strike := player.get_animation(&"stance/attack_primary")
		_check(strike != null and strike != native and is_equal_approx(strike.length, native.length),
			"%s extends a private clip without changing attack length" % id)
		if strike != null:
			for gesture: Array in Stance.Strikes.GESTURES.get(id, []):
				_check_gesture(id, gesture, rig, native, strike)
			var travel := .0
			for track in strike.get_track_count():
				if strike.track_get_type(track) != Animation.TYPE_POSITION_3D:
					continue
				var path := strike.track_get_path(track)
				if path.get_subname_count() != 1:
					continue
				var bone := rig.find_bone(path.get_subname(0))
				var body := id == "giant_centipede" and path.get_subname(0) == &"body"
				if bone < 0 or (not body and rig.get_bone_parent(bone) >= 0):
					continue
				var from := strike.position_track_interpolate(track, .0)
				for i in strike.track_get_key_count(track):
					var point: Vector3 = strike.track_get_key_value(track, i)
					travel = maxf(travel, Vector2(point.x - from.x, point.z - from.z).length())
			_check(travel > .07, "%s leaves the crouch" % id)

	if id == "giant_centipede":
		_centipede(actor)

	# A new action may interrupt the previous blend before either clip
	# reaches its next key. Both changes must preserve the visible pose.
	actor.play_action(&"combat_idle", true)
	player.advance(.31)
	actor.play_action(&"attack_primary", true)
	player.advance(.63)
	var valid := true
	for action: StringName in [&"run", &"pain"]:
		var poses: Array[Transform3D] = []
		for i in rig.get_bone_count():
			poses.append(rig.get_bone_global_pose(i))
		actor.play_action(action, action == &"pain")
		player.advance(.0)
		for i in rig.get_bone_count():
			var actual := rig.get_bone_global_pose(i)
			valid = valid and actual.is_finite() and actual.origin.distance_to(poses[i].origin) < .001 \
				and actual.basis.x.distance_to(poses[i].basis.x) < .001
		player.advance(1.0 / 60.0)
	_check(valid, "%s uninterrupted first frame" % id)
	player.advance(.26)
	_check(not player.mixer_applied.is_connected(fade._apply), "%s releases completed fade" % id)

# Check both the lead joint and the follow-through. A changed root path
# alone would leave a rigid animal sliding towards the opponent.
func _check_gesture(id: String, row: Array, rig: Skeleton3D, native: Animation, strike: Animation) -> void:
	var joint: StringName = row[0]
	var bone := rig.find_bone(joint)
	var label := "%s rotates %s" % [id, joint]
	var changed := false
	for track in strike.get_track_count():
		if strike.track_get_type(track) != Animation.TYPE_ROTATION_3D or bone < 0:
			continue
		var path := strike.track_get_path(track)
		if path.get_subname_count() != 1 or path.get_subname(0) != joint:
			continue
		var original := native.find_track(path, Animation.TYPE_ROTATION_3D)
		var times: Vector4 = row[1]
		var peak := (times.y + times.z) * .5 * strike.length
		var rest := rig.get_bone_rest(bone).basis.get_rotation_quaternion()
		var source := native.rotation_track_interpolate(original, peak) if original >= 0 else rest
		changed = source.angle_to(strike.rotation_track_interpolate(track, peak)) > .01
		break
	_check(changed, label)

# The centipede has a separate motion frame and 12 pairs of legs.
# Require that the bite travels with stepping feet and sustained support.
func _centipede(actor: ReplicatedActor3D) -> void:
	var rig := actor.get_skeleton()
	var player := actor.animation_player
	var toes := PackedInt32Array()
	for i in rig.get_bone_count():
		var name := String(rig.get_bone_name(i))
		if name.begins_with("RL_Centipede_pair_") and name.ends_with("_3"):
			toes.append(i)
	var supports := toes.size()
	var lifts := {}
	actor.play_action(&"attack_primary", true)
	for i in 35:
		player.advance(player.current_animation_length / 39.0)
		if i < 4:
			continue
		var planted := 0
		for toe in toes:
			var tip := rig.global_transform * rig.get_bone_global_pose(toe).origin
			if tip.y < actor.global_position.y + .005:
				planted += 1
			else:
				lifts[toe] = true
		supports = mini(supports, planted)
	_check(lifts.size() == 24 and supports >= 12, "centipede alternating feet %d / %d" % [lifts.size(), supports])

func _mesh(model: Node3D, count: int) -> ArrayMesh:
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if part.mesh is ArrayMesh and part.mesh.get_surface_count() == 1 \
				and part.mesh.surface_get_array_len(0) == count:
			return part.mesh
	return null

func _shared_mesh(id: String, actor: ReplicatedActor3D) -> void:
	var count: int = {"mimic": 4349, "four_armed_guardian": 3962, "golden_plains_horse": 3889, "armadillo": 3585,
		"giant_wasp": 3863, "imp": 3944, "sapling_sprite": 9000,
		"arcane_crystal_automaton": 4532}.get(id, 0)
	if count == 0:
		count = Ornaments.PIECES[id][0]
	var raw := GlbSceneCache.instantiate(_models[id].scene)
	var other := _create(id, 99)
	var source := _mesh(raw, count)
	var a := _mesh(actor._native_model, count)
	var b := _mesh(other._native_model, count)
	_check(source != null and a != null and a == b and a != source, "%s share fitted skin only" % id)
	_check(other._wild_motion != actor._wild_motion, "%s independent movement" % id)
	if a != null and source != null:
		var src: Dictionary = source.get("_surfaces")[0]
		var fit: Dictionary = a.get("_surfaces")[0]
		_check(src.skin_data != fit.skin_data and src.vertex_data == fit.vertex_data \
			and src.index_data == fit.index_data and a.get_blend_shape_count() == source.get_blend_shape_count(),
			"%s preserve original topology" % id)
		var stride := int(fit.skin_data.size() / float(count))
		var valid := stride in [16, 32]
		var changed := 0
		for i in count:
			var at := i * stride
			if src.skin_data.slice(at, at + stride) == fit.skin_data.slice(at, at + stride):
				continue
			changed += 1
			if id == "arcane_crystal_automaton":
				valid = valid and fit.skin_data.decode_u16(at + (stride >> 1)) == 65535
			var sum := 0
			for off in range(stride >> 1, stride, 2):
				sum += fit.skin_data.decode_u16(at + off)
			valid = valid and absi(65535 - sum) <= 8
		_check(valid and changed > 0, "%s normalized skin" % id)
		if Ornaments.PIECES.has(id):
			var expected := 0
			for mark: Array in Ornaments.PIECES[id].slice(1):
				expected += mark[2]
			_check(changed == expected, "%s all and only loose vertices (%d)" % [id, expected])
	other.queue_free()
	raw.free()
