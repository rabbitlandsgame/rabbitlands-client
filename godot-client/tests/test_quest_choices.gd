extends SceneTree
## Skill notes belong to a single NPC question. Answer ids and the exit stay put.
const Protocol := preload("res://src/network/protocol.gd")
const Style := preload("res://src/ui/oldcraft_dialogue_style.gd")
const MSG := Protocol.ServerMessage
var app: Node
var checks := 0
var failures := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func _settle() -> void:
	for frame in 12:
		await process_frame


func _click(button: Button, double: bool) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = button.get_global_rect().get_center()
		event.global_position = event.position
		event.button_index = MOUSE_BUTTON_LEFT
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		event.pressed = down
		event.double_click = down and double
		root.push_input(event, true)


func _wire(rows: Array, locked: Array = [], who := 71) -> PackedByteArray:
	return JSON.stringify({"event":"quest_choices", "version":1, "quest_id":145,
		"actor_id":who, "rows":rows, "locked":locked}).to_utf8_buffer()


func _open(rows: Array) -> void:
	var options := []
	for row: Dictionary in rows:
		options.append({"actor_id":71, "label":"A reply with a little more to say.", "response_id":row.id})
	options.append({"actor_id":71, "label":"I need to think about it.", "response_id":900})
	app.npc_dialogue = {"open":true, "name":"Ostrid Hollin", "text":"The book asks for a name.",
		"quest":true, "quest_id":145, "options":options}
	app.state_changed.emit(&"npc_dialogue")


