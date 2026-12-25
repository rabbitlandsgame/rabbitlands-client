extends SceneTree
## Starts the ordinary game scene against the disposable local test server.
var game: Node
var smoke := false
var failures := 0
var mount_id := "moor_pony"
var evidence := ""

func mount_key(code: Key) -> bool:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	return bool(game.call("_handle_bound_action", event))

func _init() -> void:
	call_deferred("run")

func wait_for(predicate: Callable, seconds := 30.0) -> bool:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		if predicate.call():
			return true
		await process_frame
	return false

func run() -> void:
	var config: Dictionary = {}
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--mount-session="):
			config = JSON.parse_string(FileAccess.get_file_as_string(arg.trim_prefix("--mount-session=")))
		smoke = smoke or arg == "--mount-smoke"
	if config.get("host") != "127.0.0.1":
		push_error("The Moor Pony launcher requires a local test session")
		quit(1)
		return
	mount_id = str(config.get("mount_id", "moor_pony"))
	if not preload("res://src/mounts/mount_profiles.gd").supports(mount_id):
		push_error("Unknown mount in local test session")
		quit(1)
		return
	evidence = "res://../.local/qa/" + mount_id + "-game"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(evidence))
	game = load("res://src/app/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	# Cold installations may still be preparing terrain and login controls.
	if not await wait_for(func() -> bool:
		return is_instance_valid(game.get("extension_windows")) and not game.get("_geometry_maintenance_active")
	, 150):
		push_error("Login controls or terrain did not finish loading")
		quit(1)
		return
	game.set("_dev_plain_tcp", true)
	game.get("host_edit").text = "127.0.0.1"
	game.get("port_edit").value = int(config.port)
	game.call("_on_connect_pressed")
	if not await wait_for(func() -> bool: return root.get_node("AppState").connection_state == "connected"):
		push_error("Local mount server did not connect")
		quit(1)
		return
	game.get("user_edit").text = str(config.username)
	game.get("password_edit").text = str(config.password)
	game.call("_on_login_pressed")
	var state := root.get_node("AppState")
	if not await wait_for(func() -> bool: return state.authenticated and state.actor_mounts.has(state.local_actor_id) and game.get("actor_nodes").has(state.local_actor_id), 90):
		push_error("Real game did not receive its player and mount state")
		quit(1)
		return
	var network := root.get_node("Network")
	await create_timer(3.0).timeout
	# Start close enough to judge the seat; all ordinary camera controls work.
	var camera := game.get("camera_rig") as IsometricCameraController
	camera.distance = 7.0
	camera.pitch_degrees = -35.0
	camera.yaw_degrees = -35.0
	camera.set_focus(camera.focus)
	var window: Variant = game.get("mounts_window")
	window.open()
	window.choose(mount_id)
	print("MOUNT_GAME_READY ", mount_id)
	if not smoke:
		return
	window.close()
	# Give terrain streaming and initial UI windows time to settle.
	await create_timer(3.0).timeout
	var typing := game.get("chat_input") as LineEdit
	typing.show()
	typing.grab_focus()
	if mount_key(KEY_R):
		push_error("Mount shortcut claimed a typed character")
		failures += 1
	typing.release_focus()
	game.call("_hide_chat_input")
	# Ride through the actual selection window and ordinary server command.
	window.open()
	window.choose(mount_id)
	if window.ride.disabled:
		push_error("Requested mount is unavailable in the game window")
		failures += 1
	window._ride()
	window.close()
	if not await wait_for(func() -> bool: return state.actor_mounts.get(state.local_actor_id, {}).get("mode") == "mounted", 8):
		push_error("Game summon failed: " + str(state.actor_mounts))
		quit(1)
		return
	var actor: ReplicatedActor3D = game.get("actor_nodes")[state.local_actor_id]
	if not await wait_for(func() -> bool: return is_instance_valid(actor._mount_visual), 30):
		push_error("The mounted player did not finish loading")
		quit(1)
		return
	if not is_instance_valid(actor._mount_visual) or str(actor.mount_state.get("mount_id")) != mount_id:
		push_error("Server mount state did not create the selected mount on the real player")
		quit(1)
		return
	var kit := str(config.get("melee", ""))
	if not kit.is_empty():
		if not await _check_melee(state, actor, kit):
			failures += 1
		print("MOUNT_REAL_GAME_MELEE ", mount_id, " ", kit, " failures=", failures)
		await _finish(network)
		return
	if not mount_key(KEY_SPACE):
		push_error("Mounted Space shortcut was not handled")
		failures += 1
	await create_timer(.3).timeout
	if state.actor_mounts[state.local_actor_id].gait != "burst":
		push_error("Space did not start galloping")
		failures += 1
	mount_key(KEY_SPACE)
	await create_timer(2.0).timeout
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(evidence.path_join("mounted-game.png"))
	for gait: String in ["walk", "cruise", "burst"]:
		network.send_chat("#walk" if gait == "walk" else "#run")
		network.send_chat("#gallop on" if gait == "burst" else "#gallop off")
		await create_timer(.2).timeout
		var dto: Dictionary = state.actors[state.local_actor_id]
		var destination := Vector2i(int(dto.x) + (-2 if gait == "cruise" else 2), int(dto.y))
		network.move_to(destination, gait != "walk")
		var expected := "gallop" if gait == "burst" else "trot"
		if not await wait_for(func() -> bool: return is_instance_valid(actor._mount_visual) and actor._mount_visual.action == expected, 3):
			push_error("Wrong live riding animation: " + expected)
			failures += 1
		if not await wait_for(func() -> bool: return int(state.actors[state.local_actor_id].x) == destination.x, 5):
			push_error("Mounted " + gait + " did not reach its server destination")
			failures += 1
		await create_timer(.06).timeout
		if not is_instance_valid(actor._mount_visual):
			push_error("Mounted route unexpectedly dismounted")
			failures += 1
		elif state.actor_mounts[state.local_actor_id].gait != ("burst" if gait == "burst" else "cruise"):
			push_error("Wrong authoritative riding pace")
			failures += 1
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(evidence.path_join(gait + "-game.png"))
		await create_timer(.8).timeout
	network.send_chat("#gallop on")
	await create_timer(.5).timeout
	if state.actor_mounts[state.local_actor_id].gait != "burst":
		failures += 1
	mount_key(KEY_R)
	if not await wait_for(func() -> bool: return state.actor_mounts.get(state.local_actor_id, {}).get("mode") == "on_foot", 3):
		failures += 1
	await process_frame
	if is_instance_valid(actor._mount_visual):
		failures += 1
	# R recalls the selected mount after dismounting; selection persists.
	if not mount_key(KEY_R):
		failures += 1
	if not await wait_for(func() -> bool: return state.actor_mounts.get(state.local_actor_id, {}).get("mode") == "mounted", 8):
		failures += 1
	elif state.actor_mounts[state.local_actor_id].mount_id != mount_id:
		failures += 1
	mount_key(KEY_R)
	print("MOUNT_REAL_GAME_SMOKE ", mount_id, " failures=", failures)
	await _finish(network)

func _finish(network: Node) -> void:
	network.disconnect_from_server()
	game.queue_free()
	await process_frame
	quit(1 if failures else 0)

func _check_melee(state: Node, actor: ReplicatedActor3D, kit: String) -> bool:
	var id: int = state.local_actor_id
	var ride := actor._mount_visual
	var camera := game.get("camera_rig") as IsometricCameraController
	camera.distance = 5.3
	camera.pitch_degrees = -23.0
	camera.yaw_degrees = 77.0 if kit == "shield" else 42.0
	camera.set_focus(camera.focus)
	var player: Dictionary = state.actors[id]
	var victim := -1
	for key: int in state.actors:
		var dto: Dictionary = state.actors[key]
		if key == id or int(dto.get("kind", 0)) not in [3, 5]:
			continue
		if absi(dto.x - player.x - 3) <= 1 and absi(dto.y - player.y) <= 1 \
				and game.call("_is_attackable_actor", key, dto):
			victim = key
			break
	if victim < 0:
		push_error("No opponent at the Landfall test spawn")
		return false
	state.select_actor(victim)
	game.call("_attack_selected_actor")
	var contact := false
	var until := Time.get_ticks_msec() + 20000
	while Time.get_ticks_msec() < until:
		await process_frame
		if not state.authenticated or not is_instance_valid(actor) or not is_instance_valid(ride) \
				or actor._mount_visual != ride or state.actor_mounts.get(id, {}).get("mode") != "mounted":
			push_error("Lost the rider or saddle during melee")
			return false
		var upper = ride.upper
		if contact and (upper.action == &"combat_idle" or (not actor._in_combat and upper.action.is_empty())):
			return true
		if contact or not upper.melee_active() or upper.action not in upper.melee.ATTACKS \
				or upper.pose_time < upper.melee.contact - .012:
			continue
		var melee = upper.melee
		if melee.unarmed() != (kit == "unarmed") or melee._two_handed != (kit in ["spear", "greatsword"]) \
				or melee._paired != (kit == "paired") or melee._shield != (kit == "shield"):
			push_error("Hands do not match the equipment sent at login")
			return false
		if melee.ground_strike():
			if actor.weapon_trail_tip() != null or not ride.combat_pose._low_attack or ride.combat_pose._extend < .5:
				push_error("Missing mounted ground contact or an unexpected weapon trail")
				return false
		elif kit != "unarmed" and actor.weapon_trail_tip() == null:
			push_error("No active blade at contact")
			return false
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(evidence.path_join("melee-" + kit + ".png"))
		contact = true
	push_error("No mounted strike and recovery within 20 seconds")
	return false
