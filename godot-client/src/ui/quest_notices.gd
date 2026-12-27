extends Control
## The "Quest complete" banner and the small notices that fade by themselves.
##
## Both are for a glance: neither takes a click, a key or the focus, so the
## spell wheel, the technique ring and a fight carry on underneath. The banner
## says a quest is finished and lists what the server said it paid, one line a
## reward. A notice is one line of news (a count that moved, the next step, an
## achievement) that used to stop play in a window with an OK button. Whatever
## is shown here stays in the chat log or the journal's field notes.
##
## Nothing runs per frame: a tween shows and removes each one, and this node
## never processes. Main places it over the HUD and hands it the audio
## director, the reduced-motion preference and the HUD parts to keep clear of.

signal read_field_notes(title: String)
signal achievement_shown(achievement: String)

const Discovery := preload("res://src/ui/discovery_notice.gd")
const TextColors := preload("res://src/ui/text_colors.gd")
const QuestSentences := preload("res://src/state/quest_sentences.gd")

const BANNER_WIDTH := 400.0
const NOTICE_WIDTH := 480.0
## The most notices on screen at once; a fourth replaces the oldest.
const NOTICE_LIMIT := 3
## Finished quests waiting their turn; more than this and the oldest is left
## to the chat log.
const BANNER_QUEUE_LIMIT := 4
## A canvas shorter than this (a small window, a large interface scale) has no
## room above the character for the tall banner, so it keeps the short one.
const SHORT_CANVAS := 560.0
const EDGE := 12.0
const GAP := 6.0
## Nothing is pushed below this share of the canvas height: the character
## stands in the middle, and a fight is fought there.
const TOP_SHARE := 0.34
const SOUND_COMPLETE := "level_up"
## Things that land together are one moment: a quest that pays a level and
## an achievement chimes once, not three times on top of itself.
const CHIME_GAP_MSEC := 700

var banner: PanelContainer
var banner_heading: Label
var banner_title: Label
var banner_rule: HSeparator
var banner_rewards: VBoxContainer
const MountCoats := preload("res://src/mounts/mount_coats.gd")
var _earned_line := ""
var banner_visit: Label
var notices: VBoxContainer
## The audio director, or anything with its `play(name, pitch, gain)`.
var audio: Object
## Returns true when the player asked for less motion.
var reduced_motion: Callable
## Returns the rectangles (global) of the HUD parts on screen.
var obstacles: Callable
## Sends a chat command: a notice's button uses it.
var sender: Callable
## Opens the current map if the player can use it now.
var training_map: Callable
var training_contact: Callable
var visit_trainer: Callable
var _shown_route := ""
## Seconds a banner or a notice stays at full strength. Tests shorten them.
var banner_hold := 3.4
var notice_hold := 5.0
var _app: Node
var _queue: Array[Dictionary] = []
var _showing: Dictionary = {}
var _recent_gains: Array[Dictionary] = []
var _paid_xp: Dictionary = {}
var _sheet_levels: Dictionary = {}
var _banner_tween: Tween
var _banner_short := false
var _single_line := false
var _chime_msec := -1000000
var _layout_queued := false
var _reading_windows: Array[Control] = []
var _normal_z: int
var _serif: SystemFont

func _ready() -> void:
	name = "QuestNotices"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
	set_process(false)
	get_viewport().size_changed.connect(_queue_layout)
	_app = get_node_or_null("/root/AppState")
	if _app != null:
		_app.quest_completed.connect(show_completion)
		_app.sheet_replaced.connect(_sheet_replaced)
		_app.notice_requested.connect(show_notice)
		_app.state_changed.connect(_on_state_changed)

