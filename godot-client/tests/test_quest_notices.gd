extends SceneTree
## Finishing a quest is an event: what the server's own sentences and packets
## become on the way to the "Quest complete" banner, and that the banner is
## something to glance at, never something to answer. A line of progress is
## a notice that fades by itself, not a window that stops play.

const QuestSentences := preload("res://src/state/quest_sentences.gd")
const QuestNoticesScript := preload("res://src/ui/quest_notices.gd")

var checks := 0
var failures := 0
var app: Node
var completed: Array[Dictionary] = []
var noticed: Array[Dictionary] = []

class FakeAudio:
	extends RefCounted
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
	for _index: int in count:
		await process_frame

## A chat line as the server frames it: channel byte, optional colour byte,
## UTF-8 text.
func _say(text: String, channel := 0, colour := -1) -> void:
	var payload := PackedByteArray([channel])
	if colour >= 0:
		payload.append(127 + colour)
	payload.append_array(text.to_utf8_buffer())
	app.call("_on_packet", EloriaProtocol.ServerMessage.RAW_TEXT, payload)

func _finish(quest_id: int) -> void:
	app.call("_on_packet", EloriaProtocol.ServerMessage.QUEST_FINISHED,
		PackedByteArray([quest_id & 0xff, quest_id >> 8]))

func _settle() -> void:
	await create_timer(float(app.get("QUEST_FINISH_SETTLE_SEC")) + 0.25).timeout

