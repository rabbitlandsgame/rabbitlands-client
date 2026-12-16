extends RefCounted
## Opt-in notes on the actual NPC buttons. Never create a second set of
## answers, change their order or send a choice from the comparison.
const XP_COLOUR := Color("97e5d5")
const GATE_COLOUR := Color("ffdb91")
const STYLES := [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus"]


static func present(main: Control, compare: Button, card: Dictionary, study: Callable) -> void:
	var training := main.get_node("%DialogueTraining") as Label
	var lessons := main.get_node("%DialogueLessons") as HBoxContainer
	lessons.hide()
	for child in lessons.get_children():
		lessons.remove_child(child)
		child.queue_free()
	if card.is_empty():
		compare.hide()
		compare.set_pressed_no_signal(false)
		compare.remove_meta(&"comparison")
		training.hide()
		return
	if compare.get_meta(&"comparison", {}) != card:
		compare.set_pressed_no_signal(false)
	compare.set_meta(&"comparison", card)
	compare.show()
	training.add_theme_color_override("font_color", GATE_COLOUR)
	training.text = _training_goals(card.locked, lessons, study)
	var options := main.get_node("%DialogueOptions") as VBoxContainer
	for i in card.rows.size():
		var button := options.get_child(i) as Button
		var note := Label.new()
		note.name = "Training"
		note.mouse_filter = Control.MOUSE_FILTER_IGNORE
		note.add_theme_font_size_override("font_size", 13)
		note.add_theme_color_override("font_color", XP_COLOUR)
		note.text = _earnings(card.rows[i].xp)
		note.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.add_child(note)
		note.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		note.offset_left = 22
		note.offset_top = -24
		note.offset_right = -6
		note.offset_bottom = -4
	refresh(main, compare)


static func refresh(main: Control, compare: Button) -> void:
	var card: Dictionary = compare.get_meta(&"comparison", {})
	if card.is_empty():
		return
	var expanded := compare.button_pressed
	var title := main.get_node("%DialogueInstruction") as Label
	title.text = "SKILL XP TO FINISH" if expanded else "CHOOSE YOUR COURSE"
	compare.text = "Hide skill XP" if expanded else "Compare skills"
	if not expanded and not card.locked.is_empty():
		compare.text += "  ·  %d locked" % card.locked.size()
	var footer := main.get_node("%DialogueFooter") as Label
	footer.text = "QUEST XP ONLY  /  PRACTICE AND OVERALL ARE EXTRA" if expanded \
		else "QUEST WORDS ARE RECORDED  /  ESC CLOSES"
	var training := main.get_node("%DialogueTraining") as Label
	training.visible = expanded and not card.locked.is_empty()
	var lessons := main.get_node("%DialogueLessons") as HBoxContainer
	lessons.visible = training.visible and lessons.get_child_count() > 0
	var options := main.get_node("%DialogueOptions") as VBoxContainer
	for i in card.rows.size():
		var button := options.get_child(i) as Button
		var note := button.get_node("Training") as Label
		note.visible = expanded
		button.tooltip_text = note.text if expanded else ""
		# Each reply owns its style boxes. Reserve a second line without
		# changing the authored text, hit target or keyboard focus.
		for key: StringName in STYLES:
			button.get_theme_stylebox(key).content_margin_bottom = 24.0 if expanded else 5.0
		button.update_minimum_size()


static func _earnings(xp: Dictionary) -> String:
	var parts: PackedStringArray = []
	for skill: String in xp:
		parts.append("+%s %s XP" % [_amount(int(xp[skill])), skill.capitalize()])
	return "   ·   ".join(parts) if not parts.is_empty() else "No additional skill XP"


static func _training_goals(locked: Array, lessons: HBoxContainer, study: Callable) -> String:
	var hints: PackedStringArray = []
	for gate: Array in locked:
		var steps: PackedStringArray = []
		for req: Dictionary in gate:
			steps.append("%s %d (%s XP away)" % [str(req.skill).capitalize(), int(req.level), _amount(int(req.need))])
		hints.append(" and ".join(steps))
	# A button opens one lesson. Keep compound requirements grouped and
	# readable on servers with no training tab or more complex gates.
	if not study.is_valid() or locked.is_empty() or locked.size() > 2 \
			or locked.any(func(gate: Array) -> bool: return gate.size() != 1):
		return "Train and come back for more answers.\n" + "   ·   ".join(hints)
	for i in locked.size():
		var skill := str(locked[i][0].skill)
		var link := Button.new()
		link.text = hints[i]
		link.tooltip_text = "Open the %s training guide. Come back to choose an answer." % skill.capitalize()
		link.pressed.connect(study.bind(skill))
		lessons.add_child(link)
	return "Open Training for more answers. You can come back to decide."


static func _amount(xp: int) -> String:
	var digits := str(xp)
	var result := ""
	while digits.length() > 3:
		result = "," + digits.right(3) + result
		digits = digits.left(-3)
	return digits + result
