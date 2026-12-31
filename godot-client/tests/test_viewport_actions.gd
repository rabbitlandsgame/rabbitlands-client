extends SceneTree
## Exercise production input routing and command encoding with deterministic
## pick results and a recording transport, without maps or a live server.

var failures := 0
var main: Control
var state: Node
var network: Node

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	root.size = Vector2i(1280, 720)
	network = root.get_node("Network")
	network.block_for_hud_preview()
	network.set_script(load("res://tests/fixtures/viewport_actions_network.gd"))
	network.block_for_hud_preview()
	network.set_process(false)
	main = (load("res://src/app/main.tscn") as PackedScene).instantiate() as Control
	main.set_script(load("res://tests/fixtures/viewport_actions_main.gd"))
	root.add_child(main)
	await process_frame
	main.set_process(false)
	(main.get("game_view") as Control).show()
	(main.get("login_panel") as Control).hide()
	state = root.get_node("AppState")
	state.set("local_actor_id", 1)
	state.set("actors", {
		1: {"actor_id": 1, "kind": 1, "alive": true},
		2: {"actor_id": 2, "kind": 1, "alive": true},
		3: {"actor_id": 3, "kind": 2, "alive": true},
		4: {"actor_id": 4, "kind": 3, "alive": true},
		5: {"actor_id": 5, "kind": 5, "name_colour": 4, "alive": true},
		6: {"actor_id": 6, "kind": 1, "alive": false},
		7: {"actor_id": 7, "kind": 3, "alive": false},
		8: {"actor_id": 8, "kind": 0, "alive": true}})
	main.set("picked_actor", 2)
	_check_cycle()
	_check_actions()
	_check_covered_bag()
	_check_bag_keyboard_handoff()
	_check_get_all_cancellation()
	_check_creature_inspection()
	_check_selection_rings()
	_check_camera()
	await _check_private_reply()
	main.queue_free()
	await process_frame
	print("viewport actions tests: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(failures)

func _check_private_reply() -> void:
	var frames: Array = network.get("frames")
	frames.clear()
	state.set("authenticated", true)
	var chat: PanelContainer = main.chat_hud
	var edit: LineEdit = chat.input
	chat.reset_destinations()
	chat.set_destination("party")
	_expect(chat.output.get_theme_constant("outline_size") >= 2
		and chat.output.get_theme_color("font_outline_color") == Color.BLACK
		and edit.get_theme_constant("outline_size") >= 2,
		"HUD theme keeps the outline on messages and typed text")
	edit.text = "//draft"
	edit.text_changed.emit(edit.text)
	main.call("_on_chat_submitted", edit.text)
	_expect(frames.is_empty() and edit.text == "//draft", "unaddressed replies preserve the draft and never go to a channel")
	edit.clear()
	_pm("[PM from Mira: Hello]")
	_pm("[PM to Luca: Outgoing]")
	# Use real input events so the LineEdit is responsible for text and caret.
	main.call("_show_chat_input")
	await process_frame
	for i in 2:
		var slash := InputEventKey.new()
		slash.keycode = KEY_SLASH
		slash.unicode = 47
		slash.pressed = true
		root.push_input(slash, true)
		slash.pressed = false
		root.push_input(slash, true)
		await process_frame
	_expect(edit.text == "/Mira " and edit.caret_column == 6
		and chat.destination.text.contains("Mira") and frames.is_empty(),
		"the second slash shows the last incoming sender before sending")
	main.call("_on_chat_submitted", edit.text)
	_expect(frames.is_empty() and edit.text == "/Mira ", "an address alone does not send")
	_pm("[PM from Cal: Later]")
	_expect(edit.text == "/Mira " and chat.destination.text.contains("Mira"), "a new sender cannot redirect a draft")
	main.call("_on_chat_submitted", edit.text + "meet at the gate")
	_expect_frame(EloriaProtocol.private_message("Mira meet at the gate"), "explicit address reaches the wire")
	_expect(chat.destination_key == "party" and chat.destination.text.contains("Party")
		and not chat.destination.disabled, "sending restores the pinned destination")
	edit.text = "// thanks!"
	edit.caret_column = edit.text.length()
	edit.text_changed.emit(edit.text)
	_expect(edit.text == "/Cal thanks!" and edit.caret_column == edit.text.length(), "pasted replies retain the message and use the latest sender")
	edit.text = "https://example.com/"
	edit.text_changed.emit(edit.text)
	_expect(edit.text == "https://example.com/" and not chat.destination.disabled, "embedded slashes are left alone")
	chat.reset_destinations()
	edit.text = "//"
	edit.text_changed.emit(edit.text)
	_expect(edit.text == "//", "reply recipient does not leak to the next session")
	edit.clear()
	edit.release_focus()

func _pm(message: String) -> void:
	var payload := PackedByteArray([1])
	payload.append_array(message.to_utf8_buffer())
	payload.append(0)
	state.call("_on_packet", 0, payload)

func _mouse(button: MouseButton, pressed := true,
		position := Vector2(640, 360)) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = position
	main.call("_on_world_gui_input", event)
	return event

func _check_creature_inspection() -> void:
	var actors: Dictionary = state.get("actors")
	actors[4].merge({"actor_type": 685, "name": "Rabbit", "combat_rating": 6}, true)
	state.set("selected_actor_id", -1)
	main.call("_sync_selection")
	_expect(not main.look_button.disabled, "Look is available without a selection")
	main.look_button.pressed.emit()
	_expect(main._interaction_mode == "look" and network.frames.is_empty(), "eye arms without sending a request")
	main.set("picked_actor", 4)
	_mouse(MOUSE_BUTTON_LEFT)
	_expect_frame(EloriaProtocol.look_at_player(4), "eye click requests live strength")
	var book: Control = main.reference_window
	_expect(book.is_encyclopedia_open() and book.encyclopedia.page_key() == "entry:bestiary:rabbit",
		"eye opens the matching article")
	main.set("_interaction_mode", "attack")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.ctrl_pressed = true
	main.call("_input", click)
	var context: Dictionary = main.call("_cursor_context_at", Vector2.ZERO)
	_expect(MouseCursors.choose(context) == MouseCursors.EYE, "Ctrl previews Look over a creature")
	main.call("_update_creature_hint", context, 100)
	main.call("_update_creature_hint", context, 500)
	_expect(main._creature_hint.visible and main._creature_hint.text == "A minor threat.",
		"hover describes the tier without numbers")
	main.call("_update_creature_hint", {}, 600)
	_expect(not main._creature_hint.visible, "hover clears on leaving the creature")
	actors[4].merge({"name": "Rime Matriarch", "actor_type": 594, "combat_rating": 430}, true)
	main.call("_on_world_gui_input", click)
	_expect_frame(EloriaProtocol.look_at_player(4), "Ctrl-click overrides armed attack without sending attack")
	_expect(book.is_encyclopedia_open() and book.encyclopedia.page_key() == "entry:bestiary:rime_matriarch",
		"named boss wins over the shared model even with the book open")
	book.close()
	click.ctrl_pressed = false
	main.call("_input", click)
	_expect(main._click_preview == "" and main._interaction_mode == "attack", "release restores the chosen tool")
	main.set("_interaction_mode", "look")
	click.alt_pressed = true
	main.call("_on_world_gui_input", click)
	_expect_frame(EloriaProtocol.attack_actor(4), "Alt-click overrides Look")
	actors[4]["health"] = 0
	_mouse(MOUSE_BUTTON_LEFT)
	_expect(network.frames.is_empty(), "zero-health inspection sends no request")
	actors[4].erase("health")
	for actor_id: int in [3, 5, 7, 8]:
		main.set("picked_actor", actor_id)
		_mouse(MOUSE_BUTTON_LEFT)
		_expect(network.frames.is_empty(), "Look excludes NPC, summon, dead and unknown kinds")
	main.set("picked_actor", 2)
	_mouse(MOUSE_BUTTON_LEFT)
	_expect_frame(EloriaProtocol.look_at_player(2), "player inspection retains its request")
	_expect(not book.is_open(), "a player does not open a creature article")

func _check_cycle() -> void:
	# Selection elsewhere must not determine what is available under the mouse.
	state.set("selected_actor_id", 3)
	_check_cycle_case("player", ["walk", "trade", "attack", "look"])
	main.set("picked_actor", 3)
	_check_cycle_case("NPC", ["walk", "talk"])
	main.set("picked_actor", 4)
	_check_cycle_case("creature", ["walk", "attack", "look"])
	main.set("picked_actor", 5)
	_check_cycle_case("summon", ["walk", "attack", "talk"])
	main.set("picked_actor", 6)
	_check_cycle_case("dead player", ["walk", "look"])
	main.set("picked_actor", 7)
	_check_cycle_case("dead creature", ["walk"])
	main.set("picked_actor", 8)
	_check_cycle_case("unknown actor", ["walk"])
	main.set("picked_actor", 1)
	_check_cycle_case("self", ["walk", "look"])
	state.set("ground_bags", {9: {"x": 10, "y": 20}})
	(state.get("actors") as Dictionary)[1].merge({"x": 10, "y": 20})
	_check_cycle_case("bag at own feet", ["walk", "pick", "look"])
	state.set("ground_bags", {})
	main.set("picked_actor", 2)
	state.set("lantern_tutorial", {
		"active": true, "tutorial": "borrowed_sky", "talk_actor_ids": [2]})
	_check_cycle_case("tutorial companion", ["walk", "talk", "look"])
	state.set("lantern_tutorial", {})
	main.set("picked_actor", -1)
	_check_cycle_case("ground", ["walk"])
	main.set("picked_bag", 9)
	_check_cycle_case("ground bag", ["walk", "pick"])
	var object := MapObject3D.new()
	object.object_id = 17
	object.kind = EloriaProtocol.MAP_OBJECT_HARVEST
	main.set("picked_object", object)
	_check_cycle_case("bag in front of resource", ["walk", "pick"])
	main.set("picked_bag", -1)
	_check_cycle_case("resource", ["walk", "harvest", "look"])
	object.kind = EloriaProtocol.MAP_OBJECT_INTERACTIVE
	_check_cycle_case("interactive object", ["walk", "use", "look"])
	object.kind = EloriaProtocol.MAP_OBJECT_EXIT
	_check_cycle_case("exit", ["walk", "use", "look"])
	main.set("picked_actor", 3)
	_check_cycle_case("NPC in front of object", ["walk", "talk"])
	main.set("picked_object", null)
	object.free()
	# A change of hovered target also skips tools from the old target's cycle.
	main.set("_interaction_mode", "trade")
	_mouse(MOUSE_BUTTON_RIGHT)
	_expect(str(main.get("_interaction_mode")) == "talk",
		"moving from a player to an NPC skips unavailable tools")
	main.set("picked_actor", -1)
	_mouse(MOUSE_BUTTON_RIGHT)
	_expect(str(main.get("_interaction_mode")) == "walk",
		"moving onto ground returns to Move")
	# Input is local to the viewport control and must be scaled before picking.
	var viewport: SubViewport = main.get("main_viewport") as SubViewport
	var original_size: Vector2i = viewport.size
	viewport.size = Vector2i(640, 360)
	var position := Vector2(173, 91)
	var viewport_position: Vector2 = main.call("_local_viewport_position", position)
	main.set("actors_by_position", {viewport_position: 3})
	_mouse(MOUSE_BUTTON_RIGHT, true, position)
	_expect(str(main.get("_interaction_mode")) == "talk", "cycle picks at the click position")
	viewport.size = original_size
	main.set("actors_by_position", {})
	main.set("picked_actor", 2)
	_expect((network.get("frames") as Array).is_empty(), "context changes never send a command")
	main.set("_interaction_mode", "harvest")
	var escape := InputEventAction.new()
	escape.action = "cancel"
	escape.pressed = true
	main.call("_unhandled_input", escape)
	_expect(str(main.get("_interaction_mode")) == "walk", "Escape returns to Move")
	_expect(str(main.get("_inventory_tool")) == "grab", "Escape also puts the inventory tool down")

func _check_cycle_case(label: String, actions: Array[String]) -> void:
	main.set("_interaction_mode", "walk")
	for index: int in actions.size() * 2:
		var wanted: String = actions[(index + 1) % actions.size()]
		_mouse(MOUSE_BUTTON_RIGHT)
		_mouse(MOUSE_BUTTON_RIGHT, false)
		_expect(str(main.get("_interaction_mode")) == wanted,
			"%s: right click selects %s once per click" % [label, wanted])
		_expect((network.get("frames") as Array).is_empty(),
			"cycling %s does not activate the actor" % wanted)
		_expect(MouseCursors.choose({"over_world": true, "mode": wanted})
			== int(MouseCursors.ACTION_CURSORS[wanted]), "%s has its action cursor" % wanted)
		if wanted == "use":
			_expect(str(main.get("_inventory_tool")) == "use", "Use arms item use")
		elif wanted == "look":
			_expect(str(main.get("_inventory_tool")) == "inspect", "Look arms item inspection")

func _check_actions() -> void:
	main.set("_interaction_mode", "trade")
	_mouse(MOUSE_BUTTON_LEFT)
	_expect_frame(EloriaProtocol.trade_with(2), "Trade asks the clicked player")
	_mouse(MOUSE_BUTTON_RIGHT)
	_mouse(MOUSE_BUTTON_LEFT)
	_expect_frame(EloriaProtocol.attack_actor(2), "Fight attacks the clicked player")
	_mouse(MOUSE_BUTTON_RIGHT)
	_mouse(MOUSE_BUTTON_LEFT)
	_expect_frame(EloriaProtocol.look_at_player(2), "Look inspects the clicked player")
	main.set("_interaction_mode", "use")
	main.call("_set_inventory_tool", "use")
	_mouse(MOUSE_BUTTON_LEFT)
	_expect((network.get("frames") as Array).is_empty(), "Use cannot attack a player")
	state.set("inventory", {0: {"image_id": 1, "quantity": 3, "inventory_usable": true}})
	main.call("_on_inventory_slot_pressed", 0)
	var frames: Array = network.get("frames") as Array
	_expect(frames.has(EloriaProtocol.use_inventory_item(0)), "Use applies the inventory use-item command")
	frames.clear()
	main.set("picked_actor", -1)
	var object := MapObject3D.new()
	object.object_id = 17
	object.kind = EloriaProtocol.MAP_OBJECT_INTERACTIVE
	main.set("picked_object", object)
	_mouse(MOUSE_BUTTON_LEFT)
	_expect_frame(EloriaProtocol.use_map_object(17), "Use activates a world object")
	main.set("picked_object", null)
	main.set("picked_bag", 9)
	main.set("_interaction_mode", "walk")
	_mouse(MOUSE_BUTTON_RIGHT)
	_mouse(MOUSE_BUTTON_LEFT)
	_expect_frame(EloriaProtocol.inspect_bag(9), "Pick up opens the clicked ground bag")
	state.call("close_ground_bag")
	main.set("picked_bag", -1)
	main.set("picked_object", object)
	object.kind = EloriaProtocol.MAP_OBJECT_HARVEST
	main.set("_interaction_mode", "walk")
	_mouse(MOUSE_BUTTON_RIGHT)
	_mouse(MOUSE_BUTTON_LEFT)
	_expect_frame(EloriaProtocol.harvest(17), "Harvest gathers the clicked resource")
	main.set("picked_object", null)
	main.set("picked_actor", 3)
	main.set("_interaction_mode", "walk")
	_mouse(MOUSE_BUTTON_RIGHT)
	_mouse(MOUSE_BUTTON_LEFT)
	_expect_frame(EloriaProtocol.touch_actor(3), "Talk greets the clicked NPC")
	main.set("picked_actor", 2)
	main.set("_interaction_mode", "attack")
	_mouse(MOUSE_BUTTON_RIGHT)
	_mouse(MOUSE_BUTTON_LEFT)
	_expect_frame(EloriaProtocol.look_at_player(2), "Look inspects the clicked player")
	main.set("picked_actor", -1)
	for mode: String in MouseCursors.WORLD_ACTIONS:
		if mode == "walk":
			continue
		main.set("_interaction_mode", mode)
		_mouse(MOUSE_BUTTON_LEFT)
		_expect((network.get("frames") as Array).is_empty(), "%s cannot move on a missed target" % mode)
	object.free()

func _check_covered_bag() -> void:
	main.set("picked_bag", 9)
	for actor_id: int in [2, 4]:
		main.set("picked_actor", actor_id)
		_expect("pick" in main.call("_available_world_actions_at", Vector2(640,360)),
			"Pick remains available over a player or creature covering the bag")
		main.set("_interaction_mode", "pick")
		var context: Dictionary = main.call("_cursor_context_at", Vector2(640,360))
		_expect(context.get("target") == "bag" and MouseCursors.choose(context) == MouseCursors.PICK,
			"deliberate Pick promises the bag through an overlapping body")
		_mouse(MOUSE_BUTTON_LEFT)
		_expect_frame(EloriaProtocol.inspect_bag(9), "deliberate Pick requests the covered bag through the normal server path")
		state.call("close_ground_bag")
	main.set("picked_actor", 4)
	main.set("_interaction_mode", "walk")
	_mouse(MOUSE_BUTTON_LEFT)
	_expect_frame(EloriaProtocol.attack_actor(4), "ordinary creature clicks still attack instead of recovering a covered bag")
	main.set("_interaction_mode", "pick")
	var alt_click := InputEventMouseButton.new()
	alt_click.button_index = MOUSE_BUTTON_LEFT
	alt_click.pressed = true
	alt_click.alt_pressed = true
	main.call("_handle_world_click", alt_click, Vector2(640,360))
	_expect_frame(EloriaProtocol.attack_actor(4), "Alt retains deliberate attack priority over covered-bag Pick")
	state.set("pending_spell_target", "actor")
	_expect("pick" not in main.call("_available_world_actions_at", Vector2(640,360)),
		"an armed actor spell does not offer the covered bag as Pick")
	var context: Dictionary = main.call("_cursor_context_at", Vector2(640,360))
	_expect(context.get("target") == "creature" and MouseCursors.choose(context) == MouseCursors.WAND,
		"the armed actor spell keeps its target cursor")
	_mouse(MOUSE_BUTTON_LEFT)
	_expect((network.get("frames") as Array).is_empty(), "an actor spell never falls through to a bag request")
	main.set("picked_actor", 1)
	state.set("ground_bags", {9:{"x":10,"y":20}})
	_expect("pick" not in main.call("_available_world_actions_at", Vector2(640,360)),
		"a self-targeted spell does not offer Pick from the own-feet bag fallback")
	context = main.call("_cursor_context_at", Vector2(640,360))
	_expect(context.get("target") == "self" and MouseCursors.choose(context) == MouseCursors.WAND,
		"a self-targeted spell keeps its cursor above the bag at the player's feet")
	state.set("pending_spell_target", "")
	main.set("picked_actor", 4)
	var panel: Control = main.get("techniques_panel")
	var sender: Callable = panel.get("request_sender")
	var requests: Array[Dictionary] = []
	panel.set("request_sender", func(request: Dictionary) -> void: requests.append(request))
	panel.set("pending_key", "cleave")
	_expect("pick" not in main.call("_available_world_actions_at", Vector2(640,360)),
		"an armed technique retains the actor instead of offering covered-bag Pick")
	_mouse(MOUSE_BUTTON_LEFT)
	_expect(requests.size() == 1 and int(requests[0].get("target_id", -1)) == 4
		and (network.get("frames") as Array).is_empty(), "the armed technique receives its target without inspecting the bag")
	main.set("picked_actor", 1)
	panel.set("pending_key", "cleave")
	_expect("pick" in main.call("_available_world_actions_at", Vector2(640,360)),
		"a creature technique that cannot target self preserves the own-feet bag action")
	_mouse(MOUSE_BUTTON_LEFT)
	_expect_frame(EloriaProtocol.inspect_bag(9), "the own-feet bag still opens when an armed technique cannot claim self")
	_expect(requests.size() == 1, "self bag inspection does not spend the armed creature technique")
	panel.set("request_sender", sender)
	panel.call("cancel_pending")
	state.call("close_ground_bag")
	state.set("ground_bags", {})
	main.set("picked_bag", -1)
	main.set("picked_actor", 2)
	main.set("_interaction_mode", "walk")

func _check_bag_keyboard_handoff() -> void:
	(state.get("actors") as Dictionary)[1].merge({"x":10,"y":20})
	state.set("ground_bags", {9:{"x":10,"y":20}})
	main.set("picked_bag", 9)
	main.set("picked_actor", 4)
	main.set("_interaction_mode", "pick")
	var frames: Array = network.get("frames") as Array
	for source: String in ["world Pick", "inventory Get All"]:
		for modern: bool in [false, true]:
			state.call("close_ground_bag")
			main.call("_sync_ground_bag")
			if modern:
				network.call("apply_move_intent_state", {"enabled":true,"epoch":3,"keepalive_msec":1000})
			else:
				network.set("move_intent_enabled", false)
			main.set("_keyboard_moving", true)
			main.set("_keyboard_intent_epoch", 3 if modern else -1)
			frames.clear()
			if source == "world Pick": _mouse(MOUSE_BUTTON_LEFT)
			else: main.call("_on_inventory_get_all_pressed")
			# The following frame releases the held key. It must have no late
			# stop capable of superseding the just-issued bag inspection.
			main.call("_stop_keyboard_movement")
			var stop := EloriaProtocol.move_intent(3, Vector2i.ZERO, false) if modern \
				else EloriaProtocol.move_to(10,20,false)
			_expect(frames.size() == 2 and frames[0] == stop and frames[1] == EloriaProtocol.inspect_bag(9),
				"%s retires %s keyboard motion before inspection, with no late move" % [source, "modern" if modern else "legacy"])
			_expect(not bool(main.get("_keyboard_moving")) and int(main.get("_keyboard_intent_epoch")) == -1,
				"%s retires keyboard tracking after the inspection handoff" % source)
			if source == "inventory Get All":
				_expect(int(main.get("_ground_bag_get_all_requested_msec")) >= 0
					and int(main.get("_ground_bag_get_all_bag_id")) == 9,
					"Get All preserves its current one-shot pickup intent after retiring movement")
			frames.clear()
	state.call("close_ground_bag")
	main.call("_sync_ground_bag")
	network.set("move_intent_enabled", false)
	state.set("ground_bags", {})
	main.set("picked_bag", -1)
	main.set("picked_actor", 2)
	main.set("_interaction_mode", "walk")

func _check_get_all_cancellation() -> void:
	for command: int in [EloriaProtocol.ServerMessage.CLOSE_BAG, EloriaProtocol.ServerMessage.DESTROY_BAG]:
		state.call("close_ground_bag")
		state.set("ground_bags", {9:{"x":10,"y":20}})
		main.call("_on_inventory_get_all_pressed")
		_expect_frame(EloriaProtocol.inspect_bag(9), "Get All inspects its own-feet bag before requesting contents")
		main.call("_sync_ground_bag")
		_expect(int(main.get("_ground_bag_get_all_requested_msec")) >= 0,
			"a current in-flight inspection keeps its one-shot Get All intent")
		var payload := PackedByteArray([9]) if command == EloriaProtocol.ServerMessage.DESTROY_BAG else PackedByteArray()
		state.call("_on_packet", command, payload)
		main.call("_sync_ground_bag")
		_expect(int(main.get("_ground_bag_get_all_requested_msec")) == -1
			and int(main.get("_ground_bag_get_all_bag_id")) == -1
			and not main.inventory_description.text.contains("Opening the ground bag"),
			"closing or destroying an unopened bag retires Get All and its opening feedback")
		# A later bag using the same wire ID can open normally, with no stale
		# Pick Up frames from the cancelled earlier Get All request.
		state.call("begin_ground_bag_inspection", 9)
		state.call("_on_packet", EloriaProtocol.ServerMessage.HERE_YOUR_GROUND_ITEMS,
			PackedByteArray([1,1,0,3,0,0,0,0]))
		main.call("_sync_ground_bag")
		_expect((network.get("frames") as Array).is_empty(), "a same-ID reopen cannot inherit a cancelled Get All")
	state.call("close_ground_bag")
	state.set("ground_bags", {})

func _check_selection_rings() -> void:
	# The offline fixture skips the normal login. Enable the in-game
	# selection listener while the recording transport handles our clicks.
	var authenticated: bool = state.get("authenticated")
	state.set("authenticated", true)
	var actors := {}
	var adapter := CoordinateAdapter.new({"walkingHeight": 0.0})
	for id: int in [1, 2]:
		var actor := ReplicatedActor3D.new()
		(main.get("world_root") as Node3D).add_child(actor)
		actor.configure({"actor_id": id, "x": 0, "y": 0, "rotation": 0, "kind": 1,
			"health": 10, "max_health": 10}, adapter, {}, {})
		actors[id] = actor
	main.set("actor_nodes", actors)
	var own := actors[1].get_node("SelectionRing") as MeshInstance3D
	var other := actors[2].get_node("SelectionRing") as MeshInstance3D
	var spells: Control = main.get("magic_selection")
	var frames: Array = network.get("frames")
	main.set("_interaction_mode", "walk")
	main.set("picked_actor", 2)
	_mouse(MOUSE_BUTTON_LEFT)
	_expect(other.visible and not own.visible, "a clicked player gets the selection ring")
	main.set("picked_actor", 1)
	_mouse(MOUSE_BUTTON_LEFT)
	_expect(state.get("selected_actor_id") == 1 and not own.visible and not other.visible,
		"an ordinary self click leaves no ring on either player")
	_expect(not main.call("_shows_selection_ring", 1),
		"rebuilding a selected local body cannot restore a permanent ring")
	spells.begin(0, 1)
	_expect(not own.visible, "a self-only spell does not select a recipient")
	for ending: String in ["finished", "cancelled", "error", "movement", "escape"]:
		spells.begin(1, 1)
		_expect(not own.visible, "arming a spell does not automatically target the caster")
		_mouse(MOUSE_BUTTON_LEFT)
		_expect(own.visible and not other.visible and spells.active_target_cast.get("target_id") == 1,
			"choosing yourself for a target spell marks only the caster")
		spells._receive({"kind": "target_cast", "actor_id": 1, "id": 1, "phase": "channel"})
		_expect(own.visible, "self targeting lasts through the channel")
		match ending:
			"movement":
				network.emit_signal("movement_requested", Vector2i(1, 1))
			"escape":
				spells.cancel()
			"error":
				spells._receive({"kind": "error", "message": "Spell rejected"})
			_:
				spells._receive({"kind": "target_cast", "actor_id": 1, "id": 1, "phase": ending})
		_expect(not own.visible and spells.active_target_cast.is_empty(),
			"the self marker disappears immediately on " + ending)
	spells.begin(1, 1)
	main.set("picked_actor", 2)
	_mouse(MOUSE_BUTTON_LEFT)
	spells.cancel()
	_expect(other.visible and not own.visible, "a remote recipient keeps ordinary selection after casting")
	state.call("select_actor", -1)
	_expect(not other.visible, "deselecting removes the other player's ring")
	frames.clear()
	state.set("authenticated", authenticated)
	main.set("actor_nodes", {})
	for actor: ReplicatedActor3D in actors.values():
		actor.free()

func _check_camera() -> void:
	var rig: IsometricCameraController = main.get("camera_rig") as IsometricCameraController
	rig.set_focus(Vector3(8, 12, -4))
	var yaw := rig.yaw_degrees
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(40, -12)
	_mouse(MOUSE_BUTTON_RIGHT)
	main.call("_on_world_gui_input", motion)
	_expect(is_equal_approx(rig.yaw_degrees, yaw), "right drag cannot rotate")
	_mouse(MOUSE_BUTTON_MIDDLE)
	main.call("_on_world_gui_input", motion)
	_expect(not is_equal_approx(rig.yaw_degrees, yaw)
		and rig.global_position.is_equal_approx(rig.focus), "middle drag rotates without panning")
	yaw = rig.yaw_degrees
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_MIDDLE
	main.call("_input", release)
	main.call("_on_world_gui_input", motion)
	_expect(is_equal_approx(rig.yaw_degrees, yaw), "release over another window ends rotation")
	_mouse(MOUSE_BUTTON_MIDDLE)
	main.notification(MainLoop.NOTIFICATION_APPLICATION_FOCUS_OUT)
	main.call("_on_world_gui_input", motion)
	_expect(is_equal_approx(rig.yaw_degrees, yaw), "focus loss ends rotation")
	var distance := rig.distance
	_mouse(MOUSE_BUTTON_WHEEL_UP)
	_expect(rig.distance < distance and rig.global_position.is_equal_approx(rig.focus),
		"wheel scrolling zooms without moving the focus")
	var player := Node3D.new()
	(main.get("world_root") as Node3D).add_child(player)
	main.set("actor_nodes", {1: player})
	for point: Vector3 in [Vector3(16, 20, 4), Vector3(-8, 24, 12)]:
		player.global_position = point
		main.call("_update_local_actor_follow")
		_expect(rig.focus.is_equal_approx(point) and rig.global_position.is_equal_approx(point),
			"the camera follows the player's full position after camera input")

func _expect_frame(wanted: PackedByteArray, label: String) -> void:
	var frames: Array = network.get("frames") as Array
	_expect(frames.size() == 1 and frames[0] == wanted, label + " (got %s)" % str(frames))
	frames.clear()

func _expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error("FAIL: " + label)