func _build() -> void:
	_serif = SystemFont.new()
	_serif.font_names = PackedStringArray(["Georgia", "Liberation Serif", "Noto Serif", "serif"])
	notices = VBoxContainer.new()
	notices.name = "Notices"
	notices.mouse_filter = Control.MOUSE_FILTER_IGNORE
	notices.add_theme_constant_override("separation", 4)
	notices.minimum_size_changed.connect(_queue_layout)
	add_child(notices)
	banner = PanelContainer.new()
	banner.name = "QuestCompleteBanner"
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("29251ff2")
	frame.border_color = Color("aa8a50")
	frame.set_border_width_all(2)
	frame.set_corner_radius_all(4)
	frame.content_margin_left = 18
	frame.content_margin_right = 18
	frame.content_margin_top = 10
	frame.content_margin_bottom = 12
	banner.add_theme_stylebox_override("panel", frame)
	banner.minimum_size_changed.connect(_queue_layout)
	add_child(banner)
	var body := VBoxContainer.new()
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_theme_constant_override("separation", 3)
	banner.add_child(body)
	banner_heading = _line(body, "Heading", 21)
	banner_heading.add_theme_font_override("font", _serif)
	TextColors.bind(banner_heading, "ready_title")
	banner_title = _line(body, "Title", 16)
	banner_title.add_theme_color_override("font_color", Color("f4ead0"))
	banner_rule = HSeparator.new()
	banner_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rule := StyleBoxLine.new()
	rule.color = Color("aa8a5088")
	rule.thickness = 1
	banner_rule.add_theme_stylebox_override("separator", rule)
	body.add_child(banner_rule)
	banner_rewards = VBoxContainer.new()
	banner_rewards.name = "Rewards"
	banner_rewards.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_rewards.add_theme_constant_override("separation", 1)
	body.add_child(banner_rewards)
	banner_visit = _line(body, "Revisit", 13)
	banner_visit.add_theme_color_override("font_color", Color("93ecdf"))
	banner_visit.clip_text = true
	banner_visit.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	banner.hide()

func _line(parent: Control, node_name: String, font_size: int) -> Label:
	var label := Label.new()
	label.name = node_name
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label

func _on_state_changed(path: StringName) -> void:
	if path == &"combat_state":
		# A fight that starts under the tall banner shrinks it out of the way.
		_layout()
	elif path in [&"quest_visits", &"rumour_link"] and banner.visible:
		# The archive may arrive just after the reward. No second toast or chime.
		_update_visit()
	elif path in [&"mount_states", &"mount_deltas"] and banner.visible and _earned_line != _coat_reward():
		_fill_banner()
		_queue_layout()
	elif path in [&"map_markers", &"map"]:
		_training_route()
	elif path == &"quest_notes":
		for row: Node in _live_notices():
			if row.has_meta("story") and not _app.quest_notes.has(row.get_meta("story")):
				_drop_notice(row as Control)
	elif path == &"authentication" or path == &"connection":
		if _app != null and not bool(_app.get("authenticated")):
			clear()

func _current_training_route() -> String:
	var visit := MapMarker3D.visit_label(_app)
	if not visit.is_empty():
		return visit
	return "Nash - Training" if MapMarker3D.training_marked(_app) else ""


## Wait for the actual marker. A visit may lead through more than one door.
func _training_route() -> void:
	var route := _current_training_route()
	if _shown_route == route:
		return
	_shown_route = route
	for row: Node in _live_notices():
		if row.has_meta("training"):
			_drop_notice(row as Control)
	if not route.is_empty() and training_map.is_valid() and not _in_fight():
		var pin: Dictionary = training_contact.call() if training_contact.is_valid() else {}
		if not pin.is_empty() and visit_trainer.is_valid():
			show_notice({"kind":"training", "text":"Nash can explain the job at the beacon.",
				"action":{"label":"Run to Nash", "pin":pin,
				"tooltip":"Run to Nash and talk when you arrive. Esc cancels the conversation."}})
			return
		var text := "Nash is by the beacon. Click Nash - Training on your map to walk there."
		if route != "Nash - Training":
			text = "%s   ·   Click the gold label on your map to walk there." % route
		show_notice({"kind": "training", "text": text,
			"action": {"label": "View map", "tooltip": "Open the map and look for the gold quest marker."}})

