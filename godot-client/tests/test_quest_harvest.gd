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
	var approach := player.global_position
	player.global_position = visible.global_position
	cue.sync()
	var body: Rect2 = cue._player_bounds(camera, view, Vector2(main.main_viewport.size))
	_check(cue.visible and cue._plant == visible and cue._behind_player and not body.intersects(cue.get_rect()),
		"A plant underfoot keeps its target and places its button to the side of the player.")
	var first_side := cue.get_rect()
	hidden.hide()
	var banner_at: Vector2 = main.actor_resource_overlay.position
	main.actor_resource_overlay.position = first_side.get_center() - main.actor_resource_overlay.size * 0.5
	cue.sync()
	_check(cue.visible and cue._plant == visible and not body.intersects(cue.get_rect())
		and not first_side.intersects(cue.get_rect()) and not main.actor_resource_overlay.get_rect().intersects(cue.get_rect()),
		"Flip to the other side if the resource bars occupy the first choice.")
	main.actor_resource_overlay.position = banner_at
	hidden.show()
	player.global_position = approach
	cue.sync()
	_check(not cue._behind_player, "Return the target circle to the plant once the player moves away.")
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
	app.rumour_link = {"enabled":true}
	app.actors[123].merge({"x":15, "y":210})
	app.map_markers[535] = {"marker_id":535, "map_id":"landfall", "x":64, "y":247, "label":"Gather fresh Sage"}
	cue.reset()
	app.lantern_tutorial = job
	main.lantern_guide.apply_state(job)
	var tracker: Control = main.lantern_guide.card
	var action: Button = tracker.shortcut
	_check(action.text == "Walk there" and tracker.map_button.visible, "Offer the meadow walk and keep the map available.")
	net.outgoing.clear()
	action.button_down.emit()
	app.map_markers[535].x = 65
	action.pressed.emit()
	_check(net.outgoing.is_empty(), "Never walk to a pin left over from a different step.")
	app.map_markers[535].x = 64
	app.npc_dialogue = {"open":true,"options":[{"actor_id":77,"response_id":2},{"actor_id":77,"response_id":900}]}
	action.button_down.emit()
	action.pressed.emit()
	_check(net.outgoing.is_empty() and app.npc_dialogue.open, "Never walk past a pending choice.")
	app.npc_dialogue.options = []
	action.button_down.emit()
	action.pressed.emit()
	_check(net.outgoing.is_empty() and app.npc_dialogue.open, "An incoming answer list might still contain choices.")
	app.npc_dialogue.options = [{"actor_id":77,"response_id":900}]
	action.button_down.emit()
	action.pressed.emit()
	_check(not app.npc_dialogue.open, "Dismiss a farewell-only page when the next walk is chosen.")
	_check(net.outgoing == [EloriaProtocol.move_to(64, 247, false)], "One click on the card sends only a walk.")
	app.actors[123].merge({"x":64,"y":247},true)
	net.outgoing.clear()
	cue.sync()
	main.lantern_guide._refresh()
	_check(action.text == "Pick Sage" and cue._plant == visible, "The card follows the actual visible plant.")
	action.button_down.emit()
	app.harvest = {"active":true, "resource":"Sage", "object_id":102}
	action.pressed.emit()
	_check(net.outgoing.is_empty(), "A delayed click never stops a newly started harvest.")
	app.harvest = {"active":false}
	cue.sync()
	main.lantern_guide._refresh()
	action.button_down.emit()
	action.pressed.emit()
	_check(net.outgoing == [EloriaProtocol.harvest(102)], "A card click gathers in the same way as the world cue.")
	app.harvest = {"active":true, "resource":"Sage", "object_id":102}
	cue.sync()
	main.lantern_guide._refresh()
	_check(action.text == "Stop gathering", "This plant can be stopped from the card.")
	net.outgoing.clear()
	action.button_down.emit()
	action.pressed.emit()
	_check(net.outgoing.is_empty(), "Share the debounce with the world button.")
	cue._next_click = 0
	action.button_down.emit()
	action.pressed.emit()
	_check(net.outgoing == [EloriaProtocol.harvest(102)], "An intentional stop toggles that same node.")
	app.harvest = {"active":false}
	job.gather_limit = 2
	cue._next_click = 0
	cue.sync()
	main.lantern_guide.apply_state(job)
	main.lantern_guide._refresh()
	_check(action.text == "Pick 2 Sage" and cue.text == "Pick Sage",
		"Only the card offers a fixed amount, once confirmed by the server.")
	net.outgoing.clear()
	action.button_down.emit()
	action.pressed.emit()
	_check(net.outgoing == [EloriaProtocol.encode(EloriaProtocol.ClientMessage.HARVEST,
		PackedByteArray([102, 0, 81, 43]))], "Ask for a guided start without specifying the count.")
	net.outgoing.clear()
	cue._next_click = 0
	app.harvest = {"active":true, "resource":"Sage", "object_id":102}
	cue.sync()
	main.lantern_guide._refresh()
	action.button_down.emit()
	action.pressed.emit()
	_check(net.outgoing == [EloriaProtocol.encode(EloriaProtocol.ClientMessage.HARVEST,
		PackedByteArray([102, 0, 81, 45]))], "An explicit stop never restarts a completed harvest.")
	app.harvest = {"active":false}
	main.lantern_guide.hide()
	cue.sync()
	_check(not cue.visible, "Respect a hidden or untracked job.")
	_door(action)
	_ferry(action)
	_lessons(action)
	_landing(action)
	await _patrol(action)
	_campaign_walk()
	app.authenticated = false
	# A cancelled draw may have queued a final world refresh. Retire the
	# synthetic actor records together with their stand-in nodes.
	app.actors.clear()
	main.actor_nodes.clear()
	main.map_object_nodes.clear()
	main.queue_free()
	await process_frame
	print("Guided gathering: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func _campaign_walk() -> void:
	var marker := {"map":"landfall", "tile":[200,188], "label":"Road to Reedfall"}
	var route := {"kind":"shelves", "map":"reedfall", "key":"practice", "active":true,
		"run_id":"test", "title":"The Empty Shelves of Landfall", "travel":{"markers":[marker]}}
	app.ground_bag = {}
	app.campaign = route
	main.lantern_guide.apply_campaign(route)
	var leg: Dictionary = main.lantern_guide.field_action
	net.outgoing.clear()
	_check(leg.get("kind") == "travel", "Follow a single expedition leg on the present map.")
	main._on_guide_shortcut()
	_check(net.outgoing == [EloriaProtocol.move_to(200, 188, false)], "Use the actual map coordinates and send no expedition action.")
	net.outgoing.clear()
	marker.tile = [192, 176]
	main._on_guide_shortcut()
	_check(net.outgoing.is_empty(), "A different tile with the same label cannot inherit the click.")
	route.travel.markers.append({"map":"landfall", "tile":[20,30], "label":"Other road"})
	main.lantern_guide.apply_campaign(route)
	_check(main.lantern_guide.field_action.get("kind") == "map", "Let the player choose between roads on the map.")
	main.lantern_guide.set_campaign_tracked(false)
	_check(not main.lantern_guide.using_campaign(), "Untracking the expedition drops its navigation.")


func _door(action: Button) -> void:
	var leg := {"tutorial":"field_dispatch","active":true,"key":"t09_0","adventure":"A Little Fire",
		"map":"landfall","target":[66,248],"target_actor":0,"target_id":"","control":"dialogue",
		"waypoint":"enter","door_id":59204}
	app.map_markers[537] = {"marker_id":537,"map_id":"landfall","x":66,"y":248,"label":"Enter for Ilka Tarn"}
	var door := _node(59204, Vector2i(66,248), "Portal", EloriaProtocol.MAP_OBJECT_INTERACTIVE)
	door.building_door = true
	app.map_objects[59204] = {"kind":door.kind,"object_id":59204,"x":66,"y":248}
	app.lantern_tutorial = leg
	main.lantern_guide.apply_state(leg)
	net.outgoing.clear()
	_check(action.text == "Go inside", "A marked shop entrance has an explicit action when reached.")
	action.button_down.emit()
	app.map_objects[59204].x = 69
	action.pressed.emit()
	_check(net.outgoing.is_empty(), "An object id reused on a different tile cannot open a door.")
	app.map_objects[59204].x = 66
	action.button_down.emit()
	action.pressed.emit()
	_check(net.outgoing == [EloriaProtocol.use_map_object(59204)], "Use the actual entrance once.")
	net.outgoing.clear()
	main._next_field_click = 0
	door.building_door = false
	door.building_exit = true
	leg.waypoint = "leave"
	leg.control = "spells"
	leg.item = "Fire Bolt"
	main.lantern_guide.apply_state(leg)
	action.button_down.emit()
	action.pressed.emit()
	_check(action.text == "Go outside" and net.outgoing == [EloriaProtocol.use_map_object(59204)],
		"The exit is a separate decision before using Fire Bolt outside.")
	leg.erase("waypoint")
	leg.erase("door_id")
	main.lantern_guide.apply_state(leg)
	_check(action.text == "Spellbook", "Restore the lesson's controls at the destination.")
	action.button_down.emit()
	leg.control = "inventory"
	main.lantern_guide.apply_state(leg)
	action.pressed.emit()
	_check(not main.inventory_panel.visible, "A held shortcut cannot open a different tool on release.")
	main._next_field_click = 0
	app.map_objects.clear()


func _ferry(action: Button) -> void:
	var leg := {"tutorial":"field_dispatch", "active":true, "key":"t17_2", "adventure":"The Road Home",
		"map":"reedfall", "target":[316,202], "target_actor":0, "target_id":"", "control":"dialogue",
		"waypoint":"ferry", "door_id":31}
	var before: Dictionary = app.actors[123].duplicate()
	app.current_map = "reedfall"
	app.map_markers[537] = {"marker_id":537,"map_id":"reedfall","x":316,"y":202,"label":"Ferryman Caldus"}
	var boat := _node(31, Vector2i(316,202), "Portal", EloriaProtocol.MAP_OBJECT_INTERACTIVE)
	app.map_objects[31] = {"kind":boat.kind,"object_id":31,"x":316,"y":202}
	app.actors[123].merge({"x":4, "y":70}, true)
	app.lantern_tutorial = leg
	main.lantern_guide.apply_state(leg)
	_check(action.text == "Walk there", "The long walk must not queue a crossing.")
	app.actors[123].merge({"x":316, "y":202}, true)
	main.lantern_guide._refresh()
	net.outgoing.clear()
	_check(action.text == "Board boat", "Boarding is an explicit choice at Lakehead Landing.")
	action.button_down.emit()
	action.pressed.emit()
	_check(net.outgoing.is_empty(), "Do not activate an unrelated object at the dock.")
	boat.sailing = MapObject3D.Heraldry.sailing("reedfall", 31, boat.server_tile)
	action.button_down.emit()
	action.pressed.emit()
	_check(net.outgoing == [EloriaProtocol.use_map_object(31)], "Use the verified Greenlight boat once.")
	main._next_field_click = 0
	app.actors[123] = before
	app.current_map = "landfall"
	app.map_objects.clear()
	app.map_markers.clear()


func _lessons(action: Button) -> void:
	var task := {"tutorial":"field_dispatch","active":true,"key":"t36_4","adventure":"A letter",
		"map":"landfall","control":"chat","item":"","draft":"mail_send"}
	app.lantern_tutorial = task
	main.lantern_guide.apply_state(task)
	net.outgoing.clear()
	main.chat_input.text = "Waiting by the gate"
	action.button_down.emit()
	action.pressed.emit()
	_check(action.text == "Write letter" and main.chat_input.has_focus() and main.chat_input.text == "Waiting by the gate",
		"An existing message survives opening the letter lesson.")
	main.chat_input.clear()
	action.button_down.emit()
	action.pressed.emit()
	_check(main.chat_input.text == "#mail send Hemmen Dispatch | " and main.chat_input.caret_column == main.chat_input.text.length(),
		"A letter to the watch leaves the body for the player to write.")
	main.chat_input.clear()
	task.draft = "beam"
	main.lantern_guide.apply_state(task)
	action.button_down.emit()
	action.pressed.emit()
	_check(action.text == "Prepare beam" and main.chat_input.text == "#beam me" and net.outgoing.is_empty(),
		"A draft never submits mail, chat or a teleport.")
	main.chat_input.clear()
	main._hide_chat_input()
	task.erase("draft")
	task.control = "knowledge"
	main.lantern_guide.apply_state(task)
	for i in 2:
		action.button_down.emit()
		action.pressed.emit()
	_check(action.text == "Knowledge" and main.stats_panel.visible and main.stats_tabs.current_tab == 1,
		"The reading job opens Knowledge and a second click keeps it open.")
	main.stats_panel.hide()


func _landing(action: Button) -> void:
	var guide := {"tutorial":"signed_ashore", "active":true, "key":"signed", "chapter":"SIGNED ASHORE",
		"map":"landfall", "control":"dialogue", "item":"", "target":[66,248], "target_id":"Hemmen",
		"target_actor":30293, "next_step":"Choose Sign me in at Hemmen's desk."}
	app.map_markers[534] = {"marker_id":534,"map_id":"landfall","x":66,"y":248,"actor_id":30293,"label":"Sign the register"}
	app.actors[30293] = {"kind":2,"name":"Hemmen","x":66,"y":248}
	app.lantern_tutorial = guide
	main.lantern_guide.apply_state(guide)
	_check(action.text == "Talk to Hemmen", "The register can be reached through the card.")
	net.outgoing.clear()
	action.button_down.emit()
	app.map_markers[534].actor_id = 30294
	action.pressed.emit()
	_check(net.outgoing.is_empty(), "A different marker actor cannot take over a conversation.")
	app.map_markers[534].actor_id = 30293
	app.actors[30293].name = "Nash"
	main.lantern_guide._refresh()
	_check(action.text == "View map", "Check the actual speaker as well as the marker id.")
	app.actors[30293].name = "Hemmen"
	main.lantern_guide._refresh()
	action.button_down.emit()
	action.pressed.emit()
	_check(net.outgoing == [EloriaProtocol.touch_actor(30293)], "Talk to Hemmen without signing the register.")
	app.map_markers.clear()
	app.actors.erase(30293)
	guide.erase("target_actor")
	guide.key = "attribute"
	guide.control = "stats"
	main.lantern_guide.apply_state(guide)
	action.button_down.emit()
	action.pressed.emit()
	_check(action.text == "Statistics" and main.stats_panel.visible and main.stats_tabs.current_tab == 0,
		"The pick point lesson opens Statistics, leaving the choice to the player.")
	main.stats_panel.hide()


func _patrol(action: Button) -> void:
	var hunt := {"tutorial":"field_dispatch", "active":true, "map":"landfall", "control":"world",
		"key":"t02_2", "item":"", "adventure":"Herb Road", "target":[68, 248], "count":1, "required":2,
		"quarry":"Rabbit", "shoot":false, "target_actor":60000, "next_step":"Defeat 1 more Rabbit."}
	var marker := {"marker_id":537, "map_id":"landfall", "x":68, "y":248, "label":"Patrol target", "actor_id":60000}
	app.actors[60000] = {"kind":5,"name":"Rabbit","x":68,"y":248,"health":5,"alive":true}
	app.map_markers[537] = marker
	app.lantern_tutorial = hunt
	var rabbit := ReplicatedActor3D.new()
	main.world_root.add_child(rabbit)
	main.actor_nodes[60000] = rabbit
	main.lantern_guide.apply_state(hunt)
	await process_frame
	var tracker: Control = main.lantern_guide.card
	_check(tracker.objective.text == hunt.next_step and action.text == "Attack Rabbit",
		"Give a direct instruction and a separate deliberate action on the named creature.")
	net.outgoing.clear()
	for change: Dictionary in [{"kind":1}, {"kind":2}, {"name":"Goat"}, {"alive":false},
			{"map_handle":7}, {"map":"elsewhere"}, {"x":80}, {"health":0}]:
		var original: Dictionary = app.actors[60000]
		action.button_down.emit()
		app.actors[60000] = original.merged(change, true)
		action.pressed.emit()
		_check(net.outgoing.is_empty(), "No attack after " + str(change))
		app.actors[60000] = original
	action.button_down.emit()
	app.map_markers[537].actor_id = 60001
	action.pressed.emit()
	app.map_markers[537].actor_id = 60000
	_check(net.outgoing.is_empty(), "A marker update never redirects an attack.")
	var local: Dictionary = app.actors[60000]
	app.actors[60000] = local.merged({"map_handle":7, "map":"maps/landfall.elm"})
	_check(main.lantern_guide.current_action(hunt).get("kind") == "hunt",
		"an animal first seen across a seam is a local target after the crossing")
	app.actors[60000] = local.merged({"map_handle":0, "map":"maps/warrenmead.elm"})
	_check(main.lantern_guide.current_action(hunt).get("kind") != "hunt",
		"an actor left behind cannot be attacked by its original zero handle")
	app.actors[60000] = local
	action.button_down.emit()
	action.pressed.emit()
	action.button_down.emit()
	action.pressed.emit()
	_check(net.outgoing == [EloriaProtocol.attack_actor(60000)] and app.selected_actor_id == 60000,
		"One normal attack, even on double click.")
	var fx: Control = main._combat_feedback
	_check(fx._request.get("id") == 60000 and fx._request.kind == "aim", "identify the requested target before a round comes back")
	var system: Control = main.system_chat_hud
	var view: Rect2 = main.viewport_container.get_global_rect()
	var log_area: Rect2 = system.output.get_global_rect()
	var spot := (log_area.get_center() - view.position) * Vector2(main.main_viewport.size) / view.size
	rabbit.global_position = main.gameplay_camera.project_position(spot, 40)
	system.call("_process", 0.2)
	_check(fx.overlaps_target(log_area) and system.output.modulate.a < 0.2,
		"unattended system text yields to a rabbit behind it")
	system.output.grab_focus()
	system.call("_process", 0.2)
	_check(is_equal_approx(system.output.modulate.a, 1.0), "reading restores the system text")
	system.output.release_focus()
	rabbit.global_position = main.gameplay_camera.project_position(Vector2(main.main_viewport.size) * 0.5, 40)
	system.call("_process", 0.2)
	_check(not fx.overlaps_target(log_area) and is_equal_approx(system.output.modulate.a, 1.0),
		"the system log returns as the target moves clear")
	fx.outcome({"active":false, "event":EloriaProtocol.COMBAT_EVENT_DEFEAT, "target_id":59999})
	_check(fx._request.get("id") == 60000, "a late defeat cannot cancel the next requested target")
	var creature_focus := EloriaProtocol.CREATURE_FOCUS_EFFECT
	app._on_packet(79, PackedByteArray([creature_focus, 96, 234, 124, 0, 1]))
	_check(app.creature_attackers.is_empty(), "do not mark an attack on a different player")
	fx.windup({"actor_id":60000, "target_id":123, "power":6})
	_check(app.creature_attackers.is_empty(), "windup alone adds no visual warning")
	app._on_packet(79, PackedByteArray([creature_focus, 96, 234, 123, 0, 1]))
	_check(app.creature_attackers.has(60000), "a focused creature gets a diamond")
	fx.outcome({"active":true, "event":EloriaProtocol.COMBAT_EVENT_MISS, "target_id":60000})
	_check(fx._request.get("kind") == "lock" and fx._results.get(false, {}).get("kind") == "evade", "a confirmed miss shows a glancing cue")
	fx.outcome({"active":true, "event":EloriaProtocol.COMBAT_EVENT_INCOMING, "target_id":60000, "recent_damage":1})
	fx.reset()
	fx._process(1.0)
	_check(app.creature_attackers.has(60000) and fx.visible, "focus survives a strike and transient effects")
	app._on_packet(79, PackedByteArray([creature_focus, 96, 234, 123, 0, 2]))
	fx._process(0.1)
	_check(app.creature_attackers.is_empty() and not fx.visible, "losing focus removes the diamond")
	fx.reset()
	main._map_walk_target = {"map":"landfall", "tile":Vector2i(67, 248), "run":true,
		"quest_actor":60000, "quest_key":hunt.key, "quest_marker":537}
	var route := {"tile":Vector2i(68, 248), "map":"landfall", "key":hunt.key, "pin_actor":60000, "marker":537}
	_check(main._quest_trip_status(route).get("running", false), "a moving rabbit keeps the running caption")
	route.pin_actor = 60001
	_check(main._quest_trip_status(route).is_empty(), "a different rabbit needs a new trip")
	main._map_walk_target.clear()
	net.outgoing.clear()
	hunt.shoot = true
	main.lantern_guide.apply_state(hunt)
	main._next_field_click = 0
	action.button_down.emit()
	action.pressed.emit()
	_check(action.text == "Shoot Rabbit" and net.outgoing.is_empty(), "Never turn a shot into a melee attack.")
	app.actors[123].appearance.weapon = 64
	_check(main._range_weapon_equipped(), "a classic bow on the initial appearance enables range lock")
	app.actors[123].equipment_visuals = {}
	_check(not main._range_weapon_equipped(), "unwear clears range lock even if the character logged in with a bow")
	app.actors[123].equipment_visuals = {0:164}
	action.button_down.emit()
	action.pressed.emit()
	_check(net.outgoing.is_empty(), "an unequipped quiver never turns Shoot into a melee approach")
	app.inventory[37] = {"quantity":1}
	app.inventory_names[37] = "Basic Quiver"
	action.button_down.emit()
	action.pressed.emit()
	_check(net.outgoing == [EloriaProtocol.attack_actor(60000)], "A shot uses the newly equipped training bow and its quiver.")
	net.outgoing.clear()
	var focus := EloriaProtocol.RANGING_FOCUS_EFFECT
	var effect := EloriaProtocol.ServerMessage.SEND_SPECIAL_EFFECT
	app._on_packet(effect, PackedByteArray([focus, 124, 0, 96, 234, 1]))
	_check(app.ranging_target == -1, "Ignore another player's shots.")
	app._on_packet(effect, PackedByteArray([focus, 123, 0, 96, 234, 1]))
	app._on_packet(effect, PackedByteArray([focus, 123, 0, 95, 234, 2]))
	main.lantern_guide.apply_state(hunt)
	main._next_field_click = Time.get_ticks_msec() + 500
	action.button_down.emit()
	action.pressed.emit()
	_check(action.text == "Stop shooting" and net.outgoing == [EloriaProtocol.stop_shooting(60000)]
		and main._combat_target_actor_id() == 60000, "Stop immediately after confirmation and keep the target until the server stops it.")
	net.outgoing.clear()
	main._next_field_click = 0
	action.button_down.emit()
	app.actors[123].aiming_at = 60000
	app._on_packet(effect, PackedByteArray([focus, 123, 0, 96, 234, 2]))
	action.pressed.emit()
	_check(main._combat_target_actor_id() == -1 and net.outgoing.is_empty(),
		"Interrupting a draw clears the pose and a late Stop cannot restart the attack.")
	app.inventory.erase(37)
	app.inventory_names.erase(37)
	main._next_field_click = 0
	net.outgoing.clear()
	var loot := {"tutorial":"field_dispatch", "active":true, "map":"landfall", "control":"world",
		"key":"t02_3", "item":"Raw Meat", "adventure":"Herb Road", "target":[68, 248], "count":0,
		"required":1, "loot_bag":0, "target_actor":0}
	app.map_markers[537] = {"marker_id":537, "map_id":"landfall", "x":68, "y":248, "label":"Collect Raw Meat"}
	app.ground_bags = {1:{"bag_id":1,"x":68,"y":248}, 0:{"bag_id":0,"x":68,"y":248}}
	app.lantern_tutorial = loot
	main.lantern_guide.apply_state(loot)
	_check(action.text == "Open bag" and net.outgoing.is_empty(), "A matching drop is available, with no auto pickup.")
	action.button_down.emit()
	app.ground_bags.erase(0)
	action.pressed.emit()
	_check(net.outgoing.is_empty(), "Never fall back to the other bag on the tile.")
	app.ground_bags[0] = {"bag_id":0,"x":69,"y":248}
	action.button_down.emit()
	action.pressed.emit()
	_check(net.outgoing.is_empty(), "Ignore a reused bag ID on another tile.")
	app.ground_bags[0].x = 68
	action.button_down.emit()
	action.pressed.emit()
	_check(net.outgoing == [EloriaProtocol.inspect_bag(0)], "Only inspect the exact marked bag.")
	app.ground_bag.open = true
	main.lantern_guide._refresh()
	_check(not action.visible, "An open bag needs no second prompt.")
