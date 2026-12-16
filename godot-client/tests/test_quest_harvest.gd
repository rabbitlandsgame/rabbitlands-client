extends SceneTree
## Follow a job's own approach tile, pick a real world node and send exactly
## the ordinary harvest command. Use a synthetic screen with a covered plant.

var checks := 0
var failures := 0
var main: Control
var app: Node
var net: Node


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func _node(id: int, tile: Vector2i, label: String, kind := EloriaProtocol.MAP_OBJECT_HARVEST) -> MapObject3D:
	var obj := MapObject3D.new()
	obj.object_id = id
	obj.kind = kind
	obj.label = label
	obj.server_tile = tile
	main.world_root.add_child(obj)
	obj.global_position = main.adapter.tile_center(tile.x, tile.y)
	main.map_object_nodes[id] = obj
	return obj


func _run() -> void:
	create_timer(120).timeout.connect(func() -> void: quit(99))
	app = root.get_node("AppState")
	net = root.get_node("Network")
	net.set_script(load("res://tests/fixtures/minimap_drag_network_probe.gd"))
	net.block_for_hud_preview()
	root.size = Vector2i(1280, 720)
	main = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	main.set_process(false)
	main.exterior_stream.set_process(false)
	main.camera_rig.set_process(false)
	main.camera_rig.set_physics_process(false)
	main.login_panel.hide()
	main.game_view.show()
	main.full_map.hide()
	main.lantern_guide.show()
	main.chat_input.release_focus()
	app.current_map = "landfall"
	app.authenticated = true
	app.local_actor_id = 123
	app.actors = {123:{"health":20, "sitting":false, "appearance":{}}}
	main.adapter = CoordinateAdapter.new()
	var player := Node3D.new()
	main.world_root.add_child(player)
	main.actor_nodes[123] = player
	player.global_position = main.adapter.tile_center(64, 247)
	main.main_viewport.size = Vector2i(1280, 720)
	var camera: Camera3D = main.gameplay_camera
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 20
	camera.global_position = player.global_position + Vector3.UP * 40
	camera.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
	var job := {"tutorial":"watchpost", "active":true, "control":"world", "map":"landfall",
		"key":"sage", "item":"Sage", "target":[64, 247], "count":0, "required":2}
	var cue: Button = main._quest_harvest
	app.lantern_tutorial = job
	var hidden := _node(100, Vector2i(64, 249), "Sage")
	var visible := _node(102, Vector2i(61, 249), "Sage")
	_node(103, Vector2i(65, 247), "Sage", EloriaProtocol.MAP_OBJECT_INTERACTIVE)
	_node(104, Vector2i(68, 247), "Bramble")
	var view: Control = main.viewport_container
	var behind := view.position + camera.unproject_position(hidden.global_position) * view.size / Vector2(main.main_viewport.size)
	main.actor_resource_overlay.position = behind - main.actor_resource_overlay.size * 0.5
	main.actor_resource_overlay.show()
	net.outgoing.clear()
	cue.sync()
	_check(cue.visible and cue._plant == visible and cue.text == "Pick Sage",
		"Name the nearest visible Sage in the meadow, ignoring the one behind the player's banner.")
	_check(not cue.get_rect().intersects(main.actor_resource_overlay.get_rect()) and net.outgoing.is_empty(),
		"Showing a prompt is not an action.")
	cue.button_down.emit()
	cue.pressed.emit()
	_check(net.outgoing == [EloriaProtocol.harvest(102)], "One deliberate click uses the actual plant.")
	net.outgoing.clear()
	cue._next_click = 0
	cue.button_down.emit()
	app.harvest = {"active":true, "resource":"Sage", "object_id":102}
	cue.pressed.emit()
	_check(net.outgoing.is_empty() and cue._stopping, "Do not cancel harvesting if the action changed mid-click.")
	app.lantern_tutorial = job.merged({"control":"manufacture", "item":"Bandage"}, true)
	cue.sync()
	_check(cue.visible and cue.text == "Stop gathering", "Keep a way to stop as soon as Mixing opens up.")
	cue.button_down.emit()
	cue.pressed.emit()
	_check(net.outgoing == [EloriaProtocol.harvest(102)], "Stop the active node through the same command.")
	net.outgoing.clear()
	app.harvest = {"active":false}
	cue.sync()
	_check(not cue.visible, "Clear once the two Sage are in the pack.")
	for change: Dictionary in [{"count":2}, {"paused":true}, {"map":"elsewhere"}, {"target":[30, 247]},
			{"item":"Flint"}, {"control":"inventory"}, {"tutorial":"followup"}, {"active":false}]:
		app.lantern_tutorial = job.merged(change, true)
		cue.sync()
		_check(not cue.visible, "Ignore " + str(change))
	app.lantern_tutorial = job.merged({"tutorial":"field_dispatch", "item":"Bramble", "adventure":"Herbs"}, true)
	cue.sync()
	_check(cue.visible and cue._plant.object_id == 104, "A field dispatch names its own plant.")
	app.lantern_tutorial = job.merged({"tutorial":"signed_ashore", "key":"olive", "item":"Olive"}, true)
	var olive := _node(105, Vector2i(61, 248), "Olive")
	cue.sync()
	_check(cue.visible and cue._plant == olive, "Find the grove in Signed Ashore.")
	cue.button_down.emit()
	olive.hide()
	cue._next_click = 0
	cue.pressed.emit()
	_check(not cue.visible and net.outgoing.is_empty(), "A hidden or missing node is never harvested.")
	olive.show()
	for layer: String in ["full_map", "manufacturing_panel", "console_panel"]:
		var panel: Control = main.get(layer)
		panel.show()
		cue.sync()
		_check(not cue.visible, "Yield to " + layer)
		panel.hide()
	main.lantern_guide.hide()
	cue.sync()
	_check(not cue.visible, "Respect a hidden or untracked job.")
	app.authenticated = false
	main.actor_nodes.clear()
	main.map_object_nodes.clear()
	main.queue_free()
	await process_frame
	print("Guided gathering: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