func _run() -> void:
	create_timer(120).timeout.connect(func() -> void: quit(99))
	_sentences()
	app = root.get_node("AppState")
	app.quest_completed.connect(func(event: Dictionary) -> void: completed.append(event))
	app.notice_requested.connect(func(notice: Dictionary) -> void: noticed.append(notice))
	await _completions()
	_progress_lines()
	await _banner()
	await _notice_strip()
	await _in_game()
	print("quest notices: %d checks; %d failures" % [checks, failures])
	print("quest notice tests: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(failures)

func _sentences() -> void:
	var story := QuestSentences.completion(
		"The Salt Road complete. Reward: 1,500 Attack experience, 250 Gold Coins, 3 Bandage; "
		+ "500 Attack experience, Bandage, the Hardy perk (Bandage placed in storage).")
	_expect(story.get("title") == "The Salt Road", "the title is what stands before 'complete. Reward:'")
	_expect(story.get("rewards") == ["2,000 Attack experience", "250 Gold Coins", "4 Bandage",
			"the Hardy perk", "Bandage placed in storage"],
		"two payments are added up, a thousands comma is not a separator, the storage note is its own line: "
		+ str(story.get("rewards")))
	_expect(QuestSentences.completion("The Long Hunt: The Bailiff complete. Reward: nothing but the thanks.").rewards
		== ["Nothing but the thanks"], "a quest that pays nothing says so")
	_expect(QuestSentences.completion("The Salt Road: 3 of 10.").is_empty()
		and QuestSentences.completion("Daily quest complete!\nReturn to Batu.").is_empty(),
		"a line of progress and a titled lesson are not completions")
	var lesson := QuestSentences.lesson(
		"Lesson complete: Read the Board. +40 Attack XP, +80 Overall XP. Saved to your permanent character.")
	_expect(lesson.get("title") == "Read the Board" and lesson.get("rewards") == ["40 Attack XP", "80 Overall XP"],
		"a lesson's line gives its title and amounts: " + str(lesson))
	_expect(QuestSentences.lesson("Nash: Lesson complete: nothing.").is_empty(),
		"somebody saying the words is not a lesson")
	_expect(QuestSentences.receipt("You received 250 gold, 30 Mortar and Pestle and 1,500 Overall XP."
			+ " Sent to your storage: 30 Mortar and Pestle.")
		== ["250 gold", "30 Mortar and Pestle", "1,500 Overall XP", "Sent to storage: 30 Mortar and Pestle"],
		"a receipt splits at its commas and its last 'and', not inside a name")
	_expect(QuestSentences.receipt("You received 250 gold and 1,500 Overall XP. You received 300 Overall XP.")
		== ["250 gold", "1,800 Overall XP"], "two receipts in one line are added together")
	_expect(QuestSentences.receipt("You received 3 pickpoints.").is_empty()
		and QuestSentences.receipt("Removed Hardy. You received 3 pickpoints.").is_empty()
		and QuestSentences.receipt("Mara: You received my letter?").is_empty(),
		"a pick point refund and a line of talk are not receipts")
	_expect(QuestSentences.contract_rewards({"xp": {"attack": 1200, "overall": 0}, "gold": 150, "marks": 2,
			"items": [{"name": "Bandage", "count": 3}, {"name": "Torch", "count": 1}]})
		== ["1,200 Attack experience", "150 Gold Coins", "3 Bandage", "Torch", "2 service marks"],
		"a contract's posted pay reads one line a part")
	_expect(QuestSentences.started_title("The Salt Road started. Walk to the cairn. About 12 minutes left.")
		== "The Salt Road" and QuestSentences.started_title("The road started badly.").is_empty(),
		"an accepted quest names itself")

## Every family of quest reaches the same signal, once.
func _completions() -> void:
	# An isle story: the finished packet, then the reward sentence on the
	# popup channel. One banner, with the rewards; no window.
	_finish(40)
	_expect(completed.is_empty(), "the packet waits a moment for the sentence that names it")
	_say("The Salt Road complete. Reward: 1,500 Attack experience, 250 Gold Coins.", 255, 6)
	_expect(completed.size() == 1 and completed[0].title == "The Salt Road"
		and completed[0].rewards == ["1,500 Attack experience", "250 Gold Coins"],
		"an isle story completes with its title and rewards: " + str(completed))
	_expect(not bool(app.popup.open), "the reward sentence no longer opens a window")
	_expect(str((app.chat_lines.back() as Dictionary).text).begins_with("The Salt Road complete."),
		"the sentence is still in the chat log")
	await _settle()
	_expect(completed.size() == 1, "the packet does not complete it a second time")
	_expect(app.quest_titles.get(40) == "The Salt Road" and app.finished_quests.has(40),
		"the quest's number has its title from then on")
	completed.clear()

	# The Long Hunt says its ending in chat, then the same two things.
	_say("The Long Hunt: The Bailiff: The Bailiff is taken.", 0, 1)
	_finish(64)
	_say("The Long Hunt: The Bailiff complete. Reward: 900 Ranging experience.", 255, 6)
	await _settle()
	_expect(completed.size() == 1 and completed[0].title == "The Long Hunt: The Bailiff",
		"a hunt completes once, under its whole title")
	completed.clear()

	# A tutorial dispatch: its lesson line comes first, the packet after.
	_say("Lesson complete: Read the Board. +40 Attack XP, +80 Overall XP.")
	_expect(completed.is_empty(), "a lesson's line alone is a step paid, not a quest finished")
	_finish(1011)
	_expect(completed.size() == 1 and completed[0].title == "Read the Board"
		and completed[0].rewards == ["40 Attack XP", "80 Overall XP"],
		"a dispatch completes with its lesson's title and amounts: " + str(completed))
	await _settle()
	_expect(completed.size() == 1, "and only once")
	completed.clear()

	# A chapter that sends only the packet: the title is the one that has
	# just left the journal, and the banner goes up without rewards.
	app.call("_on_packet", EloriaProtocol.ServerMessage.ELORIA_QUEST_JOURNAL_STATE, _journal(["Frost on the Shelves", "Kill Them All"]))
	_finish(1203)
	app.call("_on_packet", EloriaProtocol.ServerMessage.ELORIA_QUEST_JOURNAL_STATE, _journal(["Kill Them All"]))
	_expect(completed.is_empty(), "still waiting for a sentence")
	await _settle()
	_expect(completed.size() == 1 and completed[0].title == "Frost on the Shelves"
		and (completed[0].rewards as Array).is_empty(),
		"a bare finish is titled by the quest that left the journal: " + str(completed))
	completed.clear()

	# A Measure quest pays without a finished packet: its receipt is the event.
	app.campaign = {"kind": "opening", "title": "The Missing Measure: Clear the Worker"}
	_say("You received 250 gold and 1,500 Overall XP.")
	_expect(completed.size() == 1 and completed[0].title == "The Missing Measure: Clear the Worker"
		and completed[0].rewards == ["250 gold", "1,500 Overall XP"],
		"a campaign quest completes on its receipt: " + str(completed))
	await _settle()
	_expect(completed.size() == 1, "nothing follows it")
	app.campaign = {}
	completed.clear()

	# A daily contract: the server says it is claimed, then the board comes
	# back without the row. The row's own posted pay is what the banner lists.
	app.call("_store_contracts_board", _board([_contract("c1", "Daily: Reed Cutting"), _contract("c2", "Daily: Wolf Watch")]))
	_say("Contract complete! Your rewards and service marks have been recorded.")
	app.call("_store_contracts_board", _board([_contract("c2", "Daily: Wolf Watch")]))
	_expect(completed.size() == 1 and completed[0].title == "Daily: Reed Cutting"
		and completed[0].rewards == ["1,200 Harvesting experience", "150 Gold Coins", "2 service marks"],
		"a claimed contract completes with the pay it was posted with: " + str(completed))
	await _settle()
	_expect(completed.size() == 1, "once")
	completed.clear()
	# A contract given up leaves the board the same way, without the sentence.
	app.call("_store_contracts_board", _board([]))
	await _settle()
	_expect(completed.is_empty(), "an abandoned contract is not a finished one")

	# A finish nothing names still goes up, as the bare banner.
	_finish(77)
	await _settle()
	_expect(completed.size() == 1 and str(completed[0].title).is_empty(),
		"a finish with no sentence at all is still announced")
	completed.clear()

## One line of progress is a notice; a lesson and a moderator still get the
## window.
func _progress_lines() -> void:
	noticed.clear()
	app.call("close_popup")
	_say("The Salt Road: 3 of 10 wolves.", 0, 1)
	_expect(noticed.is_empty() and not bool(app.popup.open), "a count said in chat stays in chat")
	_say("The Salt Road: The wolves are thinned. Return to Mara Vell.", 255, 6)
	_expect(noticed.size() == 1 and noticed[0].text == "The Salt Road: The wolves are thinned. Return to Mara Vell."
		and not bool(app.popup.open), "one line of progress is a notice, not a window: " + str(noticed))
	_expect(str((app.chat_lines.back() as Dictionary).text).begins_with("The Salt Road: The wolves"),
		"and it is in the chat log")
	app.call("_on_packet", EloriaProtocol.ServerMessage.HERE_IS_QUEST_ID, PackedByteArray([41, 0]))
	_say("The Cairn Road started. Walk east to the cairn. About 12 minutes left.", 255, 6)
	_expect(noticed.size() == 2 and not bool(app.popup.open), "an accepted quest's first step is a notice too")
	_expect(app.quest_titles.get(41) == "The Cairn Road", "and the quest the person spoke of has its title")
	noticed.clear()
	_say("The Gate Warden\n\nWalk close and click Gate Warden Ilyon to talk.", 255, 6)
	_expect(noticed.is_empty() and bool(app.popup.open) and app.popup.title == "The Gate Warden",
		"a titled lesson of several lines is still a window")
	app.call("close_popup")
	_say("[Mod PM from Ann: please answer me]", 255, 6)
	_expect(noticed.is_empty() and bool(app.popup.open), "a moderator's message is still a window")
	app.call("close_popup")
	_say("You were warned by moderator Ann. Review rule 3.", 255, 1)
	_expect(noticed.is_empty() and bool(app.popup.open), "and so is a warning")
	app.call("close_popup")
	# A question waiting for its answer is not touched by a line of progress.
	app.popup = {"open": true, "popup_id": 4001, "title": "Halfway", "text": "Keep going?", "options": []}
	_say("The Salt Road: 4 of 10 wolves. Keep at it.", 255, 6)
	_expect(int(app.popup.popup_id) == 4001 and noticed.size() == 1 and app._pending_text_popups.is_empty(),
		"a notice neither replaces a question nor queues behind it")
	app.popup = app._empty_popup_state()
	noticed.clear()

func _journal(titles: Array) -> PackedByteArray:
	var payload := PackedByteArray([titles.size() & 0xff, titles.size() >> 8])
	for title: String in titles:
		payload.append_array(PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0, 0]))
		for text: String in [title, "Do the thing.", "Landfall"]:
			payload.append_array(text.to_utf8_buffer())
			payload.append(0)
	return payload

