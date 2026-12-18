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
		if routes.is_empty():
			expect(player.get_animation_library(&"spell_variants").get_animation_list().size() == 1,
				"one cast loads just its own gesture")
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
	expect(gestures.size() == 22, "twenty-two casting gestures across %d visuals" % routes.size())
	expect(player.get_animation(routes[2]) == player.get_animation("spell_poses/Combat_Cast_Aggressive_guard"),
		"direct command and named spell share the same full standing pose")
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
	_play(routes[81])
	for time in [0.25, 0.45, 0.53, 0.65]:
		_at(time)
		var head := _bone(&"Head").origin
		expect(_bone(&"index_03_r").origin.distance_to(head) > 0.135, "sighting hand clears the face")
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

	# The second stance only needs three of the casting gestures. These
	# libraries must not pin remote humanoids to full finger detail.
	var library := player.get_animation_library(&"spell_variants")
	expect(library.get_animation_list().size() == SpellAnimationLibrary.PROFILES.size() + 3,
		"changing stance only prepares the selected poses")
	caster.set_spell_variant(2)
	caster.play_action(&"cast_aggressive", true)
	player.advance(0.23)
	skeleton.force_update_all_bone_transforms()
	var clip := player.assigned_animation
	var at := player.current_animation_position
	var hands := _positions(HANDS)
	const Crowd := preload("res://src/actors/crowd_animation_library.gd")
	expect(Crowd.set_hand_detail(player, skeleton, false) and not Crowd.hand_detail_full(player),
		"crowd detail is available after casting and changing stance")
	expect(Crowd.set_hand_detail(player, skeleton, true) and Crowd.hand_detail_full(player),
		"the caster can resume full hand detail")
	skeleton.force_update_all_bone_transforms()
	expect(player.assigned_animation == clip and is_equal_approx(player.current_animation_position, at)
		and _difference(hands, _positions(HANDS)) < 0.001, "changing detail preserves the active gesture")
	caster.play_action(&"combat_idle", true)

# Choosing a destination restarts the action clock. The hands should
# travel from the current targeting pose, even on an immediate selection.
func _targeting(caster: ReplicatedActor3D) -> void:
	for combat in [false, true]:
		caster._in_combat = combat
		var idle := &"combat_idle" if combat else &"idle"
		for visual: int in [2, 18, 9, 72]:
			var action := SpellPresentation.action_for_effect(visual)
			caster.set_spell_variant(visual)
			caster.play_action(idle, true)
			player.advance(0.2)
			caster.play_action(action, true)
			var marker := SpellPresentation.release_marker(action)
			_at(marker)
			var release := _positions(HANDS)
			for lead in [0.04, 0.12, 0.34, 1.7, 3.15]:
				caster.play_action(idle, true)
				player.advance(0.2)
				caster.play_action(&"cast_channel_enter")
				for i in roundi(lead * 60.0): player.advance(1.0 / 60.0)
				skeleton.force_update_all_bone_transforms()
				var hands := _positions(HANDS)
				var feet := _positions(FEET)
				var drift := 0.0
				caster.set_spell_variant(visual)
				caster.play_action(action, true)
				var step := 0.0
				for i in floori(marker * 120.0):
					player.advance(1.0 / 120.0)
					skeleton.force_update_all_bone_transforms()
					var now := _positions(HANDS)
					step = maxf(step, _difference(hands, now))
					if i == 0:
						expect(step < 0.045, "targeted release starts at the held pose, %.3f m" % step)
					drift = maxf(drift, _difference(feet, _positions(FEET)))
					hands = now
				expect(drift < 0.003, "choosing a target keeps both feet planted (%.4f m)" % drift)
				expect(step < 0.08, "targeting %.2f s into %d from %s, largest hand step %.3f m" % [lead, visual, idle, step])
				expect(absf(player.current_animation_position - marker) < 0.01 and _difference(hands, release) < 0.035,
					"targeted spell %d still reaches its release pose on time" % visual)

