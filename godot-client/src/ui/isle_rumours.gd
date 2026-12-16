extends VBoxContainer
## Open leads and conversations earned by a finished story share one
## route. Turning a page never accepts a quest or chooses a response.

signal map_requested
const Coast := preload("res://src/ui/rumour_coast.gd")
const FILTERS := ["All stories", "Follow clues", "Gather or mix", "Hunts", "No hunting", "Decisions", "Skill choices"]
const TAGS := {"clues":"Clues", "timed":"Timed", "watch":"Watch", "emote":"Emotes",
	"ranged":"Ranging", "hunt":"Hunting", "harvest":"Gathering", "mix":"Mixing",
	"choice":"Decisions", "errand":"Errand"}
const INK := Color("f6e5c3")
const GOLD := Color("ffda83")
const SEA := Color("93ecdf")
const COMMAND := "#quests rumours"

var sender: Callable
var _random_first := false
var _short := false
var _paper := StyleBoxFlat.new()
var filter: OptionButton
var visiting := false
var _visit_heading: Label
var _ending := ""
var previous: Button
var next: Button
var surprise: Button
var count: Label
var picture: Control
var place: Label
var giver: Label
var distance: Label
var page: RichTextLabel
var action: Button
var clear: Button
var instruction: Label

var _link := {}
var _rows: Array[Dictionary] = []
var _choices: Array[Dictionary] = []
var _index := 0
var _pending := ""
var _timeout: Timer
var _rng := RandomNumberGenerator.new()


func build(style: Callable) -> void:
	name = "IsleRumours"
	hide()
	size_flags_vertical = SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	add_child(bar)
	filter = OptionButton.new()
	filter.name = "Style"
	for item: String in FILTERS:
		filter.add_item(item)
	filter.size_flags_horizontal = SIZE_EXPAND_FILL
	filter.item_selected.connect(func(_item: int) -> void: _choose())
	bar.add_child(filter)
	_visit_heading = _label(bar, 16, GOLD)
	_visit_heading.text = "Who remembers"
	_visit_heading.size_flags_horizontal = SIZE_EXPAND_FILL
	_visit_heading.hide()
	previous = _button(bar, "‹", "Previous rumour", func() -> void: _move(-1))
	count = _label(bar, 14, INK)
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	count.custom_minimum_size.x = 58
	next = _button(bar, "›", "Next rumour", func() -> void: _move(1))
	surprise = _button(bar, "Surprise me", "Draw a different story from this selection.", _surprise)
	picture = Coast.new()
	picture.name = "Coast"
	picture.mouse_filter = MOUSE_FILTER_IGNORE
	picture.clip_contents = true
	add_child(picture)
	place = _label(picture, 13, GOLD)
	giver = _label(picture, 20, Color.WHITE)
	distance = _label(picture, 14, INK)
	for label: Label in [place, giver, distance]:
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.add_theme_color_override("font_outline_color", Color("111720"))
		label.add_theme_constant_override("outline_size", 4)
		label.mouse_filter = MOUSE_FILTER_IGNORE
	page = RichTextLabel.new()
	page.name = "Story"
	page.bbcode_enabled = true
	page.scroll_active = true
	page.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.size_flags_vertical = SIZE_EXPAND_FILL
	page.add_theme_color_override("default_color", INK)
	page.add_theme_font_size_override("normal_font_size", 16)
	_paper.bg_color = Color("191d22")
	_paper.border_color = Color("795936")
	_paper.set_border_width_all(1)
	page.add_theme_stylebox_override("normal", _paper)
	add_child(page)
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 8)
	add_child(footer)
	instruction = _label(footer, 14, SEA)
	instruction.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	instruction.custom_minimum_size = Vector2(40, 42)
	instruction.size_flags_vertical = SIZE_FILL
	instruction.text_overrun_behavior = TextServer.OVERRUN_TRIM_WORD_ELLIPSIS
	instruction.max_lines_visible = 2
	instruction.size_flags_horizontal = SIZE_EXPAND_FILL
	instruction.mouse_filter = MOUSE_FILTER_PASS
	clear = _button(footer, "Clear", "Remove just the rumour from the map.", func() -> void: _request("clear"))
	action = _button(footer, "Mark giver", "Mark a route without accepting this quest.", _activate)
	for button: Button in [filter, previous, next, surprise, clear, action]:
		style.call(button, button == action)
		button.add_theme_font_size_override("font_size", 14)
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.custom_minimum_size.y = 34
	for button: Button in [previous, next]:
		button.custom_minimum_size.x = 38
		button.add_theme_font_size_override("font_size", 20)
	_timeout = Timer.new()
	_timeout.one_shot = true
	_timeout.wait_time = 10.0
	_timeout.timeout.connect(func() -> void: _error("No reply. Reopen Rumours to try again."))
	add_child(_timeout)
	fit(false)


