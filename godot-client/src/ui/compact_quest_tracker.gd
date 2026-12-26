extends PanelContainer
## Shared quest chrome. It changes presentation only; owners dispatch actions.
const TextColors := preload("res://src/ui/text_colors.gd")
const Placement := preload("res://src/ui/quest_tracker_placement.gd")
const MENU_MARKS := {
	"map": '<path d="M2 5L7 3L13 5L18 3V15L13 17L7 15L2 17Z M7 3V15M13 5V17"/>',
	"instructions": '<path d="M10 5C7 3 4 3 2 4v12c3-1 5-1 8 1m0-12c3-2 6-2 8-1v12c-3-1-5-1-8 1V5z"/>',
	"replay": '<path d="M4 8a6.5 6.5 0 1 1 0 5M4 3v5h5"/>',
	"leave": '<path d="M8 3H3v14h5M10 6l5 4-5 4M6 10h10"/>',
	"hide": '<path d="M2 2l16 16M8 4c5-1 8 3 10 6-1 2-2 3-4 4M5 5c-1 1-2 3-3 5 2 3 5 6 8 6l2-.2"/><path d="M8 8a3 3 0 0 0 4 4"/>',
	"untrack": '<path d="M5 8V3h10v14l-5-3-5 3v-5M2 10h7"/>'}
static var _menu_icons: Dictionary = {}
signal compact_toggled(value: bool)
signal map_requested()
signal journal_requested()
signal instructions_toggled(value: bool)
signal replay_requested()
signal hide_requested()
signal untrack_requested()
signal encounter_leave_requested()
## The count on the card went up; `complete` when it reached its target.
signal progress_ticked(complete: bool)

const BORDER := Color("9f8a53")
const GROUND := Color("13282cf5")
## What the counter flashes to when it ticks, and the card when it completes.
const TICK_FLASH := Color("ffd24a")
const DONE_BORDER := Color("ffe08a")
const DONE_GROUND := Color("274a3ef5")
const TICK_SOUND := "ui_click"
## The player's reduced-motion preference, shared by every card: the bar
## then jumps to its value instead of sliding. Main keeps it current.
static var reduced_motion := false
static var _tick_sound_msec := -1000000

var heading: Label
var objective: Label
var journal_button: Button
var objective_button: Button
var collapse: Button
var more: Button
var map_button: Button
var counter: Label
var secondary: Label
var shortcut: Button
var cargo: Label
var progress: ProgressBar
var details: VBoxContainer
var details_scroll: ScrollContainer
var details_close: Button
var recovery_slot: VBoxContainer
var instructions_button: Button
var replay_button: Button
var hide_button: Button
var untrack_button: Button
var encounter_leave_button: Button
var encounter_leave_menu_button: Button
var alert_label: Label
var _column: VBoxContainer
var _meta: HBoxContainer
var _ribbon_counter: Label
var _menu: PanelContainer
var _compact := false
var _details_open := false
var _complete := false
var _replay_ready := false
var _replay_retry := false
var _signature := ""
var _exit_signature := ""
var _exit_divider: HSeparator
var _fit_queued := false
var _detail_region: VBoxContainer
var _detail_header: HBoxContainer
var _detail_rule: HSeparator
var _own_details_scroll := true
var _minimap: Control
var _automatic_placement := false
var _preferred_origin := Vector2.INF
var _last_placed_origin := Vector2.INF
var _panel_style: StyleBoxFlat
var _shown_title := ""
var _shown_ratio := -1.0
var _shown_count := -1
var _bar_target := -1.0
var _bar_tween: Tween
var _flash_tween: Tween

func _ready() -> void:
	configure()
	if not get_viewport().size_changed.is_connected(_queue_fit): get_viewport().size_changed.connect(_queue_fit)

