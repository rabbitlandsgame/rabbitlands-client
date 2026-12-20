extends SceneTree
## Real animated bodies, camera projection, name boxes and cast encoder.
## The network fixture captures frames without opening a socket.
var main: Control
var app: Node
var network: Node
var spells: Control
var camera: Camera3D
var checks := 0
var failures := 0
var recovered := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(what)

func _run() -> void:
	create_timer(100).timeout.connect(func() -> void: quit(99))
	network = root.get_node("Network")
	network.block_for_hud_preview()
	network.set_script(load("res://tests/fixtures/viewport_actions_network.gd"))
	network.block_for_hud_preview()
	app = root.get_node("AppState")
	root.size = Vector2i(1280, 840)
	main = load("res://src/app/main.tscn").instantiate()
	root.add_child(main)
	main.set_process(false)
	main.set_physics_process(false)
	main.get_node("LoginPanel").hide()
	main.get_node("LoginBackground").hide()
	main.game_view.show()
	main.camera_rig.set_process(false)
	camera = main.gameplay_camera
	main.gameplay_world = camera.get_world_3d()
	spells = main.magic_selection
	app.authenticated = true
	app.local_actor_id = 1
	app.current_map = "landfall"
	app.actors = {1:{"actor_id":1, "name":"Mira", "kind":1, "health":40, "max_health":80}}
	for i: int in 6: await process_frame
	var models: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json"))
	var gear: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/equipment.json"))
	for key: String in ["luminous_female", "luminous_male"]:
		var actor := ReplicatedActor3D.new()
		main.world_root.add_child(actor)
		var ally := {"actor_id":12, "name":"Tobin", "kind":1, "actor_type":1 if key == "luminous_male" else 0,
			"x":0, "y":0, "rotation":0, "health":18, "max_health":75, "alive":true, "appearance":{"skin":2, "eyes":1}}
		var model: Dictionary = models.models[key]
		var clips: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(model.animationMap))
		var errors := actor.configure(ally, CoordinateAdapter.new({"walkingHeight":0.0}), model, clips, gear)
		_check(errors.is_empty() and actor.get_skeleton() != null, "Built %s %s" % [key, errors])
		if not errors.is_empty() or actor.get_skeleton() == null:
			actor.free()
			continue
		app.actors[12] = ally
		main.actor_nodes[12] = actor
		actor.set_physics_process(false)
		actor.set_nameplate_visible(true)
		actor.set_health_visible(true)
		actor.animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		actor.global_position = Vector3.ZERO
		actor.server_target = Vector3.ZERO
		await physics_frame
		await physics_frame
		_orbit(0, 25, 6)
		_banner(actor)
		ally.alive = false
		ally.health = 0
		actor.apply_vitals(0, 75)
		actor._sync_death_presentation(ally)
		actor._hold_death_pose()
		await process_frame
		_check(actor.death_animation_finished(), "Inspect the held death pose")
		var rig := actor.get_skeleton()
		var initial := recovered
		for view: Vector3 in [Vector3(0, 24, 6), Vector3(90, 30, 6), Vector3(124, 50, 12), Vector3(-47, 70, 31)]:
			_orbit(view.x, view.y, view.z)
			_banner(actor)
			var missed := 0
			for bone: String in ["Head", "spine_03", "pelvis", "hand_l", "hand_r", "calf_l", "calf_r", "foot_l", "foot_r"]:
				var idx := rig.find_bone(bone)
				_check(idx >= 0, "Joint " + bone)
				if idx < 0: continue
				var joint := rig.global_transform * rig.get_bone_global_pose(idx).origin
				var at := camera.unproject_position(joint)
				var original: int = main._pick_actor_ray(at)
				_check(main._pick_actor(at) == original, "No heal assistance when unarmed")
				spells.begin(27, 1)
				_check(main._pick_actor(at) == original, "Other spells keep ordinary world clicks")
				spells.cancel(false)
				spells.begin(1, 1)
				_check(main._pick_actor(at) == 12, "Heal hits %s at %s" % [bone, view])
				_check(main._pick_actor(at + Vector2(3, 2)) == 12, "Tolerance at " + bone)
				if original != 12:
					missed += 1
					recovered += 1
					if missed == 1:
						_cast_at(at, "Fallen " + bone)
						var banner := actor.overhead_target_rect(camera, MapObject3D.screen_pixels_per_unit(camera))
						var expected := 12 if banner.has_point(at) else 1
						_check(main._pick_heal_recipient(at, 1, 1) == expected, "A visible name takes priority, then a direct hit on a standing ally")
						actor.set_drawn(false)
						_check(main._pick_heal_recipient(at, -1, 1) < 0, "Hidden bodies cannot take an assisted click")
						actor.set_drawn(true)
						ally.kind = 3
						_check(main._pick_heal_recipient(at, -1, 1) < 0, "No assistance for dead wildlife")
						ally.kind = 1
				spells.cancel(false)
		_check(recovered > initial, "Check clicks outside the old capsule for " + key)
		main.actor_nodes.erase(12)
		app.actors.erase(12)
		actor.free()
	await _own_banner()
	main.free()
	await process_frame
	print("HEAL PICKS: ", checks - failures, "/", checks, " checks · ", recovered, " formerly missed joints")
	quit(failures)

