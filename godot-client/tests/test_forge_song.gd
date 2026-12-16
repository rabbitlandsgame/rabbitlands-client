extends SceneTree
## The real tracker and journal open the same private instrument. Saved
## music can be played locally, but never submitted from the archive.

const Protocol := preload("res://src/network/protocol.gd")
const TITLE := "The Fourth Knock"
var app: Node
var checks := 0
var errors := 0
var sent: Array[String] = []


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		push_error(what)
		errors += 1


func _frames() -> void:
	for i in 8:
		await process_frame


func _actions(rows: Array) -> void:
	var packet := {"event":"quest_actions", "version":1, "rows":rows}
	app.call("_on_packet", Protocol.ServerMessage.ELORIA_LANTERN_STATE, JSON.stringify(packet).to_utf8_buffer())


func _key(code: Key) -> void:
	var press := InputEventKey.new()
	press.keycode = code
	press.pressed = true
	root.push_input(press, true)
	press.pressed = false
	root.push_input(press, true)


func _run() -> void:
	create_timer(80).timeout.connect(func() -> void: quit(99))
	root.size = Vector2i(1280,720)
	root.get_node("Network").block_for_hud_preview()
	app = root.get_node("AppState")
	var main: Control = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames()
	app.authenticated = true
	main.login_panel.hide()
	main.get_node("%GameView").show()
	var win: Control = main.extension_windows
	main.campaign_scene.reduced_motion = true
	var entry := {"title":TITLE, "objective":"Answer the nails at the forge.", "location":"Landfall Town",
		"current":0, "target":1, "ready":false}
	app.quest_journal.append(entry)
	app.state_changed.emit(&"quest_journal")
	win._tracked_quest_title = TITLE
	win._sync_tracked_quest()
	var shortcut: Button = win.tracked_quest.shortcut
	var prompt := {"title":TITLE, "emote":"cheer", "forge":{"part":"brass", "call":"2132"}}
	_actions([{"title":TITLE, "seconds":6, "forge":{"part":"listen", "call":"2132"}}])
	var panel: Control = main._forge_song
	var actor: Node = main.audio_director
	_check(not panel.visible and not shortcut.visible, "Listening is automatic and leaves the world usable.")
	var start: int = actor._next_voice
	panel._beat()
	_check(actor._next_voice != start and actor._voices[start].bus == &"RL Activity", "Use the normal gathering mixer.")
	actor.enabled = false
	start = actor._next_voice
	panel._beat()
	_check(actor._next_voice == start, "Respect mute.")
	panel.sender = func(text: String) -> Error:
		sent.append(text)
		return OK
	main.emotes_window.configure(func(text: String) -> void: sent.append(text))
	_actions([prompt])
	await _frames()
	_check(shortcut.text == "Play nails" and shortcut.is_visible_in_tree(), "Tracked shortcut at the forge.")
	shortcut.pressed.emit()
	_check(panel.visible and not panel._stage.motion and main._world_input_blocked(), "Modal and reduced motion.")
	_key(KEY_H)
	_check(panel.duet.hint and panel._places[0].text == "3" and not panel._places[3].visible,
		"Reverse order as visible numbers. Only three places on the first round.")
	_key(KEY_3)
	_key(KEY_KP_3)
	_check(panel._miss and panel.duet.entered == "3" and panel._stage.guide == 0, "Give a cue after a wrong note.")
	_key(KEY_R)
	_actions([prompt])
	_key(KEY_ESCAPE)
	_check(not panel.visible and sent.is_empty() and not main._world_input_blocked(), "No progress request on Escape.")
	win.toggle_quest_journal()
	await _frames()
	_check(win.quest_song_button.is_visible_in_tree() and win.quest_song_button.text == "Play nails",
		"Play from the journal too.")
	win.quest_song_button.pressed.emit()
	_check(panel.visible and panel.duet.entered == "3", "Resume from the previous note.")
	panel._keys[0].pressed.emit()
	_key(KEY_2)
	_check(panel.duet.verse == 1 and not panel._stage.partner, "First round complete.")
	for digit: String in "2312":
		panel._keys[int(digit)-1].pressed.emit()
	_check(panel._stage.partner and panel._finish.disabled, "Wait for a personal tune.")
	for digit: String in "1321":
		panel._keys[int(digit)-1].pressed.emit()
	_key(KEY_BACKSPACE)
	_check(panel.duet.entered == "132" and panel._finish.disabled, "Undo before sending.")
	_key(KEY_2)
	_check(sent.is_empty() and not panel._finish.disabled, "Wait for explicit finish.")
	panel._finish.pressed.emit()
	panel._finish.pressed.emit()
	_check(sent == ["#quests knock 3122312 1322"] and not panel.visible, "One deliberate submission.")
	_actions([])
	_check(not win.quest_song_button.visible and not shortcut.visible, "Remove both stale actions.")
	var note := {"step":3, "sky":"night", "place":"Landfall Town", "text":"A bird sings.",
		"song":{"part":"brass","tune":"1322"}}
	var field := {"event":"quest_notes", "version":1, "title":TITLE, "rows":[note], "fresh":false}
	app.call("_on_packet", Protocol.ServerMessage.ELORIA_LANTERN_STATE, JSON.stringify(field).to_utf8_buffer())
	win.read_field_notes(TITLE)
	await _frames()
	_check(win.quest_song_button.text == "Play tune" and win.quest_detail.get_parsed_text().contains("1   3   2   2"),
		"Written notes and replay are both available.")
	root.content_scale_factor = 1.5
	win.quest_song_button.pressed.emit()
	await _frames()
	_check(panel.visible and panel.duet.saved == "1322" and not panel._help.visible, "Open the real saved tune.")
	_check(root.get_visible_rect().encloses(panel._stage.get_global_rect())
		and panel._stage.get_global_rect().encloses(panel._again.get_global_rect()), "Short-window controls fit.")
	_key(KEY_2)
	_key(KEY_R)
	panel._finish.pressed.emit()
	_check(not panel.visible and sent.size() == 1 and win.quest_panel.visible, "Free play returns to notes, without a send.")
	root.content_scale_factor = 1.0
	win.quest_panel.hide()
	app.quest_notes.clear()
	_actions([prompt])
	shortcut.pressed.emit()
	_actions([])
	_check(not panel.visible and panel._progress == null, "Leaving the spot dismisses the instrument.")
	_actions([prompt])
	shortcut.pressed.emit()
	panel._finish.pressed.emit()
	_check(sent.back() == "cheer" and not panel.visible, "Pim can play the part by the ordinary emote path.")
	app.call("_on_connection_state_changed", "disconnected")
	main.call("_on_connection_state_changed", "disconnected")
	_check(app.forge_score.is_empty() and panel._progress == null, "Nothing carries to a new character.")
	print("Pim's forge: %d checks, %d failures." % [checks, errors])
	quit(1 if errors else 0)
