extends PanelContainer
## Selecting one companion or the whole group never issues an order.
const Parts := preload("res://src/ui/crafting_window_parts.gd")
const Book := preload("res://src/ui/companion_book.gd")
const MINT := Color("9ee0c7")
var catalog: ManufacturingCatalog
var selection := -1
var _main: Control
var _image: TextureRect
var _header: HBoxContainer
var _dropped := Vector2.INF
var _name: Label
var _vitals: Label
var _next: Button
var _all: Button
var _members: Array[int] = []
var _portraits := HBoxContainer.new()
var _orders: VBoxContainer
var _trail: VBoxContainer
var _goal: Label
var _hint: Label
var _meter: ProgressBar
var _use: Button
var _buttons := {}
var _extra: VBoxContainer
var _fold: Button
var _notice: Label
var _guard := PopupMenu.new()
var _who: Array[int] = []
var _confirm_until := 0
var choosing_target := false
var _last_second := -1
var _notice_until := 0
var _dismissed_notice_at := -1
var _highlighted := ""
var _dismiss: Button
var send_command: Callable = func(text: String) -> Error: return Network.send_chat(text)

func configure(main: Control, recipes: ManufacturingCatalog) -> void:
	_main = main
	catalog = recipes
	name = "CompanionBar"
	hide()
	custom_minimum_size.x = 306
	theme = main.theme.duplicate() if main.theme != null else Theme.new()
	theme.set_color("font_color", "Label", Color.WHITE)
	add_theme_stylebox_override("panel", Parts.style(Color("997b44"), Color("15221fff"), 5))
	var stack := VBoxContainer.new()
	add_child(stack)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 2)
	_orders = body
	stack.add_child(body)
	var header := HBoxContainer.new()
	header.custom_minimum_size.y = 40
	_header = header
	body.add_child(header)
	_image = Parts.icon(header, null, 36)
	_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portraits.add_theme_constant_override("separation", 0)
	_portraits.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(_portraits)
	for i in 3:
		Parts.icon(_portraits, null, 26).mouse_filter = Control.MOUSE_FILTER_IGNORE
	var summary := VBoxContainer.new()
	summary.add_theme_constant_override("separation", 0)
	summary.mouse_filter = Control.MOUSE_FILTER_IGNORE
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(summary)
	_name = Parts.label(summary, "", 13)
	_name.modulate = Parts.AMBER
	_name.autowrap_mode = TextServer.AUTOWRAP_OFF
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_vitals = Parts.label(summary, "", 12)
	_vitals.autowrap_mode = TextServer.AUTOWRAP_OFF
	_vitals.modulate = Parts.IVORY
	_meter = ProgressBar.new()
	_meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_meter.show_percentage = false
	_meter.custom_minimum_size.y = 4
	_meter.add_theme_stylebox_override("background", _track(Color("41483d")))
	_meter.add_theme_stylebox_override("fill", _track(Color("67cfac")))
	summary.add_child(_meter)
	_next = Parts.button(header, "", _cycle)
	_next.name = "OneSummon"
	_all = Parts.button(header, "All", _scope_changed)
	_all.name = "AllSummons"
	_all.toggle_mode = true
	_all.custom_minimum_size.x = 34
	_all.tooltip_text = "Give orders to all active summons. Click again for one."
	for state: String in ["pressed", "hover_pressed"]:
		_all.add_theme_stylebox_override(state, Parts.style(MINT, Color("295048")))
	var drag := WindowDrag.attach(self, header)
	drag.moved.connect(func(at: Vector2) -> void: _dropped = at)
	drag.reserved_bottom = 90
	drag.reserved_right = 101
	_fold = Parts.button(header, "−", _toggle)
	_fold.tooltip_text = "Show or hide orders"
	_fold.custom_minimum_size.x = 24
	_extra = VBoxContainer.new()
	body.add_child(_extra)
	var commands := HBoxContainer.new()
	commands.add_theme_constant_override("separation", 2)
	_extra.add_child(commands)
	for key: String in ["assist", "free", "focus", "guard", "recall", "stay"]:
		var button := Parts.button(commands, "Free Attack" if key == "free" else key.capitalize(), _order.bind(key))
		button.custom_minimum_size.y = 25
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.name = key.capitalize()
		button.tooltip_text = {"assist":"Join my fight", "guard":"Protect me or a nearby party member",
			"free":"Hunt wildlife and monsters within 8 tiles. Includes enemy players and summons in PvP areas.",
			"focus":"Choose a wild creature with your next click. Right-click or Escape cancels.",
			"recall":"Disengage and return without attacking", "stay":"Stop here and hold position"}[key]
		_buttons[key] = button
	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", 2)
	_extra.add_child(tools)
	_use = Parts.button(tools, "", _order.bind("use"), true)
	_use.name = "Ability"
	_use.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	Parts.button(tools, "Book", _main._on_summoning_button_pressed)
	_dismiss = Parts.button(tools, "Dismiss", _check_dismiss)
	_dismiss.name = "Dismiss"
	for button: Button in tools.get_children():
		button.custom_minimum_size.y = 25
	_notice = Parts.label(_extra, "", 12)
	_notice.custom_minimum_size.x = 235
	_notice.modulate = MINT
	_trail = VBoxContainer.new()
	stack.add_child(_trail)
	var aim := HBoxContainer.new()
	_trail.add_child(aim)
	_goal = Parts.label(aim, "", 13)
	_goal.modulate = Parts.AMBER
	_goal.autowrap_mode = TextServer.AUTOWRAP_OFF
	_goal.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_goal.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	WindowDrag.attach(self, aim)
	Parts.button(aim, "Pact", _open_pact).name = "ViewPact"
	Parts.button(aim, "×", AppState.track_pact.bind("")).tooltip_text = "Stop tracking this pact"
	_hint = Parts.label(_trail, "", 12)
	_hint.modulate = Parts.IVORY
	# Reserve the line width before revealing a hidden tracker. A label that
	# wraps at one pixel briefly makes the entire bar taller than the screen.
	_hint.custom_minimum_size.x = 288
	stack.add_theme_constant_override("separation", 2)
	_trail.add_theme_constant_override("separation", 1)
	_extra.add_theme_constant_override("separation", 2)
	add_child(_guard)
	_guard.id_pressed.connect(_protect)
	AppState.state_changed.connect(_changed)
	get_viewport().size_changed.connect(_fit)
	minimum_size_changed.connect(_fit, CONNECT_DEFERRED)
	main.full_map.visibility_changed.connect(_refresh)
	main.dialogue_panel.visibility_changed.connect(_refresh)
	main.summoning_window.panel.visibility_changed.connect(_refresh)
	_refresh()