func configure() -> void:
	if heading != null: return
	mouse_filter = Control.MOUSE_FILTER_STOP
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color = GROUND
	style.border_color = BORDER
	style.set_border_width_all(1); style.set_corner_radius_all(6)
	style.content_margin_left = 11; style.content_margin_right = 11
	style.content_margin_top = 8; style.content_margin_bottom = 8
	add_theme_stylebox_override("panel",style)
	_panel_style = style
	_column = VBoxContainer.new(); _column.add_theme_constant_override("separation",5)
	add_child(_column)
	var header := HBoxContainer.new(); header.add_theme_constant_override("separation",5)
	_column.add_child(header)
	collapse = Button.new(); collapse.name = "CollapseQuest"
	collapse.text = "▾"; collapse.flat = true
	collapse.custom_minimum_size = Vector2(22,24)
	collapse.pressed.connect(func() -> void: compact_toggled.emit(not _compact))
	header.add_child(collapse)
	heading = Label.new(); heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	heading.add_theme_font_size_override("font_size",13)
	TextColors.bind(heading,"guide_heading"); header.add_child(heading)
	journal_button = _text_link(heading, "OpenQuestJournal")
	journal_button.pressed.connect(func() -> void:
		close_more()
		journal_requested.emit())
	_ribbon_counter = Label.new(); _ribbon_counter.add_theme_font_size_override("font_size",12)
	_ribbon_counter.add_theme_color_override("font_color",Color("e9c36f")); header.add_child(_ribbon_counter)
	map_button = Button.new()
	map_button.name = "QuestMap"
	map_button.icon = _menu_icon("map")
	map_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	TextColors.bind(map_button, "guide_heading", "icon_normal_color")
	map_button.flat = true
	map_button.custom_minimum_size = Vector2(28, 24)
	map_button.tooltip_text = "View map"
	map_button.hide()
	map_button.pressed.connect(func() -> void: close_more(); map_requested.emit())
	header.add_child(map_button)
	more = Button.new(); more.name = "QuestMore"; more.text = "More"; more.flat = true
	more.add_theme_font_size_override("font_size",12)
	more.custom_minimum_size.y = 24
	more.tooltip_text = "Instructions, Replay scene, Hide and Untrack"
	more.pressed.connect(func() -> void: close_more() if _menu.visible else open_more())
	header.add_child(more)
	objective = Label.new(); objective.name = "QuestNextAction"
	objective.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	objective.max_lines_visible = 2; objective.text_overrun_behavior = TextServer.OVERRUN_TRIM_WORD_ELLIPSIS
	objective.add_theme_font_size_override("font_size",14); _column.add_child(objective)
	objective_button = _text_link(objective, "ToggleQuestInstructions")
	objective_button.pressed.connect(func() -> void:
		close_more()
		instructions_toggled.emit(not _details_open))
	progress = ProgressBar.new(); progress.name = "QuestProgress"
	progress.show_percentage = false; progress.custom_minimum_size.y = 4
	var track := StyleBoxFlat.new(); track.bg_color = Color("34504a"); track.set_corner_radius_all(2)
	var fill := StyleBoxFlat.new(); fill.bg_color = Color("81b894"); fill.set_corner_radius_all(2)
	progress.add_theme_stylebox_override("background",track); progress.add_theme_stylebox_override("fill",fill)
	_column.add_child(progress)
	_meta = HBoxContainer.new(); _meta.add_theme_constant_override("separation",8); _column.add_child(_meta)
	# The count and the destination share the space *beside* the action.
	# A long location must never squeeze a short count into a vertical stack.
	var facts := VBoxContainer.new()
	facts.add_theme_constant_override("separation", 1)
	facts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	facts.alignment = BoxContainer.ALIGNMENT_CENTER
	_meta.add_child(facts)
	counter = Label.new(); counter.name = "QuestCounter"
	counter.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; counter.add_theme_font_size_override("font_size",12)
	facts.add_child(counter)
	secondary = Label.new(); secondary.add_theme_font_size_override("font_size",12)
	secondary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	secondary.add_theme_color_override("font_color",Color("bac8c2")); facts.add_child(secondary)
	shortcut = Button.new()
	shortcut.name = "QuestShortcut"
	shortcut.add_theme_font_size_override("font_size",13)
	shortcut.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	shortcut.custom_minimum_size.y = 30
	TextColors.bind(shortcut, "ui_bright")
	for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
		var face := StyleBoxFlat.new()
		face.bg_color = Color("1b3836") if state == "normal" else Color("29504a") if state == "hover" else Color("0e211e")
		face.set_corner_radius_all(5)
		face.set_border_width_all(1)
		face.border_color = BORDER if state == "normal" else DONE_BORDER
		face.content_margin_left = 10
		face.content_margin_right = 10
		shortcut.add_theme_stylebox_override(state, face)
	shortcut.size_flags_horizontal = Control.SIZE_SHRINK_END
	shortcut.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	shortcut.hide()
	_meta.add_child(shortcut)
	cargo = Label.new(); cargo.name = "QuestCarriedCargo"
	cargo.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cargo.add_theme_font_size_override("font_size",12)
	cargo.add_theme_color_override("font_color",Color("bac8c2")); _column.add_child(cargo)
	alert_label = Label.new(); alert_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	alert_label.add_theme_font_size_override("font_size",12)
	alert_label.add_theme_color_override("font_color",Color("ffb39c")); _column.add_child(alert_label)
	encounter_leave_button = Button.new(); encounter_leave_button.name = "LeaveCompletedEncounter"
	encounter_leave_button.custom_minimum_size.y = 32
	encounter_leave_button.add_theme_font_size_override("font_size",13)
	encounter_leave_button.pressed.connect(func() -> void: encounter_leave_requested.emit())
	encounter_leave_button.hide(); _column.add_child(encounter_leave_button)
	recovery_slot = VBoxContainer.new(); recovery_slot.name = "QuestRecovery"; _column.add_child(recovery_slot)
	_detail_region = VBoxContainer.new(); _detail_region.name = "InstructionsFoldout"
	_detail_region.add_theme_constant_override("separation",6); _column.add_child(_detail_region)
	_detail_rule = HSeparator.new()
	var detail_line := StyleBoxLine.new(); detail_line.color = Color("53665e"); detail_line.thickness = 1
	_detail_rule.add_theme_stylebox_override("separator",detail_line); _detail_region.add_child(_detail_rule)
	_detail_header = HBoxContainer.new(); _detail_region.add_child(_detail_header)
	var detail_title := Label.new(); detail_title.text = "Instructions"
	detail_title.add_theme_font_size_override("font_size",13); TextColors.bind(detail_title,"guide_heading")
	detail_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL; _detail_header.add_child(detail_title)
	details_close = Button.new(); details_close.name = "CloseInstructions"; details_close.text = "×"
	details_close.flat = true; details_close.custom_minimum_size = Vector2(24,24)
	details_close.tooltip_text = "Close instructions and keep the quest card visible."
	details_close.pressed.connect(func() -> void:
		if not _complete: instructions_toggled.emit(false); more.grab_focus())
	_detail_header.add_child(details_close)
	details_scroll = ScrollContainer.new(); details_scroll.name = "InstructionsScroll"
	details_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_detail_region.add_child(details_scroll)
	details = VBoxContainer.new(); details.name = "QuestInstructions"
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.add_theme_constant_override("separation",6); details_scroll.add_child(details)
	_menu = PanelContainer.new(); _menu.name = "QuestMoreMenu"; _menu.set_as_top_level(true)
	_menu.z_as_relative = false; _menu.z_index = 245; _menu.hide()
	var menu_style := StyleBoxFlat.new(); menu_style.bg_color = Color("193237")
	menu_style.border_color = Color("89916b"); menu_style.set_border_width_all(1)
	menu_style.set_corner_radius_all(5); menu_style.set_content_margin_all(5)
	_menu.add_theme_stylebox_override("panel",menu_style); add_child(_menu)
	var actions := VBoxContainer.new(); actions.add_theme_constant_override("separation",2); _menu.add_child(actions)
	instructions_button = _menu_button(actions,"Instructions","Read the full objective and use its work controls.","instructions")
	replay_button = _menu_button(actions,"Replay scene","Replay the current cinematic without changing quest progress.","replay")
	var divider := HSeparator.new()
	var line := StyleBoxLine.new(); line.color = Color("53665e"); line.thickness = 1
	divider.add_theme_stylebox_override("separator",line); actions.add_child(divider)
	hide_button = _menu_button(actions,"Hide","Hide this card while keeping the quest tracked. Reopen it from Quests.","hide")
	untrack_button = _menu_button(actions,"Untrack","Stop following this quest. Your progress stays saved in Quests.","untrack")
	_exit_divider = HSeparator.new(); _exit_divider.add_theme_stylebox_override("separator",line); actions.add_child(_exit_divider); _exit_divider.hide()
	encounter_leave_menu_button = _menu_button(actions,"Pause and leave","Return to the public map. Completed progress is kept.","leave")
	encounter_leave_menu_button.name = "LeaveQuestEncounter"; encounter_leave_menu_button.hide()
	encounter_leave_menu_button.pressed.connect(func() -> void: close_more(); encounter_leave_requested.emit())
	instructions_button.name = "QuestInstructions"; replay_button.name = "QuestReplay"
	hide_button.name = "HideQuest"; untrack_button.name = "UntrackQuest"
	instructions_button.toggle_mode = true
	instructions_button.pressed.connect(func() -> void: close_more(); instructions_toggled.emit(not _details_open))
	replay_button.pressed.connect(func() -> void:
		if _replay_ready: close_more(); replay_requested.emit())
	hide_button.pressed.connect(func() -> void: close_more(); hide_requested.emit())
	untrack_button.pressed.connect(func() -> void: close_more(); untrack_requested.emit())
	visibility_changed.connect(func() -> void:
		if not is_visible_in_tree(): close_more())
	resized.connect(func() -> void:
		if _menu.visible: _place_more())
	minimum_size_changed.connect(_queue_fit)
	set_process(false)

