extends Control
## The fold-out in the quest journal. Everything up to an exit is local. The
## saved story and the two routes the player can recall come from the server.

const Trail := preload("res://src/state/button_trail.gd")
const Meadow := preload("res://src/ui/button_meadow.gd")
const PAPER := preload("res://assets/ui/oldcraft_inspired/eloria_parchment.png")
const SIZE := Vector2(916, 574)
const GOLD := Color("ebc37a")
const PALE := Color("f3e9cd")
const INK := Color("392518")
const TAB_NAMES := ["The coat", "Herb beds", "Gate lamps", "Medicine", "The ward"]
const FINDS := ["brass buttons", "greens", "wicks", "bottles", "sparks"]
const ARROWS := {KEY_UP:"u", KEY_RIGHT:"r", KEY_DOWN:"d", KEY_LEFT:"l",
	KEY_W:"u", KEY_D:"r", KEY_S:"d", KEY_A:"l"}
const GUIDE := [
	"Tap a lit square or use the arrow keys. Tap a paw print to rewind.",
	"Hop over a low fence by tapping the rail or the square beyond.",
	"Enter a burrow to pop out of its twin. Both holes count as used.",
	"Cross the fence and use the burrows. Tap your trail to rewind.",
	"Each square can be used once. Try the rails and the burrows.",
]

var sender: Callable
var audio: Object
var reduced_motion: Callable
var board: Meadow
var trail: Trail
var pages: Array = []
var current := 0
var _sheet: Panel
var _serif: SystemFont
var _tabs: Array[Button] = []
var _legs: Array[Button] = []
var _progress: Label
var _source: Label
var _title: Label
var _voice: Label
var _prompt: Label
var _goal: Label
var _help: Label
var _undo: Button
var _restart: Button
var _hint: Button
var _next: Button
var _letter: Button
var _afterword: Label
var _job: Button
var _drafts: Dictionary = {}
var _goal_side := "a"
var _waiting := ""
var _timeout: Timer


func _ready() -> void:
	name = "ButtonsRun"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_serif = SystemFont.new()
	_serif.font_names = PackedStringArray(["Georgia", "Liberation Serif", "Noto Serif", "serif"])
	_timeout = Timer.new()
	_timeout.one_shot = true
	_timeout.wait_time = 8.0
	add_child(_timeout)
	_timeout.timeout.connect(func() -> void: failed("No reply yet. Reopen the trail to check your choice."))
	_build()
	resized.connect(_fit)
	_fit()
	hide()


func _fit() -> void:
	var factor := minf(1.0, minf((size.x - 16) / SIZE.x, (size.y - 16) / SIZE.y))
	_sheet.scale = Vector2.ONE * maxf(0.1, factor)
	_sheet.position = ((size - SIZE * _sheet.scale) * 0.5).round()
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("10171085"))


func _box(bg: Color, border: Color, radius := 4, width := 1) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(width)
	box.set_corner_radius_all(radius)
	box.set_content_margin_all(0)
	return box


func _label(parent: Control, id: String, rect: Rect2, px: int, color: Color, serif := false) -> Label:
	var label := Label.new()
	label.name = id
	label.position = rect.position
	label.size = rect.size
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", px)
	if serif:
		label.add_theme_font_override("font", _serif)
	parent.add_child(label)
	return label


func _button(id: String, caption: String, rect: Rect2, pressed: Callable) -> Button:
	var b := Button.new()
	b.name = id
	b.text = caption
	b.position = rect.position
	b.size = rect.size
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", 16)
	b.add_theme_color_override("font_color", PALE)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color("a49c86"))
	b.add_theme_stylebox_override("normal", _box(Color("302e26"), Color("816a43")))
	b.add_theme_stylebox_override("hover", _box(Color("52432d"), GOLD))
	b.add_theme_stylebox_override("pressed", _box(Color("70412a"), GOLD, 4, 2))
	b.add_theme_stylebox_override("hover_pressed", _box(Color("7b492b"), GOLD, 4, 2))
	b.add_theme_stylebox_override("disabled", _box(Color("24251f"), Color("4a4636")))
	b.add_theme_stylebox_override("focus", _box(Color.TRANSPARENT, Color("fff2bb"), 4, 2))
	b.pressed.connect(pressed)
	_sheet.add_child(b)
	return b


