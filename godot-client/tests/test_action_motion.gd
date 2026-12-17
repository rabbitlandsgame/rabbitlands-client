extends SceneTree
## Exercise the production animation cache and both books with their real
## rigs. All motion is sampled in skeleton space (+Z forward), in metres.
const Rigs := preload("res://src/ui/action_preview_rigs.gd")
const Spells := preload("res://src/ui/spell_effect_preview.gd")
const Techniques := preload("res://src/ui/technique_effect_preview.gd")
const Motions := preload("res://src/world/technique_presentation.gd")
const TechniqueClips := preload("res://src/actors/technique_animation_library.gd")
const HANDS := [&"hand_l", &"hand_r"]
const FEET := [&"foot_l", &"foot_r", &"ball_l", &"ball_r"]
var failures := 0
var checks := 0
var player: AnimationPlayer
var skeleton: Skeleton3D

func _init() -> void:
	_run.call_deferred()

func expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _play(clip: StringName) -> void:
	player.stop()
	player.play(clip, 0.0)
	player.advance(0.0)

func _at(time: float) -> void:
	player.seek(time, true)
	skeleton.force_update_all_bone_transforms()

func _bone(name: StringName) -> Transform3D:
	return skeleton.get_bone_global_pose(skeleton.find_bone(name))

func _positions(bones: Array) -> PackedVector3Array:
	var points := PackedVector3Array()
	for name: StringName in bones:
		points.append(_bone(name).origin)
	return points

func _difference(a: PackedVector3Array, b: PackedVector3Array) -> float:
	var worst := 0.0
	for i in a.size():
		worst = maxf(worst, a[i].distance_to(b[i]))
	return worst

func _series(clip: StringName, bones: Array) -> Array[PackedVector3Array]:
	_play(clip)
	var duration := player.current_animation_length
	var frames: Array[PackedVector3Array] = []
	for i in ceili(duration * 60) + 1:
		_at(minf(i / 60.0, duration))
		frames.append(_positions(bones))
	return frames

# Command-only casts, targeting, and cancellation can run before a
# visual ID is known. Cover real playback, including the return blend.
func _commands(actor: ReplicatedActor3D) -> void:
	var toes := FEET + [&"ball_leaf_l", &"ball_leaf_r"]
	for combat in [false, true]:
		actor._in_combat = combat
		var idle := &"combat_idle" if combat else &"idle"
		for action: StringName in [&"cast", &"cast_defensive", &"heal", &"cast_channel_enter", &"pain"]:
			actor.play_action(idle, true)
			player.advance(0.2)
			skeleton.force_update_all_bone_transforms()
			var support := _positions(toes)
			var hands := _positions(HANDS)
			var step := 0.0
			var drift := 0.0
			actor.play_action(action, true)
			expect(actor.current_action == action, "%s plays from %s" % [action, idle])
			for i in 246:
				if action == &"cast_channel_enter" and i == 140:
					expect(actor.current_action == &"cast_channel", "the channel sustains from %s" % idle)
					actor.play_action(&"cast_exit", true)
				player.advance(1.0 / 120.0)
				skeleton.force_update_all_bone_transforms()
				drift = maxf(drift, _difference(support, _positions(toes)))
				var now := _positions(HANDS)
				step = maxf(step, _difference(hands, now))
				hands = now
			expect(drift < 0.010 and step < 0.085 and actor.current_action == idle,
				"%s returns to %s, foot drift %.4f, hand step %.4f" % [action, idle, drift, step])