func _open_pact() -> void:
	cancel_focus()
	_main._on_summoning_button_pressed()
	_main.summoning_window.select_tracked_pact()

func _show_trail(row: Dictionary) -> void:
	_trail.visible = not row.is_empty()
	if not _trail.visible: return
	_goal.text = str(row.name) + " pact"
	var pact: Dictionary = row.pact
	if pact.seen:
		_hint.text = "Discovery complete. Offer 1× %s in the book." % pact.offering
		return
	if pact.has("target") or pact.get("sole", false):
		var target := str(pact.resident if pact.get("sole", false) else pact.target)
		var action := "Defeat %s" % target
		if pact.method == "partner": action = "Hunt %s together" % target
		elif pact.method == "offer": action = "Get within 6 tiles of %s" % target
		# A single suggested destination fits the tracker. The book lists all routes.
		var place := str(pact.habitat).get_slice(",", 0).get_slice(" or ", 0)
		_hint.text = "%s\n%s   ·   Bring 1× %s" % [action, place, pact.offering]
		return
	var task := "Help defeat one"
	if pact.method == "partner": task = "Hunt with your companion"
	elif pact.method == "offer": task = "Approach within six tiles"
	_hint.text = "%s in %s. Bring 1× %s." % [task, pact.habitat, pact.offering]

