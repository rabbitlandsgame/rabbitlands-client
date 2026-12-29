extends PanelContainer
## Gilded ledger. The server supplies every category, threshold, reward and
## worn title. Only navigation, filtering and paging are local choices.
signal title_requested(title: String)

const Art := preload("res://src/ui/leaderboard_art.gd")
const GOLD := Color("efc581")
const TEXT := Color("f4e4c9")
const MUTED := Color("d1c0a6")
const GREEN := Color("a5d69c")
const PAGE_SIZE := 5
const WINDOW := Vector2(1040, 684)
const SUBJECTS := {
	"Combat": "combat", "Trials": "overall", "Gathering": "gathering",
	"Crafting": "manufacturing", "Quests": "books", "Exploration": "maps",
	"Mastery": "perks", "Society": "utility", "Feats": "commerce",
}
const EMBLEMS := {
	"first_blood": "mirror", "culler": "lucky hitter", "thinner_of_herds": "dancing",
	"hardened": "eagle eye", "undaunted": "artificer", "wolfsbane": "trophy hunter",
	"antler_and_ash": "lucky archer", "stonebreaker": "two handed wielding",
	"drakebane": "life stealing", "grave_quiet": "bone eater", "giant_feller": "giantslayer",
	"wall_of_the_city": "standard bearer",
}

var header: Label
var tabs: VBoxContainer
var rows: VBoxContainer
var title_picker: OptionButton
var search: LineEdit
var filter: OptionButton
var _total_bar: ProgressBar
var _percent: Label
var _category: Label
var _count: Label
var _status: Label
var _matches: Label
var _page_number: Label
var _next: Button
var _previous: Button
var _scroll: ScrollContainer
var _entries: Array = []
var _section := ""
var _page := 0
var _built := false

func _ready() -> void:
	name = "Achievements"
	z_index = 26
	hide()
	add_theme_stylebox_override("panel", _box("171411", "bb924d", 6, 6))
	get_viewport().size_changed.connect(_fit)
	_fit()

func _fit() -> void:
	var available := get_viewport_rect().size - Vector2(WindowDrag.RESERVED_RIGHT_RAIL, WindowDrag.RESERVED_BOTTOM_BAR)
	var room := (available - Vector2(14, 14)).max(Vector2.ONE)
	# Keep the header and the navigation together on narrow viewports.
	size = Vector2(WINDOW.x, clampf(room.y, 656.0, WINDOW.y))
	scale = Vector2.ONE * minf(1.0, minf(room.x / size.x, room.y / size.y))
	WindowDrag.place_default(self, ((available - size * scale) / 2.0).round())

func _draw() -> void:
	Art.frame(self, GOLD)