func _casts(caster: ReplicatedActor3D) -> void:
	var originals := {}
	var references := {}
	var witness := HANDS + FEET + [&"pelvis", &"root"]
	_play(&"Fighting_Idle")
	_at(0.0)
	var rest := _positions(witness)
	for action: StringName in [&"cast_aggressive", &"cast_defensive", &"heal"]:
		var donor := caster.resolver.clip_for_action(action)
		originals[action] = donor
		references[action] = _series(donor, witness)
	var routes := {}
	var gestures := {}
	for id: int in SpellPresentation.EFFECT_ACTIONS:
		var action := SpellPresentation.action_for_effect(id)
		caster.set_spell_variant(id)
		var name := caster.resolver.clip_for_action(action)
		expect(name.begins_with("spell_variants/") and player.has_animation(name), "gesture for visual %d" % id)
		routes[id] = name
		if gestures.has(name): continue
		var marker := SpellPresentation.release_marker(action)
		var source := player.get_animation(originals[action])
		var variant := player.get_animation(name)
		expect(variant != source and variant.loop_mode == Animation.LOOP_NONE and is_equal_approx(variant.length, source.length),
			"%s keeps its donor clock" % name)
		var frames := _series(name, witness)
		var drift := 0.0
		var stride := 0.0
		var closing := INF
		var transfer := 0.0
		for i in frames.size():
			for foot in range(2, 6):
				drift = maxf(drift, frames[i][foot].distance_to(rest[foot]))
			drift = maxf(drift, frames[i][7].distance_to(rest[7]))
			transfer = maxf(transfer, frames[i][6].distance_to(rest[6]))
			closing = minf(closing, frames[i][0].distance_to(frames[i][1]))
			if i > 0:
				for hand in 2:
					stride = maxf(stride, frames[i][hand].distance_to(frames[i-1][hand]))
		expect(drift < 0.002 and transfer > 0.045, "%s transfers weight without dragging the feet" % name)
		expect(stride < 0.13 and closing > 0.085, "%s has no snap or crossed wrists" % name)
		expect(_difference(frames.front(), rest) < 0.001 and _difference(frames.back(), rest) < 0.001,
			"%s retains both boundary poses" % name)
		var signature := PackedVector3Array()
		for t: float in [marker * 0.58, marker, marker + 0.18]:
			_at(t)
			signature.append_array(_positions(HANDS))
		for other: String in gestures:
			expect(_difference(signature, gestures[other]) > 0.08, "%s and %s have distinct gestures" % [name, other])
		gestures[name] = signature
	expect(gestures.size() == 14, "fourteen casting gestures across %d visuals" % routes.size())
	var heal: PackedVector3Array = gestures[routes[1]]
	expect(heal[2].y > 1.45 and heal[4].y > 1.45, "raised healing palm through release")
	var grab: PackedVector3Array = gestures[routes[86]]
	expect(grab[2].z - grab[4].z > 0.21, "life drain pulls back as the energy returns")
	_play(routes[83])
	_at(0.45)
	var pointer := skeleton.get_bone_pose_rotation(skeleton.find_bone(&"index_02_l"))
	var folded := skeleton.get_bone_pose_rotation(skeleton.find_bone(&"ring_02_l"))
	expect(pointer.angle_to(Quaternion.IDENTITY) + 0.40 < folded.angle_to(Quaternion.IDENTITY), "magic bolt points with the leading index finger")
	_play(routes[86])
	_at(0.45)
	var finger := skeleton.find_bone(&"middle_02_l")
	var opened := skeleton.get_bone_pose_rotation(finger)
	_at(0.67)
	expect(opened.angle_to(skeleton.get_bone_pose_rotation(finger)) > 0.45, "life drain closes around the returning energy")
	var high := SpellAnimationLibrary.presentation_clip(player, skeleton, routes[86], "", true)
	expect(high == routes[86], "a full-detail cast can reuse its shared standing animation")
	for action in originals:
		var unchanged := _series(originals[action], witness)
		var drift := 0.0
		for i in unchanged.size():
			drift = maxf(drift, _difference(unchanged[i], references[action][i]))
		expect(drift < 0.0001, "%s was not changed in place" % action)
	var shared := SpellAnimationLibrary.install(player, caster.resolver)
	expect(player.get_animation_library(&"spell_variants").get_animation_list().size() == gestures.size() and not shared.is_empty(),
		"repeated installation does not grow the player library")
	var enter := _series(&"Combat_Channel_Enter", HANDS)
	var hold := _series(&"Combat_Channel", HANDS)
	var exit := _series(&"Combat_Channel_Exit", HANDS)
	expect(_difference(enter.back(), hold.front()) < 0.002 and _difference(hold.front(), exit.front()) < 0.04,
		"channel holds its pose across the enter and exit seams")
	expect(_difference(exit.back(), enter.front()) < 0.08, "channel lowers its hands only once")