func _orbit(yaw: float, pitch: float, radius: float) -> void:
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	camera.fov = 50
	camera.near = 0.1
	var target := Vector3.UP * 0.92
	camera.global_position = target + (Vector3.BACK.rotated(Vector3.RIGHT, -deg_to_rad(pitch))).rotated(Vector3.UP, deg_to_rad(yaw)) * radius
	camera.look_at(target)

func _banner(actor: ReplicatedActor3D) -> void:
	var per_unit := MapObject3D.screen_pixels_per_unit(camera)
	var box := actor.overhead_target_rect(camera, per_unit)
	var name_node: Label3D = actor.get_node("Nameplate")
	var name_at := camera.unproject_position(name_node.global_position)
	_check(box.has_area() and box.has_point(name_at), "Banner includes the drawn name")
	for at: Vector2 in [name_at, box.end - Vector2(2, 2)]:
		spells.begin(1, 2)
		_check(main._pick_actor(at) == 12, "Click anywhere on the name or health row")
		_check(main._pick_heal_recipient(at, 1, 1) == 12, "Banner wins over an unrelated body")
		main._cursor_context_at(at)
		_check(spells._recipient_prompt().contains("Tobin"), "Preview the actual recipient before spending")
		_cast_at(at, "Nameplate")
	actor.set_nameplate_visible(false)
	_check(not actor.overhead_target_rect(camera, per_unit).has_area(), "Hidden name boxes have no hit area")
	actor.set_nameplate_visible(true)
	actor.set_overhead_crowded(true)
	_check(not actor.overhead_target_rect(camera, per_unit).has_area(), "Suppressed name boxes have no hit area")
	actor.set_overhead_crowded(false)

func _cast_at(at: Vector2, label: String) -> void:
	network.frames.clear()
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	main._handle_world_click(event, at)
	_verify_frame(12, label)

func _verify_frame(target: int, label: String) -> void:
	var sent: Array = []
	for frame: PackedByteArray in network.frames:
		if frame[0] == 202:
			sent.append(JSON.parse_string(frame.slice(3).get_string_from_utf8()))
	_check(sent.size() == 1 and sent[0].op == "cast" and int(sent[0].id) == 1
		and int(sent[0].target_id) == target, "%s sends exactly one Heal Target to %d %s" % [label, target, sent])
	spells._receive({"kind":"target_cast", "phase":"finished", "id":1, "actor_id":1})

func _own_banner() -> void:
	var own: Control = main.actor_resource_overlay
	main._sync_local_name_colors(app.actors[1])
	own.show()
	own.position = Vector2(515, 280)
	own.move_to_front()
	for n in 6: await process_frame
	for part: Control in [main.overhead_player_name, own.get_node("Rows/HealthRow/Bar")]:
		spells.begin(1, 1)
		network.frames.clear()
		var at := part.get_global_rect().get_center()
		var move := InputEventMouseMotion.new()
		move.position = at
		move.global_position = at
		root.push_input(move, true)
		_check(MouseCursors.choose(main._cursor_context()) == MouseCursors.WAND and spells._recipient_prompt().contains("yourself"),
			"Own banner identifies a self cast")
		var click := InputEventMouseButton.new()
		click.position = at
		click.global_position = at
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		root.push_input(click, true)
		click.pressed = false
		root.push_input(click, true)
		_verify_frame(1, "Own " + str(part.name))
