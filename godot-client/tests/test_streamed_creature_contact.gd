extends SceneTree
## Physical support in the current native clips was measured at model Y=0.
## Several preserved culling envelopes extend far below those foot contacts.
## Check the final actor transform with the actual delivery, not a mesh AABB.
var failures := 0

func _init() -> void:
	_run.call_deferred()

func expect(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _run() -> void:
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json"))
	var adapter := CoordinateAdapter.new({"metresPerTile": 1.0, "walkingHeight": 0.0})
	for name: String in ["tengu", "nightweave_spider", "crystal_cave_spider", "highland_orc",
			"storm_chimera", "dragon_turtle"]:
		var model: Dictionary = registry.models[name]
		var mapping: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(model.animationMap))
		var actor := ReplicatedActor3D.new()
		root.add_child(actor)
		var errors := actor.configure({"actor_id": 7, "x": 4, "y": 9, "rotation": 0, "kind": 5,
			"name": name, "name_colour": 14, "scale": 1.0, "health": 20, "max_health": 20},
			adapter, model, mapping)
		expect(errors.is_empty(), "%s loaded %s" % [name, errors])
		actor.set_physics_process(false)
		actor.set_combat_target(true)
		actor.set_surface_height(21.0)
		var visual := actor.get_node("NativeModel") as Node3D
		print(name, " floor correction ", visual.position.y, " bounds ", actor._native_body_bounds)
		for scale_factor: float in [1.0, 2.0]:
			actor.set_server_scale(scale_factor)
			for action: StringName in [&"idle", &"combat_idle", &"attack_primary"]:
				actor.play_action(action, true)
				actor.animation_player.advance(0.0)
				expect(absf(visual.global_position.y - actor.global_position.y) < 0.005,
					"%s %s x%.2f has its contact plane on the actor" % [name, action, scale_factor])
		if name == "highland_orc":
			_check_orc(actor)
			var raw := model.duplicate(true)
			raw["import"].erase("poseProfile")
			var reference := ReplicatedActor3D.new()
			root.add_child(reference)
			expect(reference.configure({"actor_id": 8, "name": name, "kind": 5, "x": 0, "y": 0, "rotation": 0},
				adapter, raw, mapping).is_empty(), "Orc source reference loads")
			expect(reference.animation_player.get_animation("Fighting_Idle")
				!= actor.animation_player.get_animation("Fighting_Idle"), "Pose fitting leaves the source library intact")
			reference.free()
		if name == "tengu":
			expect(mapping.actions.attack_primary == "Sword_Attack" and mapping.actions.fly == "Fly",
				"Tengu combat stays grounded and flight retains the winged clip")
		if name.ends_with("_spider"):
			var normal := Vector3(.17, 1.0, -.24).normalized()
			actor.set_surface_height(21.0, normal)
			actor._advance_surface_orientation(1.0, true)
			expect(visual.global_basis.y.normalized().dot(normal) > .999,
				"the six spider contacts align to the slope as a unit")
			actor.set_surface_height(21.0)
			actor._advance_surface_orientation(1.0, true)
			expect(visual.global_basis.y.normalized().is_equal_approx(Vector3.UP), "level ground removes the tilt")
		actor.queue_free()
		await process_frame
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	await process_frame
	print("Creature ground contacts: ", failures, " failures")
	quit(int(failures != 0))


func _check_orc(actor: ReplicatedActor3D) -> void:
	var player := actor.animation_player
	var rig := actor.get_skeleton()
	var planted := {}
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for clip: String in ["Idle_A", "Fighting_Idle", "Hit_Chest", "Sword_Attack", "Walk", "Jog"]:
		player.play(clip, 0.0)
		player.advance(.05)
		for frame: int in 31:
			player.seek(player.current_animation_length * frame / 31.0, true)
			for side: String in ["l", "r"]:
				var foot := rig.get_bone_global_pose(rig.find_bone("back_leg_foot_" + side))
				var knee := rig.get_bone_global_pose(rig.find_bone("back_leg_lower_" + side))
				var hip := rig.get_bone_global_pose(rig.find_bone("back_leg_upper_" + side))
				expect(foot.is_finite() and knee.is_finite(), clip + " keeps the leg finite")
				if clip in ["Walk", "Jog"]:
					continue
				if not planted.has(side):
					planted[side] = foot
				var support: Transform3D = planted[side]
				expect(foot.origin.distance_to(support.origin) < .003, clip + " keeps the sole planted")
				expect(foot.basis.y.angle_to(support.basis.y) < .01, clip + " keeps the ankle level")
				expect(absf(knee.origin.x) < absf(foot.origin.x) + .025 and knee.origin.z > hip.origin.z,
					clip + " brings the knee forward between hip and foot")
				if clip != "Sword_Attack":
					var wrist := rig.find_bone("hand_" + side)
					expect(rig.get_bone_pose_rotation(wrist).angle_to(
						rig.get_bone_rest(wrist).basis.get_rotation_quaternion()) > .5,
						clip + " releases the bind-pose wrist")
	var left: Transform3D = planted.l
	var right: Transform3D = planted.r
	var span := (left.origin.x - right.origin.x) * actor._import_scale
	expect(span > .55 and span < .61, "orc supports its weight below the shoulders")
