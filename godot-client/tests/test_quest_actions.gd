extends SceneTree
## A gesture belongs to this character at this spot and always takes a click.
const Protocol := preload("res://src/network/protocol.gd")
const TITLE := "The Smallest Signature"
var app: Node
var performed: Array[String] = []
var checks := 0
var failures := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func _settle() -> void:
	for frame in 12:
		await process_frame


func _wire(rows: Array) -> PackedByteArray:
	return JSON.stringify({"event":"quest_actions", "version":1, "rows":rows}).to_utf8_buffer()


func _send(rows: Array) -> void:
	app.call("_on_packet", Protocol.ServerMessage.ELORIA_LANTERN_STATE, _wire(rows))


func _run() -> void:
	create_timer(80).timeout.connect(func() -> void: quit(99))
	var gesture := {"title":TITLE, "emote":"greet"}
	var watch := {"title":TITLE, "seconds":6}
	for invalid: Array in [[null], [gesture, gesture], [{"emote":"dance"}], [{"title":""}],
			[{"title":TITLE, "seconds":121}], [{"title":TITLE, "seconds":-1}],
			[{"title":TITLE, "seconds":1.5}], [{"title":TITLE, "emote":"#quests"}],
			[{"title":TITLE, "emote":"wave"}], [gesture.merged(watch)]]:
		_check(Protocol.decode_lantern(_wire(invalid)).get("error", "") == "quest_actions",
			"Refuse a malformed or ambiguous action.")
	root.size = Vector2i(1280, 720)
	var net: Node = root.get_node("Network")
	net.set_script(load("res://tests/fixtures/minimap_drag_network_probe.gd"))
	net.block_for_hud_preview()
	app = root.get_node("AppState")
	var main: Control = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _settle()
	app.authenticated = true
	main.login_panel.hide()
	main.get_node("%GameView").show()
	main.emotes_window.configure(func(wire: String) -> void: performed.append(wire))
	var win: Control = main.extension_windows
	var card: Control = win.tracked_quest
	var button: Button = card.shortcut
	var entry := {"title":TITLE, "objective":"Greet Pip by the beacon.",
		"location":"Landfall", "current":0, "target":1, "ready":false}
	app.quest_journal.append(entry)
	app.state_changed.emit(&"quest_journal")
	win._tracked_quest_title = TITLE
	win._sync_tracked_quest()
	await _settle()
	_check(card.is_visible_in_tree() and not button.visible, "Walking there offers no remote action.")
	# A rumour never substitutes for the gold marker. A different story's
	# speaker can be standing on the same tile without owning this action.
	var asked: Array[int] = []
	main._quest_walk.talk = func(id: int) -> Error:
		asked.append(id)
		return OK
	app.rumour_link = {"enabled":true}
	app.local_actor_id = 4
	app.current_map = "landfall"
	app.actors[4] = {"kind":1,"x":134,"y":194}
	app.actors[99] = {"kind":2,"name":"Ostrid Hollin","x":136,"y":195}
	var mark := {"marker_id":560, "map_id":"landfall","label":TITLE,"x":136,"y":195,"actor_id":99}
	app.map_markers[561] = mark.duplicate()
	app.map_markers[560] = mark.merged({"label":"Other quest"},true)
	win._sync_tracked_quest()
	_check(not button.visible, "Never answer another story or a rumour.")
	app.map_markers[560] = mark
	win._sync_tracked_quest()
	await _settle()
	_check(button.text == "Talk to Ostrid" and button.is_visible_in_tree(), "A nearby reporter can be asked.")
	button.button_down.emit()
	button.pressed.emit()
	_check(asked == [99], "Open just the marked conversation.")
	button.button_down.emit()
	app.map_markers.erase(560)
	button.pressed.emit()
	_check(asked == [99], "A removed marker cannot finish a click.")
	app.map_markers[560] = mark
	app.actors[4].x = 124
	win._sync_tracked_quest()
	_check(button.text == "Walk to Ostrid", "Give a short approach a separate label.")
	app.actors[4].x = 95
	win._sync_tracked_quest()
	_check(button.text == "Walk there" and card.map_button.visible, "One walk or the map for a longer approach.")
	net.outgoing.clear()
	button.button_down.emit()
	app.map_markers[560] = mark.merged({"x":137},true)
	button.pressed.emit()
	_check(net.outgoing.is_empty(), "A different leg under a held pointer takes no action.")
	app.map_markers[560] = mark
	button.button_down.emit()
	net.magic_pending = {"spell_id":4}
	net.magic_scope = "location"
	button.pressed.emit()
	_check(net.outgoing.is_empty() and not net.magic_pending.is_empty(), "Do not aim a spell through a travel button.")
	net.magic_pending = {}
	net.magic_scope = ""
	button.button_down.emit()
	button.pressed.emit()
	_check(net.outgoing == [Protocol.move_to(136,195,false)] and main._map_walk_target.get("tile") == Vector2i(136,195)
		and not main.full_map.visible and not main._quest_walk.is_processing() and asked == [99],
		"A long walk sets the map target with no queued talk or reply.")
	net.outgoing.clear()
	app.map_markers[560] = {"x":103,"y":198,"marker_id":560,"label":"Road to Reedfall — " + TITLE,"map_id":"landfall"}
	win._sync_tracked_quest()
	button.button_down.emit()
	button.pressed.emit()
	_check(net.outgoing == [Protocol.move_to(103,198,false)], "A crossing walks only to the road on this map.")
	net.outgoing.clear()
	var door := MapObject3D.new()
	door.object_id = 59001
	door.kind = Protocol.MAP_OBJECT_INTERACTIVE
	door.server_tile = Vector2i(98,194)
	door.building_door = true
	main.world_root.add_child(door)
	main.map_object_nodes[59001] = door
	app.map_objects[59001] = {"kind":door.kind,"x":98,"y":194}
	app.map_markers[560] = {"x":98,"y":194,"marker_id":560,"label":TITLE,"map_id":"landfall"}
	win._sync_tracked_quest()
	_check(button.text == "Go inside", "Use a single building on the story marker.")
	button.button_down.emit()
	app.map_objects[59002] = {"kind":door.kind,"x":98,"y":194}
	button.pressed.emit()
	_check(net.outgoing.is_empty(), "Do not pick between two objects on the same tile.")
	app.map_objects.erase(59002)
	button.button_down.emit()
	button.pressed.emit()
	_check(net.outgoing == [Protocol.use_map_object(59001)], "One click uses the chosen building without submitting any answers.")
	door.building_door = false
	door.building_exit = true
	app.map_markers[560].label = "Leave this building for " + TITLE
	win._sync_tracked_quest()
	_check(button.text == "Go outside", "Leave the same way when directed to a different shop.")
	app.map_objects.clear()
	main.map_object_nodes.erase(59001)
	door.queue_free()
	app.map_markers[560] = mark
	app.actors[4].x = 134
	_send([gesture])
	_check(button.text == "Greet", "The story action takes precedence over a marked person.")
	_send([watch])
	_check(not button.visible, "Don't cover a watch with a travel action.")
	app.map_markers.clear()
	_send([])
	_check(not button.visible, "No automatic clue when the trail becomes a riddle.")
	var other := {"title":"The Second Party", "emote":"cheer"}
	_send([other])
	_check(not button.visible, "An untracked story cannot change this card.")
	_send([gesture, other])
	await _settle()
	_check(button.is_visible_in_tree() and button.text == "Greet" and performed.is_empty(),
		"The tracker offers the right emote and waits for a click.")
	_check(card.get_global_rect().encloses(button.get_global_rect()), "Button fits the card.")
	button.pressed.emit()
	button.pressed.emit()
	_check(performed == ["greet"] and not main.emotes_window.is_open(), "One emote with the normal cooldown.")
	_send([])
	button.pressed.emit()
	_check(not button.visible and app.quest_gestures.is_empty() and performed == ["greet"],
		"Leaving removes the action.")
	_send([{"title":TITLE, "emote":"dance"}])
	win._on_tracked_quest_compact(true)
	await _settle()
	_check(not button.is_visible_in_tree() and card.heading.text.contains("Dance"), "Ribbon mentions the gesture.")
	win._on_tracked_quest_compact(false)
	_check(button.text == "Dance" and button.is_visible_in_tree(), "Expand to perform.")
	_send([watch])
	_check(not button.visible and card.secondary.text.contains("Keep watch · 0:06"),
		"The watch replaces the action.")
	app.quest_watches[TITLE] = Time.get_ticks_msec() + 2400
	win._tick_quest_clock()
	_check(card.secondary.text.contains("0:03"), "Count down using local elapsed time.")
	win._on_tracked_quest_compact(true)
	app.quest_watches[TITLE] = Time.get_ticks_msec() + 900
	win._tick_quest_clock()
	_check(card.heading.text.contains("0:01"), "The ribbon counts down too.")
	app.quest_watches[TITLE] = Time.get_ticks_msec() - 1
	win._tick_quest_clock()
	_check(card.heading.text == "Stay here…" and not app.quest_journal[0].ready,
		"The alarm alone can bank a watch.")
	_send([])
	_check(not card.heading.text.contains("Stay here") and win._quest_clock_timer.is_stopped(),
		"Leaving a watch restores ordinary instructions.")
	win._on_tracked_quest_compact(false)
	var another := {"title":"Page Forty", "objective":"Find a page.", "location":"Pinebrow",
		"current":1, "target":4, "ready":false}
	app.quest_journal.push_front(another)
	app.quest_journal[1].merge({"current":3, "target":3, "ready":true, "location":"Landfall Town"}, true)
	app.map_markers[560] = mark
	app.state_changed.emit(&"quest_journal")
	await _settle()
	_check(card.counter.get_line_count() == 1 and card.secondary.text.contains("Ready to turn in")
		and not card.counter.get_global_rect().intersects(button.get_global_rect()),
		"Keep the ready count readable alongside a location and a live shortcut.")
	card.objective_button.pressed.emit()
	_check(card.details.is_visible_in_tree(), "Open the full directions from the objective.")
	card.objective_button.pressed.emit()
	_check(not card.details.is_visible_in_tree(), "Click the objective again to close them.")
	win.toggle_quest_journal()
	_check(win.quest_list.is_selected(1) and win.quest_list.get_item_text(1).contains("tracked")
		and win.quest_list.get_item_text(1).contains("ready"), "Start on the tracked page with its turn-in status.")
	win._on_quest_view(true)
	card.journal_button.pressed.emit()
	_check(win.quest_panel.visible and not win._quest_showing_archive and win.quest_list.is_selected(1)
		and win._quest_page_title == TITLE, "The title goes directly from the archive to this quest.")
	win.quest_list.select(0)
	win.quest_list.item_selected.emit(0)
	app.state_changed.emit(&"quest_journal")
	_check(win.quest_list.is_selected(0) and win._quest_page_title == another.title
		and win._tracked_quest_title == TITLE, "Progress does not interrupt browsing or change tracking.")
	win.quest_list.item_activated.emit(0)
	win.quest_list.item_activated.emit(0)
	_check(win._tracked_quest_title == another.title and win.quest_track_button.text == "Untrack"
		and not win.quest_list.get_item_text(1).contains("tracked"), "Activate twice without untracking.")
	card.hide_requested.emit()
	_check(not card.visible and win.quest_list.get_item_text(0).contains("hidden"), "A hidden card stays listed.")
	win.quest_list.item_activated.emit(0)
	_check(card.visible and win._tracked_quest_title == another.title, "Activate a hidden quest to restore its card.")
	win.quest_panel.hide()
	_send([watch, other])
	app.call("_on_connection_state_changed", "disconnected")
	_check(app.quest_gestures.is_empty() and app.quest_watches.is_empty(), "Prompts never cross characters.")
	print("Quest actions: %d checks, %d failures." % [checks, failures])
	quit(1 if failures else 0)