static func _box(fill: String, edge: String, x := 0, y := 0, curve := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(fill)
	if not edge.is_empty():
		s.border_color = Color(edge)
		s.set_border_width_all(1)
	s.set_content_margin_all(y)
	s.content_margin_left = x
	s.content_margin_right = x
	s.set_corner_radius_all(curve)
	return s

static func _add(parent: Node, child: Control, expand := false) -> void:
	if expand:
		child.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(child)

static func _line(parent: Node, gap: int) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", gap)
	_add(parent, line)
	return line

static func _text(parent: Node, value: String, pixels := 15, tint := TEXT, heading := false) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", tint)
	if heading:
		label.add_theme_font_override("font", Art.title_font())
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_add(parent, label)
	return label

static func _picture(parent: Node, texture: Texture2D, pixels: int) -> TextureRect:
	var picture := TextureRect.new()
	picture.texture = texture
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.custom_minimum_size = Vector2.ONE * pixels
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_add(parent, picture)
	return picture

static func _style(button: Button, back := "17120f") -> void:
	button.add_theme_stylebox_override("normal", _box(back, "73532f", 9, 5, 3))
	button.add_theme_stylebox_override("hover", _box("49331d", "bd945d", 9, 5, 3))
	button.add_theme_stylebox_override("pressed", _box("53361d", "d6a55b", 9, 5, 3))
	button.add_theme_stylebox_override("hover_pressed", button.get_theme_stylebox("pressed"))
	button.add_theme_color_override("font_color", TEXT)
	button.add_theme_color_override("font_pressed_color", GOLD)
	button.add_theme_color_override("font_hover_pressed_color", GOLD)
	button.add_theme_font_size_override("font_size", 15)

static func _meter(bar: ProgressBar, value: int, target: int, finished := false) -> void:
	bar.show_percentage = false
	bar.max_value = maxi(1, target)
	bar.value = clampi(value, 0, target)
	bar.custom_minimum_size = Vector2(0, 7)
	bar.add_theme_stylebox_override("background", _box("0e0b0a", "", 0, 0, 3))
	var fill := _box("84b273" if finished else "dfae58", "", 0, 0, 3)
	fill.border_color = Color("b3dba6") if finished else Color("ffdb8f")
	fill.border_width_top = 1
	bar.add_theme_stylebox_override("fill", fill)

func _banner(body: VBoxContainer) -> void:
	var area := PanelContainer.new()
	area.add_theme_stylebox_override("panel", _box("271b12", "a88045", 0, 0))
	_add(body, area)
	var scenery := "res://assets/ui/start_screen/02-amberwood-lantern-path-poster.jpg"
	if ResourceLoader.exists(scenery) or FileAccess.file_exists(scenery):
		var art := _picture(area, Art.texture(scenery), 0)
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		art.modulate = Color(1, 0.85, 0.66, 0.28)
		art.clip_contents = true
	var pad := MarginContainer.new()
	for side: String in ["left", "right"]:
		pad.add_theme_constant_override("margin_" + side, 21)
	_add(area, pad)
	var line := _line(pad, 16)
	line.custom_minimum_size.y = 92
	line.mouse_filter = Control.MOUSE_FILTER_STOP
	WindowDrag.attach(self, line)
	var brand := CenterContainer.new()
	_add(line, brand)
	_picture(brand, Art.texture("res://assets/ui/hud-borders/laurel.png"), 70)
	_picture(brand, Art.texture("res://assets/branding/rabbitlands-mark-64.png"), 42)
	var words := VBoxContainer.new()
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	_add(line, words, true)
	_text(words, "R A B B I T   L A N D S", 12, GOLD)
	_text(words, "Achievements", 29, Color("ffe1a6"), true)
	_add(line, Control.new(), true)
	var tally := VBoxContainer.new()
	tally.custom_minimum_size.x = 200
	tally.alignment = BoxContainer.ALIGNMENT_CENTER
	tally.add_theme_constant_override("separation", 7)
	_add(line, tally)
	var summary := _line(tally, 8)
	header = _text(summary, "")
	header.name = "AchievementsHeader"
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_percent = _text(summary, "", 15, GOLD)
	_add(tally, _total_bar)
	_add(line, Control.new(), true)
	_text(line, "Wearing", 15, MUTED)
	title_picker.name = "TitlePicker"
	title_picker.fit_to_longest_item = false
	title_picker.custom_minimum_size.x = 184
	title_picker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_picker.clip_text = true
	_style(title_picker)
	title_picker.add_theme_color_override("font_color", GOLD)
	title_picker.item_selected.connect(_choose_title)
	_add(line, title_picker)
	var close := Button.new()
	close.text = "×"
	close.tooltip_text = "Close"
	close.custom_minimum_size = Vector2(32, 32)
	close.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_style(close)
	close.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	close.pressed.connect(hide)
	var close_pad := MarginContainer.new()
	close_pad.add_theme_constant_override("margin_top", 9)
	_add(line, close_pad)
	_add(close_pad, close)

func _build() -> void:
	_built = true
	tabs = VBoxContainer.new()
	rows = VBoxContainer.new()
	title_picker = OptionButton.new()
	search = LineEdit.new()
	filter = OptionButton.new()
	_total_bar = ProgressBar.new()
	_next = Button.new()
	_previous = Button.new()
	_scroll = ScrollContainer.new()
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 0)
	_add(self, body)
	_banner(body)
	var main := _line(body, 0)
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var left := PanelContainer.new()
	left.custom_minimum_size.x = 218
	left.add_theme_stylebox_override("panel", _box("211b15", "614829", 10, 14))
	_add(main, left)
	var nav := VBoxContainer.new()
	nav.add_theme_constant_override("separation", 12)
	_add(left, nav)
	_text(nav, "  CATEGORIES", 14, GOLD, true)
	var categories := ScrollContainer.new()
	categories.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	categories.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_add(nav, categories)
	tabs.name = "Categories"
	tabs.add_theme_constant_override("separation", 4)
	_add(categories, tabs, true)
	var right := PanelContainer.new()
	right.add_theme_stylebox_override("panel", _box("161310", "614829", 19, 12))
	_add(main, right, true)
	var book := VBoxContainer.new()
	book.add_theme_constant_override("separation", 10)
	_add(right, book)
	var tools := _line(book, 12)
	tools.custom_minimum_size.y = 43
	_category = _text(tools, "", 22, GOLD, true)
	_count = _text(tools, "", 15, MUTED)
	_add(tools, Control.new(), true)
	for label: String in ["All", "In progress", "Earned", "Titles"]:
		filter.add_item(label)
	_style(filter)
	filter.item_selected.connect(func(_i: int) -> void: _show_page(0))
	filter.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_add(tools, filter)
	search.name = "Search"
	search.placeholder_text = "Search"
	search.clear_button_enabled = true
	search.custom_minimum_size = Vector2(183, 34)
	search.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	search.add_theme_stylebox_override("normal", _box("100e0c", "725532", 10, 4, 3))
	search.add_theme_font_size_override("font_size", 15)
	search.add_theme_color_override("font_placeholder_color", MUTED)
	search.text_changed.connect(func(_s: String) -> void: _show_page(0))
	search.text_submitted.connect(func(_s: String) -> void: search.release_focus())
	_add(tools, search)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_add(book, _scroll)
	rows.name = "AchievementsBody"
	rows.add_theme_constant_override("separation", 7)
	_add(_scroll, rows, true)
	var foot := _line(book, 10)
	_matches = _text(foot, "", 14, MUTED)
	_status = _text(foot, "", 14, GOLD)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.clip_text = true
	_previous.text = "‹"
	_next.text = "›"
	for arrow: Button in [_previous, _next]:
		_style(arrow)
		arrow.custom_minimum_size.x = 32
		arrow.pressed.connect(_move_page.bind(1 if arrow == _next else -1))
		arrow.tooltip_text = "Next page" if arrow == _next else "Previous page"
	_add(foot, _previous)
	_page_number = _text(foot, "")
	_add(foot, _next)
	_fit()