## A finished quest: {"title", "rewards": Array of lines, "kind"}. Shown at
## once, or after the one already on screen.
func show_completion(event: Dictionary) -> void:
	_retire_progress(str(event.get("title", "")))
	var receipt := event.duplicate(true)
	receipt.arrived = Time.get_ticks_msec()
	_queue.append(receipt)
	while _queue.size() > BANNER_QUEUE_LIMIT:
		_queue.pop_front()
	if not banner.visible:
		_next_banner()

## Retire only the obsolete objective for this story. The clue stays
## available to read, and messages about other quests keep their turn.
func _retire_progress(title: String) -> void:
	if title.is_empty():
		return
	for row: Node in _live_notices():
		if row.get_meta("progress_for", "") == title:
			_drop_notice(row as Control)


## One line of news: {"text", "kind", "action": {"label", "command"},
## "sound", "pitch", "gain"}. Only "text" is needed.
func show_notice(notice: Dictionary) -> void:
	var text := str(notice.get("text", "")).strip_edges()
	if text.is_empty():
		return
	var title := str(notice.get("title", ""))
	if notice.get("kind") in ["find", "progress"]:
		_retire_progress(title)
	var earned := str(notice.get("achievement", "")) if not notice.has("action") else ""
	var unlocks := PackedStringArray()
	if not earned.is_empty():
		unlocks.append(earned)
		achievement_shown.emit(earned)
	var pair: Control
	for row: Node in _live_notices():
		# Two clues in quick succession still leave both in the journal.
		if notice.get("kind") == "find" and row.has_meta("story"):
			_drop_notice(row as Control)
			continue
		# The server says some lines twice; the one showing simply stays longer.
		if str(row.get_meta("text", "")) == text or (
				not earned.is_empty() and earned in row.get_meta("unlocks", PackedStringArray())):
			_run_notice(row as Control, _notice_seconds(text, notice))
			return
		if not earned.is_empty() and row.has_meta("unlocks"):
			pair = row as Control
	# Two achievements often arrive around a first kill. Keep the area above
	# the character free for damage and levels. Never combine title buttons.
	if pair != null:
		var names: PackedStringArray = pair.get_meta("unlocks")
		if names.size() == 1:
			var together := "Unlocked  ·  %s  ·  %s" % [names[0], earned]
			var label := pair.get_node("Line/Text") as Label
			var font := label.get_theme_font("font")
			var width := font.get_string_size(together, HORIZONTAL_ALIGNMENT_LEFT, -1,
				label.get_theme_font_size("font_size")).x
			if width <= minf(NOTICE_WIDTH, _top_band().size.x) - 24.0:
				unlocks.insert(0, names[0])
				text = together
				_drop_notice(pair)
	var live := _live_notices()
	while live.size() >= NOTICE_LIMIT:
		_drop_notice(live.pop_front() as Control)
	var row := _notice_row(text, notice)
	if not unlocks.is_empty():
		row.set_meta("unlocks", unlocks)
	if notice.get("kind") == "progress" and not title.is_empty():
		row.set_meta("progress_for", title)
	notices.add_child(row)
	_layout()
	_run_notice(row, _notice_seconds(text, notice))
	if notice.has("sound"):
		_play(str(notice.sound), float(notice.get("pitch", 1.0)), float(notice.get("gain", 1.0)))

## Forget everything on screen and waiting (a logout).
func clear() -> void:
	_queue.clear()
	_shown_route = ""
	_recent_gains.clear()
	_sheet_levels.clear()
	_paid_xp.clear()
	_showing = {}
	if _banner_tween != null:
		_banner_tween.kill()
		_banner_tween = null
	banner.hide()
	for row: Node in _live_notices():
		_drop_notice(row as Control)

func shows_achievement(achievement: String) -> bool:
	for row: Node in _live_notices():
		if achievement in row.get_meta("unlocks", PackedStringArray()):
			return true
	return false