## Keep the title's ellipsis and the objective's two-line wrap. A transparent
## button gives both labels ordinary click, touch and keyboard activation.
func _text_link(label: Label, node_name: String) -> Button:
	var link := Button.new()
	link.name = node_name
	link.flat = true
	link.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var underline := StyleBoxFlat.new()
	underline.draw_center = false
	underline.border_color = BORDER
	underline.border_width_bottom = 1
	for state: String in ["hover", "pressed", "hover_pressed", "focus"]:
		link.add_theme_stylebox_override(state, underline)
	link.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	label.add_child(link)
	link.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return link


static func _menu_icon(identity: String) -> Texture2D:
	if not _menu_icons.has(identity):
		var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 20 20"><g fill="none" stroke="white" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">%s</g></svg>' % MENU_MARKS[identity]
		var image := Image.new()
		if image.load_svg_from_string(svg) != OK: return null
		_menu_icons[identity] = ImageTexture.create_from_image(image)
	return _menu_icons[identity]

func _menu_button(parent: VBoxContainer, label: String, hint: String, mark: String) -> Button:
	var button := Button.new(); button.text = label; button.tooltip_text = hint
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT; button.flat = true
	button.icon = _menu_icon(mark)
	button.add_theme_constant_override("h_separation",10)
	button.add_theme_constant_override("icon_max_width",16)
	for state: String in ["icon_normal_color","icon_hover_color","icon_pressed_color","icon_hover_pressed_color"]:
		button.add_theme_color_override(state,Color("e9c36f"))
	button.add_theme_color_override("icon_disabled_color",Color("80948d"))
	button.add_theme_font_size_override("font_size",14)
	button.custom_minimum_size.y = 34; parent.add_child(button)
	return button

