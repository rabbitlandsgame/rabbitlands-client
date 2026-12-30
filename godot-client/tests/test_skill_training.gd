extends SceneTree
## Feed real protocol frames into the production HUD, without connecting.

const P := preload("res://src/network/protocol.gd")
const Training := preload("res://src/ui/skill_training.gd")
const XPTable := preload("res://src/state/experience_curve.gd")
var failures := 0

func _init() -> void:
	_run.call_deferred()

func _expect(ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
		push_error("FAIL: " + detail)

func _page() -> Dictionary:
	var skills := {}
	for key: String in P.TRAINING_SKILLS:
		skills[key] = {"project":"", "tip":"Practice " + key}
	skills.tailoring.merge({"id":"T06", "active":false, "side":true,
		"title":"A Cap for Cold Ears", "xp":300, "goal":"Make 3 Thread for 120 XP. Collect 180 XP at hand-in."})
	skills.tailoring.project = "Thread"
	skills.potion.project = "Bandage"
	skills.crafting.project = "Quartz Lens"
	skills.summoning.project = "Otter"
	return {"version":1, "event":"skill_training", "mode":"open", "skills":skills}

func _send(app: Node, value: Dictionary) -> void:
	app.call("_on_packet", P.ServerMessage.ELORIA_LANTERN_STATE, JSON.stringify(value).to_utf8_buffer())

func _protocol() -> void:
	_expect(P.CLIENT_CAPABILITIES.has("skill_training_v1"), "training is negotiated")
	var page := _page()
	_expect(P.decode_lantern(JSON.stringify(page).to_utf8_buffer()).type == "skill_training",
		"valid offer")
	for change: Dictionary in [{"id":"T 1"}, {"id":"T01\n#quests"}, {"id":"T-1"},
			{"xp":-1}, {"xp":1.25}, {"xp":"300"}, {"title":[]}, {"side":1},
			{"active":true}, {"goal":false}, {"objective":"Out of place"}, {"project":null}, {"tip":""}]:
		var bad := page.duplicate(true)
		bad.skills.tailoring.merge(change, true)
		_expect(P.decode_lantern(JSON.stringify(bad).to_utf8_buffer()).type == "invalid",
			"reject partial or unsafe offer " + str(change))
	for value: Variant in ["", "A".repeat(41), false]:
		var bad := page.duplicate(true)
		bad.skills.tailoring.contact = value
		_expect(P.decode_lantern(JSON.stringify(bad).to_utf8_buffer()).type == "invalid", "validate contacts")
	var done := {"title":"Two caps", "memory":"Hemmen is wearing one.", "skills":["tailoring"]}
	for value: Variant in [{"T00":done}, {"T06":done, "T07":done}, {"T06":null},
			{"T06":done.merged({"skills":["overall"]}, true)}, {"T06":done.merged({"memory":""}, true)}]:
		var bad := page.merged({"finished":value})
		_expect(P.decode_lantern(JSON.stringify(bad).to_utf8_buffer()).type == "invalid", "validate completed work")
	page.mode = "opening"
	page.opening = {"status":"offered", "reward":"75 Harvesting XP and 100 Potion XP"}
	_expect(P.decode_lantern(JSON.stringify(page).to_utf8_buffer()).type == "invalid",
		"no offers before the opening")
	page.skills.tailoring = {"tip":"Try Thread.", "project":"Thread"}
	page.opening.status = "invalid"
	_expect(P.decode_lantern(JSON.stringify(page).to_utf8_buffer()).type == "invalid", "validate opening status")
	page.mode = "open"
	page.erase("opening")
	page.skills.erase("magic")
	_expect(P.decode_lantern(JSON.stringify(page).to_utf8_buffer()).type == "invalid",
		"requires a tip for every trainable skill")

func _shortcuts(app: Node, main: Control, book: ManufacturingCatalog) -> void:
	var card := {"version":1, "active":true, "tutorial":"field_dispatch", "adventure":"A Cap for Cold Ears",
		"title":"A Cap for Cold Ears", "stage":1, "total":7, "scene":1, "key":"t06_0",
		"count":1, "required":3, "hint":"Make 3 Thread. Eat when hungry.", "control":"manufacture", "item":"Thread",
		"recipe_skill":"tailoring", "target":[10, 10], "target_id":"", "map":"landfall",
		"flags":{"crafted":false, "prepared":false, "repaired":false, "lit":false}}
	for skill: Variant in ["", "attack", 42, ["tailoring"]]:
		var bad := card.duplicate()
		bad.recipe_skill = skill
		_expect(P.decode_lantern(JSON.stringify(bad).to_utf8_buffer()).type == "invalid", "validate recipe method")
	_send(app, card)
	var shortcut: Button = main.lantern_guide._tracker.shortcut
	_expect(shortcut.visible and shortcut.text == "Open recipe", "quest step offers its method")
	var objective: Label = main.lantern_guide._tracker.objective
	_expect(objective.text == "Make 3 Thread." and objective.tooltip_text == card.hint,
		"show the action and keep the complete instructions")
	shortcut.pressed.emit()
	_expect(main.manufacturing_panel.visible and main.selected_manufacturing_recipe == Training.recipe_for(book, "tailoring", "Thread")
		and main._manufacturing_quantity_value() == 2, "fill in the remaining quantity")
	_expect(main._mix_pending.is_empty() and main.manufacturing_queue.is_empty(), "opening a recipe never starts work")
	var run: Dictionary = main._quest_mix_run(main.selected_manufacturing_recipe, 2, -1)
	main._settle_mix_run(run, 1, false, false, "lost")
	_expect(main._manufacturing_quantity_value() == 1 and "Ingredients lost" in main.manufacturing_server_status,
		"retry only the last Thread after losing one set of ingredients")
	main._set_manufacturing_quantity(4)
	main._settle_mix_run(run, 1, false, false, "kept")
	_expect(main._manufacturing_quantity_value() == 4 and "Ingredients kept" in main.manufacturing_server_status,
		"keep an edited quantity when the player changes plans")
	_expect(not main._quest_mix_run(main.selected_manufacturing_recipe, 2, 0).has("step")
		and not main._quest_mix_run(main.selected_manufacturing_recipe, 4, -1).has("step"),
		"leave the queue and oversized practice batches alone")
	main._set_manufacturing_quantity(2)
	main._settle_mix_run(run, 1, true)
	_expect(main._manufacturing_quantity_value() == 2 and main._mix_pending.is_empty(),
		"an interrupted mix never restarts itself")
	main.manufacturing_panel.hide()
	card.merge({"tutorial":"watchpost", "chapter":"HELP FOR THE WATCHPOST", "paused":false,
		"item":"Bandage", "recipe_skill":"potion", "count":0, "required":1}, true)
	_send(app, card)
	shortcut.pressed.emit()
	_expect(main.selected_manufacturing_recipe == Training.recipe_for(book, "potion", "Bandage")
		and main._manufacturing_quantity_value() == 1, "use the Watchpost method without the old batch")
	main.manufacturing_panel.hide()
	var lesson := card.merged({"tutorial":"signed_ashore", "chapter":"SIGNED ASHORE", "stage":6, "total":10,
		"recipe_skill":"manufacturing", "flags":{"grove":true,"temple":false,"gate":true,"light":false}}, true)
	for pair: Array in [["plank","Wood Plank"], ["torch","Torch"]]:
		lesson.key = pair[0]
		lesson.item = pair[1]
		_send(app, lesson)
		shortcut.button_down.emit()
		shortcut.pressed.emit()
		_expect(shortcut.text == "Open recipe" and main.manufacturing_panel.visible
			and main.selected_manufacturing_recipe == Training.recipe_for(book, "manufacturing", pair[1])
			and main._manufacturing_quantity_value() == 1 and main._mix_pending.is_empty(),
			"select the Signed Ashore method without crafting " + str(pair[1]))
		main.manufacturing_panel.hide()
	lesson.item = "Wood Plank"
	_expect(P.decode_lantern(JSON.stringify(lesson).to_utf8_buffer()).type == "invalid",
		"the Torch lesson cannot open another recipe")
	card.paused = true
	_send(app, card)
	_expect(not shortcut.visible, "no step shortcut when the job is paused")
	card.paused = false
	card.erase("recipe_skill")
	_send(app, card)
	_expect(not shortcut.visible, "old guides with ambiguous recipes are still accepted")
	card.merge({"key":"sage", "control":"world", "item":"Sage", "required":2, "count":0,
		"hint":"Follow the marker to the Sage meadow by Ilyon. Click a plant to gather."}, true)
	_send(app, card)
	_expect(shortcut.visible and shortcut.text == "View map" and objective.text == "Gather 2 Sage in the marked meadow."
		and objective.tooltip_text == card.hint, "the first gathering action fits on the tracker")
	card.count = 1
	_send(app, card)
	_expect(objective.text == "Gather 1 more Sage in the marked meadow.", "count what is still needed")
	card.merge({"key":"t06_0", "required":1, "count":0, "control":"inventory"}, true)
	_send(app, card)
	_expect(shortcut.visible and shortcut.text == "Open pack", "equipment step opens the pack")
	card.tutorial = "field_dispatch"
	card.item = "Wool Cap"
	for slot: Variant in [35, 44, 38.5, "37"]:
		card.equipment_slot = slot
		_expect(P.decode_lantern(JSON.stringify(card).to_utf8_buffer()).type == "invalid", "validate equipment position")
	for slot: int in [37, 38]:
		card.equipment_slot = slot
		_send(app, card)
		_expect(main.lantern_guide._item_button() == main.equipment_slot_buttons[slot - 36],
			"inspect the cap in this character's equipment")
	card.erase("equipment_slot")
	card.control = "world"
	card.item = ""
	card.target_actor = 41
	card.hint = "Defeat 2 Rabbits. Keep 1 Raw Meat for Ilyon. Search south and west of his gate."
	_send(app, card)
	_expect(objective.text == "Defeat 2 Rabbits. Keep 1 Raw Meat for Ilyon." and objective.tooltip_text == card.hint,
		"hunters can see what to keep before leaving the bag behind")
	card.hint = "Hit a Rabbit from two to four tiles away. Moving targets earn extra Ranging XP. Keep 1 Raw Meat."
	_send(app, card)
	_expect(objective.text == "Hit a Rabbit from two to four tiles away." and objective.tooltip_text == card.hint,
		"show shot distance in the tracker and keep moving-target advice in the tooltip")
	# Open Training immediately after taking the next job at the gate.
	main._show_training("ranging")
	main.stats_panel.position = Vector2(183, 6)
	main.stats_panel.size = Vector2(690, 545)
	main.quest_notices.show_notice({"text":"Achievement unlocked: Errand Run"})
	main.quest_notices.show_completion({"title":"Help for the Watchpost",
		"rewards":["325 Overall XP", "75 Harvesting XP", "100 Potion XP"]})
	for frame in 6: await process_frame
	var next_step: Rect2 = main.lantern_guide.card.get_global_rect()
	_expect(main.lantern_guide.card.is_visible_in_tree() and main.quest_notices.banner.is_visible_in_tree()
		and not main.quest_notices.banner.get_global_rect().intersects(next_step)
		and not main.quest_notices.notices.get_global_rect().intersects(next_step),
		"the Watchpost receipt leaves the next quest and shortcut readable alongside Training")
	main.quest_notices.clear()
	main.stats_panel.hide()
	card.erase("target_actor")
	card.control = "summoning"
	card.item = "Otter"
	card.hint = "Call an Otter out of combat. Choose Otter in Summoning."
	_send(app, card)
	_expect(shortcut.visible and shortcut.text == "Summoning", "the companion job links to Summoning")
	shortcut.pressed.emit()
	var companions: Control = main.summoning_window
	_expect(companions.is_open() and companions.status_label.text == card.hint
		and objective.text == "Call an Otter out of combat." and objective.tooltip_text == card.hint,
		"the short action fits the tracker and the window keeps the complete instruction")
	_expect(main.lantern_guide.control_for_step() == companions.call_button
		and companions.catalog.recipe(companions._chosen).output == "Otter",
		"point to the button that calls the selected Otter")
	card.item = ""
	card.hint = "Let your Otter hit a Rabbit. Choose Attack at will in Behaviour."
	_send(app, card)
	_expect(main.lantern_guide.control_for_step() == companions.behavior_button
		and companions.status_label.text == card.hint and objective.text == "Let your Otter hit a Rabbit.",
		"keep orders one click away while the patrol target is marked")
	shortcut.pressed.emit()
	_expect(main.summoning_window.is_open(), "reading the same step twice leaves the list open")
	main.summoning_window.close()
	card.control = "spells"
	var spells: Control = main.spells_window
	spells.set_filter("favorites", false)
	spells.search.text = "unrelated"
	for spell: String in ["Fire Bolt", "Heal", "Restore Ether"]:
		card.item = spell
		card.hint = "Cast " + spell + ". Check the cost in the spellbook."
		_send(app, card)
		_expect(objective.text == "Cast " + spell + "." and objective.tooltip_text == card.hint,
			"show a complete spell instruction")
		_expect(shortcut.text == "Spellbook", "the cast step points to the book")
		shortcut.pressed.emit()
		_expect(spells.is_open() and spells.current_tab == "magic" and spells.selected_spell_id >= 0
			and spells.catalog.spell(spells.selected_spell_id).name == spell, "inspect " + spell)
		spells.close()
		_expect(spells._filter == "favorites" and spells.search.text == "unrelated", "restore the book filters")
	card.control = "dialogue"
	_send(app, card)
	_expect(not shortcut.visible, "clear shortcut on the way to an NPC")
	var collapsed := Control.new()
	collapsed.clip_contents = true
	main.add_child(collapsed)
	var answer := Control.new()
	collapsed.add_child(answer)
	_expect(not main.lantern_guide._highlight_rect(answer).has_area(),
		"wait for a dialogue layout before highlighting an answer")
	collapsed.queue_free()

func _meter(app: Node, main: Control) -> void:
	var strip: Control = load("res://src/ui/hud_resource_strip.gd").new()
	strip.source = main
	strip.config = {"show_values":true}
	strip.keys.assign(["experience"])
	strip._process(0)
	var font := ThemeDB.fallback_font
	var values := Vector2(35, 70)
	_expect(strip.tooltip_text.contains("35 XP to level 2")
		and strip._experience_text(font, 150, values, false) == ["Tailoring XP", "35 / 70"],
		"the HUD identifies the watched skill and explains the next level")
	_expect(strip._experience_text(font, 34, values, true)[0] == "XP",
		"a narrow preset leaves room for progress")
	app.stats.merge({"engineering":1, "engineering_exp":85, "engineering_exp_next":120})
	main.call("_watch_skill", "engineering")
	strip._process(0)
	_expect(strip.tooltip_text.contains("Engineering") and not strip.tooltip_text.contains("Tailoring"),
		"switch watched skills even when their bar values match")
	app.stats.engineering_base = 200
	main.call("_sync_experience_meter", app.stats)
	strip._process(0)
	_expect(strip._experience_text(font, 150, Vector2.ONE, false)[1] == "Max level"
		and strip.tooltip_text.contains("Max level"), "a full meter at the cap has no false XP target")
	main.call("_watch_skill", "tailoring")
	strip.free()

func _local_work(app: Node, main: Control, training: Training, book: ManufacturingCatalog) -> void:
	# The same recipe table powers Training, the pack check and the real Mixing window.
	for trade: String in Training.Projects.TRADES:
		for item: Array in Training.Projects.TRADES[trade]:
			_expect(Training.recipe_for(book, trade, item[0]) >= 0, "available method for " + str(item[0]))
	var vial := Training.recipe_for(book, "engineering", "Empty Vial")
	var quiver := Training.recipe_for(book, "engineering", "Basic Quiver")
	_expect(ManufacturingCatalog.success_percent(book.recipe(vial), 4) == 65
		and ManufacturingCatalog.chances(book.recipe(vial), 4).contains("68% at Engineering 5")
		and ManufacturingCatalog.chances(book.recipe(vial), 30) == "97% success", "show improving odds up to the cap")
	var otter := book.recipe(Training.recipe_for(book, "summoning", "Otter"))
	_expect(ManufacturingCatalog.success_percent(otter, 0) == 50
		and ManufacturingCatalog.success_percent(otter, -17) == 0, "summoning has its own curve")
	var page := _page()
	page.skills.engineering.merge({"id":"T08", "active":false, "side":true, "contact":"Hanne Ashby",
		"title":"The Spare That Matters", "xp":300, "project":"Basic Quiver"}, true)
	var stats: Dictionary = app.stats
	app.stats = {"engineering_base":4, "engineering_exp":460, "food":20, "ether":32}
	_send(app, page)
	training.select_skill("engineering")
	_expect(training._visit.visible and training._visit.text == "Find Hanne Ashby"
		and training._job.text == "Ask Nash", "either person can offer the same job")
	training.refresh(page, app.stats, 460, "", {}, false, "Leave this building for Hanne Ashby")
	_expect(training._visit.text == "Clear route", "doorway still belongs to this visit")
	var projects := training._projects
	_expect(projects.visible and training._recipe == quiver, "show the job recipe first")
	projects._buttons[2].pressed.emit()
	_expect(training._recipe == vial and training._project.text.contains("3 successes")
		and training._tip.text.contains("potions") and training._chance.text.contains("65% success")
		and training._materials.text.contains("2 Quartz"), "select another method without mixing")
	page.skills.engineering.erase("contact")
	page.skills.engineering.merge({"active":true, "objective":"Make three Basic Quivers."}, true)
	_send(app, page)
	_expect(not projects.visible and not training._visit.visible and training._recipe == quiver,
		"the job takes priority when accepted")
	page.skills.engineering.project = "Empty Vial"
	page.skills.engineering.objective = "Make two vials."
	_send(app, page)
	_expect(training._recipe == vial and not projects.visible, "the second order changes the active method")
	var pack: Dictionary = app.inventory
	var names: Dictionary = app.inventory_names
	app.inventory = {0:{"quantity":2}, 1:{"quantity":1}, 2:{"quantity":1}}
	app.inventory_names = {0:"Quartz", 1:"Coal", 2:"Hatchet"}
	page.skills.engineering = {"project":"Mortar and Pestle", "tip":"Make a tool."}
	page.finished = {"T08":{"title":"The Spare That Matters", "memory":"The medicine chest has two vials.",
		"skills":["engineering"]}}
	_send(app, page)
	_expect(projects.visible and not training._job.visible and training._objective.text.contains("medicine chest")
		and training._recipe == vial and training._chance.text.contains("Ready to make"),
		"remember the delivery and suggest a project available in the pack")
	projects._buttons[1].pressed.emit()
	main._refresh_training()
	_expect(training._recipe == quiver and main._mix_pending.is_empty() and main.manufacturing_queue.is_empty(),
		"a deliberate choice survives refresh without spending materials")
	app.inventory = pack
	app.inventory_names = names
	app.stats = stats
	training.select_skill("tailoring")
	_send(app, _page())

func _run() -> void:
	root.size = Vector2i(1280, 720)
	create_timer(75).timeout.connect(func() -> void: quit(99))
	_protocol()
	root.get_node("Network").block_for_hud_preview()
	var app := root.get_node("AppState")
	var main := (load("res://src/app/main.tscn") as PackedScene).instantiate() as Control
	root.add_child(main)
	await process_frame
	main.get_node("%GameView").show()
	var tabs := main.get_node("%StatsTabs") as TabContainer
	_expect(tabs.get_tab_count() == 5, "legacy servers have no empty tab")
	app.set("authenticated", true)
	app.set("stats", {"tailoring":5, "tailoring_base":1, "tailoring_exp":85, "tailoring_exp_next":120})
	var guide := {"version":1, "active":true, "key":"recall"}
	app.set("lantern_tutorial", guide.duplicate())
	var page := _page()
	_send(app, page)
	_expect(tabs.get_tab_count() == 6 and not main.stats_panel.visible, "receiving work does not open Statistics")
	var training := tabs.get_node("Training") as Training
	var previous: String = main.get("_selected_experience_skill")
	var right_click := InputEventMouseButton.new()
	right_click.pressed = true
	right_click.button_index = MOUSE_BUTTON_RIGHT
	main.call("_on_skill_row_gui_input", right_click, "tailoring")
	await process_frame
	_expect(training.is_visible_in_tree() and training.selected == "tailoring", "right-click opens the chosen skill")
	_expect(main.get("_selected_experience_skill") == previous, "browsing leaves the meter alone")
	_expect(training._modifier.visible and training._modifier.text == "+4"
		and training._buttons.tailoring.get_node("Rank").text == "5", "training shows current level and signed modifier")
	_expect(training._goal.text.contains("35 XP to level 2") and is_equal_approx(training._progress.value, 0.5),
		"base level, not boosted level, determines the next goal")
	_expect(training._reward.text.contains("300 Tailoring XP") and training._reward.text.contains("level 4"),
		"forecast includes unearned XP only")
	_expect(training._objective.visible and training._objective.text == page.skills.tailoring.goal,
		"see the first paid action before asking Nash")
	_expect(training._job.text == "Ask Nash" and training._materials.text.contains("2 Cotton")
		and training._project.text.contains("2 successes"), "a first recipe with costs and base XP estimate")
	training._watch.pressed.emit()
	_expect(main.get("_selected_experience_skill") == "tailoring" and training._watch.disabled,
		"Watch XP selects the normal experience bar")
	_meter(app, main)
	page.skills.tailoring.erase("goal")
	page.skills.tailoring.merge({"active":true, "xp":180, "objective":"Make a Cloth Roll.",
		"project":"Cloth Roll"}, true)
	_send(app, page)
	_expect(training.selected == "tailoring" and training._job.text == "Track job"
		and training._objective.text == "Make a Cloth Roll." and training._reward.text.contains("180 Tailoring XP left")
		and training._reward.text.contains("level 3"), "a checkpoint changes the recommendation in place")
	_expect(app.get("lantern_tutorial") == guide, "training never replaces the active guide")
	var book: ManufacturingCatalog = main.get("manufacturing_catalog")
	var lens := Training.recipe_for(book, "crafting", "Quartz Lens")
	_expect(lens >= 0 and int(book.recipe(lens).level) == 8, "the first Quartz Lens method is the easier one")
	training.select_skill("summoning")
	_expect(training._project.text.contains("Otter") and training._materials.text.contains("5 ether")
		and training._materials.text.contains("2 Reed"), "practice shows the level-zero summon's costs")
	training._practice.pressed.emit()
	_expect(main.summoning_window.is_open() and not main.stats_panel.visible,
		"opening a summon from Training shows the companion list")
	main.summoning_window.close()
	main.call("_show_training", "potion")
	var selected := training._recipe
	_expect(selected >= 0 and book.recipe(selected).skill == "potion", "select the Potion Bandage")
	var preference: bool = main.get("manufacturing_ready_preference")
	training._practice.pressed.emit()
	_expect(main.manufacturing_panel.visible and not main.stats_panel.visible
		and int(main.get("selected_manufacturing_recipe")) == selected
		and not main.manufacturing_ready_only.button_pressed, "show the exact method even with an empty pack")
	main.manufacturing_panel.hide()
	main.call("_on_manufacturing_button_pressed")
	_expect(main.manufacturing_ready_only.button_pressed == preference, "the user's normal mixing filter survives")
	main.manufacturing_panel.hide()
	main.call("_show_training", "tailoring")
	app.set("stats", {"tailoring_base":200, "tailoring_exp":XPTable.for_level(200)})
	main.call("_refresh_training")
	_expect(training._goal.text.contains("Max level") and training._progress.value == 1.0
		and not training._reward.text.contains("level") and not training._project.text.contains("level up"),
		"the cap has no unreachable goal")
	page.skills.tailoring = {"tip":"Spin Cotton", "project":"Thread"}
	page.mode = "opening"
	page.opening = {"status":"offered", "reward":"75 Harvesting XP and 100 Potion XP"}
	_send(app, page)
	_expect(training._title.text == "Help for the Watchpost" and training._reward.text.contains("100 Potion XP")
		and training._job.text == "Ask Nash", "show the first job and its own reward")
	var route := {"event":"isle_rumours", "version":1, "view":"link", "enabled":true, "marked":0, "who":"", "via":""}
	_send(app, route)
	var win: Control = main.extension_windows
	win.toggle_quest_journal()
	await process_frame
	_expect(win._invitation_action.text == "Ask Nash" and win._isle_invitation.show_case
		and win.quest_detail.get_parsed_text().contains(page.opening.reward)
		and win.quest_detail.get_parsed_text().contains("Ilyon") and win._draw_rumour.visible,
		"first journal offers the kit, its live rewards and a different adventure")
	_send(app, route.merged({"marked":145, "who":"Ostrid Hollin", "via":"Ostrid Hollin"}, true))
	_expect(not win._isle_invitation.show_case and win._invitation_action.text == "View map"
		and win.quest_detail.get_parsed_text().contains("Ostrid Hollin"),
		"a deliberately marked adventure wins over the first job")
	_send(app, route)
	page.opening.status = "skipped"
	_send(app, page)
	_expect(not win._invitation_action.visible and not win._isle_invitation.show_case,
		"skipping leaves the first job out of the way")
	win.quest_panel.hide()
	_expect(training._objective.text.contains("skipped"), "skipped work has a way back")
	page.opening.status = "active"
	app.set("lantern_tutorial", {"active":true, "tutorial":"watchpost", "title":"Gather fresh Sage",
		"hint":"Gather 2 Sage in the meadow.", "stage":2, "total":4})
	main.lantern_guide.apply_state(app.get("lantern_tutorial"))
	main.lantern_guide.set_quest_tracked(false)
	_send(app, page)
	_expect(training._job.text == "Show guide" and training._objective.text.contains("2 Sage"), "live opening hint")
	training._job.pressed.emit()
	_expect(main.lantern_guide.is_quest_tracked() and not main.stats_panel.visible, "restore the opening guide locally")
	app.quest_journal.append({"title":"Help for the Watchpost", "objective":"Gather 2 Sage by the gate.",
		"location":"Landfall", "current":1, "target":4, "ready":false})
	app.state_changed.emit(&"quest_journal")
	win.toggle_quest_journal()
	await process_frame
	_expect(win.quest_list.custom_minimum_size.y < 60 and win.quest_detail.get_parsed_text().contains(page.opening.reward)
		and not win._isle_invitation.visible, "a single active job makes room for directions and pay")
	for i in 9:
		app.quest_journal.append({"title":"Story %d" % i, "objective":"Ask at the quay."})
	app.state_changed.emit(&"quest_journal")
	_expect(win.quest_list.custom_minimum_size.y >= 64, "the list grows for a full journal")
	win.quest_panel.hide()
	app.quest_journal.clear()
	app.state_changed.emit(&"quest_journal")
	main.call("_show_training", "tailoring")
	page.erase("opening")
	for mode in ["away", "open"]:
		page.mode = mode
		_send(app, page)
		_expect(not training._job.visible and not training._reward.visible and training._tip.text == "Spin Cotton",
			"no stale offer in " + mode)
	main.stats_panel.hide()
	win.toggle_quest_journal()
	await process_frame
	_expect(win._invitation_action.visible and win._invitation_action.text == "Train a skill",
		"an empty journal leads to training after the watchpost")
	win._invitation_action.pressed.emit()
	await process_frame
	_expect(training.is_visible_in_tree() and training.selected == "tailoring" and not win.quest_panel.visible,
		"Training returns to the selected skill without choosing a job")
	_expect(not training._story.visible, "no dead story button with an older realm")
	_local_work(app, main, training, book)
	var sent: Array[String] = []
	win.rumours.sender = func(command: String) -> Error:
		sent.append(command)
		return OK
	_send(app, route.merged({"awards":true}))
	_expect(training._story.is_visible_in_tree(), "story XP is available in Training")
	training._story.pressed.emit()
	await process_frame
	_expect(not main.stats_panel.visible and win.rumours.is_visible_in_tree() and sent == ["#quests rumours"],
		"one request for stories, no quest accepted")
	_send(app, {"event":"isle_rumours", "version":1, "view":"cards", "offset":0, "more":false, "later":"",
		"rows":[{"id":146, "title":"The Fourth Knock", "who":"Pim", "place":"Landfall Town",
		"far":1, "summary":"Look for Pim.", "tags":["music"], "xp":{"engineering":[150,450]}}]})
	_expect(win.rumours._skill() == "tailoring" and win.rumours._choices.is_empty()
		and win.rumours.page.get_parsed_text().contains("Tailoring XP") and not win.rumours.action.visible,
		"no unrelated offers if the requested skill runs dry")
	win.quest_panel.hide()
	main.stats_panel.hide()
	await _shortcuts(app, main, book)
	app.call("_on_connection_state_changed", "disconnected")
	main.call("_on_connection_state_changed", "disconnected")
	_expect(app.get("skill_training").is_empty() and tabs.get_tab_count() == 5, "logout clears character-specific work")
	main.queue_free()
	await process_frame
	print("skill training: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(failures)
