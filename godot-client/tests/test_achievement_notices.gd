extends SceneTree
## Levels and achievements are felt: the level-up sound on a level, a notice
## when the catalogue flips an entry to done (with a button that wears the
## title it carries), and the server's overhead announcement decoded so the
## people standing near an earner see it over their head.
const QuestNoticesScript := preload("res://src/ui/quest_notices.gd")

var failures := 0
var checks := 0
var app: Node
var noticed: Array[Dictionary] = []
var overtexts: Array = []

class FakeAudio extends RefCounted:
	var played: Array = []
	func play(sound: String, pitch := 1.0, gain := 1.0) -> bool:
		played.append([sound, pitch, gain])
		return true

func _init() -> void:
	_run.call_deferred()

func _expect(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error("FAIL: " + label)

func _frames(count := 3) -> void:
	for index in count:
		await process_frame

func _u16(value: int) -> PackedByteArray:
	return PackedByteArray([value & 0xff, (value >> 8) & 0xff])

func _u32(value: int) -> PackedByteArray:
	return PackedByteArray([value & 0xff, (value >> 8) & 0xff, (value >> 16) & 0xff, (value >> 24) & 0xff])

func _z(text: String) -> PackedByteArray:
	var bytes := text.to_utf8_buffer()
	bytes.append(0)
	return bytes

## The catalogue packet (219): the worn title, a count, then per entry
## progress, threshold, done and five strings.
func _catalogue(worn: String, rows: Array) -> PackedByteArray:
	var payload := _z(worn)
	payload.append_array(_u16(rows.size()))
	for row: Array in rows:
		payload.append_array(_u32(int(row[2])))
		payload.append_array(_u32(int(row[3])))
		payload.append(1 if bool(row[4]) else 0)
		for text: String in [str(row[0]), str(row[1]), "Combat", "Do the thing.", str(row[5])]:
			payload.append_array(_z(text))
	return payload

func _overtext(actor_id: int, text: String, colour := -1) -> PackedByteArray:
	var payload := _u16(actor_id)
	if colour >= 0:
		payload.append(127 + colour)
	payload.append_array(_z(text))
	return payload

func _run() -> void:
	create_timer(150).timeout.connect(func() -> void:
		push_error("FAIL: achievement notices timed out")
		quit(99))
	root.size = Vector2i(1280, 720)
	var network := root.get_node("Network")
	var recorder := GDScript.new()
	recorder.source_code = 'extends "res://src/network/network_client.gd"\nvar sent_frames:Array=[]\nfunc send_frame(frame:PackedByteArray,_sensitive:=false)->Error:\n\tsent_frames.append(frame)\n\treturn OK\n'
	_expect(recorder.reload() == OK, "the transport recorder compiles")
	network.set_script(recorder)
	network.block_for_hud_preview()
	app = root.get_node("AppState")
	app.notice_requested.connect(func(notice: Dictionary) -> void: noticed.append(notice))
	app.actor_overtext.connect(func(actor_id: int, text: String, colour: int) -> void:
		overtexts.append([actor_id, text, colour]))
	_decoder()
	_catalogue_news()
	await _in_game()
	print("achievement notices: %d checks; %d failures" % [checks, failures])
	print("achievement notice tests: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(failures)

## Message 58, by hand: `0a 00`, an optional colour byte, the text, a NUL.
func _decoder() -> void:
	_expect(int(EloriaProtocol.ServerMessage.NPC_SAY_OVERTEXT) == 58, "the overhead line is message 58")
	var coloured: Dictionary = EloriaProtocol.decode_server(58,
		PackedByteArray([0x0a, 0x00, 0x83, 0x57, 0x6f, 0x6c, 0x66, 0x73, 0x62, 0x61, 0x6e, 0x65, 0x00]))
	_expect(coloured.get("type") == "actor_overtext" and coloured.actor_id == 10
		and coloured.text == "Wolfsbane" and coloured.colour == 4, "actor, colour and text are read: " + str(coloured))
	var plain: Dictionary = EloriaProtocol.decode_server(58, _overtext(513, "Rare Ém"))
	_expect(plain.get("type") == "actor_overtext" and plain.actor_id == 513 and plain.text == "Rare Ém"
		and plain.colour == 0, "no colour byte is no colour, and UTF-8 survives: " + str(plain))
	var trailing: Dictionary = EloriaProtocol.decode_server(58,
		PackedByteArray([0x0a, 0x00, 0x48, 0x69, 0x00, 0x7a, 0x7a]))
	_expect(trailing.get("text") == "Hi", "the text ends at its NUL: " + str(trailing))
	_expect(EloriaProtocol.decode_server(58, PackedByteArray([0x0a, 0x00])).get("type") == "invalid"
		and EloriaProtocol.decode_server(58, PackedByteArray()).get("type") == "invalid",
		"a packet too short for an actor and a byte of text is refused")
	app.call("_on_packet", 58, _overtext(10, "Wolfsbane", 4))
	_expect(overtexts == [[10, "Wolfsbane", 4]], "the state passes it on: " + str(overtexts))
	app.call("_on_packet", 58, _overtext(10, "", 4))
	_expect(overtexts.size() == 1, "an empty line is not shown")

## What the catalogue says is news only when an entry flips to done.
func _catalogue_news() -> void:
	noticed.clear()
	var before := [["first_blood", "First Blood", 1, 1, true, ""],
		["wolf_100", "Wolfsbane", 99, 100, false, "the Wolfsbane"],
		["walker", "Far Walker", 3, 50, false, ""]]
	app.call("_on_packet", 219, _catalogue("", before))
	_expect(noticed.is_empty() and (app.achievements_catalog.entries as Array).size() == 3,
		"the catalogue a login brings is where things stand, not news")
	var counted := before.duplicate(true)
	counted[2][2] = 4
	app.call("_on_packet", 219, _catalogue("", counted))
	_expect(noticed.is_empty(), "progress alone says nothing")
	var earned := counted.duplicate(true)
	earned[1][2] = 100
	earned[1][4] = true
	app.call("_on_packet", 219, _catalogue("", earned))
	_expect(noticed.size() == 2 and noticed[0].text == "Achievement unlocked: Wolfsbane"
		and noticed[0].get("sound") == "level_up" and not noticed[0].has("action"),
		"an entry that flips to done is said, with a sound: " + str(noticed))
	var title: Dictionary = noticed[1] if noticed.size() > 1 else {}
	var action: Dictionary = title.get("action", {})
	_expect(title.get("text") == "Title earned: the Wolfsbane" and action.get("command") == "#title the Wolfsbane"
		and action.get("label") == "Wear", "its title can be worn from the notice: " + str(title))
	noticed.clear()
	app.call("_on_packet", 219, _catalogue("the Wolfsbane", earned))
	_expect(noticed.is_empty(), "the catalogue sent back after #title is not news")
	# Two at once, one of them untitled; an entry never listed before is a
	# catalogue that grew, not something just done.
	var both := earned.duplicate(true)
	both[2][2] = 50
	both[2][4] = true
	both.append(["new_row", "Brand New", 1, 1, true, "the New"])
	app.call("_on_packet", 219, _catalogue("the Wolfsbane", both))
	_expect(noticed.size() == 1 and noticed[0].text == "Achievement unlocked: Far Walker",
		"an untitled one is one notice; a row never seen before is none: " + str(noticed))
	# A title already worn needs no button.
	noticed.clear()
	app.call("_on_packet", 219, _catalogue("the Keeper", [["keeper", "Keeper", 0, 1, false, "the Keeper"]]))
	app.call("_on_packet", 219, _catalogue("the Keeper", [["keeper", "Keeper", 1, 1, true, "the Keeper"]]))
	_expect(noticed.size() == 2 and not (noticed[1] as Dictionary).has("action"),
		"a title already worn is told without a button: " + str(noticed))
	# A new login starts over: its first catalogue is silent again.
	noticed.clear()
	app.call("_on_connection_state_changed", "disconnected")
	_expect((app.achievements_catalog.entries as Array).is_empty(), "a disconnect forgets the catalogue")
	app.call("_on_packet", 219, _catalogue("", earned))
	_expect(noticed.is_empty(), "and the next login's first catalogue is not news")
	app.call("_on_connection_state_changed", "disconnected")
	noticed.clear()

## In the game: the notice with its button, the level-up sound, the bubble.
func _in_game() -> void:
	var main: Control = load("res://src/app/main.tscn").instantiate()
	root.add_child(main)
	await _frames(8)
	main.set_process(false)
	main.get_node("LoginPanel").hide()
	main.get_node("LoginBackground").hide()
	main.game_view.show()
	await _frames(2)
	var notices: Control = main.quest_notices
	var audio := FakeAudio.new()
	notices.audio = audio
	notices.notice_hold = 30.0
	var network := root.get_node("Network")
	(network.get("sent_frames") as Array).clear()

	var rows := [["wolf_100", "Wolfsbane", 99, 100, false, "the Wolfsbane"]]
	app.call("_on_packet", 219, _catalogue("", rows))
	rows[0][2] = 100
	rows[0][4] = true
	app.call("_on_packet", 219, _catalogue("", rows))
	await _frames(4)
	_expect(notices.notice_texts() == PackedStringArray(["Achievement unlocked: Wolfsbane", "Title earned: the Wolfsbane"]),
		"both notices are on screen: " + str(notices.notice_texts()))
	_expect(audio.played.size() == 1 and audio.played[0][0] == "level_up" and float(audio.played[0][1]) > 1.0,
		"with one chime, pitched above the level-up: " + str(audio.played))
	_expect(not main.popup_panel.visible and bool(main._ring_allowed()), "no window opens and the rings stay open")
	var button := notices.notices.find_child("Action", true, false) as Button
	_expect(button != null and button.text == "Wear" and button.get_global_rect().size.y >= 32.0,
		"the title's notice has its button")
	if button != null:
		# A real click on it, through the viewport like a mouse or a finger.
		var at := button.get_global_rect().get_center()
		var motion := InputEventMouseMotion.new()
		motion.position = at
		root.push_input(motion, true)
		for pressed: bool in [true, false]:
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.position = at
			click.pressed = pressed
			root.push_input(click, true)
		await _frames(3)
		var frames: Array = network.get("sent_frames")
		var wanted := EloriaProtocol.chat("#title the Wolfsbane")
		_expect(frames.size() == 1 and frames[0] == wanted,
			"pressing it sends the title picker's own command, once: " + str(frames.size()))
		_expect(notices.notice_texts()[1] == "Wearing: the Wolfsbane", "and the notice says so")

	# A level: the sound that shipped unused, once for a burst of two skills.
	notices.clear()
	await create_timer(0.8).timeout
	audio.played.clear()
	app.stats = {"attack_base": 11, "overall_base": 30, "attack_exp": 100}
	main._on_floating_feedback_requested({"kind": "experience", "skill": "attack", "amount": 40})
	await _frames(3)
	_expect(audio.played.is_empty(), "experience alone is silent")
	main._on_floating_feedback_requested({"kind": "level", "skill": "attack", "level": 12})
	main._on_floating_feedback_requested({"kind": "level", "skill": "overall", "level": 31})
	await _frames(3)
	_expect(audio.played.size() == 1 and audio.played[0][0] == "level_up" and is_equal_approx(float(audio.played[0][1]), 1.0),
		"a level is heard, once for the burst: " + str(audio.played))
	# The state raises that feedback from the server's own partial stats.
	var raised: Array[Dictionary] = []
	app.floating_feedback_requested.connect(func(feedback: Dictionary) -> void: raised.append(feedback))
	app.call("_emit_stat_feedback", "attack_base", 12, 13)
	_expect(raised.size() == 1 and raised[0].get("kind") == "level", "a base level that rises is that feedback")
	# A quest that pays a level and an achievement is one chime, not three.
	await create_timer(0.8).timeout
	audio.played.clear()
	notices.show_completion({"title": "The Salt Road", "rewards": ["1,500 Attack experience"]})
	main._on_floating_feedback_requested({"kind": "level", "skill": "attack", "level": 14})
	notices.show_notice({"text": "Achievement unlocked: Road Warden", "sound": "level_up", "pitch": 1.19})
	await _frames(4)
	_expect(audio.played.size() == 1, "things that land together chime once: " + str(audio.played))
	notices.clear()

	# The overhead line reaches the actor it names, whatever the chat-bubble
	# option says, and one for somebody not on screen is dropped quietly.
	var bystander := ReplicatedActor3D.new()
	main.actor_nodes[10] = bystander
	root.add_child(bystander)
	await _frames(2)
	_expect(not bool(main._banner_option("speech_bubbles")), "chat bubbles are off by default")
	app.call("_on_packet", 58, _overtext(10, "Wolfsbane", 4))
	app.call("_on_packet", 58, _overtext(77, "Nobody Here", 4))
	await _frames(2)
	var bubble := bystander.get_node_or_null("SpeechBubble") as Label3D
	_expect(bubble != null and bubble.visible and bubble.text == "Wolfsbane",
		"the earner's achievement is over their head")
	_expect(bubble != null and bubble.modulate.is_equal_approx(EloriaProtocol.EL_TEXT_COLOURS[4]),
		"in the colour the server asked for")
	var previous_id: int = app.local_actor_id
	app.local_actor_id = 10
	var pair: Array[Dictionary] = [{"name": "Wolfsbane"}, {"name": "Far Walker"}]
	app.call("_tell_achievements", pair)
	await _frames(2)
	_expect(notices.notice_texts() == PackedStringArray(["Unlocked  ·  Wolfsbane  ·  Far Walker"])
		and bubble != null and not bubble.visible, "two local unlocks fit in one row, with no duplicate overhead")
	app.call("_on_packet", 58, _overtext(10, "Far Walker", 4))
	_expect(bubble != null and not bubble.visible, "a later duplicate is also suppressed")
	app.call("_on_packet", 58, _overtext(10, "Rare mix", 4))
	_expect(bubble != null and bubble.visible and bubble.text == "Rare mix", "other announcements stay")
	bystander.show_speech_bubble("Wolfsbane", 3000)
	app.call("_tell_achievements", pair)
	_expect(bubble != null and bubble.visible and notices.notice_texts().size() == 1,
		"a matching chat message stays and a repeated catalogue adds no new rows")
	app.local_actor_id = previous_id
	app.call("_on_packet", 58, _overtext(10, "Far Walker", 4))
	_expect(bubble != null and bubble.visible and bubble.text == "Far Walker", "nearby earners stay visible")
	main.actor_nodes.erase(10)
	bystander.queue_free()
	main.queue_free()
	await _frames(3)