func set_encounter_exit(action: Dictionary = {}) -> void:
	configure()
	var label := str(action.get("label",""))
	var complete := bool(action.get("complete",false))
	var signature := JSON.stringify(action)
	encounter_leave_button.text = label
	encounter_leave_button.tooltip_text = str(action.get("tooltip",""))
	encounter_leave_button.visible = not label.is_empty() and complete
	encounter_leave_menu_button.text = label
	encounter_leave_menu_button.tooltip_text = str(action.get("tooltip",""))
	encounter_leave_menu_button.visible = not label.is_empty() and not complete
	_exit_divider.visible = encounter_leave_menu_button.visible
	more.tooltip_text = "Instructions, Replay scene, Pause and leave, Hide and Untrack" if encounter_leave_menu_button.visible \
		else "Instructions, Replay scene, Hide and Untrack"
	if signature != _exit_signature:
		_exit_signature = signature; reset_size(); _queue_fit()
	if _menu.visible: _place_more()

func apply_presentation(title: String, summary: Dictionary, compact: bool, details_open: bool,
		replay_ready := false, replay_retry := false, complete := false) -> void:
	configure()
	_compact = compact and not complete; _details_open = details_open or complete; _complete = complete
	_replay_ready = replay_ready; _replay_retry = replay_retry
	var action := str(summary.get("objective",title))
	var amount := str(summary.get("counter",""))
	var carried := str(summary.get("cargo",""))
	var shipment := amount + ("\n" if not amount.is_empty() and not carried.is_empty() else "") + carried
	var ribbon_action := str(summary.get("ribbon_objective",""))
	if ribbon_action.is_empty(): ribbon_action = action
	heading.text = ribbon_action if _compact else title
	heading.tooltip_text = title + "\n" + str(summary.get("full_objective",action))
	journal_button.visible = not complete
	journal_button.tooltip_text = heading.tooltip_text + "\nOpen in Quests"
	heading.add_theme_font_size_override("font_size",18 if complete else 13)
	objective.text = action; objective.tooltip_text = str(summary.get("full_objective",action))
	objective_button.tooltip_text = objective.tooltip_text + ("\nClose instructions" if _details_open else "\nRead instructions")
	objective.visible = not _compact and not complete and not action.is_empty()
	counter.text = amount; counter.tooltip_text = shipment; counter.visible = not amount.is_empty()
	secondary.text = str(summary.get("secondary","")); secondary.visible = not secondary.text.is_empty()
	cargo.text = carried; cargo.visible = not _compact and not complete and not carried.is_empty()
	cargo.tooltip_text = carried + "\nIn transit. Only deliveries count as secured stock."
	shortcut.text = str(summary.get("shortcut",""))
	shortcut.visible = not shortcut.text.is_empty()
	shortcut.tooltip_text = str(summary.get("shortcut_tip",""))
	map_button.visible = not _compact and not complete and bool(summary.get("show_map", false))
	_meta.visible = not _compact and not complete and (counter.visible or secondary.visible or shortcut.visible)
	_ribbon_counter.text = str(summary.get("ribbon_counter",amount)); _ribbon_counter.tooltip_text = shipment
	_ribbon_counter.visible = _compact and not amount.is_empty()
	# Allow a useful objective to keep room even with a long resource counter.
	_ribbon_counter.custom_minimum_size.x = 108 if _ribbon_counter.visible else 0
	_ribbon_counter.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_ribbon_counter.size_flags_horizontal = Control.SIZE_SHRINK_END
	progress.visible = not _compact and not complete and float(summary.get("progress",-1)) >= 0
	_show_progress(title,float(summary.get("progress",-1)),amount)
	progress.tooltip_text = shipment
	var challenge := str(summary.get("challenge", ""))
	alert_label.text = str(summary.get("alert", ""))
	var optional := alert_label.text.is_empty() and not challenge.is_empty()
	if optional:
		alert_label.text = challenge
	alert_label.add_theme_color_override("font_color", Color("b8dbb5") if optional else Color("ffb39c"))
	alert_label.visible = not complete and not alert_label.text.is_empty() and not (optional and _compact)
	details.visible = _details_open
	_detail_region.visible = _details_open
	_detail_header.visible = not complete; _detail_rule.visible = not complete
	collapse.visible = not complete; more.visible = not complete
	for button: Button in [instructions_button,replay_button,hide_button,untrack_button]: button.visible = not complete
	collapse.text = "▸" if _compact else "▾"
	collapse.tooltip_text = "Expand quest card" if _compact else "Collapse to quest ribbon"
	more.text = "⋯" if _compact else "More"
	instructions_button.set_pressed_no_signal(_details_open)
	replay_button.disabled = not replay_ready
	replay_button.text = "Retry scene" if replay_retry else "Replay scene"
	replay_button.tooltip_text = "Retry the interrupted cinematic. Your progress is saved." if replay_retry \
		else "Replay the current cinematic without changing quest progress." if replay_ready else "No scene is ready to replay yet."
	if complete: close_more()
	var signature := title + JSON.stringify(summary) + str([_compact,_details_open,complete])
	if signature != _signature:
		_signature = signature; reset_size(); _queue_fit()
	if _menu.visible: _place_more()