# Positive means the knee bends toward the toes. A hyperextended
# starting pose can otherwise keep both feet planted and bend backwards.
func _knee_bend(side: String) -> float:
	var hip := _bone(StringName("thigh_" + side)).origin
	var knee := _bone(StringName("calf_" + side)).origin
	var foot := _bone(StringName("foot_" + side))
	var line := (foot.origin - hip).normalized()
	var forward := foot.basis.y.slide(line).normalized()
	return (knee - hip).dot(forward)

func _switch_stance(caster: ReplicatedActor3D) -> void:
	for fighting in [false, true]:
		caster._in_combat = fighting
		var idle := &"combat_idle" if fighting else &"idle"
		for visual: int in [2, 1, 75]:
			caster.play_action(idle, true)
			player.advance(0.0)
			skeleton.force_update_all_bone_transforms()
			var support := _positions(FEET)
			var hands := _positions(HANDS)
			caster.set_spell_variant(visual)
			caster.play_action(SpellPresentation.action_for_effect(visual), true)
			player.advance(1.0 / 120.0)
			skeleton.force_update_all_bone_transforms()
			expect(_difference(hands, _positions(HANDS)) < 0.055, "cast starts from %s" % idle)
			var worst := 0.0
			var count := ceili((player.current_animation_length + 0.20) * 120)
			for i in count:
				player.advance(1.0 / 120.0)
				skeleton.force_update_all_bone_transforms()
				worst = maxf(worst, _difference(support, _positions(FEET)))
				if i == 36:
					expect(minf(_knee_bend("l"), _knee_bend("r")) > 0.035,
						"both knees flex forward in cast %d from %s" % [visual, idle])
			expect(worst < 0.01 and caster.current_action == idle,
				"cast %d recovers to %s without a foot swap (%.4f m)" % [visual, idle, worst])

func _defence() -> void:
	var guard := _series(&"Fighting_Idle", FEET + [&"Head"])
	var reaction := _series(&"Combat_Recoil", FEET + [&"Head"])
	var drift := 0.0
	for i in reaction.size():
		for foot in 4:
			drift = maxf(drift, guard[i][foot].distance_to(reaction[i][foot]))
	expect(drift < 0.002 and reaction[5][4].z < guard[5][4].z - 0.12,
		"reaction bends away from contact and keeps the fighting stance")
	expect(_difference(reaction.back(), guard[reaction.size()-1]) < 0.015, "recoil recovers without a second hit")
	var toes := FEET + [&"ball_leaf_l", &"ball_leaf_r"]
	_play(&"Fighting_Idle")
	_at(0.0)
	var rest := _positions(toes)
	for name: StringName in [&"Technique_Shield_Bash", &"Technique_Brace", &"Technique_Retreat"]:
		var worst := 0.0
		for pose: PackedVector3Array in _series(name, toes):
			worst = maxf(worst, _difference(pose, rest))
		expect(worst < 0.002, "%s keeps ankles and toes in guard" % name)
	var dodge := _series(&"Technique_Step_Back", toes)
	var lowest := INF
	for pose: PackedVector3Array in dodge:
		for toe in pose: lowest = minf(lowest, toe.y)
	expect(lowest >= -0.001 and dodge[24][4].y > 0.07 and dodge[24][5].y > 0.06, "dodge clears the floor, including the blend")
	expect(_difference(rest, dodge.front()) < 0.002 and _difference(rest, dodge.back()) < 0.002,
		"dodge leaves and lands in guard")
	var marker := Motions.contact_delay("shield_bash", "strike", 1.0)
	for name: StringName in [&"Technique_Shield_Bash", &"Technique_Brace"]:
		_play(name)
		_at(marker)
		var hand := _bone(&"hand_l")
		var normal := (hand.basis * TechniqueClips.SHIELD_NORMAL).normalized()
		var center := hand * TechniqueClips.SHIELD_CENTER
		expect(normal.z > 0.985 and center.z > 0.57 and absf(center.x) < 0.10,
			"%s presents its face, centered and extended" % name)
		if name == &"Technique_Shield_Bash":
			_at(marker - 0.13)
			var loaded := _bone(&"hand_l") * TechniqueClips.SHIELD_CENTER
			expect(center.z - loaded.z > 0.18, "shield drives forward from the loaded guard")