func notice_texts() -> PackedStringArray:
	var texts := PackedStringArray()
	for row: Node in _live_notices():
		texts.append(str(row.get_meta("text", "")))
	return texts

func reward_lines() -> PackedStringArray:
	var lines := PackedStringArray()
	for child: Node in banner_rewards.get_children():
		if child is Label and not child.is_queued_for_deletion():
			lines.append((child as Label).text)
	return lines

func _calm() -> bool:
	return reduced_motion.is_valid() and bool(reduced_motion.call())

func _in_fight() -> bool:
	return _app != null and bool((_app.get("combat_state") as Dictionary).get("active", false))

func _short_form() -> bool:
	return _in_fight() or size.y < SHORT_CANVAS

## Large type can leave a narrow gap beside the dialogue. At 150%
## there's still height for individual rewards, even when the heading
## must be small. A fight keeps the whole payout on one line.
func _single_reward_line() -> bool:
	return _in_fight() or size.y < 430.0

## The chime on its own (a level gained). False when one has only just rung.
func chime(pitch := 1.0, gain := 1.0) -> bool:
	return _play(SOUND_COMPLETE, pitch, gain)

func _play(sound: String, pitch: float, gain: float) -> bool:
	if audio == null or not audio.has_method("play"):
		return false
	if sound == SOUND_COMPLETE:
		var now := Time.get_ticks_msec()
		if now - _chime_msec < CHIME_GAP_MSEC:
			return false
		_chime_msec = now
	audio.call("play", sound, pitch, gain)
	return true

func _next_banner() -> void:
	if _banner_tween != null:
		_banner_tween.kill()
		_banner_tween = null
	if _queue.is_empty():
		_showing = {}
		banner.hide()
		return
	_showing = _queue.pop_front()
	_paid_xp.clear()
	_fill_banner()
	banner.show()
	_layout()
	_play(SOUND_COMPLETE, 0.84, 0.9)
	var grows := not _banner_short and not _calm()
	banner.modulate.a = 0.0
	banner.scale = Vector2(0.86, 0.86) if grows else Vector2.ONE
	_banner_tween = create_tween()
	_banner_tween.tween_property(banner, "modulate:a", 1.0, 0.18)
	if grows:
		_banner_tween.parallel().tween_property(banner, "scale", Vector2.ONE, 0.34) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# Another finish is waiting: give this one a shorter turn.
	var lines := banner_rewards.get_child_count()
	_banner_tween.tween_interval(banner_hold * (0.5 if not _queue.is_empty() else 1.0)
		+ 0.3 * maxf(0.0, lines - 3))
	_banner_tween.tween_property(banner, "modulate:a", 0.0, 0.2 if _calm() else 0.6)
	_banner_tween.tween_callback(_next_banner)

func _coat_reward() -> String:
	var row: Dictionary = _app.actor_mounts.get(_app.local_actor_id, {})
	for id: String in row.get("earned_coats", []):
		if MountCoats.QUESTS.get(id) == _showing.get("title", ""):
			return "Mount coat earned · " + MountCoats.LABELS[id]
	return ""


