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