func sync(catalog: Dictionary) -> void:
	if not _built:
		_build()
	_entries = catalog.get("entries", [])
	var sections: Dictionary = {}
	var completed := 0
	var worn := str(catalog.get("worn_title", ""))
	var chosen := 0
	title_picker.clear()
	title_picker.add_item("(none)")
	title_picker.set_item_metadata(0, "none")
	for entry: Dictionary in _entries:
		var group := str(entry.get("category", ""))
		var totals: Vector2i = sections.get(group, Vector2i.ZERO)
		totals.y += 1
		if bool(entry.get("done", false)):
			completed += 1
			totals.x += 1
			var title := str(entry.get("title", ""))
			if not title.is_empty():
				var i := title_picker.item_count
				title_picker.add_item(title)
				title_picker.set_item_metadata(i, title)
				if title == worn:
					chosen = i
		sections[group] = totals
	title_picker.select(chosen)
	title_picker.disabled = title_picker.item_count <= 1
	title_picker.tooltip_text = title_picker.get_item_text(chosen)
	_status.text = ""
	header.text = "No achievements yet" if _entries.is_empty() else "%d of %d earned" % [completed, _entries.size()]
	_percent.text = "%d%%" % roundi(100.0 * completed / maxi(1, _entries.size()))
	_meter(_total_bar, completed, _entries.size())
	if not sections.has(_section):
		_section = str(sections.keys()[0]) if not sections.is_empty() else ""
		search.clear()
		filter.select(0)
		_page = 0
	_clear(tabs)
	for group: String in sections:
		var button := Button.new()
		button.name = "Page" + group
		button.toggle_mode = true
		button.text = group
		button.icon = SubjectIcons.icon_for(SUBJECTS.get(group, "all"))
		button.add_theme_constant_override("icon_max_width", 28)
		button.add_theme_constant_override("h_separation", 9)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size.y = 47
		_style(button, "211b15")
		button.add_theme_stylebox_override("normal", _box("211b15", "", 9, 5))
		var active := _box("50361f", "c99752", 9, 5)
		active.border_width_left = 4
		button.add_theme_stylebox_override("pressed", active)
		button.add_theme_stylebox_override("hover_pressed", active)
		button.pressed.connect(_choose_section.bind(group))
		_add(tabs, button)
		var score := _text(button, "%d/%d" % [sections[group].x, sections[group].y], 13, MUTED)
		score.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
		score.offset_left -= 9
		score.offset_right -= 9
	_choose_section(_section, true)

static func _clear(parent: Node) -> void:
	for c: Node in parent.get_children():
		parent.remove_child(c)
		c.queue_free()

func _choose_section(group: String, refresh := false) -> void:
	_section = group
	if not refresh:
		search.clear()
	for button: Button in tabs.get_children():
		button.set_pressed_no_signal(button.text == group)
	_category.text = group
	_show_page(_page if refresh else 0, refresh)

