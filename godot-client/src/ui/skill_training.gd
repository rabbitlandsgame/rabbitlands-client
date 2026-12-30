extends MarginContainer
## One skill at a time, with the server's current offer alongside an exercise
## the player can try independently. Browsing never accepts or tracks a job.

signal selection_changed
signal watch_requested(skill: String)
signal story_requested(skill: String)
signal job_requested(skill: String)
signal visit_requested(skill: String, clear: bool)
signal practice_requested(skill: String, recipe: int)

const Projects := preload("res://src/ui/skill_projects.gd")
const XPTable := preload("res://src/state/experience_curve.gd")
const SkillProgress := preload("res://src/ui/hud_skill_progress.gd")
const TextColors := preload("res://src/ui/text_colors.gd")

var selected := "harvesting"
var _book: ManufacturingCatalog
var _grouped: Callable
var _buttons := {}
var _list: ScrollContainer
var _body: ScrollContainer
var _heading: Label
var _modifier: Label
var _icon: TextureRect
var _watch: Button
var _progress: ProgressBar
var _goal: Label
var _kind: Label
var _title: Label
var _reward: Label
var _objective: Label
var _job: Button
var _visit: Button
var _marked := false
var _projects: Projects
var _chance: Label
var _ready_in_pack: Callable
var _item_icon: Callable
var _tip: Label
var _project: Label
var _materials: Label
var _practice: Button
var _story: Button
var _recipe := -1
var _method := ""

func configure(book: ManufacturingCatalog, grouped: Callable, ready_in_pack := Callable(),
		item_icon := Callable()) -> void:
	_ready_in_pack = ready_in_pack
	_item_icon = item_icon
	name = "Training"
	_book = book
	_grouped = grouped
	for edge in ["left", "right", "top", "bottom"]:
		add_theme_constant_override("margin_" + edge, 8)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 12)
	add_child(columns)
	_list = _scroll(columns)
	_list.custom_minimum_size.x = 199
	var skills := _column(_list, 3)
	var group := ButtonGroup.new()
	for key in EloriaProtocol.TRAINING_SKILLS:
		var button := Button.new()
		button.name = key.capitalize()
		button.button_group = group
		button.toggle_mode = true
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.icon = SubjectIcons.icon_for(key)
		button.expand_icon = true
		button.add_theme_constant_override("icon_max_width", 24)
		button.add_theme_constant_override("h_separation", 7)
		button.add_theme_font_size_override("font_size", 15)
		button.text = key.capitalize()
		button.custom_minimum_size.y = 32
		button.pressed.connect(select_skill.bind(key))
		skills.add_child(button)
		var rank := _label(button, "Rank", "stats_heading", 14, false)
		rank.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		rank.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		rank.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
		rank.offset_left = -40
		rank.offset_right = -10
		rank.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_buttons[key] = button
	_body = _scroll(columns)
	_body.size_flags_horizontal = SIZE_EXPAND_FILL
	var content := _column(_body, 6)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	content.add_child(header)
	_icon = TextureRect.new()
	header.add_child(_icon)
	_heading = _label(header, "Skill", "stats_heading", 21, false)
	_heading.size_flags_horizontal = SIZE_EXPAND_FILL
	_modifier = _label(header, "Modifier", "stats_heading", 17, false)
	_watch = Button.new()
	_watch.name = "Watch"
	_watch.pressed.connect(func() -> void: watch_requested.emit(selected))
	header.add_child(_watch)
	_progress = SkillProgress.new()
	_progress.name = "LevelProgress"
	_progress.custom_minimum_size.y = 12
	_progress.max_value = 1.0
	_progress.step = 0.0
	content.add_child(_progress)
	_goal = _label(content, "Goal", "party_text", 15)

	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color("181811b0")
	style.border_color = Color("99764a")
	style.border_width_left = 3
	style.set_content_margin_all(11)
	panel.add_theme_stylebox_override("panel", style)
	content.add_child(panel)
	var card := _column(panel, 5)
	var row := HBoxContainer.new()
	card.add_child(row)
	var identity := _column(row, 2)
	_kind = _label(identity, "Status", "stats_heading", 13)
	_title = _label(identity, "Title", "quest_active", 18)
	var actions := HBoxContainer.new()
	card.add_child(actions)
	_visit = Button.new()
	_visit.name = "Visit"
	_visit.pressed.connect(func() -> void: visit_requested.emit(selected, _marked))
	_visit.hide()
	actions.add_child(_visit)
	_job = Button.new()
	_job.name = "Job"
	_job.size_flags_vertical = SIZE_SHRINK_CENTER
	_job.pressed.connect(func() -> void: job_requested.emit(selected))
	actions.add_child(_job)
	_reward = _label(card, "Reward", "stats_spend", 15)
	_objective = _label(card, "Objective", "party_text", 15)

	var practice := HBoxContainer.new()
	content.add_child(practice)
	var caption := _label(practice, "Practice", "stats_heading", 13, false)
	caption.text = "PRACTICE"
	caption.size_flags_horizontal = SIZE_EXPAND_FILL
	_story = Button.new()
	_story.name = "Story"
	_story.text = "Find a story"
	_story.hide()
	_story.pressed.connect(func() -> void: story_requested.emit(selected))
	practice.add_child(_story)
	_practice = Button.new()
	_practice.name = "Open"
	_practice.pressed.connect(func() -> void: practice_requested.emit(selected, _recipe))
	practice.add_child(_practice)
	_projects = Projects.new()
	_projects.selected.connect(func() -> void: selection_changed.emit())
	content.add_child(_projects)
	_project = _label(content, "Recipe", "stats_pending", 15)
	_chance = _label(content, "Chance", "party_text", 14)
	_materials = _label(content, "Materials", "party_muted", 14)
	_tip = _label(content, "Tip", "party_text", 15)