func _label(parent: Control, points: int, colour: Color) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", points)
	label.add_theme_color_override("font_color", colour)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	parent.add_child(label)
	return label


func _button(parent: Control, caption: String, hint: String, activated: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.tooltip_text = hint
	button.pressed.connect(activated)
	parent.add_child(button)
	return button


func fit(short: bool) -> void:
	picture.custom_minimum_size.y = 72 if short else 108
	place.position = Vector2(14, 2 if short else 11)
	giver.position = Vector2(14, 19 if short else 33)
	distance.position = Vector2(14, 46 if short else 68)
	place.size = Vector2(220, 21)
	giver.size = Vector2(240, 30)
	distance.size = Vector2(211, 24)
	page.add_theme_font_size_override("normal_font_size", 14 if short else 16)
	page.add_theme_constant_override("line_separation", 0 if short else 2)
	_paper.set_content_margin_all(5 if short else 12)
	add_theme_constant_override("separation", 5 if short else 8)
	if _short != short:
		_short = short
		if not _choices.is_empty():
			_present()


func browse_visits(people: Array, ending: String) -> void:
	if people.is_empty():
		return
	visiting = true
	_ending = ending
	filter.hide()
	surprise.hide()
	_visit_heading.show()
	show()
	_choices.assign(people)
	_index = 0
	for i in _choices.size():
		if _marked_row(_choices[i]):
			_index = i
	_present()


func browse(random_first := false) -> void:
	_random_first = random_first
	show()
	_rows.clear()
	_choices.clear()
	_index = 0
	filter.select(0)
	picture.hide()
	page.text = "Listening for news from the isles…"
	_request("cards")


func dismiss() -> void:
	hide()
	visiting = false
	_ending = ""
	filter.show()
	surprise.show()
	_visit_heading.hide()
	_timeout.stop()
	_pending = ""
	_rows.clear()
	_choices.clear()


func update_link(link: Dictionary) -> void:
	_link = link
	if not visible:
		return
	if _pending in ["mark", "clear"]:
		_pending = ""
		_timeout.stop()
	_controls()


func receive(state: Dictionary) -> void:
	if not visible or _pending.is_empty():
		return
	if state.view == "message":
		_error(state.text)
		return
	if _pending != "cards":
		return
	if int(state.offset) != _rows.size():
		_error("A page went missing. Reopen Rumours to try again.")
		return
	for r: Dictionary in state.rows:
		if _rows.any(func(other: Dictionary) -> bool: return int(other.id) == int(r.id)):
			_error("A page was repeated. Reopen Rumours to try again.")
			return
		_rows.append(r)
	if state.more:
		return
	_pending = ""
	_timeout.stop()
	if _rows.is_empty():
		page.text = ("No new stories nearby.\n\n" + _plain(state.later)
			if not str(state.later).is_empty() else "No unclaimed island stories remain. Look in Active or Completed to read your own.")
		_controls()
	else:
		var start := int(_rows[_rng.randi_range(0, _rows.size() - 1)].id) if _random_first else int(_link.get("marked", 0))
		_choose(start)


func _request(kind: String) -> void:
	if not _pending.is_empty():
		return
	_pending = kind
	_controls()
	_timeout.start()
	var command := COMMAND
	if kind == "clear":
		command += " clear"
	elif kind == "mark":
		var row := _choices[_index]
		command += " visit %d %d" % [int(row.id), int(row.actor)] if visiting else " " + str(int(row.id))
	if sender.call(command) != OK:
		_error("Could not reach the isles. Check your connection.")


func _activate() -> void:
	if not _pending.is_empty() or _choices.is_empty():
		return
	if _marked():
		map_requested.emit()
	else:
		_request("mark")


func _error(detail: String) -> void:
	_timeout.stop()
	if _pending == "cards":
		_rows.clear()
		page.text = _plain(detail)
	_pending = ""
	_controls()
	instruction.text = detail
	instruction.tooltip_text = detail


func _matches(row: Dictionary) -> bool:
	var tags: Array = row.tags
	match filter.selected:
		1: return "clues" in tags
		2: return "harvest" in tags or "mix" in tags
		3: return "hunt" in tags
		4: return "hunt" not in tags
		5: return "choice" in tags
		6: return not str(row.get("trade", "")).is_empty()
	return true


func _choose(prefer := 0) -> void:
	_choices = _rows.filter(_matches)
	_index = 0
	for i in _choices.size():
		if int(_choices[i].id) == prefer:
			_index = i
	_present()


func _move(delta: int) -> void:
	if _choices.size() < 2 or not _pending.is_empty():
		return
	_index = posmod(_index + delta, _choices.size())
	_present()


func _surprise() -> void:
	if _choices.size() > 1:
		_move(_rng.randi_range(1, _choices.size() - 1))


func _marked_row(row: Dictionary) -> bool:
	return int(_link.get("marked", 0)) == int(row.id) and (not visiting or _link.get("who") == row.who)


func _marked() -> bool:
	return not _choices.is_empty() and _marked_row(_choices[_index])


static func _plain(text: String) -> String:
	return text.replace("[", "[lb]")


func _present() -> void:
	picture.visible = not _choices.is_empty()
	_controls()
	if _choices.is_empty():
		page.text = "No open stories match this selection. Try another kind of story."
		return
	var row := _choices[_index]
	picture.set_isle(int(row.id), visiting or "watch" in row.tags)
	place.text = str(row.place).to_upper()
	giver.text = row.who
	var title := "[color=#ffda83][font_size=%d][b]%s[/b][/font_size][/color]\n" % [
		17 if _short else 21, _plain(row.title)]
	if visiting:
		distance.text = "After the story"
		page.text = title + "[color=#93ecdf]Ask in person[/color]\n“%s”\n\n%s" % [_plain(row.ask), _plain(_ending)]
		page.scroll_to_line(0)
		return
	var far := int(row.far)
	distance.text = "On this map" if far == 0 else ("One crossing away" if far == 1 else "%d crossings away" % far)
	var activities := PackedStringArray()
	for tag: String in TAGS:
		if tag in row.tags and not (tag == "hunt" and "ranged" in row.tags):
			activities.append(TAGS[tag])
	var activity := "[color=#93ecdf][font_size=%d]%s[/font_size][/color]" % [
		13 if _short else 14, "  ·  ".join(activities)]
	var story := _plain(row.summary)
	var trade := str(row.get("trade", ""))
	var gap := "\n\n" if trade.is_empty() else "\n"
	var hint := "" if trade.is_empty() else "\n[color=#ffda83][font_size=14]%s[/font_size][/color]" % _plain(trade)
	page.text = title + (story + "\n" + activity if _short else activity + gap + story) + hint
	page.scroll_to_line(0)


func _controls() -> void:
	var waiting := not _pending.is_empty()
	var marked := _marked()
	count.text = "%d / %d" % [_index + 1, _choices.size()] if _choices else "—"
	filter.disabled = waiting or _rows.is_empty()
	for button: Button in [previous, next, surprise]:
		button.disabled = waiting or _choices.size() < 2
	action.visible = not _choices.is_empty()
	action.disabled = waiting
	action.text = "View map" if marked else "Mark visit" if visiting else "Mark giver"
	action.tooltip_text = ("View the marked route to " + str(_link.get("who", "")) + "."
		if marked else "Follow the star to this person." if visiting else "Show the way to this person without taking the job.")
	clear.visible = int(_link.get("marked", 0)) > 0
	clear.disabled = waiting
	if waiting:
		instruction.text = "Looking for a route…" if _pending == "mark" else "One moment…"
	elif marked:
		var via := str(_link.via)
		instruction.text = "Talk to " + via + "." if via == _link.who else via
	elif clear.visible:
		instruction.text = "Marked  ·  " + str(_link.who)
	elif visiting:
		instruction.text = "Follow the star to hear their side."
	else:
		instruction.text = "Mark the way. Talk to the giver to start." if action.visible else ""
	instruction.tooltip_text = instruction.text