func _build() -> void:
	_sheet = Panel.new()
	_sheet.name = "WatchJournal"
	_sheet.size = SIZE
	add_child(_sheet)
	var cover := _box(Color("221f19"), Color("c19658"), 9, 2)
	cover.shadow_size = 17
	cover.shadow_color = Color("00000088")
	_sheet.add_theme_stylebox_override("panel", cover)
	var heading := _label(_sheet, "Heading", Rect2(24, 9, 295, 44), 30, GOLD, true)
	heading.text = "Button's Run"
	_progress = _label(_sheet, "Progress", Rect2(296, 12, 542, 40), 16, PALE)
	_progress.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_letter = _button("ReadLetter", "Ilyon's letter", Rect2(320, 15, 190, 34), _read_letter)
	_letter.tooltip_text = "A letter from the gate for finding both exits on every trail."
	_letter.hide()
	_button("Close", "×", Rect2(858, 15, 36, 34), close).tooltip_text = "Close (Esc). Reopen from Quests."
	for i in TAB_NAMES.size():
		var tab := _button("Trail" + str(i), TAB_NAMES[i], Rect2(22 + 176 * i, 61, 168, 38), choose_page.bind(i))
		tab.toggle_mode = true
		_tabs.append(tab)
	var frame := Panel.new()
	frame.position = Vector2(20, 112)
	frame.size = Vector2(493, 382)
	frame.add_theme_stylebox_override("panel", _box(Color("18170f"), Color("92784c"), 3, 2))
	_sheet.add_child(frame)
	board = Meadow.new()
	board.name = "Meadow"
	board.position = Vector2(4, 4)
	board.size = frame.size - Vector2(8, 8)
	board.picked.connect(pick)
	frame.add_child(board)
	var paper := TextureRect.new()
	paper.name = "Page"
	paper.texture = PAPER
	paper.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	paper.position = Vector2(524, 112)
	paper.size = Vector2(372, 382)
	paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sheet.add_child(paper)
	_source = _label(paper, "Job", Rect2(23, 15, 326, 22), 13, Color("724022"))
	_title = _label(paper, "StoryTitle", Rect2(22, 35, 330, 39), 25, INK, true)
	_voice = _label(paper, "Story", Rect2(23, 76, 326, 116), 16, INK)
	_voice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_voice.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_voice.add_theme_constant_override("line_spacing", 0)
	_afterword = _label(paper, "Letter", Rect2(23, 78, 326, 290), 16, INK)
	_afterword.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_afterword.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_afterword.add_theme_constant_override("line_spacing", 0)
	_afterword.hide()
	_prompt = _label(paper, "ExitPrompt", Rect2(22, 193, 330, 26), 14, INK)
	for side: String in ["a", "b"]:
		var leg := _button("Exit" + side.to_upper(), "", Rect2(543, 335 + _legs.size() * 72, 334, 68),
			_select_exit.bind(side))
		var marker := Panel.new()
		marker.position = Vector2(10, 16)
		marker.size = Vector2(36, 36)
		marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
		marker.add_theme_stylebox_override("panel", _box(Meadow.BERRY if side == "a" else Meadow.BROOK, GOLD, 18))
		leg.add_child(marker)
		var letter := _label(marker, "Letter", Rect2(0, 0, 36, 36), 21, Color.WHITE, true)
		letter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		letter.text = side.to_upper()
		_label(leg, "Place", Rect2(56, 4, 177, 25), 17, GOLD)
		var action := _label(leg, "Action", Rect2(220, 4, 102, 25), 13, PALE)
		action.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		var effect := _label(leg, "Effect", Rect2(56, 26, 271, 38), 14, PALE)
		effect.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		effect.add_theme_constant_override("line_spacing", -2)
		_legs.append(leg)
	_goal = _label(_sheet, "Goal", Rect2(23, 500, 562, 30), 18, GOLD)
	_help = _label(_sheet, "Help", Rect2(23, 530, 562, 28), 15, PALE)
	_undo = _button("Undo", "Undo", Rect2(595, 511, 86, 40), undo)
	_undo.tooltip_text = "Undo the last hop (Backspace)"
	_restart = _button("Restart", "Restart", Rect2(689, 511, 104, 40), restart)
	_restart.tooltip_text = "Start this trail again (R). Your saved exit stays in use."
	_job = _button("AskNash", "Ask Nash", Rect2(711, 511, 184, 40), _ask_for_job)
	_hint = _button("Hint", "Hint", Rect2(801, 511, 94, 40), hint)
	_hint.tooltip_text = "Show one helpful step (H). Select A or B to change the goal."
	_next = _button("Follow", "Next", Rect2(801, 511, 94, 40), _follow)
	_next.hide()