static func _scroll(parent: Control) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	parent.add_child(scroll)
	return scroll

static func _column(parent: Control, gap: int) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", gap)
	parent.add_child(column)
	return column

static func _label(parent: Control, node_name: String, role: String, size_px: int, wrap := true) -> Label:
	var label := Label.new()
	label.name = node_name
	if wrap:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", size_px)
	TextColors.bind(label, role)
	parent.add_child(label)
	return label

func select_skill(key: String) -> void:
	if not _buttons.has(key):
		return
	selected = key
	_body.scroll_vertical = 0
	_list.ensure_control_visible.call_deferred(_buttons[key])
	selection_changed.emit()

static func _level(key: String, stats: Dictionary) -> int:
	return int(stats.get(key + "_base", stats.get(key, 0)))

func refresh(page: Dictionary, stats: Dictionary, earned: int, watched: String, guide: Dictionary,
		can_browse := false, visit_label := "") -> void:
	_story.visible = can_browse
	_story.tooltip_text = "Look for an open island story offering %s XP." % selected.capitalize()
	for key: String in _buttons:
		var button: Button = _buttons[key]
		button.set_pressed_no_signal(key == selected)
		var rank := button.get_node("Rank") as Label
		var base := _level(key, stats)
		var current := int(stats.get(key, base))
		rank.text = str(current)
		TextColors.bind(rank, TextColors.stat_role(current, base, "stats_heading"))
		var info: Dictionary = page.skills[key]
		button.tooltip_text = str(info.get("title", info.tip))
	var level := _level(selected, stats)
	var capped := level >= XPTable.max_level_for(selected)
	var start := XPTable.for_level(level)
	var target := XPTable.for_level(level + 1)
	var left := maxi(0, target - earned) if not capped else 0
	var effective := int(stats.get(selected, level))
	_heading.text = "%s  ·  Level %d" % [selected.capitalize(), level]
	_modifier.visible = effective != level
	_modifier.text = "%+d" % (effective - level)
	_modifier.tooltip_text = "Current level %d" % effective
	TextColors.bind(_modifier, TextColors.stat_role(effective, level, "stats_heading"))
	_icon.texture = SubjectIcons.icon_for(selected)
	_watch.disabled = watched == selected
	_watch.text = "Watching XP" if _watch.disabled else "Watch XP"
	_watch.tooltip_text = "Show this skill on the experience bar"
	_progress.value = 1.0 if capped else clampf(float(earned - start) / float(target - start), 0.0, 1.0)
	_goal.text = ("Max level    ·    %s XP earned" % _grouped.call(earned) if capped else
		"%s XP to level %d    ·    %s / %s XP" % [_grouped.call(left), level + 1,
			_grouped.call(earned), _grouped.call(target)])
	var row: Dictionary = page.skills[selected]
	var finished := {}
	for job: Dictionary in page.get("finished", {}).values():
		if selected in job.skills:
			finished = job
			break
	_visit.visible = row.has("contact")
	if _visit.visible:
		_marked = visit_label.contains(str(row.contact))
		_visit.text = "Clear route" if _marked else "Find " + str(row.contact)
		_visit.tooltip_text = ("Remove the route to this job" if _marked else
			"Mark the route to %s. You can hear the offer before deciding." % row.contact)
	if page.mode == "opening":
		_show_opening(page.opening, guide)
	else:
		_show_job(row, str(page.mode), level, earned, finished)
	_show_practice(row, left, effective, page.mode == "open", not finished.is_empty())

func _show_opening(opening: Dictionary, guide: Dictionary) -> void:
	_kind.text = "GETTING STARTED"
	_title.text = "Help for the Watchpost"
	_job.visible = true
	_reward.visible = true
	_reward.text = str(opening.reward) + " at hand-in"
	_objective.visible = true
	_job.text = "Ask Nash"
	_job.tooltip_text = "Speak to Nash nearby or mark him on your map"
	match opening.status:
		"active":
			_job.text = "Show guide"
			_job.tooltip_text = "Show your current Watchpost objective"
			_objective.text = str(guide.hint) if guide.get("tutorial") == "watchpost" and guide.has("hint") \
				else "Follow the guide to finish Ilyon's dressing. Then choose a job in any skill."
		"skipped":
			_objective.text = "Ask Nash by the beacon to finish the quest you skipped. Your progress is saved."
		_:
			_objective.text = "Take the field kit from Nash by the beacon and make a Bandage for Ilyon. Then choose a job in any skill."

