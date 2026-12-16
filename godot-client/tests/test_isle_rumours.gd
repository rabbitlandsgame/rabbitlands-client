extends SceneTree
## The journal chooses a rumour locally. Only the actual server can mark a giver.
const Protocol := preload("res://src/network/protocol.gd")
const TITLE := "Equipment, Canine"
var commands: Array[String] = []
var app: Node
var main: Control
var failures := 0
var checks := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func _wait() -> void:
	for frame in 12:
		await process_frame


func _click(button: Control) -> void:
	var point := button.get_global_rect().get_center()
	var move := InputEventMouseMotion.new()
	move.position = point
	move.global_position = point
	root.push_input(move, true)
	await process_frame
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		root.push_input(event, true)
		await process_frame
	await _wait()


func _wire(data: Dictionary) -> PackedByteArray:
	return JSON.stringify({"event":"isle_rumours", "version":1}.merged(data)).to_utf8_buffer()


func _send(data: Dictionary) -> void:
	app.call("_on_packet", Protocol.ServerMessage.ELORIA_LANTERN_STATE, _wire(data))


func _request(command: String) -> Error:
	commands.append(command)
	return OK


func _run() -> void:
	create_timer(80).timeout.connect(func() -> void: quit(99))
	var dog := {"id":43, "who":"Marta Quell", "place":"Stagheath", "title":TITLE, "far":2,
		"summary":"The dog has left his [b]post[/b].", "tags":["clues", "hunt", "timed", "choice"]}
	var bread := {"id":40, "who":"Envoy Tolui Odhan", "place":"Landfall Town", "title":"Bread Still Warm",
		"trade":"Harvesting 10 gives you an extra answer.",
		"far":1, "summary":"A crofter three islands away may be able to help.", "tags":["harvest", "timed", "choice"]}
	var link := {"view":"link", "enabled":true, "marked":0, "who":"", "via":""}
	var marked := {"view":"link", "enabled":true, "marked":43, "who":"Marta Quell", "via":"Road to Twinbrook"}
	var chunk := {"view":"cards", "offset":0, "rows":[bread], "more":true, "later":""}
	var last := {"view":"cards", "offset":1, "rows":[dog], "more":false, "later":""}
	for row: Variant in [null, {}, dog.merged({"id":0},true), dog.merged({"far":1.2},true),
			dog.merged({"tags":["watch","watch"]},true), dog.merged({"tags":["answer"]},true),
			dog.merged({"trade":[]}, true), dog.merged({"trade":"a".repeat(181)}, true),
			dog.merged({"who":null},true), dog.merged({"title":"a".repeat(81)},true)]:
		_check(Protocol.decode_lantern(_wire(chunk.merged({"rows":[row]},true))).get("error") == "isle_rumours",
			"Refuse a malformed card.")
	for packet: Dictionary in [chunk.merged({"offset":-1}, true), last.merged({"more":1},true),
			chunk.merged({"rows":[]},true), link.merged({"marked":43},true),
			marked.merged({"enabled":false},true), marked.merged({"who":""},true)]:
		_check(Protocol.decode_lantern(_wire(packet)).get("error") == "isle_rumours", "Refuse invalid route or page.")
	for xp: Variant in [null, [], {"overall":[0,1]}, {"attack":[0,0]}, {"magic":[9,8]},
			{"potion":[4]}, {"ranging":[0,1,2]}, {"engineering":[-1,4294967296]}, {"summoning":["1",2]}]:
		var bad := chunk.merged({"rows":[dog.merged({"xp":xp})]}, true)
		_check(Protocol.decode_lantern(_wire(bad)).get("error") == "isle_rumours", "Refuse invalid awards.")
	root.size = Vector2i(1280,720)
	root.get_node("Network").block_for_hud_preview()
	app = root.get_node("AppState")
	main = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _wait()
	app.authenticated = true
	main.login_panel.hide()
	main.get_node("%GameView").show()
	var win: Control = main.extension_windows
	var deck: Control = win.rumours
	deck.sender = _request
	win.toggle_quest_journal()
	await _wait()
	_check(not win.rumour_button.visible and not deck.visible, "No empty feature on an older server.")
	_send(link)
	await _wait()
	await _click(win.rumour_button)
	_check(deck.is_visible_in_tree() and commands == ["#quests rumours"], "A deliberate open asks once.")
	_send(chunk)
	_check(not deck.action.visible, "A partial list cannot be marked.")
	_send(last)
	await _wait()
	_check(deck._choices.size() == 2 and deck.giver.text == bread.who and deck.distance.text == "One crossing away",
		"Nearby giver first in the order received.")
	await _click(deck.surprise)
	_check(deck.giver.text == dog.who and deck.page.get_parsed_text().contains(dog.summary),
		"A different local suggestion, with literal story text.")

	deck.filter.select(6)
	deck.filter.item_selected.emit(6)
	await _wait()
	_check(deck._choices.size() == 1 and deck.giver.text == bread.who and deck.page.get_parsed_text().contains(bread.trade),
		"Skill choices highlights stories with trade answers and tells the level.")
	deck.filter.select(4)
	deck.filter.item_selected.emit(4)
	await _wait()
	_check(deck._choices.size() == 1 and deck.giver.text == bread.who and deck.surprise.disabled,
		"No hunting excludes a story that may ask for it.")
	deck.filter.select(1)
	deck.filter.item_selected.emit(1)
	await _wait()
	_check(deck._choices.size() == 1 and deck.giver.text == dog.who and commands.size() == 1,
		"Only discoveries remain and cycling needs no further commands.")
	await _click(deck.action)
	_check(commands.back() == "#quests rumours 43" and deck.action.disabled and not deck.clear.visible,
		"Marking sends only the selected story id and waits for the real route.")
	_send(marked)
	await _wait()
	_check(deck.action.text == "View map" and deck.clear.visible and deck.instruction.text == marked.via
		and deck.instruction.size.x > 100 and deck.instruction.size.y > 18, "The next crossing is readable.")
	app.npc_dialogue["name"] = dog.who
	_check(app.marked_rumour_reply({"label":"Is there work? (%s)" % TITLE})
		and not app.marked_rumour_reply({"label":"Is there work? (Bread Still Warm)"}),
		"Only the marked offer earns the map star.")
	root.content_scale_factor = 1.5
	await _wait()
	_check(root.get_visible_rect().encloses(win.quest_panel.get_global_rect())
		and win.quest_panel.get_global_rect().encloses(deck.action.get_global_rect())
		and deck.page.size.y >= 82, "At 150% the story scrolls and the route controls stay inside the window.")
	var compact: String = deck.page.get_parsed_text()
	_check(compact.find(dog.summary) > 0 and compact.find(dog.summary) < compact.find("Clues"),
		"The hook comes before labels in a short window.")
	_check(win.quest_detail.get_parsed_text().contains(marked.via), "The marked crossing survives a return to Active.")
	root.content_scale_factor = 1.0
	await _wait()
	await _click(deck.clear)
	_check(commands.back() == "#quests rumours clear", "Only the rumour is cleared.")
	_send(link)
	await _wait()
	await _click(deck.action)
	_send({"view":"message", "text":"This offer has changed."})
	_check(not deck.action.disabled and deck.instruction.text == "This offer has changed.",
		"A refused request is visible and leaves controls usable.")
	win.quest_panel.hide()
	_check(not deck.visible and not deck._rows and not app.quest_journal and not win._tracked_quest_title,
		"No quest or tracking change on close.")
	win.toggle_quest_journal()
	await _wait()
	_check(win.quest_detail.get_parsed_text().contains("Open Rumours to find") and not win.quest_detail.text.contains(marked.via),
		"Clearing the rumour restores discovery guidance.")
	_check(win._isle_invitation.is_visible_in_tree() and not win.quest_list.visible and win._draw_rumour.visible,
		"Empty journal offers a direct way to find a story.")
	await _click(win._draw_rumour)
	_send(last)
	_check(deck.page.text.contains("missing") and not deck.action.visible, "A missing chunk cannot show stale choices.")
	await _click(win.rumour_button)
	await _click(win.rumour_button)
	_send({"view":"cards", "offset":0, "rows":[], "more":false, "later":"Finish a chapter first."})
	_check(deck.page.text.contains("Finish a chapter first.") and not deck.action.visible, "Locked hints stay readable.")
	await _click(win.rumour_button)
	app.quest_journal.append({"title":"The Unsigned Line", "location":"Landfall", "objective":"Visit the register.",
		"current":0, "target":0, "ready":false})
	app.state_changed.emit(&"quest_journal")
	await _wait()
	_check(win.quest_list.is_visible_in_tree() and not win._isle_invitation.visible and win.quest_track_button.visible,
		"Taking a story restores the ordinary list.")
	await _click(win.rumour_button)
	_send(chunk)
	win.quest_panel.hide()
	_send(last)
	_check(not deck.visible and not deck._rows and not win.quest_panel.visible, "A late page never reopens the journal.")
	app.quest_archive.append({"title":bread.title, "location":"Landfall", "detail":"The seal was [b]broken[/b]."})
	app.state_changed.emit(&"quest_archive")
	win.toggle_quest_journal()
	await _wait()
	await _click(win.quest_done_button)
	_check(win.quest_track_button.disabled, "An older archive has no invitation.")
	var one := {"id":40, "actor":30254, "title":bread.title, "who":"Oyun Tarag", "place":"Hearthcroft",
		"ask":"Is that the [b]letter[/b]?"}
	var two := {"id":40, "actor":30282, "title":bread.title, "who":"Corbin Lask", "place":"Landfall Town",
		"ask":"How is the bread?"}
	var overflow := []
	for i in 65:
		overflow.append(one.merged({"actor":i+1},true))
	for rows: Variant in [null, overflow, [null], [one, one], [one.merged({"id":-1},true)],
			[one.merged({"actor":"30254"},true)], [one.merged({"ask":"a".repeat(161)},true)]]:
		_check(Protocol.decode_lantern(_wire({"view":"visits", "rows":rows})).get("error") == "isle_rumours",
			"Reject an invalid or repeated invitation.")
	var visits := {"view":"visits", "rows":[one,two]}
	_send(visits)
	await _wait()
	_check(win.quest_track_button.text == "Revisit (2)" and win.quest_list.get_item_text(0).contains("Revisit"),
		"Late invitations update the completed journal.")
	var earlier := commands.size()
	await _click(win.quest_track_button)
	_check(deck.visiting and not deck.filter.visible and not deck.surprise.visible and deck.giver.text == one.who
		and deck.page.get_parsed_text().contains(one.ask) and deck.page.get_parsed_text().contains("[b]broken[/b]")
		and commands.size() == earlier, "The selected ending and a question are readable locally as plain text.")
	await _click(deck.action)
	_check(commands.back() == "#quests rumours visit 40 30254", "Ask to mark a single speaker.")
	_send({"view":"link", "marked":40, "enabled":true, "who":one.who, "via":one.who})
	await _wait()
	_check(deck.action.text == "View map" and deck.clear.visible, "An accepted visit opens the map.")
	var ask := {"actor_id":one.actor, "label":one.ask, "response_id":2020}
	app.npc_dialogue = {"name":one.who, "open":true, "text":"Hello", "options":[two, ask]}
	main._sync_dialogue()
	var marked_button := main.dialogue_options.get_child(1) as Button
	_check(marked_button.text == MapMarker3D.RUMOUR_SYMBOL + "  " + one.ask
		and (marked_button.get_theme_stylebox("normal") as StyleBoxFlat).border_color == MapMarker3D.RUMOUR_COLOUR
		and not app.marked_rumour_reply(ask.merged({"actor_id":two.actor},true))
		and not app.marked_rumour_reply(ask.merged({"label":"Other question"},true)),
		"Speaker, story and question match before drawing the star.")
	_send(link)
	_check(not main.dialogue_options.get_child(1).text.begins_with(MapMarker3D.RUMOUR_SYMBOL),
		"Clear removes the star from an open conversation.")
	app.close_dialogue()
	_send({"view":"link", "marked":40, "enabled":true, "who":one.who, "via":one.who})
	await _click(deck.next)
	_check(deck.action.text == "Mark visit" and deck.giver.text == two.who and deck.instruction.text.contains(one.who),
		"A second person from the same story has a different route.")
	await _click(deck.action)
	_send({"view":"link", "marked":40, "enabled":true, "who":two.who, "via":two.who})
	await _wait()
	root.content_scale_factor = 1.5
	await _wait()
	_check(root.get_visible_rect().encloses(win.quest_panel.get_global_rect())
		and win.quest_panel.get_global_rect().encloses(deck.action.get_global_rect()) and deck.page.size.y >= 82,
		"Visiting controls fit a short page.")
	root.content_scale_factor = 1.0
	await _wait()
	await _click(win.rumour_button)
	_check(not deck.visible and win.quest_track_button.text == "Revisit (2)", "Back returns to Completed.")
	await _click(win.quest_track_button)
	_check(deck.visiting and deck.giver.text == two.who and deck.action.text == "View map",
		"Reopening finds the marked person first.")
	_send({"view":"visits", "rows":[]})
	await _wait()
	_check(not deck.visible and win.quest_track_button.disabled, "Changed availability removes a stale invitation.")
	_send(visits)
	await _click(win.rumour_button)
	_check(not deck.visiting and deck.filter.visible and deck.surprise.visible,
		"Regular rumours keep their own controls after a visit.")
	_send(link.merged({"awards":true}))
	var skills := {}
	for key: String in Protocol.TRAINING_SKILLS:
		skills[key] = [0, 400]
	skills.erase("engineering")
	var all_xp := dog.merged({"xp":skills})
	var forge := {"id":146, "who":"Pim", "place":"Landfall Town", "title":"The Fourth Knock",
		"far":1, "summary":"Three nails.", "tags":["watch","music"], "xp":{"engineering":[150,450],"summoning":[150,450]}}
	var page := {"view":"cards", "offset":0, "more":false, "later":"", "rows":[all_xp, forge]}
	_send(page)
	await _wait()
	win.find_skill_story("engineering")
	_send(page)
	await _wait()
	_check(deck._skill() == "engineering" and deck.giver.text == "Pim" and deck._choices.size() == 1
		and deck.page.get_parsed_text().contains("150–450 Engineering XP")
		and deck.page.get_parsed_text().contains("Music"), "A specific skill finds a matching story and its range.")
	var previous := commands.size()
	root.content_scale_factor = 1.5
	await _wait()
	await _click(deck.filter)
	_check(deck._skill() == "engineering" and deck.filter.get_popup().visible,
		"Opening a long popup over its own button never selects the item under the mouse.")
	deck.filter.get_popup().hide()
	for i in deck.filter.item_count:
		if deck.filter.get_item_metadata(i) == "magic":
			deck.filter.select(i)
			deck.filter.item_selected.emit(i)
			break
	await _wait()
	_check(deck._skill() == "magic" and deck._choices.size() == 1 and deck.page.get_parsed_text().contains("up to 400 Magic XP")
		and commands.size() == previous, "Filter locally and distinguish possible XP from guaranteed awards.")
	deck.filter.select(0)
	deck.filter.item_selected.emit(0)
	await _wait()
	_check(deck._choices.size() == 2 and not deck.page.get_parsed_text().contains(" XP"),
		"Browsing for a story keeps the hook and the activities in focus.")
	root.content_scale_factor = 1.0
	_send(marked)
	app.call("_on_connection_state_changed", "disconnected")
	_check(app.rumour_link.is_empty() and app.quest_visits.is_empty() and not win.rumour_button.visible and not deck.visible,
		"A new character cannot inherit a lead.")
	print("Isle rumours: %d checks, %d failures." % [checks, failures])
	quit(1 if failures else 0)
