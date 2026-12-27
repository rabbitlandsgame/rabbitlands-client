extends SceneTree
## Exercise the actual game window and control boundaries. No login or map load.

const P := preload("res://src/network/protocol.gd")
const Run := preload("res://src/ui/button_run.gd")
const Trail := preload("res://src/state/button_trail.gd")
var failures := 0
var commands: Array[String] = []


func _init() -> void:
	_run.call_deferred()


func _expect(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failures += 1


func _send(state: Dictionary) -> void:
	var value := {"version":1, "event":"button_run"}
	value.merge(state)
	root.get_node("AppState").call("_on_packet", P.ServerMessage.ELORIA_LANTERN_STATE,
		JSON.stringify(value).to_utf8_buffer())


func _book() -> Dictionary:
	var pages := []
	for key: String in Trail.KEYS:
		var page := {"key":key, "title":"A little problem", "job":"The night patrol",
			"story":"No one saw it coming.", "exits":{
			"a":{"name":"Berry patch", "effect":"A red scarf.", "path":"", "ending":""},
			"b":{"name":"Brook", "effect":"A blue scarf.", "path":"", "ending":""}}}
		if key == "coat":
			page.merge({"grid":["....a",".*#*.","S...b"], "chosen":""})
		else:
			page.merge({"active":key == "T04", "reward":"Potion +200"})
		pages.append(page)
	return {"view":"open", "focus":"coat", "pages":pages}


func _click(point: Vector2) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		root.push_input(event, true)
		await process_frame


func _key(key: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.pressed = down
		root.push_input(event, true)
		await process_frame


func _command(text: String) -> Error:
	commands.append(text)
	return OK


func _run() -> void:
	create_timer(75).timeout.connect(func() -> void: quit(99))
	root.get_node("Network").block_for_hud_preview()
	var app := root.get_node("AppState")
	var main := (load("res://src/app/main.tscn") as PackedScene).instantiate() as Control
	root.add_child(main)
	await process_frame
	main.get_node("%GameView").show()
	app.set("authenticated", true)
	var link: Button = main.extension_windows.button_run_link
	_expect(not link.visible and main.get("_button_run") == null, "No empty page on an older server.")
	_send({"view":"link", "available":1, "cleared":0})
	var journal = main.extension_windows
	app.quest_archive.assign([
		{"title":"Help for the Watchpost", "location":"Landfall", "detail":"A dressing for Ilyon."},
		{"title":"Another job", "location":"Landfall", "detail":"Paid."},
		{"title":"The Last Lantern", "location":"Lantern Reach", "detail":"Home."}])
	journal._sync_quests()
	journal.quest_panel.show()
	await process_frame
	_expect(link.is_visible_in_tree() and main.get("_button_run") == null and "0/1" in link.text,
		"A newly earned puzzle is discoverable without opening it.")
	journal._on_quest_view(true)
	await process_frame
	_expect(link.is_visible_in_tree() and link.get_parent().name == "QuestViews",
		"The book is a journal destination beside Contracts.")
	_expect(journal.quest_panel.get_global_rect().encloses(link.get_global_rect()), "The link fits the journal.")
	_expect("puzzle" in link.text and not journal.quest_track_button.visible,
		"Identify the optional puzzle and leave no disabled Track action beside it.")
	journal.quest_list.select(1)
	journal._on_quest_selected(1)
	_expect(link.visible and link.get_parent() == journal.quest_active_button.get_parent(),
		"The book stays separate from unrelated story actions.")
	journal.quest_list.select(2)
	journal._on_quest_selected(2)
	_expect(link.visible, "The original opening also keeps its book.")
	_send({"view":"link", "available":0, "cleared":0})
	_expect(not link.visible, "An unavailable book disappears even on an open page.")
	_send({"view":"link", "available":1, "cleared":0})
	_expect(link.visible, "A delayed unlock also reaches an open page.")
	journal._on_quest_view(false)
	_expect(link.visible and journal.quest_active_button.button_pressed,
		"The optional activity does not change the active page.")
	journal._on_quest_view(true)
	await process_frame
	var guide := {"version":1, "active":true, "title":"Carry on"}
	app.set("lantern_tutorial", guide.duplicate())
	var book := _book()
	_send(book)
	var run := main.get("_button_run") as Run
	if run == null:
		push_error("Missing run.")
		quit(1)
		return
	run.sender = _command
	await process_frame
	_expect(run.is_visible_in_tree() and main._world_input_blocked() and not main.extension_windows.quest_panel.visible,
		"A deliberate request opens the fold-out over the game.")
	_expect(not main._keyboard_camera_allowed() and app.lantern_tutorial == guide,
		"The arrows belong to Button. No replacement guide is pinned.")
	run.reduced_motion = func() -> bool: return true
	await _key(KEY_2)
	_expect(run.current == 1 and run.trail == null and run._job.text == "Ask Nash", "Unopened trail identifies a job.")
	await _click(run._job.get_global_rect().get_center())
	_expect(not run.visible and commands == ["#tutorial button job T02"], "Only request a preview.")
	_send(book)
	await _key(KEY_4)
	_expect(run.current == 3 and run._job.text == "Track job", "Open work can be resumed.")
	await _key(KEY_1)
	run.hint()
	_expect(run.board.marked >= 0 and run.trail.moves.is_empty(), "Hint highlights without moving.")
	await _click(run.board.get_global_transform() * run.board.point(5))
	await _key(KEY_RIGHT)
	_expect(run.trail.found == 1 and run.trail.moves == "ur", "A click and an arrow reach the first button.")
	await _key(KEY_5)
	await _key(KEY_1)
	_expect(run.trail.moves == "ur", "Changing pages keeps this trail.")
	await _key(KEY_BACKSPACE)
	_expect(run.trail.found == 0, "Backspace rewinds.")
	await _key(KEY_R)
	_expect(run.trail.moves.is_empty() and commands.size() == 1, "No network traffic for hints or mistakes.")
	for direction in "ururrdru":
		run._move(direction)
	_expect(commands.back() == "#tutorial button coat ururrdru" and run._undo.disabled, "Submit a single complete trail.")
	_send({"view":"error", "message":"Try again."})
	_expect(run.trail.moves == "ururrdr" and not run._undo.disabled, "A rejected exit is retryable.")
	await _key(KEY_UP)
	book.view = "saved"
	book.pages[0].chosen = "a"
	book.pages[0].exits.a.path = "ururrdru"
	book.pages[0].exits.a.ending = "In uniform."
	_send(book)
	_send({"view":"link", "available":1, "cleared":1})
	_expect(run._voice.text == "In uniform." and run.board.scarf == "a", "Show the saved story and ribbon.")
	_expect(run._next.visible and not run._letter.visible, "Point to the next job without spoiling the letter.")
	await _key(KEY_N)
	_expect(run.current == 1 and run._job.visible, "Next opens a job preview when no other trail is open.")
	await _key(KEY_1)
	run.restart()
	for direction in "urdrruur":
		run._move(direction)
	_send(book)
	_expect(run.trail.moves == "urdrruur", "The last hop lands on this path, even with a different route on file.")
	run.undo()
	run._move("r")
	await _key(KEY_ESCAPE)
	_send(book)
	_expect(not run.visible and not main._world_input_blocked(), "An old acknowledgement cannot reopen the story.")
	book.view = "open"
	_send(book)
	_expect(run.trail.exit_id() == "a", "Reopen on the saved trail.")
	app.set("combat_state", {"active":true})
	app.state_changed.emit(&"combat_state")
	_expect(not run.visible, "A fight always returns control.")
	app.set("combat_state", {})
	var full := book.duplicate(true)
	full.pages[0].exits.b.path = "ururrdrd"
	full.pages[0].exits.b.ending = "A ribbon."
	for i in range(1, 5):
		full.pages[i] = full.pages[0].duplicate(true)
		full.pages[i].key = Trail.KEYS[i]
	_send({"view":"link", "available":5, "cleared":5})
	_send(full)
	_expect(run._letter.visible and run._next.text == "Letter", "Ten exits unlock a letter.")
	await _key(KEY_N)
	_expect(run._afterword.visible and run.trail == null and not run._job.visible, "Read without a job or a move.")
	await _key(KEY_N)
	_expect(not run._afterword.visible and run.trail.exit_id() == "a", "Back returns to the chosen trail.")
	await _key(KEY_2)
	run.undo()
	_send({"view":"link", "available":4, "cleared":4})
	_expect(not run.visible and run.pages.is_empty() and run._drafts.is_empty(), "A targeted reset drops the stale page.")
	_send(book)
	app.call("_on_connection_state_changed", "disconnected")
	main.call("_on_connection_state_changed", "disconnected")
	_expect(app.button_run.is_empty() and app.button_run_link.is_empty() and run.pages.is_empty()
			and not run.visible and not link.visible, "No page survives a change of player.")
	main.queue_free()
	await process_frame
	print("Button's Run: ", failures, " failures")
	quit(failures)
