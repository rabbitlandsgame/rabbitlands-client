extends SceneTree
## A level is news even when a quest missive is covering the character.

const QuestNotices := preload("res://src/ui/quest_notices.gd")
const POST := {"title": "Help for the Watchpost", "kind": "lesson",
	"rewards": ["325 Overall XP", "75 Harvesting XP", "100 Potion XP"]}
const BIRD := {"title": "The Fourth Knock", "kind": "quest", "rewards": [
	"150 Summoning experience", "450 Engineering experience", "1,400 Overall experience", "160 Gold Coins"]}

var checks := 0
var failures := 0
var ui: QuestNotices

func _init() -> void:
	_run.call_deferred()

func _check(value: bool, description: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error("FAIL: " + description)

func _float_gain(feedback: Dictionary) -> Label:
	var label := Label.new()
	root.add_child(label)
	ui.track_gain(label, feedback)
	return label

func _xp(skill: String, amount: int, bonus := false) -> Label:
	return _float_gain({"kind": "experience", "skill": skill, "amount": amount, "bonus": bonus})

func _level(skill: String, number: int) -> Label:
	return _float_gain({"kind": "level", "skill": skill, "level": number})

func _run() -> void:
	root.size = Vector2i(1280, 720)
	var app := root.get_node("AppState")
	ui = QuestNotices.new()
	root.add_child(ui)
	await process_frame
	await process_frame
	var practice := _xp("harvesting", 9)
	var drink := _xp("potion", 5)
	var other := _level("alchemy", 1)
	var bonus := _xp("overall", 150, true)
	var sage := _xp("harvesting", 75, true)
	var brew := _xp("potion", 100, true)
	var overall := _level("overall", 3)
	var gather := _level("harvesting", 1)
	var mix := _level("potion", 1)
	_check(mix.visible and bonus.visible, "gameplay gains appear immediately")
	ui.show_completion(POST)
	_check(not POST.has("arrived"), "the shared completion signal remains untouched")
	_check(ui.reward_lines() == PackedStringArray(["325 Overall XP    ↑ Level 3",
		"75 Harvesting XP    ↑ Level 1", "100 Potion XP    ↑ Level 1"]),
		"the three actual levels fit into the three existing rows")
	_check(not bonus.visible and not sage.visible and not brew.visible,
		"the extra Overall is accounted for once")
	_check(not overall.visible and not gather.visible and not mix.visible, "no competing level labels")
	_check(practice.visible and drink.visible and other.visible, "practice and unrelated levels stay visible")
	_check(_xp("potion", 100, true).visible, "one payment cannot absorb another")
	app.combat_state["active"] = true
	app.state_changed.emit(&"combat_state")
	_check(ui.reward_lines().size() == 1, "shrink out of the fight")
	app.combat_state["active"] = false
	app.state_changed.emit(&"combat_state")
	_check(ui.reward_lines()[2].ends_with("Level 1"), "remember levels after the layout changes")
	ui.clear()

	ui.show_completion(BIRD)
	var first := _level("engineering", 4)
	_check(first.visible, "a matching skill alone is insufficient")
	_check(_xp("engineering", -450).visible and _xp("engineering", 45).visible and first.visible,
		"a loss or an unrelated award stays separate")
	_check(not _xp("engineering", 450).visible and not first.visible, "level first, XP later")
	_check(not _xp("summoning", 150).visible and ui.reward_lines()[0] == "150 Summoning experience",
		"no level is invented from a quantity of XP")
	_xp("overall", 1400)
	_level("overall", 7)
	_check(ui.reward_lines()[2] == "1,400 Overall XP    ↑ Level 7" and ui.reward_lines()[3] == "160 Gold Coins",
		"ordinary story XP, thousands separator and gold")
	ui._showing.arrived -= QuestNotices.CHIME_GAP_MSEC + 1
	_check(_level("summoning", 2).visible, "arriving too late to be part of this hand-in")
	ui.clear()
	var stale := _xp("potion", 100, true)
	for entry: Dictionary in ui._recent_gains:
		entry.at -= QuestNotices.CHIME_GAP_MSEC + 1
	var gone := _level("potion", 1)
	gone.free()
	ui.show_completion(POST)
	_check(stale.visible and not ui.reward_lines()[2].contains("Level"), "stale and freed floats are ignored")
	ui.clear()
	var prior := _xp("harvesting", 75, true)
	ui.clear()
	ui.show_completion(POST)
	_check(prior.visible and _level("harvesting", 1).visible, "no cross-character match after logout")
	ui.clear()
	app.combat_state["active"] = true
	app.state_changed.emit(&"combat_state")
	ui.show_completion(POST)
	_check(_xp("potion", 100, true).visible and _level("potion", 1).visible,
		"compact receipts leave the feedback in the world")
	ui.clear()
	app.combat_state["active"] = false
	app.state_changed.emit(&"combat_state")
	ui.show_completion({"title": "Shield", "rewards": ["40 Attack XP", "40 Defense XP", "80 Overall XP"]})
	var derived := _level("overall", 3)
	_xp("attack", 40, true)
	_check(derived.visible, "the other skill has yet to arrive")
	_xp("defense", 40, true)
	_check(not derived.visible and ui.reward_lines()[2].ends_with("Level 3"),
		"all parts of a skill-only award cover a derived Overall gain")
	ui.clear()

	root.content_scale_factor = 1.5
	await process_frame
	await process_frame
	var conversation := Panel.new()
	root.add_child(conversation)
	conversation.position = Vector2(32, 6)
	conversation.size = Vector2(560, 432)
	ui.avoid_window(conversation)
	_xp("potion", 100, true)
	var small := _level("potion", 1)
	ui.show_completion(POST)
	_check(ui.reward_lines().size() == 3 and ui.reward_lines()[2].ends_with("Level 1") and not small.visible,
		"compact text can show all three awards beside the journal")
	await process_frame
	await process_frame
	var receipt := ui.banner.get_global_rect()
	_check(receipt.position.x > conversation.get_global_rect().end.x and receipt.end.x <= ui.size.x,
		"at 150% the full payment still fits beside the conversation")
	app.combat_state.active = true
	app.state_changed.emit(&"combat_state")
	_check(ui.reward_lines().size() == 1, "switch to combat even when the heading was already small")
	app.combat_state.active = false
	app.state_changed.emit(&"combat_state")
	_check(ui.reward_lines().size() == 3 and ui.reward_lines()[2].ends_with("Level 1"),
		"restore the lines when play is calm")
	ui.clear()
	conversation.queue_free()
	root.content_scale_factor = 1.0
	await process_frame
	await process_frame

	# Ordinary stories send the full sheet instead of individual floats.
	# Actual wire offsets for Summoning, Engineering and Overall.
	var sheet := PackedByteArray()
	sheet.resize(230)
	sheet.encode_u32(122, 200)
	sheet.encode_s16(62, 2)
	app.stats.clear()
	app.call("_on_packet", EloriaProtocol.ServerMessage.HERE_YOUR_STATS, sheet)
	_check(ui._sheet_levels.is_empty(), "the first sheet on login is not a level gain")
	sheet.encode_u32(170, 150)
	sheet.encode_s16(168, 2)
	sheet.encode_u32(194, 450)
	sheet.encode_s16(192, 4)
	sheet.encode_u32(122, 1600)
	sheet.encode_s16(62, 8)
	app.call("_on_packet", EloriaProtocol.ServerMessage.HERE_YOUR_STATS, sheet)
	app.call("_on_packet", EloriaProtocol.ServerMessage.HERE_YOUR_STATS, sheet)
	ui.show_completion(BIRD)
	_check(ui.reward_lines() == PackedStringArray(["150 Summoning XP    ↑ Level 2",
		"450 Engineering XP    ↑ Level 4", "1,400 Overall XP    ↑ Level 8", "160 Gold Coins"]),
		"a repeated sheet leaves the three earned levels intact")
	ui.clear()
	ui.show_completion(BIRD)
	sheet.encode_u32(194, 900)
	sheet.encode_s16(192, 6)
	sheet.encode_u32(170, 330)
	sheet.encode_s16(168, 3)
	sheet.encode_u32(122, 3000)
	sheet.encode_s16(60, 10)
	app.call("_on_packet", EloriaProtocol.ServerMessage.HERE_YOUR_STATS, sheet)
	_check(ui.reward_lines()[1].ends_with("Level 6") and not ui.reward_lines()[0].contains("Level")
		and not ui.reward_lines()[2].contains("Level"),
		"a later sheet counts only a trained level and an exact delta")
	ui.clear()
	ui.queue_free()
	print("Quest level receipts: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
