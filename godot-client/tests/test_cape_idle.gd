extends "res://tests/integration/rendered_cape_over_armour.gd"
## Check the skinned fabric, not helper-bone directions: the old solver had
## vertical particles while its tilted bind frames held the hem out behind.

const STEP := 1.0 / 60.0
const MAX_IDLE_SLOPE := 0.06
## The whole sheet, not only its lower half. From just below the yoke to the
## calves the cape used to come 85-90 mm in toward the legs, after the trunk
## capsule had flared it out over the shoulder blades (owner's second review,
## note 2); hung from the cloth's own line it moves under 15 mm. Only in: a
## cape held out over a knee flap is draping on it, and this kit's legguards
## stood 20-24 mm through the hem until the shins were collided.
const MAX_PLUMB_DRIFT := 0.04

# Retained legacy-asset/Verlet regression. Authored fit, skin and motion use
# their independent installed-game suite in test_cape_approved_motion.gd.
class LegacyCapeActor extends ReplicatedActor3D:
	func _approved_cape_profile(_scene_path: String, _part: int) -> String:
		return ""

func _spawn(visuals: Dictionary) -> ReplicatedActor3D:
	var actor := LegacyCapeActor.new()
	_stage.add_child(actor)
	actor.configure({"actor_id": 8200, "x": 0, "y": 0, "rotation": 0, "kind": 1,
		"name": "cape", "appearance": {}, "equipment_visuals": visuals},
		_adapter, _model_config, _animation_config, _equipment_config)
	actor.server_target = Vector3.ZERO
	return actor

func _run() -> void:
	_main = (load("res://src/app/main.tscn") as PackedScene).instantiate() as Control
	root.add_child(_main)
	await process_frame
	_main.hide()
	_equipment_config = _main.get("equipment_config") as Dictionary
	_adapter = CoordinateAdapter.new({"walkingHeight": 0.0})
	_stage = Node3D.new()
	root.add_child(_stage)
	var models: Dictionary = _main.get("models")
	for rig: String in ["luminous_male", "luminous_female"]:
		_model_config = models[rig]
		_animation_config = _main.call("_animation_for_model", _model_config)
		for body: int in BODIES:
			var actor := _spawn({"0": 114, "1": 106, "2": 1,
				"3": 117, "4": 171, "5": body, "6": 192})
			actor.set_process(false)
			actor.set_physics_process(false)
			var player := actor.animation_player
			# Sample the walk-to-idle blend at the game cadence. A single
			# advance of 0.4 s can freeze the outgoing stride on its first frame.
			actor.play_action(&"idle")
			for tick: int in 24:
				player.advance(STEP)
			player.pause()
			var skeleton := _skeleton_of(actor)
			var foot := skeleton.find_bone("foot_l")
			var planted := skeleton.get_bone_global_pose(foot).origin
			var cloth := skeleton.get_node("CapeCloth")
			_check((cloth.get("_fabric_rest") as Array).size() == 3,
				"%s body %d hangs the cloth's own measured line" % [rig, body])
			cloth.call("reset")
			_step_cloth(cloth, 180)
			_check_hang(skeleton, "%s body %d fresh idle" % [rig, body])
			var settled := _posed(skeleton, 2)
			_step_cloth(cloth, 60)
			var later := _posed(skeleton, 2)
			var drift := 0.0
			for i: int in range(settled.size()):
				drift = maxf(drift, settled[i].distance_to(later[i]))
			_check(drift < 0.008, "%s body %d settles (%.1f mm drift)"
				% [rig, body, drift * 1000.0])
			actor.play_action(&"walk")
			for frame: int in range(90):
				actor.position.z -= 0.05
				player.advance(STEP)
				_step_cloth(cloth, 1)
			actor.play_action(&"idle")
			for tick: int in 24:
				player.advance(STEP)
				_step_cloth(cloth, 1)
			player.pause()
			_check(skeleton.get_bone_global_pose(foot).origin.distance_to(planted) < .002,
				"%s body %d returns to its idle stance" % [rig, body])
			_step_cloth(cloth, 180)
			_check_hang(skeleton, "%s body %d stopped walking" % [rig, body])
			actor.queue_free()
			await process_frame
	print("cape idle tests: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	_main.queue_free()
	await process_frame
	quit(1 if _failures else 0)

func _step_cloth(cloth: Node, count: int) -> void:
	for frame: int in range(count):
		cloth.call("_process_modification_with_delta", STEP)

func _check_hang(skeleton: Skeleton3D, label: String) -> void:
	var cape := _posed(skeleton, 2)
	var anchor := skeleton.get_bone_global_pose(skeleton.find_bone("spine_03")).origin
	var depths := PackedFloat32Array()
	for fraction: float in [0.55, 0.25, 0.85, 0.40]:
		var total := 0.0
		var count := 0
		for p: Vector3 in cape:
			if absf(p.x - anchor.x) < 0.10 and absf(p.y - anchor.y * fraction) < 0.06:
				total += p.z
				count += 1
		_check(count > 0, label + " has fabric in the measured band")
		depths.append(total / maxf(count, 1))
	var slope := absf(depths[1] - depths[0])
	_check(slope < MAX_IDLE_SLOPE, "%s hangs down (%.1f mm depth change)"
		% [label, slope * 1000.0])
	# The rig's back is -z, so a cape coming in toward the legs gains z.
	var inward := depths[3] - depths[2]
	_check(inward < MAX_PLUMB_DRIFT, "%s does not follow the legs in (%+.1f mm to the calves)"
		% [label, inward * 1000.0])

func _check(ok: bool, label: String) -> void:
	if not ok:
		_failures += 1
	print("  ", "ok " if ok else "FAIL ", label)