func _show_job(row: Dictionary, mode: String, level: int, earned: int, finished: Dictionary) -> void:
	_job.visible = row.has("id")
	_reward.visible = row.has("id") and int(row.xp) > 0
	_objective.visible = true
	if not _job.visible:
		_kind.text = "LANDFALL"
		if not finished.is_empty():
			_kind.text = "COMPLETED IN LANDFALL"
			_title.text = finished.title
			_objective.text = finished.memory
		elif mode == "away":
			_title.text = "Jobs at the beacon"
			_objective.text = "Return to Nash in Landfall when you are ready to take on a dispatch."
		else:
			_title.text = "No current job for " + selected.capitalize()
			_objective.text = "Try the practice below or pick another skill to see Nash's other jobs."
		return
	var active: bool = row.active
	_kind.text = ("SIDE JOB" if row.side else "DISPATCH") + ("   ·   IN PROGRESS" if active else "   ·   LANDFALL")
	_title.text = row.title
	_job.text = "Track job" if active else "Ask Nash"
	_job.tooltip_text = ("Show this job in the guide and on the map" if active
		else "See the offer nearby or mark Nash on your map")
	_objective.text = str(row.get("objective", row.get("goal", "")))
	_objective.visible = not _objective.text.is_empty()
	var xp := int(row.xp)
	_reward.text = "+%s %s XP%s" % [_grouped.call(xp), selected.capitalize(), " left" if active else ""]
	var projected := level
	while projected < XPTable.max_level_for(selected) and earned + xp >= XPTable.for_level(projected + 1):
		projected += 1
	if projected > level:
		_reward.text += "   ·   Enough for level %d" % projected

## One output can train two different skills (Bandage), or have several
## methods in a single skill (Quartz Lens). Prefer the beginner's method.
static func recipe_for(book: ManufacturingCatalog, skill: String, output: String) -> int:
	if output.is_empty():
		return -1
	var best := -1
	for index in book.count():
		var recipe := book.recipe(index)
		if recipe.skill != skill or recipe.output != output:
			continue
		if best == -1 or int(recipe.level) < int(book.recipe(best).level):
			best = index
	return best

func _show_practice(row: Dictionary, left: int, level: int, open: bool, finished: bool) -> void:
	_tip.text = row.tip
	var method := selected + "/" + str(row.project)
	_projects.hide()
	if open and (finished or row.has("id")) and not row.get("active", false) and not str(row.project).is_empty():
		var pick := _projects.refresh(selected, _book, level, str(row.project), finished,
			recipe_for, _ready_in_pack, _item_icon)
		if pick >= 0 and _projects.visible:
			_recipe = pick
			_method = ""
			_tip.text = _projects.purpose(selected, pick)
	if not _projects.visible and _method != method:
		_method = method
		_recipe = recipe_for(_book, selected, row.project)
	_project.visible = _recipe >= 0
	_chance.visible = _recipe >= 0
	_materials.visible = _recipe >= 0
	_practice.visible = _recipe >= 0 or selected in ["magic", "summoning"]
	match selected:
		"magic": _practice.text = "Open spellbook"
		"summoning": _practice.text = "Open Summoning"
		_: _practice.text = "Open recipe"
	if _recipe < 0:
		return
	var recipe := _book.recipe(_recipe)
	_chance.text = load("res://src/ui/companion_book.gd").chances(recipe, level)
	if _ready_in_pack.is_valid() and selected != "summoning":
		_chance.text += "   ·   " + ("Ready to make" if _ready_in_pack.call(_recipe) else "Check supplies")
	var xp := int(recipe.experience)
	_project.text = "%s   ·   %d base XP" % [recipe.output, xp]
	if xp > 0 and left > 0:
		var count := ceili(float(left) / xp)
		_project.text += "   ·   %s %s to level up" % [_grouped.call(count),
			"success" if count == 1 else "successes"]
	_project.tooltip_text = "Estimate at base XP. Bonuses and quest rewards can change this."
	var costs: Array[String] = []
	for ingredient: Dictionary in recipe.ingredients:
		costs.append("%d %s" % [int(ingredient.quantity), ingredient.name])
	for tool: Dictionary in recipe.tools:
		costs.append(tool.name)
	if int(recipe.food) > 0:
		costs.append("%d food" % int(recipe.food))
	if int(recipe.mana) > 0:
		costs.append("%d ether" % load("res://src/ui/companion_book.gd").ether(recipe))
	_materials.text = "  ·  ".join(costs)