# Compare the first orbit vertex in palm space, independently of the
# hand's own motion, on both sides of the channel seams.
func _orbit(cues: CombatPresentation3D) -> Vector3:
	skeleton.force_update_all_bone_transforms()
	cues.update_pose()
	if cues._mesh.get_surface_count() != 1: return Vector3.INF
	var vertices: PackedVector3Array = cues._mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	return vertices[0] - cues.to_local(cues.hand_position(skeleton.find_bone(&"hand_l")))

func _spell_cues(caster: ReplicatedActor3D) -> void:
	var cues := caster.combat_presentation
	caster.play_action(&"combat_idle", true)
	player.advance(0.2)
	cues.update_pose()
	caster.play_action(&"cast_channel_enter", true)
	player.advance(0.0)
	var palette := WorldEffect3D.palette_for(84)
	cues.set_spell_palette(palette, 4)
	var material := CombatPresentation3D.SPELL_MATERIALS.geometry(palette, 4)
	_at(player.current_animation_length - 0.003)
	var entry := _orbit(cues)
	player.advance(0.006)
	player.advance(0.003)
	var start := _orbit(cues)
	expect(caster.current_action == &"cast_channel" and start.distance_to(entry) < 0.012,
		"targeting light rotates smoothly from entry to hold")
	player.advance(0.3)
	_at(player.current_animation_length - 0.003)
	var end := _orbit(cues)
	player.advance(0.006)
	var loop := _orbit(cues)
	expect(cues._mesh.surface_get_material(0) == material, "the hold keeps the selected spell color")
	expect(loop.distance_to(end) < 0.012 and loop.distance_to(start) > 0.025,
		"the orbit keeps moving when the targeting pose loops")
	expect(loop.distance_to(_orbit(cues)) < 0.0001, "a paused pose holds its orbit")
	caster.play_action(&"cast_exit", true)
	player.advance(0.004)
	expect(_orbit(cues).distance_to(loop) < 0.012 and cues.spell_power == 4,
		"cancelling carries the orbit and its power into the fade")
	expect(cues._mesh.surface_get_material(0) == material, "cancelling fades the same spell color")
	player.advance(0.36)
	cues.update_pose()
	expect(cues._mesh.get_surface_count() == 0, "a cancelled channel leaves no light")
	var strokes := {}
	var barriers := {}
	for visual: int in [3, 75, 6, 72, 81, 82, 92, 18, 19]:
		caster.set_spell_variant(visual)
		caster.play_action(&"cast_defensive", true)
		player.advance(0.45)
		expect(_orbit(cues).is_finite(), "visible hand light for visual %d" % visual)
		strokes[visual] = cues._mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size()
		player.advance(0.36)
		cues.update_pose()
		expect((cues._mesh.get_surface_count() == 0) == (visual not in [3, 75]),
			"only shield magic needs a late surface for visual %d" % visual)
		if visual in [3, 75] and cues._mesh.get_surface_count() == 1:
			# The hand trails have faded. In this view only the barrier
			# should remain, centered in front of its own supporting palms.
			var left := cues.to_local(cues.hand_position(skeleton.find_bone(&"hand_l")))
			var right := cues.to_local(cues.hand_position(skeleton.find_bone(&"hand_r")))
			var center := left if visual == 3 else (left + right) * 0.5
			var vertices: PackedVector3Array = cues._mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			var bounds := AABB(vertices[0], Vector3.ZERO)
			for vertex in vertices: bounds = bounds.expand(vertex)
			expect(bounds.get_center().distance_to(center + Vector3.FORWARD * 0.16) < 0.035,
				"barrier %d tracks the casting hand or hands" % visual)
			barriers[visual] = vertices.size()
	expect(barriers.get(3) != barriers.get(75), "Shield and Magic Ward draw different patterns")
	for visual: int in [6, 72, 81, 82, 92, 18, 19]:
		expect(strokes[visual] < mini(strokes[3], strokes[75]), "visual %d omits the shield disc" % visual)
	caster.play_action(&"combat_idle", true)