func receive(value: Dictionary) -> void:
	if value.view == "error":
		failed(value.message)
		return
	var saved: bool = value.view == "saved"
	if saved and (_waiting != value.focus or not visible):
		return
	_waiting = ""
	_timeout.stop()
	pages = value.pages
	var focus := Trail.KEYS.find(value.focus)
	if focus < 0:
		focus = 0
		for i in pages.size():
			if pages[i].has("grid") and pages[i].chosen == "":
				focus = i
				break
	if saved:
		_drafts.erase(value.focus)
		_sound("level_up", 1.2, 0.38)
		# The server keeps the first path to each exit. If we just took
		# a different one, let the final hop land on our actual trail.
		if trail != null and current == focus and trail.exit_id() == pages[focus].chosen:
			board.put_on(pages[0].chosen)
			_goal_side = "b" if trail.exit_id() == "a" else "a"
			_tabs_state()
			_update()
			return
	show()
	choose_page(focus)


func sync_link(value: Dictionary) -> void:
	# A quest reset can take a single page back while leaving others open.
	var available := int(value.get("available", 0))
	if available == 0 or pages.filter(func(page: Dictionary) -> bool: return page.has("grid")).size() > available:
		clear_session()


func clear_session() -> void:
	close()
	_drafts.clear()
	pages.clear()
	trail = null
	board.trail = null


func close() -> void:
	_waiting = ""
	_timeout.stop()
	hide()


func _sound(what: String, pitch: float, gain: float) -> void:
	if is_instance_valid(audio):
		audio.play(what, pitch, gain)


func _tabs_state() -> void:
	var unlocked := 0
	var solved := 0
	var exits := 0
	for i in pages.size():
		var tab := _tabs[i]
		var row: Dictionary = pages[i]
		var open := row.has("grid")
		var done: bool = open and row.chosen != ""
		tab.disabled = not _waiting.is_empty()
		tab.set_pressed_no_signal(current == i and not _afterword.visible)
		tab.text = TAB_NAMES[i] + ("  ✓" if done else "" if open else "  +")
		tab.tooltip_text = (str(row.title) if open else "Finish " + str(row.job) + " to unlock this trail.")
		if open:
			unlocked += 1
			solved += int(done)
			for option: Dictionary in row.exits.values():
				exits += int(option.path != "")
	_letter.visible = exits == 10
	_letter.disabled = not _waiting.is_empty() or _afterword.visible
	var lead := "More trails at Nash" if unlocked < 5 else "A letter at ten exits" if solved == 5 and exits < 10 else ""
	_progress.text = (lead + "     ·     " if lead else "") + "%d/5 trails     ·     %d/10 exits" % [solved, exits]


func choose_page(index: int) -> void:
	if not _waiting.is_empty():
		return
	current = index
	_afterword.hide()
	_voice.show()
	_prompt.show()
	for leg in _legs:
		leg.show()
	_next.hide()
	var row: Dictionary = pages[current]
	var locked := not row.has("grid")
	_job.visible = locked
	for button: Button in [_hint, _undo, _restart]:
		button.visible = not locked
	trail = null if locked else Trail.new(row.grid)
	if locked:
		board.show_trail(null, row.key, pages[0].chosen, true)
		_tabs_state()
		_preview(row)
		return
	if _drafts.has(row.key):
		trail.restore(_drafts[row.key])
	elif row.chosen != "":
		trail.restore(row.exits[row.chosen].path)
	_goal_side = "b" if row.chosen == "a" else "a"
	board.show_trail(trail, row.key, pages[0].chosen,
		reduced_motion.is_valid() and reduced_motion.call())
	_tabs_state()
	_update()


func _read_letter() -> void:
	if not _letter.visible or _letter.disabled:
		return
	trail = null
	board.show_trail(null, "letter", pages[0].chosen, true)
	for element: Control in [_voice, _prompt, _undo, _hint, _restart, _job, _legs[0], _legs[1]]:
		element.hide()
	_source.text = "FROM THE GATE WARDEN"
	_title.text = "A place on the roll"
	_afterword.text = ("You showed him ten ways home. He showed me an eleventh. Straight through the mess tent.\n\n"
		+ "I put Button on the watch roll today. Left two lines under his name in case he brings friends.\n\n"
		+ "The clerk asked who trained him. I put your name there, too.\n\n"
		+ "— Ilyon")
	_afterword.show()
	_goal.text = "Ten exits    ·    Both ways home"
	_help.text = "This letter stays in the journal. The watch still uses your choices."
	_tabs_state()
	_next.text = "Back"
	_next.tooltip_text = "Back to your trail (N)."
	_next.show()
	_sound("ui_click", 1.0, 0.3)