func _contract(id: String, title: String) -> Dictionary:
	return {"id": id, "title": title, "status": "accepted", "skill": "harvesting",
		"reward": {"xp": {"harvesting": 1200}, "gold": 150, "marks": 2, "items": []}}

func _board(rows: Array) -> Dictionary:
	return {"version": 1, "open": false, "accepted": rows, "offers": [], "marks": 4,
		"weekly": {"count": 1}, "reset_token": "2026-12-15", "tracked_id": ""}

## The banner itself, on its own: what it shows, that it takes no input, that
## it leaves by itself, and what it does when asked for less motion or
## while a fight is on.
func _banner() -> void:
	root.size = Vector2i(1280, 720)
	var notices: Control = QuestNoticesScript.new()
	var audio := FakeAudio.new()
	var calm := [false]
	notices.audio = audio
	notices.reduced_motion = func() -> bool: return calm[0]
	notices.banner_hold = 0.2
	root.add_child(notices)
	await _frames()
	_expect(not notices.banner.visible and not notices.is_processing(),
		"nothing shows and nothing runs per frame while there is nothing to say")
	app.quest_completed.emit({"title": "The Salt Road",
		"rewards": ["1,500 Attack experience", "250 Gold Coins", "3 Bandage"]})
	await _frames()
	_expect(notices.banner.visible and notices.banner_heading.text == "QUEST COMPLETE"
		and notices.banner_title.text == "The Salt Road"
		and notices.reward_lines() == PackedStringArray(["1,500 Attack experience", "250 Gold Coins", "3 Bandage"]),
		"the banner names the quest and lists its rewards one a line")
	_expect(audio.played.size() == 1 and audio.played[0][0] == "level_up",
		"it plays a sound that ships in the catalogue, through the audio director")
	var rect: Rect2 = notices.banner.get_global_rect()
	_expect(absf(rect.get_center().x - 640.0) <= 1.0 and rect.end.y < 330.0 and rect.position.y >= 8.0,
		"it sits top centre, above the middle of the screen: " + str(rect))
	_expect(not notices.banner_visit.visible, "no invitation without a story follow-up")
	app.quest_visits["The Salt Road"] = [{"who":"Hemmen"}]
	app.state_changed.emit(&"quest_visits")
	_expect(not notices.banner_visit.visible, "no invitation while the route is unavailable")
	app.rumour_link = {"enabled":true}
	app.state_changed.emit(&"rumour_link")
	_expect(notices.banner_visit.visible and notices.banner_visit.text.ends_with("Revisit Hemmen")
		and audio.played.size() == 1 and notices.reward_lines().size() == 3,
		"a late invitation is separate from pay and doesn't chime again")
	_expect(_takes_no_input(notices), "nothing in it stops the mouse or takes the focus")
	_expect(root.gui_get_focus_owner() == null, "it does not take the keyboard")
	_expect(notices.banner.scale.x < 1.0 or notices.banner.modulate.a < 1.0, "it arrives with a short scale and fade")
	_expect(not notices.is_processing(), "a tween moves it, not a per-frame script")
	await create_timer(1.6).timeout
	_expect(not notices.banner.visible, "it leaves by itself")

	# Less motion: no scale, only the fade.
	calm[0] = true
	notices.show_completion({"title": "Reed Cutting", "rewards": []})
	_expect(notices.banner.visible and is_equal_approx(notices.banner.scale.x, 1.0),
		"reduced motion drops the scale")
	_expect(not notices.banner_visit.visible, "a previous story cannot lend its invitation to another")
	_expect(notices.reward_lines().is_empty() and not notices.banner_rule.visible,
		"a quest with nothing to list shows its title alone")
	await create_timer(0.9).timeout
	_expect(not notices.banner.visible, "and it still leaves by itself")
	calm[0] = false

	# Two at once take turns; neither is lost.
	notices.show_completion({"title": "First", "rewards": ["1 A"]})
	notices.show_completion({"title": "Second", "rewards": ["2 B"]})
	_expect(notices.banner_title.text == "First", "the first of two shows first")
	await create_timer(1.2).timeout
	_expect(notices.banner.visible and notices.banner_title.text == "Second", "the second follows it")
	await create_timer(1.4).timeout
	_expect(not notices.banner.visible, "and the screen is clear again")

	# Many rewards: the list stops and says how many more.
	var many: Array[String] = []
	for index: int in 9:
		many.append("%d Thing %d" % [index + 1, index])
	app.quest_visits["A Generous Quest"] = [{"who":"Oyun Tarag"}, {"who":"Corbin Lask"}]
	notices.show_completion({"title": "A Generous Quest", "rewards": many})
	_expect(notices.banner_visit.visible and notices.banner_visit.text.ends_with("Revisit 2 people"),
		"two speakers still take only one line")
	await _frames()
	_expect(notices.reward_lines().size() == QuestSentences.REWARD_LINES
		and notices.reward_lines()[QuestSentences.REWARD_LINES - 1] == "and 5 more",
		"a long list is cut and counted: " + str(notices.reward_lines()))
	_expect(notices.banner.get_global_rect().end.y < 330.0, "and still ends above the middle")

	# In a fight the banner is the short one in the top band.
	app.combat_state["active"] = true
	app.state_changed.emit(&"combat_state")
	await _frames()
	rect = notices.banner.get_global_rect()
	_expect(not notices.banner_visit.visible, "a fight leaves invitations in the journal")
	app.quest_visits.clear()
	app.rumour_link = {}
	_expect(notices.reward_lines().size() == 1 and rect.end.y <= 120.0,
		"a fight shrinks it to the top band: " + str(rect) + " " + str(notices.reward_lines()))
	_expect(notices.reward_lines()[0].contains("1 Thing 0") and notices.reward_lines()[0].contains("+6 more"),
		"with its rewards on one line")
	notices.clear()
	notices.show_completion({"title": "Won In The Fight", "rewards": ["40 Attack XP"]})
	await _frames()
	_expect(is_equal_approx(notices.banner.scale.x, 1.0) and notices.banner.get_global_rect().end.y <= 120.0,
		"one that arrives in a fight does not scale over it")
	app.combat_state["active"] = false
	app.state_changed.emit(&"combat_state")
	notices.clear()

	# The largest interface scale leaves a 853x480 canvas in a 1280x720
	# window: no room above the character for the tall banner.
	root.content_scale_factor = 1.5
	await _frames()
	var canvas: Vector2 = notices.size
	notices.show_completion({"title": "A Quest With A Long Title That Would Wrap On A Narrow Screen",
		"rewards": ["1,500 Attack experience", "250 Gold Coins"]})
	await _frames()
	rect = notices.banner.get_global_rect()
	_expect(canvas.y < 500.0 and Rect2(Vector2.ZERO, canvas).encloses(rect) and rect.end.y <= 140.0,
		"at 150%% interface scale it fits inside and keeps to the top: %s in %s" % [rect, canvas])
	notices.clear()
	app.quest_visits["The Smallest Signature"] = [{"who":"Hemmen"}]
	app.rumour_link = {"enabled":true}
	notices.show_completion({"title":"The Smallest Signature", "rewards":[
		"400 Crafting experience", "1,200 Overall experience", "200 Gold Coins", "2 Bread"]})
	await _frames()
	_expect(notices.banner_visit.visible and notices.banner_visit.text == "Completed  ·  Revisit Hemmen"
		and notices.reward_lines().size() == 4 and notices.banner.get_global_rect().end.y < canvas.y * 0.5,
		"the short multi-line receipt keeps the visit and all four rewards")
	app.quest_visits.clear()
	app.rumour_link = {}
	notices.clear()
	# 800x600 at the same scale is 853x640: room for the tall one, inside.
	root.size = Vector2i(800, 600)
	await _frames()
	canvas = notices.size
	notices.show_completion({"title": "The Salt Road", "rewards": ["1,500 Attack experience", "250 Gold Coins"]})
	await create_timer(0.5).timeout
	rect = notices.banner.get_global_rect()
	_expect(Rect2(Vector2.ZERO, canvas).encloses(rect) and rect.end.y < canvas.y * 0.5,
		"at 800x600 and 150%% it fits inside, above the middle: %s in %s" % [rect, canvas])
	notices.clear()
	root.content_scale_factor = 1.0
	root.size = Vector2i(1280, 720)
	await _frames()

	# Something in the way at top centre (the target frame, the compass):
	# the banner steps under it rather than over it.
	notices.obstacles = func() -> Array[Rect2]: return [Rect2(540, 8, 200, 96)]
	notices.show_completion({"title": "Under The Target", "rewards": ["1 A"]})
	await _frames()
	rect = notices.banner.get_global_rect()
	_expect(rect.position.y >= 104.0 and rect.end.y < 330.0,
		"it steps below a HUD part at top centre: " + str(rect))
	notices.clear()
	# A chat window whose edge reaches under one end of it is no reason to move.
	notices.obstacles = func() -> Array[Rect2]: return [Rect2(20, 56, 490, 220)]
	notices.show_completion({"title": "Beside The Chat", "rewards": ["1 A"]})
	await _frames()
	_expect(notices.banner.get_global_rect().position.y <= 60.0,
		"a part off to one side does not push it down: " + str(notices.banner.get_global_rect()))
	notices.clear()
	_expect(not notices.banner.visible, "clearing (a logout) takes it down")

	var window := Control.new()
	root.add_child(window)
	window.position = Vector2(32, 114)
	window.size = Vector2(560, 560)
	notices.z_index = WindowStack.MODAL_Z - 20
	notices.avoid_window(window)
	notices.obstacles = func() -> Array[Rect2]: return [Rect2(1196, 0, 84, 640)]
	notices.show_notice({"text": "Achievement unlocked: First Mix"})
	notices.show_completion({"title": "Help for the Watchpost", "rewards": ["100 Potion XP"]})
	await _frames(5)
	for panel: Control in [notices.banner, notices.notices]:
		_expect(panel.get_global_rect().position.x > window.get_global_rect().end.x
			and panel.get_global_rect().end.x < 1196, "hand-in leaves dialogue and shortcuts clear")
	window.position = Vector2(183, 6)
	window.size = Vector2(690, 545)
	await _frames(5)
	for panel: Control in [notices.banner, notices.notices]:
		_expect(panel.get_global_rect().position.x > window.get_global_rect().end.x
			and panel.get_global_rect().end.x < 1196, "Training stays readable beside rewards")
	window.size.x = 1000.0
	await _frames()
	_expect(notices.z_index < WindowStack.WINDOW_Z, "a window fills the canvas and stays on top")
	window.hide()
	await _frames(5)
	_expect(notices.z_index == WindowStack.MODAL_Z - 20
		and is_equal_approx(notices.banner.get_global_rect().get_center().x, 640.0),
		"closing the window restores the normal banner position and depth")
	window.queue_free()
	notices.clear()
	notices.queue_free()
	await _frames()