func _run() -> void:
	create_timer(90).timeout.connect(func() -> void: quit(99))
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
	var button := main.get_node("%CompareQuestSkills") as Button
	var goals := main.get_node("%DialogueTraining") as Label
	var choices := main.get_node("%DialogueOptions") as VBoxContainer
	var scroll := main.get_node("%DialogueOptionsScroll") as ScrollContainer
	var one := {"id":2360, "xp":{"magic":400}}
	var two := {"id":2361, "xp":{}}
	var three := {"id":2363, "xp":{"attack":1500, "defense":1500, "harvesting":2000}}
	var rows := [one, two, three]
	var locked := [[{"skill":"harvesting", "level":2, "need":1}]]
	for invalid: Array in [[], [one, one], [null], [one.merged({"id":0}, true)],
			[one.merged({"xp":{"overall":1}}, true)], [one.merged({"xp":{"magic":-1}}, true)],
			[one.merged({"xp":{"magic":1.5}}, true)]]:
		_check(Protocol.decode_lantern(_wire(invalid)).type == "invalid", "Reject an invalid choice row.")
	for invalid: Array in [[[]], [{}], [[null]], [[{"skill":"quest", "level":1, "need":1}]]]:
		_check(Protocol.decode_lantern(_wire(rows, invalid)).type == "invalid", "Reject an invalid skill gate.")
	_open(rows)
	await _settle()
	_check(not button.visible and not goals.visible, "Plain server questions are unchanged.")
	app.call("_on_packet", MSG.ELORIA_LANTERN_STATE, _wire(rows, locked, 72))
	app.call("_on_packet", MSG.ELORIA_LANTERN_STATE, _wire([one, three, two], locked))
	_check(not button.visible, "Another speaker or different answers cannot decorate this question.")
	app.call("_on_packet", MSG.ELORIA_LANTERN_STATE, _wire(rows, locked))
	await _settle()
	_check(button.is_visible_in_tree() and not goals.visible and button.text.contains("1 locked"),
		"Extra training is discoverable without revealing the reply.")
	var reply := choices.get_child(2) as Button
	var original := reply.text
	var action := Callable(main, "_on_dialogue_option").bind(71, 2363)
	_check(reply.pressed.is_connected(action), "An omitted answer leaves the other ids in place.")
	button.button_pressed = true
	await _settle()
	_check(goals.is_visible_in_tree() and goals.text.contains("Harvesting 2 (1 XP away)"), "The exact gap is visible.")
	_check(choices.get_child(0).get_node("Training").text == "+400 Magic XP" and
		choices.get_child(1).get_node("Training").text == "No additional skill XP", "Zero and nonzero awards.")
	var note := reply.get_node("Training") as Label
	_check(note.text.contains("+1,500 Attack XP") and note.text.contains("+2,000 Harvesting XP"),
		"Multiple awards share a line with grouped numbers.")
	_check(note.mouse_filter == Control.MOUSE_FILTER_IGNORE and reply.get_global_rect().encloses(note.get_global_rect()),
		"The preview stays inside the original hit target.")
	_check(choices.get_child_count() == 4 and not choices.get_child(3).has_node("Training")
		and reply.text == original and reply.pressed.is_connected(action), "Same reply, same wiring, same exit.")
	_check(scroll.size.y >= choices.get_combined_minimum_size().y, "A short speech leaves room for the replies.")
	button.button_pressed = false
	await _settle()
	_check(not note.visible and not goals.visible and reply.text == original, "Fold the comparison away without choosing.")
	button.button_pressed = true
	root.size = Vector2i(800, 480)
	await _settle()
	Style.layout(main)
	await _settle()
	_check(choices.get_combined_minimum_size().y > scroll.size.y and scroll.get_v_scroll_bar().visible,
		"A short window retains scroll access to every choice.")
	scroll.scroll_vertical = 40
	var previous_scroll := scroll.scroll_vertical
	app.state_changed.emit(&"quest_titles")
	_check(previous_scroll > 0 and scroll.scroll_vertical == previous_scroll and choices.get_child(2) == reply
		and button.button_pressed, "Keep focus, comparison and scroll through unrelated journal updates.")
	net.outgoing.clear()
	reply.pressed.emit()
	reply.pressed.emit()
	_check(net.outgoing == [Protocol.npc_response(71, 2363)] and reply.disabled,
		"Repeated activation while waiting sends just one reply.")
	app.call("_on_packet", MSG.NPC_TEXT, "New question.".to_utf8_buffer())
	main._on_dialogue_option(71, 2363)
	_check(net.outgoing.size() == 1 and choices.get_child_count() == 0 and app.npc_dialogue.options.is_empty(),
		"Never reuse an answer from the previous question while waiting for the new list.")
	await _settle()
	_check(not button.visible and not goals.visible and not app.npc_dialogue.has("comparison"),
		"The next line forgets the previous comparison.")
	_open(rows)
	app.call("_on_packet", MSG.ELORIA_LANTERN_STATE, _wire(rows, locked))
	_check(scroll.scroll_vertical == 0 and not choices.get_child(2).disabled, "The new choices start at the top and are immediately usable.")
	_check(not button.button_pressed, "The next choice starts folded.")
	await _settle()
	net.outgoing.clear()
	_click(choices.get_child(0), true)
	_check(net.outgoing.is_empty(), "A second click cannot answer the next question.")
	_click(choices.get_child(0), false)
	_check(net.outgoing == [Protocol.npc_response(71, 2360)], "A deliberate click can immediately answer it.")
	app.close_dialogue()
	app.call("_on_packet", MSG.ELORIA_LANTERN_STATE, _wire(rows, locked))
	_check(not app.npc_dialogue.has("comparison") and not button.visible, "A delayed comparison cannot reopen a conversation.")
	var page := {"version":1, "event":"skill_training", "mode":"open", "skills":{}}
	for key in Protocol.TRAINING_SKILLS:
		page.skills[key] = {"project":"", "tip":"Practice " + key}
	app.call("_on_packet", MSG.ELORIA_LANTERN_STATE, JSON.stringify(page).to_utf8_buffer())
	var lessons := main.get_node("%DialogueLessons") as HBoxContainer
	_open([one,two])
	var gates := [locked[0],[{"skill":"alchemy", "level":2, "need":120}]]
	app.call("_on_packet", MSG.ELORIA_LANTERN_STATE, _wire([one,two], gates))
	await _settle()
	_check(not lessons.visible and not main.stats_panel.visible, "No training action before comparison.")
	button.button_pressed = true
	await _settle()
	_check(lessons.is_visible_in_tree() and lessons.get_child_count() == 2
		and lessons.get_child(0).text == "Harvesting 2 (1 XP away)"
		and lessons.get_child(1).text == "Alchemy 2 (120 XP away)", "An optional lesson for each missing skill.")
	_check(lessons.get_global_rect().encloses(lessons.get_child(1).get_global_rect())
		and not lessons.get_global_rect().intersects(scroll.get_global_rect()), "Small windows reserve room for the links.")
	var alchemy := lessons.get_child(1) as Button
	var old := app.npc_dialogue.comparison as Dictionary
	alchemy.pressed.emit()
	await _settle()
	_check(main._training.is_visible_in_tree() and main._training.selected == "alchemy"
		and not app.npc_dialogue.open and not lessons.visible, "Training opens on the chosen skill without a reply.")
	main.stats_panel.hide()
	_open([one,two])
	app.call("_on_packet", MSG.ELORIA_LANTERN_STATE, _wire([one,two], gates))
	main._study_before_choice("harvesting", old)
	await _settle()
	_check(app.npc_dialogue.open and not main.stats_panel.visible and not button.button_pressed,
		"A stale lesson cannot close another question, even with the same speaker and options.")
	button.button_pressed = true
	await _settle()
	lessons.get_child(0).pressed.emit()
	await _settle()
	_check(main._training.selected == "harvesting" and main._training.is_visible_in_tree(),
		"Opening the first lesson works independently of the previous selection.")
	# Large type in a desktop window. The player can back out after seeing
	# both lessons without scrolling past blank space under the question.
	main.stats_panel.hide()
	root.size = Vector2i(1280, 720)
	main._on_ui_scale_changed(1.5)
	await _settle()
	_open([one, two])
	app.npc_dialogue.text = ("The book asks for a name and a calling. Both should be things she can grow into. "
		+ "What shall I put down? She is listening, by the way. She has been sitting on my pen since you came in.")
	app.call("_on_packet", MSG.ELORIA_LANTERN_STATE, _wire([one,two], gates))
	await _settle()
	button.button_pressed = true
	await _settle()
	var speech := main.get_node("%DialogueText") as RichTextLabel
	_check(lessons.is_visible_in_tree() and speech.size.y >= speech.get_content_height()
		and scroll.get_global_rect().encloses(choices.get_child(2).get_global_rect()),
		"the full three-line question and the exit fit at 150%% with two lessons")
	var name_packet := "Ressa".to_utf8_buffer()
	name_packet.resize(20)
	app.call("_on_packet", MSG.SEND_NPC_INFO, name_packet)
	_check(app.npc_dialogue.name == "Ressa" and app.npc_dialogue.text.is_empty()
		and app.npc_dialogue.options.is_empty() and not main.dialogue_panel.visible,
		"A new speaker never inherits another NPC's words or choices.")
	print("Quest comparisons: %d checks, %d failures." % [checks, failures])
	quit(1 if failures else 0)
