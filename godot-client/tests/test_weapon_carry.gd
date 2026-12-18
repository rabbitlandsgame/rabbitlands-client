extends SceneTree

var failures := 0

func _init() -> void:
	call_deferred("run")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func check_chain(rig: Skeleton3D, original: Variant, side: String, label: String) -> void:
	var upper := rig.find_bone("upperarm_" + side)
	var elbow := rig.find_bone("lowerarm_" + side)
	var hand := rig.find_bone("hand_" + side)
	var shoulder := rig.get_bone_global_pose(upper).origin
	var hinge := rig.get_bone_global_pose(elbow).origin
	var wrist := rig.get_bone_global_pose(hand).origin
	check(shoulder.distance_to(original[upper].origin) < 0.0001, label + " shoulder stays seated")
	check(absf(shoulder.distance_to(hinge) - original[upper].origin.distance_to(original[elbow].origin)) < 0.0001,
		label + " preserves upper arm length")
	check(absf(hinge.distance_to(wrist) - original[elbow].origin.distance_to(original[hand].origin)) < 0.0001,
		label + " preserves forearm length")
	check(wrist.distance_to(original[hand].origin) < 0.26, label + " clears the body within reach")
	var rest := rig.get_bone_rest(hand)
	var pose := rig.get_bone_pose_rotation(hand)
	var turn := pose * rest.basis.orthonormalized().get_rotation_quaternion().inverse()
	var twist := wrapf(2.0 * atan2(Vector3(turn.x, turn.y, turn.z).dot(rest.origin.normalized()), turn.w), -PI, PI)
	check(absf(twist) < deg_to_rad(45.0), "%s shares roll at the wrist (%.1f degrees)" % [label, rad_to_deg(twist)])

