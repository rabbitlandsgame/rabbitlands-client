extends SceneTree
## A killing blow and the order to leave combat often arrive in one socket
## read. Play that one low strike, including when the amount arrives later.
var failures := 0

func _init() -> void:
	run.call_deferred()

func expect(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)

func run() -> void:
	var models: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json")).models
	var adapter := CoordinateAdapter.new({"walkingHeight": 0.0})
	var app: Node = root.get_node("AppState")
	var main: Control = load("res://src/app/main.gd").new()
	var on_change := func(path: StringName) -> void:
		if path == &"combat_state":
			main._sync_melee_opponent()
	app.state_changed.connect(on_change)
	app.special_effect_requested.connect(main._on_special_effect_requested)
	for scenario: int in 5:
		var split := bool(scenario & 1)
		var observer := scenario >= 2
		app.local_actor_id = 3 if observer else 1
		var fighter := ReplicatedActor3D.new()
		var stoat := ReplicatedActor3D.new()
		var people := {1: fighter, 2: stoat}
		main.actor_nodes = people
		app.actors = {}
		for id: int in [1, 2]:
			var model: Dictionary = models.luminous_male if id == 1 else models.stoat
			var anim: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(model.animationMap))
			var actor := people[id] as ReplicatedActor3D
			root.add_child(actor)
			app.actors[id] = {"actor_id": id, "kind": 1 if id == 1 else 5, "x": 0, "y": id - 1,
				"health": 15, "max_health": 15, "rotation": 0, "appearance": {}, "equipment_visuals": {}}
			expect(actor.configure(app.actors[id], adapter, model, anim).is_empty(), "Combatant loads")
			actor.set_physics_process(false)
			actor.set_process(false)
		var player := fighter.animation_player
		player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		var rig := fighter.get_skeleton()
		stoat.global_position = rig.to_global(Vector3(0, 0, 1))
		app._on_packet(2, PackedByteArray([1, 0, 18, 2, 0, 18]))
		if not observer:
			app._on_packet(227, PackedByteArray([0, 2, 0, 15, 0, 15, 0, 15, 0, 15, 0, 0, 0, 83, 0]))
		app._on_packet(2, PackedByteArray([1, 0, 46]))
		app.flush_actor_commands()
		if split:
			fighter.apply_server_state(app.actors[1], adapter)
			player.advance(.10)
		if observer:
			if scenario == 4:
				# Its record is here, but the arrival budget builds the
				# target one frame after the creature attacks.
				people.erase(2)
			app._on_packet(79, PackedByteArray([250, 1, 0, 2, 0]))
			if scenario == 4:
				fighter.apply_server_state(app.actors[1], adapter)
				player.advance(.08)
				expect(main._pending_melee_contacts.has(1), "One pending cue for the observer")
				var waiting: Dictionary = main._pending_melee_contacts.duplicate(true)
				main._pending_melee_contacts[1].expires = 0
				main._resolve_melee_contacts()
				expect(main._pending_melee_contacts.is_empty(), "Drop a cue that missed its windup")
				main._pending_melee_contacts = waiting.duplicate(true)
				main._pending_melee_contacts[1].sequence -= 1
				people[2] = stoat
				main._resolve_melee_contacts()
				expect(main._pending_melee_contacts.is_empty() and fighter._low_strike == null,
					"Do not spend an earlier cue on a new attack")
				main._pending_melee_contacts = waiting
				main._resolve_melee_contacts()
				expect(fighter._low_strike != null and fighter._low_strike.active,
					"The first swing can acquire a newly admitted target during windup")
		else:
			app._on_packet(227, PackedByteArray([1, 2, 0, 15, 0, 15, 0, 0, 0, 15, 0, 22, 0, 83, 0]))
		app._on_packet(2, PackedByteArray([2, 0, 3, 1, 0, 19]))
		if not observer:
			app._on_packet(227, PackedByteArray([5, 2, 0, 15, 0, 15, 0, 0, 0, 15, 0, 0, 0, 83, 0]))
		app.flush_actor_commands()
		people.erase(2)
		stoat.free()
		fighter.apply_server_state(app.actors[1], adapter)
		expect(not app.combat_state.active and not fighter._in_combat, "Finish releases the combat controls immediately")
		expect(fighter._swing_index == 1 and fighter.current_action in [&"attack_primary", &"attack_secondary"],
			"One lethal strike survives reduction, split=%s observer=%s" % [split, observer])
		if fighter.current_action in [&"attack_primary", &"attack_secondary"]:
			if split:
				expect(player.current_animation_position > .08, "Receiving the result does not restart the swing")
			player.advance(.18)
			if observer:
				# A crossing can change the entire world's coordinate frame
				# between receiving the hit and posing the boot.
				fighter.rebase_world(Transform3D(Basis(Vector3.UP, .4), Vector3(3, -3, 4)))
			var phase := .52 if fighter.current_action == &"attack_primary" else .42
			player.seek(player.current_animation_length * phase, true)
			expect(fighter._low_strike != null, "Unarmed low strike modifier installed")
			if fighter._low_strike == null:
				fighter.free()
				continue
			fighter._low_strike.call("_process_modification_with_delta", .1)
			var toe := rig.get_bone_global_pose(rig.find_bone("ball_l")).origin
			expect(toe.y > .15 and toe.y < .33 and toe.z > .87, "The finishing boot reaches the stoat after despawn")
			if split:
				fighter.prepare_for_relocation()
				expect(not fighter._low_strike.active and fighter._low_strike.contact_sequence < 0,
					"Relocating a kept body drops the old map's contact immediately")
			else:
				player.advance(1.1)
				fighter._low_strike.call("_process_modification_with_delta", .3)
				expect(fighter.current_action == &"idle" and not fighter._low_strike.active, "Returns to rest")
		fighter.free()
	app.state_changed.disconnect(on_change)
	main.free()
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	print("Low melee packet playback failures: ", failures)
	quit(int(failures > 0))
