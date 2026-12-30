extends SceneTree
## Exercise the same controls a player uses, including paging and preset reload.
const Presets := preload("res://src/ui/hud_presets.gd")
var failures := 0

func _init() -> void:
	call_deferred("_run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _run() -> void:
	root.get_node("Network").block_for_hud_preview()
	root.size = Vector2i(1280, 720)
	var main: Control = load("res://src/app/main.tscn").instantiate()
	root.add_child(main)
	for frame in 5: await process_frame
	main.get_node("LoginPanel").hide()
	main.game_view.show()
	var state := root.get_node("AppState")
	state.authenticated = true
	state.stats = {"health": 20, "max_health": 20, "attack": 7, "attack_base": 10,
		"pickpoints_earned": 4, "pickpoints_spent": 0}
	state.attributes.clear()
	state.attributes.append({"key":"matter", "label":"Matter", "value":104, "base":99, "maximum":100})
	state.attributes.append({"key":"might", "label":"Might", "value":6, "base":6, "maximum":100})
	state.attributes.append({"key":"magic_defense", "label":"Magic Defense", "value":104, "base":99, "maximum":100})
	main.stats_panel.show()
	main._sync_stats()
	for frame in 4: await process_frame
	var skill := main.stats_skills.get_node("SkillAttack/Value") as Control
	check(skill.get_node("Modifier").text == "-3" and skill.get_node("Current").get_meta("text_color_role") == "stats_decrease", "a skill drain shows a red signed change")
	var row := main.stats_character.get_node("Rowmatter") as Control
	check(row.get_node("Value/Current").text == "104" and row.get_node("Value/Base").text == "/ 99", "effective attribute precedes its base")
	check(row.get_node("Value/Modifier").text == "+5" and row.get_node("Value/Current").get_meta("text_color_role") == "stats_increase", "boosted attribute shows a green signed change")
	check(not row.get_node("Spend").disabled, "boost does not block buying up to the base cap")
	row.get_node("Spend").pressed.emit()
	check(row.get_node("Value/Current").text == "105" and row.get_node("Value/Base").text == "/ 100" and row.get_node("Spend").disabled, "draft raises both values without changing the modifier")
	for frame in 3: await process_frame
	for body: VBoxContainer in [main.stats_character, main.stats_skills]:
		var scroll := body.get_parent() as ScrollContainer
		var width := scroll.size.x - (scroll.get_v_scroll_bar().size.x if scroll.get_v_scroll_bar().visible else 0.0)
		check(body.size.x <= width + 1, "%s fits the stats viewport (%s in %s)" % [body.name, body.size.x, width])
	main._pickpoint_draft.clear()
	main.stats_panel.hide()
	var editor: Control = main.hud_workspace
	editor.open_editor()
	editor.choose_preset("heritage", true)
	editor.select_component("skills")
	editor._detail_tabs.current_tab = 2
	var choices := {}
	for box: Node in editor.details.find_children("*", "CheckBox", true, false):
		choices[box.text] = box
	check(choices.Attack.button_pressed and not choices.Matter.button_pressed, "existing layouts start with skills only")
	for frame in 3: await process_frame
	for name: String in ["Manufacturing", "Magic Defense"]:
		var box := choices[name] as CheckBox
		check(box.is_visible_in_tree() and box.size.x >= 110, "%s checkbox is visible and legible (%s)" % [name, box.size])
	choices.Attack.button_pressed = false
	choices.Matter.button_pressed = true
	var pages: Button = editor._skill_pages
	pages.fit(70)
	var rows: VBoxContainer = main.skill_rows
	var seen := {}
	for page in 13:
		for item: Control in rows.get_children():
			if item is ProgressBar and item.visible:
				seen[str(item.name)] = true
		if not pages.visible: break
		pages.pressed.emit()
		if pages._page == 0: break
	check(seen.size() == 13 and not seen.has("SkillRowAttack") and seen.has("AttributeRowmatter"), "paging visits only selected stats")
	var value := rows.get_node("AttributeRowmatter/Value") as Label
	check(value.text == "104" and value.get_meta("text_color_role") == "stats_increase", "HUD shows the boosted value")
	state.attributes[0].value = 99
	state.state_changed.emit(&"attributes")
	check(value.text == "99" and value.get_meta("text_color_role") == "hud_skill", "expiry restores the HUD color and value")
	var model: RefCounted = editor.model
	check(model.save_file("user://stat-test.cfg") == OK, "save HUD selection")
	var saved := Presets.new()
	saved.load_file("user://stat-test.cfg")
	var selection: Dictionary = saved.working.parts.skills.stat_visibility
	check(not selection.attack and selection["attribute:matter"], "both choices survive a preset reload")
	editor.cancel_edit()
	check(editor.model.working.parts.skills.stat_visibility.is_empty(), "cancel restores previous selection")
	main.queue_free()
	await process_frame
	print("stat modifiers: ", "PASS" if failures == 0 else "FAIL")
	quit(failures)