## Set the bar, and make a count that went up felt: the bar slides to its new
## value, the counter flashes, a soft tick sounds, and the card pulses once
## when the count is complete. Only a rise on the quest already showing
## counts; a card that has just appeared, or changed quest, simply shows
## where things stand. A card that states no ratio is judged by the first
## number of its counter ("3 / 10", "3 of 5 braces").
func _show_progress(title: String, ratio: float, amount: String) -> void:
	ratio = clampf(ratio,-1,1)
	var count := _first_number(amount)
	var rose := title == _shown_title and not title.is_empty() and (
		ratio > _shown_ratio + 0.0001 if ratio >= 0 and _shown_ratio >= 0
		else count > _shown_count and _shown_count >= 0 and ratio < 0 and _shown_ratio < 0)
	var done := ratio >= 1.0 if ratio >= 0 else false
	_shown_title = title; _shown_ratio = ratio; _shown_count = count
	var target := maxf(ratio,0) * 100
	if rose and is_visible_in_tree():
		_tick(target,done)
	elif not is_equal_approx(target,_bar_target):
		# Not a rise: no slide. An unchanged value leaves a slide to finish.
		if _bar_tween != null and _bar_tween.is_valid(): _bar_tween.kill()
		progress.value = target
	_bar_target = target

func _tick(target: float, done: bool) -> void:
	if _bar_tween != null and _bar_tween.is_valid(): _bar_tween.kill()
	if reduced_motion or not progress.visible:
		progress.value = target
	else:
		_bar_tween = create_tween()
		_bar_tween.tween_property(progress,"value",target,0.35) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if _flash_tween != null and _flash_tween.is_valid(): _flash_tween.kill()
	_flash_tween = create_tween().set_parallel(true)
	for label: Label in [counter,_ribbon_counter]:
		label.modulate = TICK_FLASH
		_flash_tween.tween_property(label,"modulate",Color.WHITE,0.7)
	if done:
		# One pulse of the whole card: colour, not size, so the card stays put
		# wherever the layout has placed and scaled it.
		_panel_style.border_color = DONE_BORDER; _panel_style.bg_color = DONE_GROUND
		_flash_tween.tween_property(_panel_style,"border_color",BORDER,0.9)
		_flash_tween.tween_property(_panel_style,"bg_color",GROUND,0.9)
	progress_ticked.emit(done)
	# Two cards may show the same quest (the journal's and the HUD's): one tick.
	var now := Time.get_ticks_msec()
	if now - _tick_sound_msec < 150: return
	_tick_sound_msec = now
	var app := get_node_or_null("/root/AppState")
	if app != null and app.has_signal("sound_requested"):
		app.emit_signal("sound_requested",{"name":TICK_SOUND,"gain":0.6,"pitch":1.5 if done else 1.25})