func _interruptions(caster: ReplicatedActor3D) -> void:
	const Crowd := preload("res://src/actors/crowd_animation_library.gd")
	var joints := FEET + [&"ball_leaf_l", &"ball_leaf_r", &"calf_l", &"calf_r"]
	for combat in [false, true]:
		var idle := &"combat_idle" if combat else &"idle"
		var next := &"idle" if combat else &"combat_idle"
		caster._in_combat = combat
		for lead in [0.03, 0.12, 1.7]:
			caster.play_action(idle, true)
			player.advance(0.2)
			caster.play_action(&"cast_channel_enter")
			for k in roundi(lead * 60.0): player.advance(1.0 / 60.0)
			skeleton.force_update_all_bone_transforms()
			var start := _positions(HANDS)
			var hands := start
			var lift := 0.0
			var step := 0.0
			caster.play_action(&"cast_exit", lead != 0.12)
			for i in 86:
				player.advance(1.0 / 120.0)
				skeleton.force_update_all_bone_transforms()
				var now := _positions(HANDS)
				for h in 2: lift = maxf(lift, now[h].y - start[h].y)
				step = maxf(step, _difference(hands, now))
				hands = now
			expect(step < 0.04 and lift < 0.06 and caster.current_action == idle,
				"cancelling after %.2f s from %s lowers hands without finishing the wind-up" % [lead, idle])

		# A combat update can arrive either during targeting or after release.
		# Keep both boots planted, then step one at a time into the new idle.
		for mode in ["release", "cancel", "walk"]:
			caster._in_combat = combat
			caster.play_action(idle, true)
			player.advance(0.2)
			caster.play_action(&"cast_channel_enter")
			for k in 40: player.advance(1.0 / 60.0)
			skeleton.force_update_all_bone_transforms()
			var previous := _positions(joints)
			var support := previous
			if mode == "release": caster._in_combat = not combat
			caster.set_spell_variant(2)
			caster.play_action(&"cast_exit" if mode == "cancel" else &"cast_aggressive", true)
			var end := ceili(player.current_animation_length * 120.0)
			var drift := 0.0
			var peak := 0.0
			var clearance := 1.0
			var lifted := Vector2.ZERO
			var planted := true
			for i in end + 80:
				if i == 15: caster._in_combat = not combat
				if i == 17: caster.play_action(caster.current_action) # Repeated action packet.
				if i == end + 16 and mode == "walk": caster.play_action(&"walk", true)
				if i == end + 16 and mode == "cancel":
					expect(Crowd.set_hand_detail(player, skeleton, false), "can change detail mid-step")
				player.advance(1.0 / 120.0)
				skeleton.force_update_all_bone_transforms()
				var now := _positions(joints)
				if i < end - 1: drift = maxf(drift, _difference(support.slice(0, 6), now.slice(0, 6)))
				peak = maxf(peak, _difference(previous, now))
				clearance = minf(clearance, minf(now[4].y, now[5].y))
				lifted = lifted.max(Vector2(now[4].y, now[5].y))
				planted = planted and minf(now[4].y, now[5].y) < 0.024
				previous = now
			if mode == "walk":
				expect(caster.current_action == &"walk" and player.assigned_animation == caster.resolver.clip_for_action(&"walk"),
					"moving during the switch to %s cancels the queued idle" % next)
				continue
			expect(drift < 0.003 and peak < 0.04, "%s from %s keeps support until recovery" % [mode, idle])
			expect(clearance > 0.005 and planted and minf(lifted.x, lifted.y) > 0.07,
				"%s steps smoothly to %s with one supporting foot" % [mode, next])
			expect(caster.current_action == next and player.assigned_animation == caster.resolver.clip_for_action(next)
				and player.is_playing(), "%s reaches the new %s loop" % [mode, next])
			Crowd.restore_full(player)
	caster._in_combat = true
	caster.play_action(&"combat_idle", true)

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
	for name: StringName in [&"Combat_Slash_A", &"Combat_Slash_B",
			&"Technique_Heavy", &"Technique_Cleave", &"Technique_Precise",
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

# Exercise the real transition from different phases of the breathing
# loop. A seek alone would miss drift or a sudden acceleration in the blend.
func _sword_cuts(actor: ReplicatedActor3D, human := false, left := false) -> void:
	actor.apply_equipment_visuals({1: 160} if left else {0: 114, 1: 106})
	actor.set_combat_effects_enabled(true)
	var cues := actor.combat_presentation
	actor._in_combat = true
	var support := [&"foot_l", &"ball_leaf_l"]
	for action: StringName in [&"attack_primary", &"attack_secondary"]:
		var forehand := action == &"attack_primary"
		var duration := HumanAttackLibrary.DURATION if human else (0.82 if forehand else 0.86)
		var direction := 1.0 if forehand != left else -1.0
		# Include the start of guard and the far end of its breathing sway.
		for start in [0.0, 0.1, 0.53, 0.87, 1.17, 1.53]:
			actor.play_action(&"combat_idle", true)
			player.advance(start)
			skeleton.force_update_all_bone_transforms()
			var planted := _positions(support)
			actor.play_action(action, true)
			var clip := player.get_animation(player.assigned_animation)
			expect(is_equal_approx(actor.action_crossfade_seconds, 0.09), "%s keeps the strike transition" % action)
			expect(is_equal_approx(clip.length, duration) and clip.get_marker_names().count(&"contact") == 1
				and is_equal_approx(clip.get_marker_time(&"contact"), 0.35), "%s single contact and duration" % action)
			player.advance(0.0)
			skeleton.force_update_all_bone_transforms()
			cues.update_pose()
			if actor.weapon_trail_tip() == null:
				expect(false, "%s missing equipped blade, left %s" % [action, left])
				continue
			var tip: Vector3 = skeleton.global_transform.affine_inverse() * actor.weapon_trail_tip()
			var drift := 0.0
			var speed := 0.0
			var clearance := INF
			var previous := -INF
			var crosses := true
			for i in range(1, floori(duration * 120.0) + 1):
				player.advance(1.0 / 120.0)
				skeleton.force_update_all_bone_transforms()
				drift = maxf(drift, _difference(planted, _positions(support)))
				var next: Vector3 = skeleton.global_transform.affine_inverse() * actor.weapon_trail_tip()
				speed = maxf(speed, tip.distance_to(next) * 120.0)
				tip = next
				if not left:
					var center := _bone(&"hand_l") * TechniqueClips.SHIELD_CENTER
					var steel := Geometry3D.get_closest_point_to_segment(center, _bone(&"hand_r").origin, tip)
					clearance = minf(clearance, minf(center.distance_to(steel), center.distance_to(_bone(&"calf_r").origin)))
				if i in [40, 41, 42]: cues.update_pose()
				if i >= 33 and i <= 51:
					crosses = crosses and tip.x * direction > previous
					previous = tip.x * direction
				if i == 42:
					var hand := cues.hand_position(skeleton.find_bone(&"hand_l" if left else &"hand_r"))
					var point := cues.to_local(skeleton.global_transform * tip)
					expect(cues._trail.size() >= 2 and cues._trail.back().tip.is_equal_approx(point)
						and cues._trail.back().inside.is_equal_approx(point.lerp(cues.to_local(hand), 0.33)),
						"%s trail follows the attacking hand" % player.assigned_animation)
					expect(absf(tip.x) < 0.06 and tip.z > 1.30 and tip.y > 0.94 and tip.y < 1.25,
						"%s points toward the target at contact" % action)
			expect(crosses and speed < 22.0, "%s one continuous arc, peak %.2f m/s" % [action, speed])
			if not left: expect(clearance > 0.41, "%s clears the round shield with blade and leading knee" % action)
			expect(drift < 0.004, "%s support drift %.4f from %.2f" % [action, drift, start])

func _advance_to_trail(cues: CombatPresentation3D) -> void:
	for dt in [0.0, 0.31, 0.01, 0.01]:
		player.advance(dt)
		skeleton.force_update_all_bone_transforms()
		cues.update_pose()

# Exercise both skeletons, changing equipment on the same live player.
# A left-hand restart uses an alias and must retain its fitted hand.
func _human_cuts(stage: Node3D) -> void:
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json"))
	var actions: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/animations/luminous.json"))
	var equipment: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/equipment.json"))
	for slug in ["luminous_male", "luminous_female"]:
		var actor := ReplicatedActor3D.new()
		stage.add_child(actor)
		var errors := actor.configure({"actor_id": 903, "x": 0, "y": 0, "rotation": 0,
			"appearance": {}, "equipment_visuals": {}}, CoordinateAdapter.new({}), registry.models[slug], actions, equipment)
		expect(errors.is_empty(), "%s loads both fitted cuts" % slug)
		actor.set_physics_process(false)
		player = actor.animation_player
		skeleton = actor.get_skeleton()
		_sword_cuts(actor, true)
		_sword_cuts(actor, true, true)
		actor.play_action(&"attack_primary", true)
		actor.play_action(&"attack_primary", true)
		expect(actor.weapon_trail_from_left() and actor.weapon_trail_tip() is Vector3, "restart follows the left blade")
		var cues := actor.combat_presentation
		_advance_to_trail(cues)
		expect(cues._trail.size() >= 2 and cues._mesh.get_surface_count() > 0, "left blade draws before the swap (%s samples, %s surfaces at %.3f)"
			% [cues._trail.size(), cues._mesh.get_surface_count(), actor.presentation_action_time()])
		actor.apply_equipment_visuals({0: 114, 1: 160})
		expect(not actor.weapon_trail_from_left() and cues._trail.is_empty() and cues._mesh.get_surface_count() == 0,
			"switching the active blade removes the old trail immediately")
		expect(actor.weapon_trail_tip() == null, "adding a second blade waits for the next attack")
		for swap in [{1: 106}, {}]:
			actor.apply_equipment_visuals(swap)
			actor.play_action(&"attack_secondary", true)
			expect(not actor.weapon_trail_from_left() and actor.weapon_trail_tip() == null,
				"empty or shield hand has no trail")
		actor.apply_equipment_visuals({0: 114, 1: 160})
		for action: StringName in [&"attack_primary", &"attack_secondary", &"attack_secondary"]:
			actor.play_action(action, true)
			_advance_to_trail(cues)
			var left := action == &"attack_secondary"
			var part := 1 if left else 0
			expect(actor.weapon_trail_from_left() == left and actor.weapon_trail_tip() is Vector3
				and actor._trail_attachment in actor._equipment_nodes[part],
				"paired cuts and restarts sample the striking blade")
			expect(cues._trail.size() >= 2, "paired cut draws a ribbon")
		actor.apply_equipment_visuals({0: 115, 1: 160})
		expect(cues._trail.size() >= 2 and actor.weapon_trail_from_left(), "a right-hand swap keeps the left cut")
		actor.apply_equipment_visuals({0: 115, 1: 106})
		_advance_to_trail(cues)
		expect(cues._trail.is_empty() and actor.weapon_trail_tip() == null,
			"removing the active left blade cannot transfer a cut to the right hand")
		actor.apply_equipment_visuals({0: 114, 1: 160})
		actor.play_action(&"attack_primary", true)
		_advance_to_trail(cues)
		actor.apply_equipment_visuals({0: 114, 1: 106})
		expect(cues._trail.size() >= 2 and cues._mesh.get_surface_count() > 0,
			"swapping only the other hand preserves an active primary trail")
		actor.free()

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
	for id in [84, 0, 73, 5, 83, 2, 10, 86, 1]:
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
		if id in [0, 5, 73, 83, 84]:
			var hand := rig.find_bone(&"hand_r" if id in [0, 5, 73] else &"hand_l")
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
	_targeting(rigs.source)
	_spell_cues(rigs.source)
	_interruptions(rigs.source)
	_defence()
	_strikes(rigs.source)
	_sword_cuts(rigs.source)
	_human_cuts(stage)
	stage.free()
	_books()
	await process_frame
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	print("action motion: %d checks, %d failures" % [checks, failures])
	quit(failures)