## Write the banner for the quest in `_showing`, tall or short as the moment
## allows. Combat leaves the most room for play.
func _fill_banner() -> void:
	_banner_short = _short_form()
	_single_line = _single_reward_line()
	var rewards: Array[String] = []
	_earned_line = _coat_reward()
	if not _earned_line.is_empty(): rewards.append(_earned_line)
	for raw: Variant in _showing.get("rewards", []):
		if not str(raw).strip_edges().is_empty():
			rewards.append(str(raw).strip_edges())
	var title := str(_showing.get("title", "")).strip_edges()
	banner_heading.text = "QUEST COMPLETE"
	banner_heading.add_theme_font_size_override("font_size", 14 if _banner_short else 21)
	banner_title.text = title
	banner_title.visible = not title.is_empty()
	banner_title.add_theme_font_size_override("font_size", 14 if _banner_short else 16)
	banner_title.autowrap_mode = TextServer.AUTOWRAP_OFF if _banner_short else TextServer.AUTOWRAP_WORD_SMART
	banner_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS if _banner_short \
		else TextServer.OVERRUN_NO_TRIMMING
	banner_title.clip_text = _banner_short
	for child: Node in banner_rewards.get_children():
		banner_rewards.remove_child(child)
		child.queue_free()
	var lines: Array[String] = []
	if _single_line:
		if not rewards.is_empty():
			var more := rewards.size() - 3
			lines.append(" · ".join(PackedStringArray(rewards.slice(0, 3)))
				+ ("  +%d more" % more if more > 0 else ""))
	else:
		var limit := 4 if _banner_short else QuestSentences.REWARD_LINES
		lines = rewards.slice(0, limit if rewards.size() <= limit else limit - 1)
		if rewards.size() > limit:
			lines.append("and %d more" % (rewards.size() - limit + 1))
	for text: String in lines:
		var label := _line(banner_rewards, "Reward", 12 if _banner_short else 14)
		label.text = text
		label.add_theme_color_override("font_color", Color("8ee4ce") if text == _earned_line else Color("d9e7c4"))
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	banner_rule.visible = not _banner_short and not lines.is_empty()
	banner_rewards.visible = not lines.is_empty()
	_update_visit()
	if not _single_line:
		if _paid_xp.is_empty():
			_paid_xp = QuestSentences.xp_rows(lines)
		_match_gains()

## Each float keeps its usual tween and lifetime. Bring a matching XP
## gain and level onto the receipt when the two packets arrive either way
## round. Other gains, including practice, keep floating over the player.
func track_gain(label: Label, feedback: Dictionary) -> void:
	if not is_visible_in_tree() or feedback.get("kind") not in ["experience", "level"]:
		return
	_recent_gains.append({"at": Time.get_ticks_msec(), "label": label, "gain": feedback})
	if _recent_gains.size() > 16:
		_recent_gains.pop_front()
	if banner.visible:
		_match_gains()

## Some stories replace the character sheet in one packet. Those never
## float XP. Keep only increases to trained levels with their exact XP
## deltas, for the same brief window as a partial update.
func _sheet_replaced(before: Dictionary, after: Dictionary) -> void:
	var now := Time.get_ticks_msec()
	for skill: String in EloriaProtocol.STATS_SKILL_LEVEL_SLOTS:
		var base := skill + "_base"
		var xp := skill + "_exp"
		if not before.has(base) or not before.has(xp):
			continue
		var level := int(after[base])
		var amount := int(after[xp]) - int(before[xp])
		if level > int(before[base]) and amount > 0:
			_sheet_levels[skill] = {"at": now, "amount": amount, "level": level}
	if banner.visible:
		_match_gains()

func _match_gains() -> void:
	if _single_line or _paid_xp.is_empty():
		return
	var now := Time.get_ticks_msec()
	if now - int(_showing.arrived) <= CHIME_GAP_MSEC:
		for skill: String in _paid_xp:
			var earned: Dictionary = _sheet_levels.get(skill, {})
			if not earned.is_empty() and now - int(earned.at) <= CHIME_GAP_MSEC \
					and int(earned.amount) == int(_paid_xp[skill].amount):
				_paid_xp[skill].level = earned.level
				_sheet_levels.erase(skill)
		_match_floats(now)
	for child: Label in banner_rewards.get_children():
		for row: Dictionary in _paid_xp.values():
			if int(row.level) > 0 and child.text == row.text:
				child.text = "%s    ↑ Level %d" % [child.text.replace(" experience", " XP"), row.level]
				child.add_theme_color_override("font_color", Color("ffda83"))