static func _first_number(text: String) -> int:
	var digits := ""
	for index: int in text.length():
		var letter := text[index]
		if letter >= "0" and letter <= "9": digits += letter
		elif letter == "," and not digits.is_empty(): continue
		elif not digits.is_empty(): break
	return int(digits) if not digits.is_empty() else -1

func _queue_fit() -> void:
	if _fit_queued: return
	_fit_queued = true
	_finish_fit.call_deferred()

func _finish_fit() -> void:
	_fit_queued = false
	if details_scroll != null and _own_details_scroll:
		var limit := minf(240,details_height_budget(get_viewport_rect().size.y-56))
		details_scroll.custom_minimum_size.y = minf(details.get_combined_minimum_size().y,limit)
	reset_size()
	if _automatic_placement: _place_automatically()

## Reserve the actual header/recovery height, rather than assuming all quests
## have the same chrome. Owners with an existing scroll use the same budget.
func details_height_budget(card_height: float) -> float:
	var body := details_scroll.get_combined_minimum_size().y
	var chrome := maxf(0,get_combined_minimum_size().y-body) if _details_open else 150.0
	var scale_y := maxf(0.01,absf(get_global_transform().get_scale().y))
	return maxf(32,card_height/scale_y-chrome)

func set_minimap(control: Control, automatic := false) -> void:
	_minimap = control
	_automatic_placement = automatic
	set_process(_automatic_placement or more_is_open())
	_queue_fit()