func _strikes(actor: ReplicatedActor3D) -> void:
	var feet := FEET + [&"ball_leaf_l", &"ball_leaf_r"]
	_play(&"Fighting_Idle")
	_at(0.0)
	var rest := _positions(feet)
	var stance := _positions(feet + HANDS)
	for name: StringName in [&"Technique_Heavy", &"Technique_Cleave", &"Technique_Precise",
			&"Technique_Sunder", &"Technique_Low_Cut", &"Technique_Thrust", &"Technique_Riposte",
			&"Technique_Executioner", &"Technique_Charge_Land", &"Technique_Charge_Strike", &"Technique_Flurry"]:
		var frames := _series(name, feet)
		var drift := 0.0
		var low := INF
		for pose: PackedVector3Array in frames:
			for i in pose.size():
				if i % 2 == 0: drift = maxf(drift, pose[i].distance_to(rest[i]))
				low = minf(low, pose[i].y)
		expect(drift < 0.004 and low >= 0.0, "%s support foot and toe clearance" % name)
		expect(_difference(rest, frames.front()) < 0.003 and _difference(rest, frames.back()) < 0.003,
			"%s returns both feet to guard" % name)
	var leap := _series(&"Technique_Charge_Leap", feet + HANDS)
	expect(_difference(stance, leap.front()) < 0.005 and _difference(stance, leap.back()) < 0.005,
		"charge starts and lands in guard even with an immediate transition")
	# Use the equipped spear. Check clearance throughout the wind-up,
	# and the point's direction and extension at the real contact time.
	actor.apply_equipment_visuals({0: 134})
	_play(&"Technique_Thrust")
	var contact := Motions.contact_delay("lunge", "strike", 1.9)
	var clearance := INF
	var ready := Vector3.ZERO
	var tip := Vector3.ZERO
	for i in 31:
		_at(contact * i / 30.0)
		var grip := _bone(&"hand_r").origin
		var knee := _bone(&"calf_r").origin
		tip = skeleton.global_transform.affine_inverse() * actor.weapon_trail_tip()
		var butt := grip - (tip - grip).normalized() * 0.45
		clearance = minf(clearance, knee.distance_to(Geometry3D.get_closest_point_to_segment(knee, butt, tip)))
		if i == 15: ready = tip
	expect(clearance > 0.14, "spear clears the front knee")
	expect(tip.z - ready.z > 0.46 and tip.z > 1.8 and tip.y > 0.8 and absf(tip.x) < 0.16,
		"lunge drives the equipped spear toward the target")