func _next_page() -> int:
	# Play an open trail first. Otherwise show the next dispatch. Once
	# all five are played, point to a page with an undiscovered ending.
	for i in pages.size():
		if pages[i].has("grid") and pages[i].chosen == "":
			return i
	for i in pages.size():
		if not pages[i].has("grid"):
			return i
	for offset in range(1, pages.size() + 1):
		var i := (current + offset) % pages.size()
		if pages[i].exits.a.path == "" or pages[i].exits.b.path == "":
			return i
	return -1


func _follow() -> void:
	if not _next.visible:
		return
	if _afterword.visible:
		choose_page(current)
		return
	var index := _next_page()
	if index < 0:
		_read_letter()
	elif index == current:
		_select_exit(_goal_side)
	else:
		choose_page(index)


func _preview(row: Dictionary) -> void:
	_source.text = "IN PROGRESS" if row.active else "DISPATCH   ·   NASH"
	_title.text = row.job
	_voice.text = row.story
	_prompt.text = "Unlocks help at the gate in wave %d" % current
	for i in _legs.size():
		var leg := _legs[i]
		var option: Dictionary = row.exits["ab"[i]]
		leg.disabled = true
		leg.get_node("Place").text = option.name
		leg.get_node("Effect").text = option.effect
		leg.get_node("Action").text = ""
		leg.tooltip_text = "Finish " + str(row.job) + " to play " + str(row.title) + "."
		leg.add_theme_stylebox_override("disabled", _box(Color("383328"), Color("64552c")))
	_goal.text = "Next trail    ·    " + str(row.title)
	_help.text = ("XP left    ·    " + str(row.reward)) if row.reward else "Finish this dispatch to open the trail."
	_job.text = "Track job" if row.active else "Ask Nash"
	_job.tooltip_text = "Follow this dispatch." if row.active else "Review this job with Nash or mark him on the map."


func _ask_for_job() -> void:
	if trail != null or not _job.visible:
		return
	if sender.is_valid() and sender.call("#tutorial button job " + Trail.KEYS[current]) == OK:
		close()
	else:
		_help.text = "Could not reach the watch. Try again."


func _update(note := "") -> void:
	var row: Dictionary = pages[current]
	var pending := not _waiting.is_empty()
	var finished := trail.exit_id() != "" and not pending
	_source.text = str(row.job).to_upper() if not finished else "TRAIL COMPLETE"
	_title.text = row.title
	_voice.text = row.exits[row.chosen].ending if finished else row.story
	_prompt.text = ("Night watch   ·   Wave %d" % current if current else "Button's scarf") + ("   ·   Change any time" if finished else "   ·   Choose either exit")
	for index in _legs.size():
		var leg := _legs[index]
		var side := "ab"[index]
		var option: Dictionary = row.exits[side]
		var known: bool = not option.path.is_empty()
		var selected: bool = row.chosen == side
		leg.disabled = pending or (finished and selected)
		leg.get_node("Place").text = option.name
		leg.get_node("Effect").text = option.effect
		leg.get_node("Action").text = (("IN USE" if selected else "SWITCH" if known else "TRY " + side.to_upper())
			if finished else ("HINT  " + side.to_upper()))
		leg.tooltip_text = ("This is your saved choice." if finished and selected else
			"Use this route again." if finished and known else
			"Try the other exit." if finished else "Point out the next hop toward " + str(option.name) + ".")
		if selected:
			leg.add_theme_stylebox_override("disabled", _box(Color("304431"), Color("64552c"), 5, 2))
	_goal.text = "%d/%d %s    ·    %s" % [trail.found, trail.total, FINDS[current],
		"Reach flag A or B" if trail.found == trail.total else "Collect them all, then reach either flag"]
	_help.text = note if note != "" else GUIDE[current]
	if pending:
		_goal.text = "Saving your trail…"
		_help.text = "Waiting for the watch."
	elif finished:
		_goal.text = "Saved    ·    " + str(row.exits[row.chosen].name)
		_help.text = "Reopen Button's Run from Quests." if not current else \
			"At the gate, light the signal with Button for help in wave %d." % current
	elif note == "":
		var stuck := true
		for direction: String in trail.links[trail.at]:
			if trail.legal(direction):
				stuck = false
				break
		if stuck:
			_help.text = "Dead end. Undo or tap a paw print to go back."
		elif trail.found == trail.total:
			_help.text = "Your exit sets the plan. You can change it later."
	_undo.disabled = pending or trail.moves.is_empty()
	_restart.disabled = pending or trail.moves.is_empty()
	_restart.text = "Run again" if finished else "Restart"
	_hint.disabled = pending or finished
	_hint.text = "Hint " + _goal_side.to_upper()
	_hint.visible = not finished
	_next.visible = finished
	if finished:
		var index := _next_page()
		_next.text = "Letter" if index < 0 else "Try " + _goal_side.to_upper() if index == current else "Next"
		_next.tooltip_text = ("Read Ilyon's letter (N)." if index < 0 else
			"Try the other exit (N)." if index == current else "See " + str(pages[index].title) + " (N).")


