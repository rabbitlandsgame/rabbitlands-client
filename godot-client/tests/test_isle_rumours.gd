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
	_send(marked)
	app.call("_on_connection_state_changed", "disconnected")
	_check(app.rumour_link.is_empty() and not win.rumour_button.visible and not deck.visible,
		"A new character cannot inherit a lead.")
	print("Isle rumours: %d checks, %d failures." % [checks, failures])
	quit(1 if failures else 0)