func _match_floats(now: int) -> void:
	var levels: Array[Dictionary] = []
	for entry: Dictionary in _recent_gains:
		if now - int(entry.at) > CHIME_GAP_MSEC or not is_instance_valid(entry.label):
			continue
		var label: Label = entry.label
		if not label.visible or label.is_queued_for_deletion():
			continue
		var gain: Dictionary = entry.gain
		var row: Dictionary = _paid_xp.get(gain.skill, {})
		if row.is_empty():
			continue
		if gain.kind == "level":
			levels.append(entry)
			continue
		var amount := int(row.get("extra", row.amount) if gain.get("bonus", false) else row.amount)
		if amount > 0 and int(gain.amount) == amount and not row.matched:
			row.matched = true
			label.hide()
	# A skill-only lesson has no separate Overall float. Its exact
	# component gains already account for the whole Overall line.
	if _paid_xp.has("overall") and int(_paid_xp.overall.extra) == 0:
		var all_skills := true
		for skill: String in _paid_xp:
			if skill != "overall" and not _paid_xp[skill].matched:
				all_skills = false
		_paid_xp.overall.matched = all_skills
	for entry: Dictionary in levels:
		var row: Dictionary = _paid_xp[entry.gain.skill]
		if row.matched and int(entry.gain.level) > 0:
			row.level = maxi(int(row.level), int(entry.gain.level))
			entry.label.hide()

func _update_visit() -> void:
	banner_visit.hide()
	if _single_line or _app == null or not _app.rumour_link.get("enabled", false):
		return
	var people: Array = _app.quest_visits.get(banner_title.text, [])
	if people.is_empty():
		return
	var who := str(people[0].who) if people.size() == 1 else "%d people" % people.size()
	banner_visit.add_theme_font_size_override("font_size", 12 if _banner_short else 13)
	var path := "Completed" if _banner_short else "Quests → Completed"
	banner_visit.text = path + "  ·  Revisit " + who
	banner_visit.show()

func _live_notices() -> Array[Node]:
	var live: Array[Node] = []
	for child: Node in notices.get_children():
		if not child.is_queued_for_deletion():
			live.append(child)
	return live

func _notice_seconds(text: String, notice: Dictionary) -> float:
	# Long lines and a line with a button to press need longer to read.
	return notice_hold + clampf((text.length() - 60) / 30.0, 0.0, 4.0) \
		+ (4.0 if notice.has("action") or notice.get("kind") == "find" else 0.0)

func _notice_row(text: String, notice: Dictionary) -> PanelContainer:
	var kind := str(notice.get("kind", "progress"))
	var row := PanelContainer.new()
	row.name = "Notice"
	row.set_meta("text", text)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color("14262bec")
	style.border_color = Color("e9c36f") if kind in ["achievement", "title"] else Color("9f8a53")
	if kind == "gear": style.border_color = Color("82cfae")
	style.set_border_width_all(1)
	style.border_width_left = 3
	style.set_corner_radius_all(4)
	style.content_margin_left = 11
	style.content_margin_right = 10
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	row.add_theme_stylebox_override("panel", style)
	if kind == "find":
		row.set_meta("story", notice.title)
		style.bg_color = Color("192538f7") if notice.sky == "night" else Color("21352ef7")
		style.border_color = Color("d3ad67")
		var find := Discovery.new()
		find.setup(notice)
		find.read_requested.connect(func() -> void:
			read_field_notes.emit(find.story)
			_drop_notice(row))
		row.add_child(find)
		return row
	var line := HBoxContainer.new()
	line.name = "Line"
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override("separation", 10)
	row.add_child(line)
	var label := Label.new()
	label.name = "Text"
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.max_lines_visible = 4
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_WORD_ELLIPSIS
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color",
		Color("a1ebc8") if kind == "gear" else Color("f1d58c") if kind in ["achievement", "title"] else Color("e6ece4"))
	line.add_child(label)
	var action: Dictionary = notice.get("action", {})
	if kind == "training" or not str(action.get("command", "")).is_empty():
		var button := Button.new()
		button.name = "Action"
		button.text = str(action.get("label", "OK"))
		button.tooltip_text = str(action.get("tooltip", ""))
		# Reachable by mouse and by touch, never by the keys that play the game.
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(64, 32)
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		button.add_theme_font_size_override("font_size", 13)
		if kind == "training":
			row.set_meta("training", true)
			var route := _shown_route
			button.pressed.connect(func() -> void:
				if route.is_empty() or route != _current_training_route() or _in_fight():
					return
				if action.has("pin"):
					if visit_trainer.is_valid() and visit_trainer.call(action.pin):
						_drop_notice(row)
				elif training_map.is_valid() and training_map.call():
					_drop_notice(row))
			line.add_child(button)
			return row
		var command := str(action.command)
		var done := str(action.get("done", ""))
		button.pressed.connect(func() -> void:
			if sender.is_valid():
				sender.call(command)
			button.disabled = true
			if not done.is_empty():
				label.text = done
				row.set_meta("text", done)
			_run_notice(row, 1.6))
		line.add_child(button)
	return row