func _placement_bounds() -> Rect2:
	var area := get_viewport_rect().grow(-8)
	area.size.y = maxf(1,area.size.y-WindowDrag.RESERVED_BOTTOM_BAR)
	return area

func _minimap_obstacles() -> Array[Rect2]:
	var result: Array[Rect2] = []
	if not is_instance_valid(_minimap) or not _minimap.is_visible_in_tree(): return result
	var bounds := _minimap.get_global_rect()
	var labels := _minimap.get_node_or_null("HudMinimapLabels") as Control
	if labels != null and labels.is_visible_in_tree() and labels.has_method("drawn_bounds"):
		bounds = bounds.merge(labels.get_global_transform() * (labels.call("drawn_bounds") as Rect2))
	result.append(bounds)
	return result

func avoid_minimap_overlap() -> void:
	global_position = Placement.place(get_global_rect(),_placement_bounds(),_minimap_obstacles()).position

func _place_automatically() -> void:
	if not is_inside_tree() or not is_visible_in_tree(): return
	if not global_position.is_equal_approx(_last_placed_origin): _preferred_origin = global_position
	var preferred := get_global_rect(); preferred.position = _preferred_origin
	global_position = Placement.place(preferred,_placement_bounds(),_minimap_obstacles()).position
	_last_placed_origin = global_position

func use_details_scroll(enabled: bool) -> void:
	configure()
	_own_details_scroll = enabled
	details_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if enabled else ScrollContainer.SCROLL_MODE_DISABLED
	if not enabled: details_scroll.custom_minimum_size.y = 0
	_queue_fit()

func open_more() -> void:
	if _complete or not is_visible_in_tree(): return
	if has_meta(WindowStack.STACK_META): WindowStack.activate(self)
	_menu.show(); _place_more(); instructions_button.grab_focus()
	set_process(true)

func close_more() -> void:
	if _menu == null or not _menu.visible: return
	var focused := get_viewport().gui_get_focus_owner()
	var held := focused != null and _menu.is_ancestor_of(focused)
	_menu.hide()
	set_process(_automatic_placement)
	if held and is_visible_in_tree() and more.visible: more.grab_focus()

func more_is_open() -> bool:
	return _menu != null and _menu.visible

func _process(_delta: float) -> void:
	if _automatic_placement: _place_automatically()
	if more_is_open(): _place_more()

func _place_more() -> void:
	var area := get_viewport().get_visible_rect().grow(-8)
	_menu.custom_minimum_size.x = minf(184,area.size.x)
	_menu.reset_size()
	var button := more.get_global_rect()
	var target := Vector2(button.end.x - _menu.size.x,button.end.y + 5)
	if target.y + _menu.size.y > area.end.y: target.y = button.position.y - _menu.size.y - 5
	_menu.global_position = target.clamp(area.position,(area.end - _menu.size).max(area.position))

func _input(event: InputEvent) -> void:
	if not more_is_open(): return
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_ESCAPE:
			close_more(); get_viewport().set_input_as_handled()
		elif event.keycode in [KEY_UP,KEY_DOWN]:
			var enabled: Array[Button] = []
			for button: Button in [instructions_button,replay_button,hide_button,untrack_button]:
				if not button.disabled: enabled.append(button)
			var index := enabled.find(get_viewport().gui_get_focus_owner())
			enabled[posmod(index + (1 if event.keycode == KEY_DOWN else -1),enabled.size())].grab_focus()
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed \
			and not _menu.get_global_rect().has_point(event.position) and not more.get_global_rect().has_point(event.position):
		close_more()
