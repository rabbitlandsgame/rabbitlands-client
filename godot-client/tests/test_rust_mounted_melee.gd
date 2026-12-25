extends "res://tests/test_rust_mounted_pose.gd"
## Both runtimes must compose equipped poses *after* sampling the seat.
## Batched riders share the native call, never a grip, clip or command clock.
func _fixture_equipment() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/equipment.json"))

func _pair(body: String, scale: float, changed_rest: bool) -> void:
	if changed_rest:
		return
	var actors: Array[ReplicatedActor3D] = []
	for i in 3:
		var actor := _actor(body, 1800 + i, scale, false)
		if actor != null:
			actors.append(actor)
	if actors.size() != 3:
		await _retire(actors)
		return
	var control = actors[0]._mount_visual
	control.rust_pose.configure(control.pose, _mount_id, null, null, "legacy")
	for i in [1, 2]:
		var ride = actors[i]._mount_visual
		ride.rust_pose.configure(ride.pose, _mount_id, _controller)
	for row: Array in [
		[{0: 115, 1: 111}, &"combat_idle"], [{0: 115, 1: 111}, &"attack_primary"],
		[{0: 134}, &"attack_secondary"], [{0: 116, 1: 161}, &"attack_flurry"],
		[{}, &"attack_primary"], [{0: 144}, &"defend"], [{0: 144}, &"pain"],
		[{0: 166}, &"ranged_draw"], [{0: 166}, &"ranged_attack"], [{0: 119}, &"attack_primary"],
	]:
		var action: StringName = row[1]
		for actor: ReplicatedActor3D in actors:
			actor._in_combat = true
			actor.apply_equipment_visuals(row[0])
			actor.play_action(action, true)
		expect(control.upper.action == action, "start seated " + str(action))
		for delta: float in [0.0, .04, .09, .075, .14, .12, .12, .22, .45]:
			var before: Dictionary = _controller.native.runtime_info()
			for actor: ReplicatedActor3D in actors:
				actor._mount_visual._step_visual(delta)
			Shim.flush_pending()
			var after: Dictionary = _controller.native.runtime_info()
			expect(int(after.pose_calls) == int(before.pose_calls) + 1, "one batch for two seats")
			for i in [1, 2]:
				_compare(actors[0], actors[i], body + " " + _mount_id + " " + str(action))
				var upper = actors[i]._mount_visual.upper
				expect(control.upper.action == upper.action and is_equal_approx(control.upper.time, upper.time),
					"seated action and contact clocks match")
				for part: int in row[0]:
					var reference := actors[0]._equipment_nodes[part][0].get_child(0) as Node3D
					var prop := actors[i]._equipment_nodes[part][0].get_child(0) as Node3D
					expect(reference.is_visible_in_tree() == prop.is_visible_in_tree(), "prop visibility")
					expect(reference.position.distance_to(prop.position) < .0001 and
						reference.basis.z.distance_to(prop.basis.z) < .0001, "matching grips")
	await _retire(actors)
