extends SceneTree
## Field signs arrive on the ordinary quest journal, not as modal prompts.
const Protocol := preload("res://src/network/protocol.gd")
const Presets := preload("res://src/ui/hud_presets.gd")
const TITLE := "Equipment, Canine"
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


func _wire(rows: Array, fresh := true) -> PackedByteArray:
	return JSON.stringify({"event":"quest_notes", "version":1, "title":TITLE,
		"rows":rows, "fresh":fresh}).to_utf8_buffer()


func _send(rows: Array, fresh := true) -> void:
	app.call("_on_packet", Protocol.ServerMessage.ELORIA_LANTERN_STATE, _wire(rows, fresh))


func _run() -> void:
	create_timer(80).timeout.connect(func() -> void: quit(99))
	var day := {"step":1, "text":"Sage lies flat beneath the brambles.", "sky":"day", "place":"Stagheath"}
	var night := {"step":2, "text":"A tuft of [b]brindle[/b] in the thorns.", "sky":"night", "place":"The thicket"}
	for invalid: Array in [[], [day, day], [night, day], [null], [day.merged({"sky":"fog"}, true)],
			[day.merged({"text":""}, true)], [day.merged({"step":1.2}, true)]]:
		_check(Protocol.decode_lantern(_wire(invalid)).get("error", "") == "quest_notes", "Reject a malformed page.")
	_check(Protocol.decode_lantern(_wire([], false)).type == "quest_notes", "An empty restore removes a page.")
	var fresh := Presets.preset(Presets.DEFAULT_PRESET)
	_check(fresh.parts.objectives.enabled, "New profiles see their tracked objective.")
	fresh.parts.objectives.enabled = false
	_check(not Presets.normalise(fresh).parts.objectives.enabled, "Respect a saved hidden tracker.")
	root.size = Vector2i(1280, 720)
	root.get_node("Network").block_for_hud_preview()
	app = root.get_node("AppState")
	main = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _wait()
	app.authenticated = true
	main.login_panel.hide()
	main.get_node("%GameView").show()
	var win: Control = main.extension_windows
	var feed: Control = main.quest_notices
	feed.notice_hold = 60.0
	var first := {"title":"Another errand", "objective":"Talk to the guard.",
		"location":"Landfall", "current":0, "target":1, "ready":false}
	var second := {"title":TITLE, "objective":"Find the brambles.\nUnder a minute left.",
		"location":"Stagheath", "current":0, "target":0, "ready":false}
	app.quest_journal.append(first)
	app.quest_journal.append(second)
	app.quest_clocks[TITLE] = Time.get_ticks_msec() + 45000
	app.state_changed.emit(&"quest_journal")

	await _wait()
	win.quest_list.select(1)
	win._on_quest_selected(1)
	if win._tracked_quest_title != TITLE:
		win._on_quest_track_pressed()
	await _wait()
	_check(win.tracked_quest.is_visible_in_tree(), "Classic keeps the pinned quest on screen.")
	_check(not win.quest_notes_button.visible, "No empty notes page.")
	_send([day], false)
	await _wait()
	_check(win.quest_notes_button.visible and feed.notice_texts().is_empty(), "Restoring a find is silent.")
	win.quest_list.select(0)
	win._on_quest_selected(0)
	_check(not win.quest_notes_button.visible, "Notes belong to one story.")
	_send([day, night])
	await _wait()
	_check(not app.popup.get("open", false) and not win.quest_panel.visible, "A find does not interrupt play.")
	var line: Control = feed._live_notices().back().get_node("Line")
	_check(line._night and line._words.text == night.text and line._read.is_visible_in_tree(),
		"The new clue comes with the right sky and a way to read it.")
	_check(not win.tracked_quest.get_global_rect().intersects(line.get_global_rect()), "The clue clears the tracker.")
	root.content_scale_factor = 1.5
	await _wait()
	_check(line._read.is_visible_in_tree() and not win.tracked_quest.get_global_rect().intersects(line.get_global_rect()),
		"At 150% the clue still clears the tracker and has a Read button.")
	root.content_scale_factor = 1.0
	await _wait()
	win._on_tracked_quest_instructions(true)
	_check(win.tracked_quest_text.text.contains(night.text) and not win.tracked_quest_text.text.contains("Under a minute")
		and win.tracked_quest.secondary.text.contains(" left"), "The latest clue and only one clock are on the tracker.")
	win._on_tracked_quest_instructions(false)
	app.combat_state = {"active":true}
	app.state_changed.emit(&"combat_state")
	await _wait()
	_check(not line._read.visible and not line._words.visible and line._heading.text.contains("saved"),
		"Combat folds a find away without losing it.")
	app.combat_state = {}
	app.state_changed.emit(&"combat_state")
	await create_timer(0.5).timeout
	await _click(line._read)
	_check(win.quest_panel.visible and win._reading_notes == TITLE and win._tracked_quest_title == TITLE
		and not win.quest_list.visible and win.quest_detail.size.y > 230, "Read goes to a full page for the right quest.")
	var page: String = win.quest_detail.get_parsed_text()
	_check(page.contains(night.text) and page.find(night.text) < page.find(day.text) and page.contains("The thicket  ·  Night"),
		"The latest clue leads on an active trail with literal brackets.")
	_check(feed.notice_texts().is_empty(), "Reading retires the notice.")
	app.call("_show_popup_line", TITLE + " started. Look beside the light.")
	app.call("_show_popup_line", TITLE + ": 100 Overall experience. Next: Read the trail.")
	await _wait()
	_check(feed.notice_texts().size() == 1 and feed.notice_texts()[0].contains("Read the trail"),
		"The latest objective replaces its own start text.")
	app.call("_show_popup_line", "Another errand: Count the parcels.")
	feed.show_completion({"title":TITLE, "rewards":["2 Bread", "400 Magic XP", "1,200 Overall XP"]})
	await _wait()
	_check(feed.notice_texts() == PackedStringArray(["Another errand: Count the parcels."]),
		"Finishing retires just this story's old progress.")
	_check(not feed.banner.get_global_rect().intersects(win.quest_panel.get_global_rect())
		and not feed.banner.get_global_rect().intersects(win.tracked_quest.get_global_rect()),
		"Rewards leave the open journal and the tracker readable.")
	feed.clear()
	win.quest_notes_button.pressed.emit()
	_check(win.quest_list.visible and win.quest_detail.text.contains("Find the brambles."), "Back to the same objective.")
	win.quest_notes_button.pressed.emit()
	win.quest_active_button.pressed.emit()
	_check(win.quest_list.visible and win._reading_notes.is_empty(), "The active tab also returns to the list.")
	win.quest_panel.hide()
	app.quest_archive.append({"title":TITLE, "location":"Stagheath", "detail":"The dog is home."})
	app.quest_journal.remove_at(1)
	app.state_changed.emit(&"quest_journal")
	app.state_changed.emit(&"quest_archive")
	win.read_field_notes(TITLE)
	await _wait()
	page = win.quest_detail.get_parsed_text()
	_check(win._quest_showing_archive and page.contains(day.text) and page.find(day.text) < page.find(night.text)
		and win.quest_notes_button.text == "Chronicle", "A finished story reads in order.")
	win.quest_panel.hide()
	_check(win._reading_notes.is_empty() and win.quest_list.visible, "Closing leaves the list ready for next time.")
	_send([day])
	win.read_field_notes(TITLE)
	_send([], false)
	await _wait()
	_check(not app.quest_notes.has(TITLE) and feed.notice_texts().is_empty() and win._reading_notes.is_empty()
		and not win.quest_notes_button.visible and win.quest_detail.text.contains("The dog is home."),
		"A reset erases the read page and notice.")
	_send([day])
	app.call("_on_connection_state_changed", "disconnected")
	await _wait()
	_check(app.quest_notes.is_empty() and feed.notice_texts().is_empty(), "Finds never cross characters.")
	print("Field notes: %d checks, %d failures." % [checks, failures])
	quit(1 if failures else 0)