## The whole client: the server's packets put the banner up, and play goes on.
func _in_game() -> void:
	root.get_node("Network").block_for_hud_preview()
	var main: Control = load("res://src/app/main.tscn").instantiate()
	root.add_child(main)
	main.set_process(false)
	app.authenticated = true
	main.get_node("LoginPanel").hide()
	main.get_node("LoginBackground").hide()
	main.game_view.show()
	for window: Control in main.window_stack._windows:
		window.hide()
	await _frames(8)
	var notices: Control = main.quest_notices
	_expect(notices != null and notices.get_parent() == main.game_view and notices.audio == main.audio_director,
		"the game view carries the banner, with the audio director behind it")
	_expect(bool(main._ring_allowed()), "(the rings are open before the quest finishes)")
	_finish(40)
	_say("The Salt Road complete. Reward: 1,500 Attack experience, 250 Gold Coins.", 255, 6)
	await _frames(4)
	_expect(notices.banner.is_visible_in_tree() and notices.banner_title.text == "The Salt Road"
		and notices.reward_lines().size() == 2, "the server's packet and sentence put the banner up")
	_expect(not main.popup_panel.visible, "and no window with an OK button")
	_expect(bool(main._ring_allowed()), "the spell wheel and the technique ring stay open under it")
	_expect(root.gui_get_focus_owner() == null or not notices.is_ancestor_of(root.gui_get_focus_owner()),
		"it holds no focus")
	var over: Vector2 = (notices.banner as Control).get_global_rect().get_center()
	var hit := _control_at(main, over)
	_expect(hit == null or not notices.is_ancestor_of(hit), "a click on it goes to what is under it")
	_expect(notices.z_index > WindowStack.WINDOW_Z and notices.z_index < WindowStack.MODAL_Z,
		"it draws over the HUD and under anything modal")
	# In a fight the combat readout takes top centre; the banner goes under it.
	app.combat_state["active"] = true
	app.state_changed.emit(&"combat_state")
	await _frames(6)
	var readout: Control = main.extension_windows.combat_panel
	_expect(readout.is_visible_in_tree()
		and not readout.get_global_rect().intersects(notices.banner.get_global_rect())
		and notices.banner.get_global_rect().end.y <= 720.0 * 0.34 + 1.0,
		"in a fight it clears the combat readout and the middle: %s under %s" % [
			notices.banner.get_global_rect(), readout.get_global_rect()])
	app.combat_state["active"] = false
	app.state_changed.emit(&"combat_state")
	await _frames(2)
	# A line of progress while the banner is up: a notice above it, and
	# still no window and no closed ring.
	_say("The Cairn Road: 2 of 5 marks read.", 255, 6)
	await _frames(4)
	_expect(notices.notice_texts().size() == 1 and not main.popup_panel.visible and bool(main._ring_allowed()),
		"a line of progress shows without a window, and the rings stay open")
	_say("The Gate Warden\n\nWalk close and click Gate Warden Ilyon to talk.", 255, 6)
	await _frames(4)
	_expect(main.popup_panel.visible and main.popup_title.text == "The Gate Warden",
		"a titled lesson still opens its window")
	app.call("close_popup")
	await _frames(2)
	app.call("_on_connection_state_changed", "disconnected")
	await _frames(2)
	_expect(not notices.banner.visible and notices.notice_texts().is_empty(), "a disconnect takes both down")
	main.queue_free()
	await _frames(2)

