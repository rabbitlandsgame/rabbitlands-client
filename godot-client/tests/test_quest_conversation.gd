extends SceneTree
## No path simulation. Drive the real conversation controller with the
## snapshots a walking player sees and capture only the two outbound actions.
var controller: Script
var commands: Array = []
var checks := 0
var failures := 0
var app: Node
var net: Node
var approach: Node


func _init() -> void:
	_run.call_deferred()


func _expect(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(label)


func _step(x: int) -> void:
	app.actors[4].x = x
	if approach.is_processing():
		approach._process(0)


func _start() -> void:
	commands.clear()
	app.actors[4].x = 2
	_expect(approach.begin(99, true) and commands == [[Vector2i(8, 1), true]], "Start one ordinary walk.")


func _cancelled(why: String) -> void:
	_step(6)
	_expect(commands.size() == 1 and not approach.is_processing() and not approach.is_processing_input(),
		"No unwanted conversation after " + why)


func _tracker_contact() -> void:
	commands.clear()
	app.map_markers[537] = {"map_id":"landfall", "actor_id":99}
	var guide := {"active":true, "tutorial":"field_dispatch", "control":"dialogue", "map":"landfall",
		"target_id":"Nash", "target_actor":99, "key":"t04_8"}
	app.lantern_tutorial = guide
	app.actors[99].x = 42
	_expect(controller.guide_action(guide).label == "View map", "No talk from across Landfall.")
	app.actors[99].x = 8
	var approach_action: Dictionary = controller.guide_action(guide)
	_expect(approach_action.label == "Walk to Nash" and approach.ask_guide(approach_action),
		"A nearby giver blocked by a nameplate can be approached from the tracker.")
	app.lantern_tutorial.key = "other"
	_cancelled("changed objective at the same speaker")
	app.lantern_tutorial.key = "t04_8"
	commands.clear()
	_expect(not approach.ask_guide(approach_action) and commands.is_empty(), "Do not turn Walk into Talk.")
	var speak: Dictionary = controller.guide_action(guide)
	_expect(speak.label == "Talk to Nash" and approach.ask_guide(speak) and commands == [99],
		"Ask only, with no response or movement.")
	commands.clear()
	app.map_markers.erase(537)
	_expect(not approach.ask_guide(speak), "Reject a removed pin.")
	app.map_markers[537] = {"map_id":"landfall", "actor_id":99}
	app.actors[99].name = "Hemmen"
	_expect(not approach.ask_guide(speak), "Reject a new NPC with the same id.")
	app.actors[99].name = "Nash"
	app.actors[99].map_handle = 3
	_expect(not approach.ask_guide(speak), "Reject an actor across a map seam.")
	app.actors[99].map_handle = 0
	app.pending_spell_target = "actor"
	_expect(not approach.ask_guide(speak), "Do not interrupt spell targeting.")
	app.pending_spell_target = ""
	guide.control = "world"
	_expect(controller.guide_action(guide).label == "View map" and not approach.ask_guide(speak),
		"Never talk to a commissioner while gathering.")
	guide.control = "dialogue"
	guide.paused = true
	_expect(controller.guide_action(guide).is_empty() and commands.is_empty(), "No paused or stale clicks.")
	app.map_markers.erase(537)
	guide.paused = false
	guide.tutorial = "watchpost"
	guide.erase("target_actor")
	app.actors[99].name = "Gate Warden Ilyon"
	guide.target_id = app.actors[99].name
	app.map_markers[535] = {"map_id":"landfall", "actor_id":99}
	var last: Dictionary = controller.guide_action(guide)
	_expect(last.label == "Talk to Ilyon" and approach.ask_guide(last) and commands == [99],
		"Watchpost associates Ilyon's name with his own marker.")
	app.map_markers.erase(535)
	app.actors[99].name = "Nash"
	app.actors[4].x = 2
	app.lantern_tutorial = {}
	commands.clear()


func _watch_stops() -> void:
	var guide := {"active":true, "tutorial":"field_dispatch", "control":"world", "map":"landfall",
		"target_id":"Nell's satchel", "target_actor":0, "key":"t23_1", "target":[3, 1]}
	app.map_markers[537] = {"map_id":"landfall", "x":3, "y":1, "label":"Nell's satchel"}
	for role: String in controller.WATCH_ACTIONS:
		var stop: Dictionary = controller.WATCH_ACTIONS[role]
		if role != "Nell's satchel":
			app.rumour_link.enabled = false
			guide.key = "late_cart_1"
		guide.target_id = role
		app.map_markers[537].label = role
		app.map_objects[stop.id] = {"kind":EloriaProtocol.MAP_OBJECT_INTERACTIVE, "label":role, "x":5, "y":1}
		var action: Dictionary = controller.guide_action(guide)
		_expect(action.kind == "search" and action.id == stop.id and action.tile == Vector2i(5, 1),
			"Approach beside the object and interact with the actual " + role)
		app.map_objects[stop.id].label = "Another object"
		_expect(controller.guide_action(guide).kind != "search", "No stale click on a replacement object.")
		app.map_objects.erase(stop.id)
	app.map_markers[537] = {"map_id":"landfall", "x":2, "y":1, "actor_id":15, "label":"Old Brock"}
	guide.merge({"target":[2, 1], "target_id":"Old Brock", "key":"late_cart_4",
		"quarry":"Old Brock", "shoot":false, "target_actor":15}, true)
	app.actors[15] = {"name":"Old Brock", "kind":5, "x":10, "y":1, "health":15, "map_handle":0}
	var follow: Dictionary = controller.guide_action(guide)
	_expect(follow.kind == "travel" and follow.pin_actor == 15 and follow.tile == Vector2i(10, 1),
		"At the last known tile, offer a walk to the same moving enemy.")
	app.actors[15].x = 8
	_expect(controller.guide_action(guide).kind == "hunt", "Attack is a separate, in-range click.")
	app.rumour_link.enabled = true
	app.companions = {"active":[{"here":true, "species":"red_fox", "id":31, "name":"Red Fox"},
		{"here":true, "species":"river_otter", "id":32, "name":"Otter"}]}
	for key: String in ["t10_2", "t35_3"]:
		guide.key = key
		var order: Dictionary = controller.guide_action(guide)
		_expect(order.get("companion") == 32 and order.label == "Send Otter" and order.actor == 15,
			"Both companion patrols send the Otter at the marked creature.")
	app.companions = {}
	_expect(controller.guide_action(guide).get("kind") != "hunt", "A fading Otter cannot turn Send into a personal attack.")
	app.rumour_link.enabled = false
	guide.key = "late_cart_4"
	app.actors[15].name = "Another animal"
	_expect(controller.guide_action(guide).kind == "map", "A reused actor ID cannot redirect the walk.")
	app.actors.erase(15)
	app.npc_dialogue = {"open":true, "options":[{"actor_id":99, "response_id":4499}]}
	_expect(controller.escort_speaker() == 99, "Esc can withdraw from the waiting party.")
	app.npc_dialogue.options[0].response_id = 900
	_expect(controller.escort_speaker() == -1, "Dismissing other dialogue stays local.")
	app.close_dialogue()
	app.rumour_link.enabled = true
	app.map_markers[537] = {"map_id":"landfall", "x":6, "y":1, "actor_id":15}
	app.actors[15] = {"name":"Nell Reed", "kind":2, "x":8, "y":1, "map_handle":0}
	app.lantern_tutorial = {"active":true, "tutorial":"field_dispatch", "control":"dialogue", "map":"landfall",
		"target_id":"Nell Reed", "target_actor":15, "key":"t23_2", "target":[6.0, 1.0]}
	commands.clear()
	_expect(approach.ask_guide(controller.guide_action(app.lantern_tutorial)) and commands == [[Vector2i(6, 1), false]],
		"The personal rescue points to the ground beside Nell.")
	_step(6)
	_expect(commands == [[Vector2i(6, 1), false], 15], "The approach still speaks to the marked runner once.")
	_step(2)
	commands.clear()
	app.lantern_tutorial = {}
	app.actors.erase(15)
	app.map_markers.erase(537)


func _return_to_nash() -> void:
	var notices = load("res://src/ui/quest_notices.gd").new()
	root.add_child(notices)
	var requests := []
	notices.training_map = func() -> bool:
		requests.append("map")
		return true
	# A pin in a different map cannot be followed on the local view.
	app.map_markers[536] = {"map_id": "landfall_town", "actor_id": 99}
	app.state_changed.emit(&"map_markers")
	_expect(not MapMarker3D.training_marked(app) and notices.notice_texts().is_empty(), "Skip off-map pins.")
	app.map_markers[536].map_id = "landfall"
	app.state_changed.emit(&"map_markers")
	app.state_changed.emit(&"map_markers")
	_expect(MapMarker3D.training_marked(app) and notices.notice_texts().size() == 1, "A single route prompt.")
	var rows: Array = notices._live_notices()
	if not rows.is_empty():
		var button: Button = rows[0].get_node("Line/Action")
		_expect(button.text == "View map", "Offer a map, not an automatic walk.")
		button.pressed.emit()
		_expect(requests == ["map"] and commands.is_empty() and notices.notice_texts().is_empty(),
			"Opening the map takes no other action.")
	app.map_markers.clear()
	app.state_changed.emit(&"map_markers")
	app.map_markers[536] = {"map_id": "landfall", "actor_id": 99}
	app.state_changed.emit(&"map_markers")
	rows = notices._live_notices()
	_expect(rows.size() == 1, "Another request can show a route after the first visit.")
	app.map_markers.clear()
	if not rows.is_empty():
		rows[0].get_node("Line/Action").pressed.emit()
	app.state_changed.emit(&"map_markers")
	_expect(notices.notice_texts().is_empty() and requests == ["map"], "Reject stale clicks and retire the route.")
	app.combat_state.active = true
	app.map_markers[536] = {"map_id": "landfall", "actor_id": 99}
	app.state_changed.emit(&"map_markers")
	_expect(notices.notice_texts().is_empty(), "No new map button over a fight.")
	app.combat_state.active = false
	app.map_markers.clear()
	app.map_markers[539] = {"map_id": "landfall", "label": "Wynn Vell"}
	app.state_changed.emit(&"map_markers")
	rows = notices._live_notices()
	_expect(rows.size() == 1 and notices.notice_texts()[0].contains("Wynn Vell"), "Show the named route.")
	app.map_markers[539].label = "Hanne Ashby"
	if not rows.is_empty():
		rows[0].get_node("Line/Action").pressed.emit()
	_expect(requests == ["map"], "An old button cannot follow the next contact.")
	app.state_changed.emit(&"map_markers")
	rows = notices._live_notices()
	if not rows.is_empty():
		rows[0].get_node("Line/Action").pressed.emit()
	_expect(requests == ["map", "map"] and commands.is_empty(), "View a visit without starting it.")
	app.map_markers.clear()
	notices.free()


func _run() -> void:
	net = root.get_node("Network")
	app = root.get_node("AppState")
	net.block_for_hud_preview()
	# Game autoloads exist after startup of a standalone SceneTree script.
	create_timer(60).timeout.connect(func() -> void: quit(99))
	controller = load("res://src/world/quest_conversation.gd")
	approach = controller.new()
	root.add_child(approach)
	await process_frame
	approach.walk = func(tile: Vector2i, run: bool) -> Error:
		net.movement_requested.emit(tile)
		commands.append([tile, run])
		return OK
	approach.talk = func(id: int) -> Error:
		commands.append(id)
		return OK
	app.authenticated = true
	app.local_actor_id = 4
	app.current_map = "landfall"
	app.rumour_link = {"enabled":true, "marked":0}
	app.skill_training = {"mode":"opening", "opening":{"status":"offered"}}
	app.actors[4] = {"name":"Pippin", "kind":1, "x":2, "y":1}
	app.actors[99] = {"name":"Nash", "kind":2, "x":8, "y":1, "map_handle":0}
	_return_to_nash()
	_expect(controller.landing_contact() == -1, "Nash cannot make the landing offer.")
	app.actors[99].name = "Gate Warden Ilyon"
	_expect(controller.landing_contact() == -1 and not approach.ask_about_landing(99),
		"Only a nearby contact can be asked from the journal.")
	app.actors[99].x = 5
	_expect(controller.landing_contact() == 99 and approach.ask_about_landing(99)
		and commands == [99], "Ask only for conversation.")
	app.actors[99].kind = 1
	_expect(not approach.ask_about_landing(99), "A recycled player id cannot take a journal click.")
	app.actors[99].kind = 2
	app.actors[99].x = 8
	app.actors[99].name = "Nash"
	_tracker_contact()
	_watch_stops()
	_expect(not approach.begin(99) and not approach.is_processing(), "No automatic walk for ordinary services.")
	app.quest_offer_actors[99] = true
	_expect(controller.nash_on_plaza() == 99, "Offer the walk at the plaza.")
	_start()
	_step(3)
	_expect(commands.size() == 1, "Wait outside talking distance.")
	_step(4)
	_step(5)
	_expect(commands == [[Vector2i(8, 1), true], 99] and not approach.is_processing(),
		"Reach the speaker and ask exactly once. No response is chosen.")
	_expect(controller.nash_on_plaza() < 0 and not approach.begin(99), "A nearby person can be asked directly.")
	_start()
	net.movement_requested.emit(Vector2i(4, 3))
	_cancelled("another destination")
	_start()
	app.actors[99].x = 9
	_cancelled("the person moved")
	app.actors[99].x = 8
	_start()
	app.current_map = "twinbrook"
	_cancelled("a crossing")
	app.current_map = "landfall"
	_start()
	app.combat_state.active = true
	_cancelled("a fight")
	app.combat_state.active = false
	_start()
	app.pending_spell_target = "actor"
	_cancelled("preparing a spell")
	app.pending_spell_target = ""
	_start()
	approach._deadline = 0
	_cancelled("timeout")
	_start()
	var cancel := InputEventAction.new()
	cancel.action = "ui_cancel"
	cancel.pressed = true
	approach._input(cancel)
	_cancelled("Esc on the way to the speaker")
	_start()
	var press := InputEventMouseButton.new()
	press.pressed = true
	press.button_index = MOUSE_BUTTON_LEFT
	approach._input(press)
	_cancelled("a click elsewhere")
	_start()
	net.coordinate_route_cancelled.emit()
	_cancelled("a coordinate reset")
	_start()
	app.quest_offer_actors.clear()
	_cancelled("withdrawal of the offer")
	app.actors[4].x = 2
	app.quest_handin_actors[99] = true
	_expect(approach.begin(99), "Hand-ins can be approached too.")
	app.quest_handin_actors.clear()
	app.map_markers[561] = {"actor_id":99}
	_start()
	net.connection_state_changed.emit("disconnected")
	_expect(commands.size() == 1 and not approach.is_processing() and not app.actors.has(4),
		"Disconnect cancels before any actor data can be reused.")
	app.authenticated = true
	app.rumour_link = {"enabled":true, "marked":40}
	app.local_actor_id = 4
	app.actors[4] = {"kind":1, "x":2, "y":1}
	app.quest_offer_actors[99] = true
	for npc: Dictionary in [{"kind":2, "map_handle":1}, {"kind":1}, {"kind":3}, {"kind":2, "x":30}]:
		app.actors[99] = {"name":"Nash", "x":8, "y":1}.merged(npc, true)
		_expect(not approach.begin(99), "Never follow a player, animal, distant speaker or neighbour's copy.")
	app.actors[99] = {"name":"Nash", "kind":2, "x":8, "y":1}
	approach.locked = func() -> bool: return true
	_expect(not approach.begin(99), "Movement locks still apply.")
	approach.locked = Callable()
	approach.walk = func(_tile: Vector2i, _run: bool) -> Error: return ERR_UNAVAILABLE
	_expect(not approach.begin(99) and not approach.is_processing(), "A refused walk arms no reply.")
	print("Quest conversations: %d checks, %d failures." % [checks, failures])
	quit(1 if failures else 0)