func _track(color: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(2)
	return box

func _fit() -> void:
	if not visible: return
	size = Vector2(306, get_combined_minimum_size().y)
	# The transparent chat surface still receives pointer events.
	var chat: Rect2 = _main.chat_hud.get_rect()
	var y := maxf(112, chat.end.y + 10.0) if chat.position.x < 324 and _main.chat_hud.visible else 112.0
	var limit := (get_viewport_rect().size - size - Vector2(101, 96)).max(Vector2(6, 6))
	var drag := get_node("WindowDrag") as WindowDrag
	if drag.is_dragging(): return
	# Restore the player's drop after temporary size changes (especially
	# when a tracked goal reappears after closing the book).
	var at := _dropped if _dropped.is_finite() else Vector2(18, y)
	position = at.clamp(Vector2(6, 6), limit)

func _changed(part: StringName) -> void:
	if choosing_target and part in [&"map", &"connection", &"death"]: cancel_focus()
	if part in [&"companions", &"pact_tracking", &"connection", &"map", &"death"]:
		_refresh()

func _refresh() -> void:
	if not is_instance_valid(_main): return
	var data: Dictionary = AppState.companions
	var pets: Array = data.get("active", [])
	var ids: Array[int] = []
	for pet: Dictionary in pets: ids.append(int(pet.id))
	if _members != ids:
		_members = ids
		# Never redirect a queued click or dismissal to a changed group.
		if pets.size() < 2: _all.set_pressed_no_signal(false)
		cancel_focus()
		_guard.hide()
		_reset_dismiss()
	_show_trail(AppState.pact_target())
	_orders.visible = not pets.is_empty()
	visible = (_orders.visible or _trail.visible) and not (_main.full_map.visible or _main.dialogue_panel.visible or _main.summoning_window.is_open())
	set_process(visible and _orders.visible)
	if not visible or not _orders.visible:
		cancel_focus()
		_guard.hide()
		_reset_dismiss()
		_fit()
		return
	var index := pets.find_custom(func(row: Dictionary) -> bool: return int(row.id) == selection)
	if index < 0:
		cancel_focus()
		selection = int(pets[0].id)
		index = 0
		_reset_dismiss()
	var a: Dictionary = pets[index]
	var group := _all.button_pressed
	var nearby: bool = pets.any(func(pet: Dictionary) -> bool: return pet.here) if group else a.here
	if not nearby: cancel_focus()
	_name.text = "All summons · %d" % pets.size() if group else (a.nickname if a.nickname else a.name) + ("   ★" if int(a.rank) == 5 else "")
	_header.tooltip_text = "Orders apply to the whole group" if group else str(a.name)
	if not group and a.has("attack") and a.has("defense"):
		_header.tooltip_text += "   ·   %d attack   ·   %d defense at call" % [a.attack, a.defense]
	_image.visible = not group
	_meter.visible = not group
	_portraits.visible = group
	if group:
		for i in _portraits.get_child_count():
			var portrait := _portraits.get_child(i) as TextureRect
			portrait.visible = i < pets.size()
			if portrait.visible: portrait.texture = Book.portrait(catalog, pets[i].name)
	else:
		_image.texture = Book.portrait(catalog, a.name)
	_all.visible = pets.size() > 1
	_next.visible = pets.size() > 1
	_next.text = "One" if group else "%d/%d  ›" % [index + 1, pets.size()]
	_next.tooltip_text = "Return to one companion" if group else "Select the next companion"
	_dismiss.tooltip_text = "Release every active summon" if group else "Release this companion and free its capacity"
	for key: String in _buttons:
		_buttons[key].disabled = not nearby and key != "recall"
	var message := str(data.get("notice", ""))
	_notice_until = int(data.received_msec) + 4200 if message else 0
	if int(data.received_msec) == _dismissed_notice_at or Time.get_ticks_msec() >= _notice_until \
			or (not nearby and not data.get("failed", false)):
		_notice_until = 0
	_notice.text = "Click a wild creature · Esc to cancel" if choosing_target else message
	if choosing_target and group: _notice.text = "All · Click a wild creature · Esc to cancel"
	_notice.modulate = Color("ffc096") if _notice_until and data.get("failed", false) else MINT
	for row: Dictionary in AppState.companion_book.get("rows", []):
		if row.species == a.species:
			_use.tooltip_text = row.description
			break
	_draw_time()
	_fit()

func _cycle() -> void:
	var pets: Array = AppState.companions.get("active", [])
	if pets.is_empty(): return
	if _all.button_pressed:
		_all.set_pressed_no_signal(false)
	else:
		var index := pets.find_custom(func(row: Dictionary) -> bool: return int(row.id) == selection)
		selection = int(pets[(index + 1) % pets.size()].id)
	_scope_changed()

func _scope_changed() -> void:
	cancel_focus()
	_guard.hide()
	# An acknowledgement belongs to the previous order, not the next pet.
	_dismissed_notice_at = int(AppState.companions.received_msec)
	_reset_dismiss()
	_refresh()

func _toggle() -> void:
	cancel_focus()
	_extra.visible = not _extra.visible
	_fold.text = "−" if _extra.visible else "+"
	_reset_dismiss()
	_fit()

func _process(_delta: float) -> void:
	var second := floori(Time.get_ticks_msec() / 250.0)
	if _last_second != second:
		_last_second = second
		if _confirm_until and Time.get_ticks_msec() >= _confirm_until:
			_reset_dismiss()
		if _notice_until and Time.get_ticks_msec() >= _notice_until:
			_refresh()
		else:
			_draw_time()

## Read hits and heals from the same visible actor as the overhead bar.
## The keeper's own selection can change independently of this order.
static func focus_line(a: Dictionary, elapsed: float, actors: Dictionary) -> String:
	var focus: Dictionary = a.get("focus", {})
	if focus.is_empty() or elapsed >= float(focus.seconds) or not a.here: return ""
	var target: Dictionary = actors.get(int(focus.actor), {})
	var hp := int(target.get("health", 0))
	var maximum := int(target.get("max_health", 0))
	if hp <= 0 or maximum <= 0: return ""
	var title := str(target.get("name", "Target"))
	if title.length() > 20: title = title.left(19).strip_edges() + "…"
	return "Focus · %s · %d/%d HP" % [title, hp, maximum]

func _draw_order(a: Dictionary, elapsed: float) -> void:
	var line := focus_line(a, elapsed, AppState.actors)
	var order := "focus" if line else str(a.order)
	if _all.button_pressed:
		for pet: Dictionary in AppState.companions.active:
			if pet.order != a.order or pet.here != a.here or (order == "guard" and pet.guard != a.guard) \
					or pet.get("focus", {}).get("actor", 0) != a.get("focus", {}).get("actor", 0):
				order = "mixed"
				break
	if order != _highlighted:
		_highlighted = order
		for key: String in _buttons:
			var on := key == order
			var style := Parts.style(MINT if on else Parts.BRONZE, Color("295048") if on else Color("1b1e19"), 4)
			_buttons[key].add_theme_stylebox_override("normal", style)
			_buttons[key].add_theme_stylebox_override("hover", style)
	if choosing_target or _notice_until: return
	if order == "mixed":
		_notice.text = "Mixed orders · Choose an order for all"
		return
	if not a.here:
		_notice.text = "Away · Recall on open ground or dismiss"
		return
	match order:
		"focus": _notice.text = line
		"free": _notice.text = "Free Attack · Hunting nearby enemies"
		"guard": _notice.text = "Guarding " + str(a.guard)
		"filter": _notice.text = a.behavior
		"recall": _notice.text = "Returning · Attacks paused"
		"stay": _notice.text = "Holding position"
		_: _notice.text = "Assisting your fight"

func _allows_ability(a: Dictionary) -> bool:
	var stationary: bool = a.get("effect", "") in ["chest", "ambush", "brace", "moonwell", "fault"]
	return a.here and a.order != "recall" and (a.order != "stay" or stationary)

func _draw_time() -> void:
	var data: Dictionary = AppState.companions
	if _all.button_pressed and _members.size() > 1:
		var elapsed := (Time.get_ticks_msec() - int(data.received_msec)) / 1000.0
		var ready := {}
		var nearby := 0
		var abilities := PackedStringArray()
		var next_ready := 0
		for pet: Dictionary in data.active:
			if pet.here: nearby += 1
			var left := maxi(0, ceili(float(pet.ready) - elapsed))
			if _allows_ability(pet):
				if left: next_ready = mini(left, next_ready) if next_ready else left
				else: ready[pet.species] = true
			abilities.append("%s · %s" % [pet.name, pet.ability] + (" · %ds" % left if left else ""))
		_vitals.text = "%d here · %d ready" % [nearby, ready.size()]
		_use.text = "Next ability · %ds" % next_ready if ready.is_empty() and next_ready else "Use ready abilities"
		_use.tooltip_text = "\n".join(abilities) + "\nOne cooldown per species."
		_use.disabled = ready.is_empty()
		_draw_order(data.active[0], elapsed)
		return
	for a: Dictionary in data.get("active", []):
		if int(a.id) != selection: continue
		var elapsed := (Time.get_ticks_msec() - int(data.received_msec)) / 1000.0
		_draw_order(a, elapsed)
		var server_hp := int(AppState.actors.get(selection, {}).get("health", a.hp))
		var hp := clampi(server_hp, 0, int(a.maximum))
		_meter.max_value = a.maximum
		_meter.value = hp
		var delta := ceili(float(hp) / a.decay) - ceili(float(a.hp) / a.decay)
		var seconds := maxi(0, ceili(float(a.life) + delta * 20 - elapsed))
		_vitals.text = "%d/%d HP    ~%d:%02d" % [hp, a.maximum, floori(seconds / 60.0), seconds % 60]
		var remaining := maxi(0, ceili(float(a.ready) - elapsed))
		_use.disabled = remaining > 0 or not _allows_ability(a)
		_use.text = str(a.ability) + ("   %ds" % remaining if remaining else "")
		break

func _reset_dismiss() -> void:
	_confirm_until = 0
	_dismiss.text = "Dismiss all" if _all.button_pressed else "Dismiss"

func _check_dismiss() -> void:
	cancel_focus()
	if _confirm_until > Time.get_ticks_msec():
		_order("dismiss")
	else:
		_confirm_until = Time.get_ticks_msec() + 4000
		_dismiss.text = "Confirm all?" if _all.button_pressed else "Confirm?"

func _order(key: String) -> void:
	_reset_dismiss()
	var aiming := cancel_focus()
	if key == "focus":
		if aiming: return
		if _main._has_carry() or not _main.magic_selection.pending.is_empty():
			_notice_until = Time.get_ticks_msec() + 4200
			_notice.text = "Finish your current action first."
			return
		choosing_target = true
		_buttons.focus.text = "Cancel"
		_refresh()
		return
	if key == "guard" and not AppState.companions.get("allies", []).is_empty():
		_guard.clear()
		_who = [0]
		_guard.add_item("Guard me", 0)
		for ally: Dictionary in AppState.companions.allies:
			_guard.add_item("Guard " + str(ally.name), _who.size())
			_who.append(int(ally.id))
		_guard.position = Vector2i(_buttons.guard.get_screen_position() + Vector2(0, 28))
		_guard.popup()
		return
	_send("%s %s" % [key, _recipient()])

func _recipient() -> String:
	return "all" if _all.button_pressed else str(selection)

func cancel_focus() -> bool:
	if not choosing_target: return false
	choosing_target = false
	_buttons.focus.text = "Focus"
	_refresh.call_deferred()
	return true

func focus_on(id: int) -> void:
	if not choosing_target: return
	var target: Dictionary = AppState.actors.get(id, {})
	if int(target.get("kind", 0)) != ReplicatedActor3D.CREATURE_ACTOR_KIND \
			or ReplicatedActor3D.is_summon(target) or not _main._is_attackable_actor(id, target):
		_notice.text = "Choose a living wild creature · Esc to cancel"
		return
	cancel_focus()
	AppState.select_actor(id)
	_send("focus %s %d" % [_recipient(), id])

func _protect(index: int) -> void:
	if index >= 0 and index < _who.size():
		_send("guard %s" % _recipient() + (" %d" % _who[index] if index else ""))

func _send(args: String) -> void:
	if send_command.call("#companion " + args) != OK:
		_notice_until = Time.get_ticks_msec() + 4200
		_notice.text = "Command failed. Check your connection."