func _choose_title(index: int) -> void:
	var wanted := str(title_picker.get_item_metadata(index))
	_status.text = "Updating title…"
	title_requested.emit(wanted)

func title_failed(reason: String) -> void:
	_status.text = "Could not update title. " + reason

func _matches_filter(entry: Dictionary) -> bool:
	var done := bool(entry.get("done", false))
	match filter.selected:
		1:
			if done: return false
		2:
			if not done: return false
		3:
			if str(entry.get("title", "")).is_empty(): return false
	var query := search.text.strip_edges()
	return query.is_empty() or str(entry.get("name", "")).containsn(query) \
		or str(entry.get("description", "")).containsn(query) or str(entry.get("title", "")).containsn(query)

func _move_page(delta: int) -> void:
	_show_page(_page + delta)

func _show_page(number: int, refresh := false) -> void:
	var matches: Array[Dictionary] = []
	var done := 0
	var total := 0
	for entry: Dictionary in _entries:
		if str(entry.get("category", "")) != _section:
			continue
		total += 1
		done += int(bool(entry.get("done", false)))
		if _matches_filter(entry):
			matches.append(entry)
	_count.text = "%d / %d" % [done, total]
	var pages := maxi(1, ceili(float(matches.size()) / PAGE_SIZE))
	_page = clampi(number, 0, pages - 1)
	_page_number.text = "%d / %d" % [_page + 1, pages]
	_previous.disabled = _page == 0
	_next.disabled = _page == pages - 1
	_matches.text = "1 achievement" if matches.size() == 1 else "%d achievements" % matches.size()
	if not refresh:
		_scroll.scroll_vertical = 0
	_clear(rows)
	if matches.is_empty() and not _entries.is_empty():
		_text(rows, "No matches in this category.", 16, MUTED)
	for i: int in range(_page * PAGE_SIZE, mini((_page + 1) * PAGE_SIZE, matches.size())):
		_add_row(matches[i])

func _add_row(entry: Dictionary) -> void:
	var key := str(entry.get("key", ""))
	var done := bool(entry.get("done", false))
	var value := int(entry.get("progress", 0))
	var target := maxi(1, int(entry.get("target", 1)))
	var reward := str(entry.get("title", ""))
	var row := PanelContainer.new()
	row.name = "Achievement" + key
	row.custom_minimum_size.y = 81
	var fill := "202419" if done else "262018"
	var resting := _box(fill, "4d3d27", 14, 7, 2)
	var highlight := _box("2b321e" if done else "352819", "a17d41", 14, 7, 2)
	row.add_theme_stylebox_override("panel", resting)
	row.mouse_entered.connect(row.add_theme_stylebox_override.bind("panel", highlight))
	row.mouse_exited.connect(row.add_theme_stylebox_override.bind("panel", resting))
	_add(rows, row)
	var line := _line(row, 15)
	line.name = "Line"
	var seal := PanelContainer.new()
	seal.custom_minimum_size = Vector2(46, 46)
	seal.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	seal.add_theme_stylebox_override("panel", _box("19150f", "916939", 6, 6, 23))
	_add(line, seal)
	var crest := PerkIcons.icon_for(EMBLEMS.get(key, ""))
	if crest == null:
		crest = Art.subject(SUBJECTS.get(_section, "all"))
	_picture(seal, crest, 32)
	var words := VBoxContainer.new()
	words.name = "Words"
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override("separation", 1)
	_add(line, words, true)
	var title := _text(words, str(entry.get("name", "")), 17, Color("f7dfb3"), true)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var detail := _text(words, str(entry.get("description", "")), 14, MUTED)
	detail.name = "Description"
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if not reward.is_empty():
		var gift := _text(words, ("✦  Title earned  ·  " if done else "✦  Title  ·  ") + reward, 14, GOLD)
		gift.name = "Grants"
		gift.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var tally := VBoxContainer.new()
	tally.name = "Tally"
	tally.alignment = BoxContainer.ALIGNMENT_CENTER
	tally.custom_minimum_size.x = 138
	tally.add_theme_constant_override("separation", 7)
	_add(line, tally)
	var count := _text(tally, "✓  Earned" if done else "%d / %d" % [value, target], 15, GREEN if done else TEXT)
	count.name = "Count"
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	count.tooltip_text = "%d / %d" % [value, target]
	count.mouse_filter = Control.MOUSE_FILTER_PASS
	var bar := ProgressBar.new()
	bar.name = "Progress"
	_meter(bar, value, target, done)
	_add(tally, bar)