## Show a notice (again) and let it fade after `seconds`.
func _run_notice(row: Control, seconds: float) -> void:
	_stop_notice(row)
	var tween := create_tween()
	row.set_meta("tween", tween)
	if row.modulate.a < 1.0:
		tween.tween_property(row, "modulate:a", 1.0, 0.15)
	tween.tween_interval(seconds)
	tween.tween_property(row, "modulate:a", 0.0, 0.2 if _calm() else 0.6)
	tween.tween_callback(_drop_notice.bind(row))

func _stop_notice(row: Control) -> void:
	if row.has_meta("tween"):
		var running := row.get_meta("tween") as Tween
		if running != null and running.is_valid():
			running.kill()
		row.remove_meta("tween")

func _drop_notice(row: Control) -> void:
	if not is_instance_valid(row) or row.is_queued_for_deletion():
		return
	_stop_notice(row)
	notices.remove_child(row)
	row.queue_free()
	_queue_layout()

func _queue_layout() -> void:
	if _layout_queued or not is_inside_tree():
		return
	_layout_queued = true
	_layout.call_deferred()

## A hand-in opens dialogue, and a player may open Training before the rewards
## fade. Keep both readable as windows open, move or close.
func avoid_window(window: Control) -> void:
	if _reading_windows.is_empty():
		_normal_z = z_index
	_reading_windows.append(window)
	window.visibility_changed.connect(_queue_layout)
	window.item_rect_changed.connect(_queue_layout)

func _top_band() -> Rect2:
	var band := Rect2(EDGE, 0, size.x - EDGE * 2.0, size.y * TOP_SHARE)
	if _reading_windows.is_empty():
		return band
	z_index = _normal_z
	var to_local := get_global_transform().affine_inverse()
	var center := Rect2((size.x - NOTICE_WIDTH) * 0.5, 0, NOTICE_WIDTH, band.size.y)
	var occupied := Rect2()
	var free: Array[Rect2] = [band]
	for window: Control in _reading_windows:
		if is_instance_valid(window) and window.is_visible_in_tree():
			var bounds: Rect2 = to_local * window.get_global_rect()
			if band.intersects(bounds):
				occupied = occupied.merge(bounds) if occupied.has_area() else bounds
				# A journal on the left and the tracker on the right can
				# still leave a readable column between them.
				for i in range(free.size() - 1, -1, -1):
					var slot := free[i]
					if not slot.intersects(bounds):
						continue
					free.remove_at(i)
					var left := bounds.position.x - GAP - slot.position.x
					var right := slot.end.x - bounds.end.x - GAP
					if left > 0.0:
						free.append(Rect2(slot.position.x, 0, left, slot.size.y))
					if right > 0.0:
						free.append(Rect2(bounds.end.x + GAP, 0, right, slot.size.y))
	if not center.intersects(occupied):
		return band
	var minimum := maxf(220.0 if _short_form() else 248.0, banner_heading.get_combined_minimum_size().x + 36.0)
	var best := Rect2()
	for slot: Rect2 in free:
		if slot.size.x > best.size.x:
			best = slot
	if best.size.x < minimum:
		z_index = WindowStack.WINDOW_Z - 1
		return band
	band = best
	# Leave the outside column of shortcuts free when space allows.
	if obstacles.is_valid():
		for raw: Variant in obstacles.call():
			var part: Rect2 = to_local * (raw as Rect2)
			if not band.intersects(part):
				continue
			if part.position.x - GAP >= band.position.x + NOTICE_WIDTH or (
					part.end.x >= band.end.x and part.position.x - GAP >= band.position.x + minimum):
				band.end.x = part.position.x - GAP
			elif part.position.x <= band.position.x and part.end.x + GAP <= band.end.x - minimum:
				band = band.intersection(Rect2(part.end.x + GAP, 0, band.size.x, band.size.y))
	return band