func _books() -> void:
	var tech := Techniques.new()
	root.add_child(tech)
	tech.size = Vector2(784, 434)
	tech.set_technique({"key": "lunge"})
	tech.source.animation_player.advance(0.0)
	tech.source.get_skeleton().force_update_all_bone_transforms()
	var extent := tech._camera.size * 0.5 * tech.size.y / tech.size.x
	var tip: Vector3 = tech._camera.get_camera_transform().affine_inverse() * tech.source.weapon_trail_tip()
	expect(tip.y < extent - 0.05, "the wide preview includes the spear tip")
	tech.set_technique({"key": "step_back"})
	expect(is_zero_approx(tech._camera.v_offset), "selecting a dodge releases the overhead framing")
	tech.set_process(false)
	tech.stage.process_mode = Node.PROCESS_MODE_DISABLED
	var start := tech.source.position
	tech._process(0.3)
	expect(tech.source.animation_player.assigned_animation == "Technique_Step_Back"
		and tech.target.animation_player.assigned_animation == "Technique_Precise", "step back evades a real incoming swing")
	tech._process(0.56)
	expect(tech.source.position.x < start.x - 1.0 and tech.target.current_action != &"pain", "only the preview escapes")
	tech.set_technique({"key": "fighting_retreat"})
	start = tech.source.position
	tech._process(0.5)
	expect(tech.source.animation_player.assigned_animation == "Technique_Retreat" and tech.source.position == start,
		"fighting retreat prepares a guard without fleeing")
	tech.set_technique({"key": "flurry"})
	tech._process(0.30)
	var opponent := tech.target.animation_player
	for i in 3:
		tech._process(0.18)
		opponent.advance(0.18)
		var waiting := tech.target.current_action == &"combat_idle" if i == 0 else opponent.current_animation_position > 0.32
		expect(waiting, "flurry waits for contact %d" % i)
		tech._process(0.012)
		opponent.advance(0.012)
		expect(tech.target.current_action == &"pain" and opponent.current_animation_position < 0.02,
			"flurry restarts recoil on contact %d" % i)
		tech._process(0.16)
		opponent.advance(0.16)
	opponent.advance(0.30)
	expect(tech.target.current_action == &"combat_idle", "the final recoil settles into guard")
	tech.set_technique({"key": "riposte"})
	tech._process(0.50)
	expect(tech.target._equipment_visuals.get(0) == 114 and tech.target.current_action == &"attack_primary",
		"riposte opponent is armed and attacks first")
	tech._process(0.71)
	tech.replay()
	tech._process(0.29)
	expect(tech.target.current_action == &"combat_idle", "replay clears queued counter")
	tech._process(0.94)
	tech.hide()
	var spell := Spells.new()
	spell.rigs = tech.rigs
	root.add_child(spell)
	spell.set_expanded(true)
	for id in [84, 0, 83, 2, 10, 86, 1]:
		spell.set_spell({"visual": id, "scope": "target"}, 1)
		spell.set_process(false)
		spell.stage.process_mode = Node.PROCESS_MODE_DISABLED
		var caster := spell.rigs.source
		var recipient := spell.rigs.target
		var fx: WorldEffect3D = spell.effects.get_child(0)
		expect(recipient._equipment_visuals.get(0, 0) == 0 and recipient.current_action == &"combat_idle",
			"switch to spell %d clears the weapon and old hit" % id)
		var marker := SpellPresentation.release_marker(caster.current_action)
		expect(is_equal_approx(fx.release_delay, marker), "release follows %d animation" % id)
		caster.animation_player.advance(marker)
		var rig := caster.get_skeleton()
		rig.force_update_all_bone_transforms()
		fx._update_anchors()
		if id in [0, 83, 84]:
			var hand := rig.find_bone(&"hand_r" if id == 0 else &"hand_l")
			var palm := rig.global_transform * rig.get_bone_global_pose(hand)
			expect(fx.to_global(fx.flight.start).distance_to(palm.origin) < 0.055, "effect %d starts on its leading hand" % id)
		var contact := marker + (0.0 if id in [10, 86] else float(fx.flight.duration))
		spell._process(contact - 0.002)
		expect(recipient.current_action == &"combat_idle", "no early hit for %d" % id)
		spell._process(0.004)
		expect((recipient.current_action == &"pain") == (id != 1), "damage at contact, no flinch on a heal for %d" % id)
		spell.replay()
		expect(recipient.current_action == &"combat_idle", "replay clears reaction %d" % id)
	spell.free()
	tech.free()

func _run() -> void:
	var stage := Node3D.new()
	root.add_child(stage)
	var rigs := Rigs.new()
	rigs.attach(stage)
	player = rigs.source.animation_player
	skeleton = rigs.source.get_skeleton()
	_commands(rigs.source)
	_casts(rigs.source)
	_switch_stance(rigs.source)
	_defence()
	_strikes(rigs.source)
	stage.free()
	_books()
	await process_frame
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	print("action motion: %d checks, %d failures" % [checks, failures])
	quit(failures)