func pick(index: int) -> void:
	if trail == null or not _waiting.is_empty() or index == trail.at:
		return
	if trail.tracks.has(index):
		_rewind(trail.tracks[index])
		return
	if trail.exit_id() != "":
		return
	for direction: String in trail.links[trail.at]:
		var step: Vector2i = trail.links[trail.at][direction]
		if step.x == index or (trail.cells[index] == "=" and
				trail.coord(trail.at) + Trail.DIR[direction] == trail.coord(index)):
			_move(direction)
			return
	if trail.cells[index] in ["a", "b"]:
		_select_exit(trail.cells[index])
	else:
		_update("Move to a lit square beside Button. Tap a paw print to rewind.")


func _move(direction: String) -> void:
	if not _waiting.is_empty() or trail.exit_id() != "":
		return
	if not trail.legal(direction):
		var target: Vector2i = trail.links[trail.at].get(direction, Vector2i(-1, -1))
		if target.x >= 0 and trail.tracks.has(target.x):
			_update("Already on your trail. Tap a paw print or use Backspace to rewind.")
		elif target.x >= 0 and trail.cells[target.x] in ["a", "b"]:
			_update("Find all the " + FINDS[current] + " before leaving.")
		else:
			_update("The hedge is too high. Look for a lit square.")
		return
	var before := trail.found
	trail.advance(direction)
	board.marked = -1
	board.hop()
	var key: String = pages[current].key
	if trail.exit_id() != "":
		# Closing before the reply must not leave a draft hiding the save.
		_drafts.erase(key)
		_submit(trail.moves)
		return
	_drafts[key] = trail.moves
	if trail.found > before:
		_sound("item_pickup", 1.0 + 0.09 * trail.found, 0.46)
	else:
		_sound("ui_click", 1.18 + 0.07 * (trail.moves.length() % 2), 0.2)
	_update()


func _submit(moves: String) -> void:
	_waiting = pages[current].key
	_tabs_state()
	_update()
	_timeout.start()
	if not sender.is_valid() or sender.call("#tutorial button " + _waiting + " " + moves) != OK:
		failed("Could not reach the watch. Try the exit again.")


func failed(message: String) -> void:
	_waiting = ""
	_timeout.stop()
	if not visible or trail == null:
		return
	if trail.exit_id() != "":
		_rewind(trail.moves.length() - 1)
	_tabs_state()
	_update(message)


func _select_exit(side: String) -> void:
	if not _waiting.is_empty():
		return
	_goal_side = side
	if trail.exit_id() != "":
		var option: Dictionary = pages[current].exits[side]
		if not option.path.is_empty():
			_submit(option.path)
			return
		restart()
	hint()


func undo() -> void:
	_rewind(trail.moves.length() - 1)


func restart() -> void:
	_rewind(0)


func _rewind(count: int) -> void:
	if not _waiting.is_empty():
		return
	trail.rewind(count)
	_drafts[pages[current].key] = trail.moves
	board.marked = -1
	board.refresh()
	_update()


func hint() -> void:
	if _hint.disabled:
		return
	var next := trail.hint(_goal_side)
	board.marked = next
	board.queue_redraw()
	var action := "Hop to the gold ring."
	if next < 0:
		action = "Try another approach."
	elif trail.tracks.has(next):
		action = "Tap the ring to rewind to the last fork."
	elif trail.cells[next] == "o":
		action = "Enter the marked burrow."
	elif trail.coord(next).distance_to(trail.coord(trail.at)) > 1.5:
		action = "Hop over the fence to the gold ring."
	_update("Exit " + _goal_side.to_upper() + "    ·    " + action)


func handle_key(event: InputEventKey) -> bool:
	if not event.pressed:
		return false
	var key := event.keycode if event.keycode else event.physical_keycode
	if event.echo:
		return ARROWS.has(key) and trail != null
	if key == KEY_ESCAPE or event.is_action_pressed("cancel"):
		close()
	elif key >= KEY_1 and key <= KEY_5:
		choose_page(key - KEY_1)
	elif key == KEY_N and _next.visible:
		_follow()
	elif trail == null:
		return false
	elif ARROWS.has(key):
		_move(ARROWS[key])
	elif key == KEY_BACKSPACE:
		undo()
	elif key == KEY_R:
		restart()
	elif key == KEY_H:
		hint()
	else:
		return false
	return true