## Notices take the top band, centred; the banner sits under them, a little
## lower when it is the tall one. Both step down past a HUD part in the way,
## but never as far as the middle of the screen.
func _layout() -> void:
	_layout_queued = false
	if not is_inside_tree() or size.x <= 0.0:
		return
	var band := _top_band()
	var top := EDGE
	var live := _live_notices()
	notices.visible = not live.is_empty()
	if not live.is_empty():
		var width := minf(NOTICE_WIDTH, band.size.x)
		for row: Node in live:
			if row.has_meta("story"):
				(row.get_node("Line") as Discovery).fit(width - 24.0, _in_fight(),
					_short_form() or live.size() > 1 or banner.visible)
				continue
			var action := row.get_node_or_null("Line/Action") as Control
			var taken := 24.0 + (action.get_combined_minimum_size().x + 10.0 if action != null else 0.0)
			(row.get_node("Line/Text") as Label).custom_minimum_size.x = maxf(80.0, width - taken)
		notices.custom_minimum_size.x = width
		notices.reset_size()
		var x := roundf(band.get_center().x - width * 0.5)
		notices.position = Vector2(x, roundf(_clear_top(x, width, notices.size.y, EDGE)))
		top = notices.position.y + notices.size.y + GAP
	if banner.visible:
		if _short_form() != _banner_short or _single_line != _single_reward_line():
			_fill_banner()
		var width := minf(BANNER_WIDTH, band.size.x)
		var inner := width - 36.0
		banner_title.custom_minimum_size.x = inner
		for child: Node in banner_rewards.get_children():
			(child as Control).custom_minimum_size.x = inner
		banner.custom_minimum_size.x = width
		banner.reset_size()
		var from := top if _banner_short else maxf(top, roundf(size.y * 0.06))
		var x := roundf(band.get_center().x - width * 0.5)
		banner.position = Vector2(x, roundf(_clear_top(x, width, banner.size.y, from)))
		banner.pivot_offset = banner.size * 0.5

## The highest place at or below `from` where a box of this size
## covers no HUD part, or the lowest place allowed when there is none. Only a
## part under the middle half of the box counts: a chat window whose edge
## reaches under one end is no reason to move.
func _clear_top(x: float, width: float, height: float, from: float) -> float:
	var limit := maxf(from, size.y * TOP_SHARE - height)
	var y := from
	if not obstacles.is_valid():
		return y
	var to_local := get_global_transform().affine_inverse()
	var parts: Array[Rect2] = []
	for raw: Variant in obstacles.call():
		var part: Rect2 = to_local * (raw as Rect2)
		# A part that spans the screen is a layer, not something to step around.
		if part.size.x > 0.0 and part.size.y > 0.0 \
				and (part.size.x < size.x * 0.7 or part.size.y < size.y * 0.25):
			parts.append(part)
	var core_left := x + width * 0.25
	for _pass: int in parts.size() + 1:
		var moved := false
		for part: Rect2 in parts:
			if Rect2(core_left, y, width * 0.5, height).grow(GAP * 0.5).intersects(part):
				y = part.end.y + GAP
				moved = true
		if not moved:
			break
	return minf(y, limit)
