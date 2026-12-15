extends SceneTree
## A count that goes up is felt: the tracker card slides its bar, flashes its
## counter, ticks softly, and pulses once when the count is complete. Nothing
## happens for a card that has only just appeared or changed quest.
const Tracker := preload("res://src/ui/compact_quest_tracker.gd")

var checks := 0
var failures := 0
var sounds: Array[Dictionary] = []

class GuideStub extends Control:
	signal tracking_changed()
	signal window_visibility_changed()
	func quest_title() -> String: return ""
	func is_quest_tracked() -> bool: return false
	func using_campaign() -> bool: return false
	func campaign_entry() -> Dictionary: return {}
	func prefer_standard_quest() -> void: pass
	func is_window_hidden(_identity := "") -> bool: return false

func _init() -> void: run.call_deferred()
func expect(value: bool, message: String) -> void:
	checks += 1
	if not value: failures += 1; push_error("FAIL: " + message)
func settle(count := 4) -> void:
	for index in count: await process_frame

func summary(current: int, target: int, noun := "wolves") -> Dictionary:
	return {"objective": "Thin the %s." % noun, "counter": "%d / %d" % [current, target],
		"progress": float(current) / float(target)}

func run() -> void:
	create_timer(90).timeout.connect(func() -> void: push_error("FAIL: tracker tick timed out"); quit(99))
	root.size = Vector2i(1280, 720)
	root.get_node("Network").block_for_hud_preview()
	var app := root.get_node("AppState")
	app.sound_requested.connect(func(sound: Dictionary) -> void: sounds.append(sound))
	Tracker.reduced_motion = false
	var card: PanelContainer = Tracker.new()
	root.add_child(card)
	var ticks: Array[bool] = []
	card.progress_ticked.connect(func(complete: bool) -> void: ticks.append(complete))

	card.apply_presentation("The Salt Road", summary(3, 10), false, false)
	await settle()
	expect(ticks.is_empty() and sounds.is_empty() and is_equal_approx(card.progress.value, 30.0)
		and card.counter.modulate == Color.WHITE, "a card that has just appeared only shows where things stand")
	card.apply_presentation("The Salt Road", summary(3, 10), false, false)
	expect(ticks.is_empty(), "the same count said again is not a tick")

	card.apply_presentation("The Salt Road", summary(4, 10), false, false)
	expect(ticks == [false] and card.counter.text == "4 / 10", "a count that goes up ticks: " + str(ticks))
	expect(sounds.size() == 1 and sounds[0].name == Tracker.TICK_SOUND and float(sounds[0].gain) < 1.0,
		"with one soft sound: " + str(sounds))
	expect(card.counter.modulate.is_equal_approx(Tracker.TICK_FLASH), "the counter flashes")
	expect(card.progress.value < 40.0, "the bar slides from where it was instead of jumping")
	expect(not card.is_processing(), "and no per-frame script runs for it")
	# The same value presented again while the bar is sliding leaves it sliding.
	card.apply_presentation("The Salt Road", summary(4, 10), false, false)
	expect(card.progress.value < 40.0 and ticks.size() == 1, "a repeat does not cut the slide short")
	await create_timer(0.9).timeout
	expect(is_equal_approx(card.progress.value, 40.0) and card.counter.modulate.is_equal_approx(Color.WHITE),
		"the bar arrives and the flash is gone: %s %s" % [card.progress.value, card.counter.modulate])

	# A count that goes down (a new stage) is shown, not celebrated.
	sounds.clear(); ticks.clear()
	card.apply_presentation("The Salt Road", summary(0, 5, "boars"), false, false)
	expect(ticks.is_empty() and sounds.is_empty() and is_equal_approx(card.progress.value, 0.0),
		"a count that starts over jumps back without a tick")
	# Another quest on the card is a new card.
	card.apply_presentation("The Cairn Road", summary(4, 5, "marks"), false, false)
	expect(ticks.is_empty() and is_equal_approx(card.progress.value, 80.0), "a change of quest is not a tick")

	# The last one: a brighter tick and one pulse of the card.
	card.apply_presentation("The Cairn Road", summary(5, 5, "marks"), false, false)
	var style := card.get_theme_stylebox("panel") as StyleBoxFlat
	expect(ticks == [true] and sounds.size() == 1 and float(sounds[0].pitch) > 1.25,
		"the count that completes it says so: %s %s" % [ticks, sounds])
	expect(style.border_color.is_equal_approx(Tracker.DONE_BORDER) and style.bg_color.is_equal_approx(Tracker.DONE_GROUND),
		"and the card lights once")
	var placed := card.get_global_rect()
	await create_timer(1.1).timeout
	expect(style.border_color.is_equal_approx(Tracker.BORDER) and style.bg_color.is_equal_approx(Tracker.GROUND)
		and card.get_global_rect() == placed and card.scale == Vector2.ONE,
		"then is as it was, never having moved or grown")
	card.apply_presentation("The Cairn Road", summary(5, 5, "marks"), false, false)
	expect(ticks.size() == 1, "a finished count said again does not pulse again")

	# A card whose counter has no ratio is judged by its first number.
	sounds.clear(); ticks.clear()
	card.apply_presentation("Stock The Stores", {"objective": "Bring sage.", "counter": "1,250 of 3,000 sage"}, false, false)
	card.apply_presentation("Stock The Stores", {"objective": "Bring sage.", "counter": "1,400 of 3,000 sage"}, false, false)
	expect(ticks == [false] and not card.progress.visible, "a counter without a bar still ticks: " + str(ticks))
	card.apply_presentation("Stock The Stores", {"objective": "Bring sage.", "counter": "1,400 of 3,000 sage"}, false, false)
	card.apply_presentation("Stock The Stores", {"objective": "Find the cellar."}, false, false)
	card.apply_presentation("Stock The Stores", {"objective": "Bring thyme.", "counter": "2 of 9 thyme"}, false, false)
	expect(ticks.size() == 1, "a counter that comes back after a gap is not a tick")

	# The slim ribbon shows the same count and flashes too.
	sounds.clear(); ticks.clear()
	card.apply_presentation("The Salt Road", summary(1, 4), true, false)
	card.apply_presentation("The Salt Road", summary(2, 4), true, false)
	expect(ticks == [false] and card._ribbon_counter.visible
		and card._ribbon_counter.modulate.is_equal_approx(Tracker.TICK_FLASH), "the slim card's counter flashes")
	expect(is_equal_approx(card.progress.value, 50.0), "its hidden bar is simply set")

	# Reduced motion: the bar is where it should be at once; the flash and tick stay.
	Tracker.reduced_motion = true
	card.apply_presentation("The Salt Road", summary(2, 4), false, false)
	sounds.clear(); ticks.clear()
	card.apply_presentation("The Salt Road", summary(3, 4), false, false)
	expect(ticks == [false] and is_equal_approx(card.progress.value, 75.0), "reduced motion: the bar does not slide")
	Tracker.reduced_motion = false

	# A hidden card says nothing.
	card.hide()
	sounds.clear(); ticks.clear()
	card.apply_presentation("The Salt Road", summary(4, 4), false, false)
	expect(ticks.is_empty() and sounds.is_empty() and is_equal_approx(card.progress.value, 100.0),
		"a card nobody can see does not tick")
	card.queue_free()
	await settle()

	# Through the journal: the pinned quest's count comes from the server.
	app.authenticated = true
	var quest := {"title": "A useful delivery", "objective": "Gather Sage.", "location": "Landfall",
		"current": 1, "target": 3, "ready": false}
	app.quest_journal.assign([quest.duplicate(true)])
	var guide := GuideStub.new(); root.add_child(guide)
	var windows: Control = load("res://src/ui/extension_windows.gd").new(); root.add_child(windows)
	windows.configure(null, guide); await settle(6)
	windows._on_quest_track_pressed(); await settle(6)
	var pinned: PanelContainer = windows.tracked_quest
	var pinned_ticks: Array[bool] = []
	pinned.progress_ticked.connect(func(complete: bool) -> void: pinned_ticks.append(complete))
	expect(pinned.visible and pinned.counter.text == "1 / 3", "the pinned card shows the journal's count")
	sounds.clear()
	quest.current = 2
	app.quest_journal.assign([quest.duplicate(true)]); app.state_changed.emit(&"quest_journal"); await settle(6)
	expect(pinned_ticks == [false] and pinned.counter.text == "2 / 3" and sounds.size() == 1,
		"a journal that counts up ticks the pinned card once: %s %s" % [pinned_ticks, sounds.size()])
	quest.current = 3; quest.ready = true
	app.quest_journal.assign([quest.duplicate(true)]); app.state_changed.emit(&"quest_journal"); await settle(6)
	expect(pinned_ticks == [false, true], "and the last one completes it: " + str(pinned_ticks))
	windows.queue_free(); guide.queue_free()
	await settle()
	print("quest tracker tick: %d checks; %d failures" % [checks, failures])
	print("quest tracker tick tests: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(failures)