func run() -> void:
	var models: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json"))
	var equipment: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/equipment.json"))
	var adapter := CoordinateAdapter.new({"walkingHeight": 0.0})
	for option: Dictionary in models.creationOptions:
		var model: Dictionary = models.models[option.model]
		var fitted := HumanLocomotionPolish.supports(model)
		var animations: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(model.animationMap))
		var actor := ReplicatedActor3D.new()
		root.add_child(actor)
		var errors := actor.configure({"actor_id": 901, "x": 0, "y": 0, "rotation": 0,
			"appearance": {}, "equipment_visuals": {0: 114, 1: 160}}, adapter, model, animations, equipment)
		check(errors.is_empty(), "%s: %s" % [option.model, errors])
		actor.set_physics_process(false)
		actor.animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		var carry := actor._weapon_carry
		check(carry != null and carry.active, "dual wield enables carry: " + str(option.model))
		actor.play_action(&"walk", true)
		actor.animation_player.advance(0.01)
		await create_timer(actor.action_blend_seconds + 0.05).timeout
		check(is_equal_approx(float(carry.get("_weight")), 1.0), "carry blends in")
		for action: StringName in [&"walk", &"run"]:
			actor.play_action(action, true)
			actor._advance_facing_offset(1.0)
			for heading: float in [0.0, PI * 0.5, PI, -PI * 0.5]:
				actor.rotation.y = heading
				var hand_paths := {0: PackedVector3Array(), 1: PackedVector3Array()}
				for phase: float in [0.05, 0.3, 0.6, 0.9]:
					actor.animation_player.seek(actor.animation_player.current_animation_length * phase, true)
					var skeleton := actor.get_skeleton()
					var animated_arms := {}
					for side: String in ["r", "l"]:
						for segment: String in ["upperarm_", "lowerarm_", "hand_"]:
							var bone := skeleton.find_bone(segment + side)
							animated_arms[bone] = skeleton.get_bone_global_pose(bone)
					carry.call("_process_modification_with_delta", 0.0)
					var wrists := {}
					for side: String in ["r", "l"]:
						wrists[side] = skeleton.get_bone_global_pose(skeleton.find_bone("hand_" + side))
						if fitted:
							check_chain(skeleton, animated_arms, side, "%s %s %s" % [option.model, action, side])
							continue
						for segment: String in ["upperarm_", "lowerarm_"]:
							var bone := skeleton.find_bone(segment + side)
							check((animated_arms[bone] as Transform3D).is_equal_approx(skeleton.get_bone_global_pose(bone)),
								"%s %s retains animated %s%s swing" % [option.model, action, segment, side])
					actor.animation_player.advance(0.0)
					await process_frame
					await process_frame
					for part: int in [0, 1]:
						var attachment: BoneAttachment3D = actor._equipment_nodes[part][0]
						var prop := attachment.get_child(0) as Node3D
						var held: Transform3D = wrists["r" if part == 0 else "l"]
						var animated_wrist: Vector3 = skeleton.global_transform * held.origin
						check(attachment.global_position.distance_to(animated_wrist) < 0.0001,
							"%s %s hand %d follows its posed wrist" % [option.model, action, part])
						hand_paths[part].append(actor.to_local(attachment.global_position))
						var axis := actor.global_basis.orthonormalized().inverse() * prop.global_basis.y.normalized()
						if fitted:
							check(absf(axis.x) < 0.002 and axis.z < -0.32 and axis.y > 0.28,
								"%s %s points ahead and lifts with the arm (%s)" % [option.model, action, axis])
						else:
							check(-axis.z > 0.98, "%s %s %.2f hand %d points forward" % [option.model, action, phase, part])
						check(prop.global_position.distance_to(attachment.global_position) < 0.12 * actor.rig_fit_scale(),
							"weapon stays in its grip: " + str(option.model))
				for part: int in [0, 1]:
					var forward_min := INF
					var forward_max := -INF
					for position: Vector3 in hand_paths[part]:
						forward_min = minf(forward_min, position.z)
						forward_max = maxf(forward_max, position.z)
					check(forward_max - forward_min > 0.08 * actor.rig_fit_scale(),
						"%s %s hand %d swings through the stride" % [option.model, action, part])
		# Fade back out, then compare the whole body with the unmodified clip.
		actor.play_action(&"idle", true)
		actor.animation_player.advance(0.2)
		await create_timer(actor.action_blend_seconds + 0.05).timeout
		check(is_zero_approx(float(carry.get("_weight"))), "carry releases on stopping")
		var skeleton := actor.get_skeleton()
		for action: StringName in [&"idle", &"attack_primary", &"ranged_draw", &"cast_aggressive", &"death"]:
			actor.play_action(action, true)
			actor.animation_player.advance(0.15)
			var before: Array[Transform3D] = []
			var before_local: Array[Transform3D] = []
			var expected_fingers := {}
			for side: String in ["r", "l"]:
				for finger: Array in carry.call("_fist", skeleton, side):
					expected_fingers[finger[0]] = finger[1]
			for bone: int in skeleton.get_bone_count():
				before.append(skeleton.get_bone_global_pose(bone))
				before_local.append(skeleton.get_bone_pose(bone))
			carry.call("_process_modification_with_delta", 1.0)
			var gripping := action == &"idle" or (action == &"attack_primary" and HumanLocomotionPolish.supports(model))
			for bone: int in skeleton.get_bone_count():
				if gripping and expected_fingers.has(bone):
					check(skeleton.get_bone_pose_rotation(bone).angle_to(expected_fingers[bone]) < 0.01,
						"%s %s closes %s around its hilt" % [option.model, action, skeleton.get_bone_name(bone)])
					check(skeleton.get_bone_pose_position(bone).is_equal_approx(before_local[bone].origin),
						"closing a grip retains the joint length")
					continue
				var bone_name := skeleton.get_bone_name(bone)
				if action == &"idle" and bone_name in ["hand_r", "hand_l"]:
					if fitted:
						check_chain(skeleton, before, str(bone_name).right(1), str(option.model) + " idle")
					else:
						check(before[bone].origin.distance_to(skeleton.get_bone_global_pose(bone).origin) < 0.0001,
							"%s idle wrist keeps its animated position" % option.model)
					var part := 0 if bone_name == "hand_r" else 1
					var prop := actor._equipment_nodes[part][0].get_child(0) as Node3D
					check(prop.transform.is_equal_approx(prop.get_meta(&"fighting_grip")),
						"%s idle socket stays inside the fist" % option.model)
					continue
				var ancestor := skeleton.get_bone_parent(bone)
				var finger_leaf := false
				while ancestor >= 0:
					if skeleton.get_bone_name(ancestor) in ["hand_r", "hand_l"]:
						finger_leaf = true
						break
					ancestor = skeleton.get_bone_parent(ancestor)
				if gripping and finger_leaf:
					check(before_local[bone].is_equal_approx(skeleton.get_bone_pose(bone)),
						"%s %s retains the local pose of the fingertip leaf" % [option.model, action])
					continue
				if fitted and action == &"idle" and bone_name in ["upperarm_r", "lowerarm_r", "upperarm_l", "lowerarm_l"]:
					check(before_local[bone].origin.is_equal_approx(skeleton.get_bone_pose_position(bone)),
						"carrying keeps the elbow and shoulder on their binds")
					continue
				check(before[bone].is_equal_approx(skeleton.get_bone_global_pose(bone)),
					"non-travel pose is unchanged: %s %s" % [option.model, action])
			if action == &"idle" and not fitted:
				for arm: String in ["upperarm_r", "lowerarm_r", "upperarm_l", "lowerarm_l"]:
					var bone := skeleton.find_bone(arm)
					check(before[bone].is_equal_approx(skeleton.get_bone_global_pose(bone)),
						"%s closing the idle fist retains %s" % [option.model, arm])
		actor.current_action = &"idle"
		actor.play_action(&"run", true)
		actor.animation_player.advance(0.01)
		var gate := AnimationGate.new()
		actor.set_animation_tier(AnimationGate.Tier.PAUSED, gate)
		check(not carry.active, "offscreen carry pauses")
		actor.set_animation_tier(AnimationGate.Tier.FULL, gate)
		check(carry.active, "visible carry resumes")
		actor.apply_equipment_visuals({0: 164})
		check(carry.active, "the bow closes its holding hand")
		var bow_hands: Array = carry.get("_hands")
		check(bow_hands.size() == 1 and bow_hands[0].side == "l" and bow_hands[0].get("finger_only", false),
			"the current bow closes its holding left hand and owns a wrist grip")
		actor.apply_equipment_visuals({0: 114})
		check(carry.active and (carry.get("_hands") as Array).size() == 1, "swapping back enables main hand only")
		actor.apply_equipment_visuals({})
		check(not carry.active, "unarmed locomotion is unchanged")
		actor.queue_free()
		await process_frame
	print("weapon carry tests: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	NativeAnimationImporter.clear()
	quit(0 if failures == 0 else 1)