## The deepest visible control that would take a click at `point`.
func _control_at(node: Node, point: Vector2) -> Control:
	var children := node.get_children()
	children.reverse()
	for child: Node in children:
		if child is CanvasItem and not (child as CanvasItem).visible:
			continue
		var found := _control_at(child, point)
		if found != null:
			return found
	if node is Control and (node as Control).mouse_filter == Control.MOUSE_FILTER_STOP \
			and (node as Control).get_global_rect().has_point(point):
		return node as Control
	return null

## The strip of notices on its own.
func _notice_strip() -> void:
	root.size = Vector2i(1280, 720)
	var notices: Control = QuestNoticesScript.new()
	var audio := FakeAudio.new()
	var sent: Array[String] = []
	notices.audio = audio
	notices.sender = func(command: String) -> void: sent.append(command)
	notices.notice_hold = 0.3
	root.add_child(notices)
	await _frames()
	app.notice_requested.emit({"text": "The Salt Road: The wolves are thinned. Return to Mara Vell."})
	await _frames()
	_expect(notices.notice_texts() == PackedStringArray(["The Salt Road: The wolves are thinned. Return to Mara Vell."]),
		"a notice shows its line")
	var rect: Rect2 = notices.notices.get_global_rect()
	_expect(absf(rect.get_center().x - 640.0) <= 1.0 and rect.position.y >= 8.0 and rect.end.y <= 120.0
		and rect.size.y < 60.0, "top centre, one line high: " + str(rect))
	_expect(_takes_no_input(notices), "it stops no click and takes no focus")
	_expect(not notices.is_processing() and audio.played.is_empty(), "no per-frame script, no sound of its own")
	await create_timer(1.4).timeout
	_expect(notices.notice_texts().is_empty() and not notices.notices.visible, "it fades by itself")

	# A long line wraps inside the strip instead of running off it.
	notices.notice_hold = 30.0
	notices.show_notice({"text": "The Cairn Road started. Walk the salt road east past the drowned mill, "
		+ "cross at the second ford and read the marks cut into the cairn before the tide turns. About 12 minutes left."})
	await _frames(4)
	rect = notices.notices.get_global_rect()
	_expect(rect.size.x <= notices.NOTICE_WIDTH + 1.0 and rect.size.y > 40.0 and rect.end.y <= 720.0 * 0.34,
		"a long line wraps and stays in the top band: " + str(rect))
	# The newest goes under the others; a fourth takes the oldest's place.
	notices.show_notice({"text": "two"})
	notices.show_notice({"text": "three"})
	notices.show_notice({"text": "four"})
	await _frames()
	_expect(notices.notice_texts() == PackedStringArray(["two", "three", "four"]),
		"three at most, oldest out first: " + str(notices.notice_texts()))
	notices.show_notice({"text": "three"})
	_expect(notices.notice_texts().size() == 3, "a line said twice is shown once")
	# Under a banner the strip keeps the top and the banner sits below it.
	notices.banner_hold = 30.0
	notices.show_completion({"title": "The Salt Road", "rewards": ["250 Gold Coins"]})
	await _frames(4)
	_expect(notices.banner.get_global_rect().position.y >= notices.notices.get_global_rect().end.y,
		"the banner sits under the notices, not on them")
	notices.clear()
	await _frames()
	_expect(notices.notice_texts().is_empty() and not notices.banner.visible, "clearing takes both down")

	# A notice may carry one button (a title to wear). It is the only thing
	# that takes a click, and never the keyboard.
	# Its chime straight after the banner's is the same moment: not doubled.
	audio.played.clear()
	notices.show_notice({"text": "Achievement unlocked: Road Warden", "sound": "level_up", "pitch": 1.2})
	_expect(audio.played.is_empty(), "a chime on the heels of another is left out")
	await create_timer(notices.CHIME_GAP_MSEC / 1000.0 + 0.1).timeout
	notices.clear()
	notices.show_notice({"text": "Title earned: the Wolfsbane", "kind": "title", "sound": "level_up", "pitch": 1.2,
		"action": {"label": "Wear", "command": "#title the Wolfsbane", "done": "Wearing: the Wolfsbane"}})
	await _frames(4)
	var button := notices.notices.find_child("Action", true, false) as Button
	_expect(button != null and button.text == "Wear" and button.focus_mode == Control.FOCUS_NONE
		and button.size.y >= 32.0, "the button is there, big enough for a finger, out of the keyboard's way")
	_expect(audio.played.size() == 1 and audio.played[0][0] == "level_up", "a notice can ask for a sound")
	if button != null:
		button.pressed.emit()
		_expect(sent == ["#title the Wolfsbane"] and button.disabled
			and notices.notice_texts() == PackedStringArray(["Wearing: the Wolfsbane"]),
			"pressing it sends the command once and says so: " + str(sent))
	notices.queue_free()
	await _frames()

func _takes_no_input(node: Node) -> bool:
	if node is Control:
		var control := node as Control
		if control.is_visible_in_tree() and (control.mouse_filter != Control.MOUSE_FILTER_IGNORE
				or control.focus_mode != Control.FOCUS_NONE):
			return false
	for child: Node in node.get_children():
		if not _takes_no_input(child):
			return false
	return true
