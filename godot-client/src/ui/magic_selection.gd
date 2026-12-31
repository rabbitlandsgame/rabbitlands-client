extends Control
## Server-authored inventory quotes and portal entrances for utility spells.
const HUD_STYLE = preload("res://src/ui/compact_hud_style.gd")
signal status_changed(message: String)
signal selection_changed
signal cast_submitted(spell_id: int, power: int)
var catalog: SpellCatalog
var pending: Dictionary = {}
var active_target_cast: Dictionary = {}
var _target_cast_phase := "approach"
var _coordinate_token: Dictionary = {}
var popup: AcceptDialog
var choices: OptionButton
var quantity: SpinBox
var description: Label
var entries: Array = []
var kind := ""
var target_mode := "prepared"
var target_validator: Callable
var party_panel: Control
var world_recipient := ""
## The practice scene supplies a local simulation; live play uses Network.
var request_sender: Callable
var _hint: Label
var _feedback := ""
var _feedback_until := 0
var _feedback_recipient := ""

func _send(data: Dictionary) -> Error:
	if not request_sender.is_valid() and Network.coordinates.selected and not Network.coordinates.matches(_coordinate_token):
		return ERR_INVALID_PARAMETER
	var error: Error = int(request_sender.call(data)) if request_sender.is_valid() else Network.magic_request(data)
	if error != OK: status_changed.emit("Could not send spell. Check your connection.")
	elif data.get("op") == "cast": cast_submitted.emit(int(data.id), int(data.power))
	return error

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint = Label.new()
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint.add_theme_stylebox_override("normal", HUD_STYLE.box(Color("17130ee3"), HUD_STYLE.BRASS, 6))
	_hint.add_theme_color_override("font_color", HUD_STYLE.TEXT)
	_hint.add_theme_constant_override("outline_size", 2)
	_hint.add_theme_color_override("font_outline_color", Color(0.04, 0.03, 0.02))
	add_child(_hint)
	status_changed.connect(func(message: String):
		_feedback = message
		_feedback_recipient = _party_recipient()
		_feedback_until = Time.get_ticks_msec() + 2500)
	popup = AcceptDialog.new()
	popup.title = "Spell selection"
	popup.min_size = Vector2i(520, 220)
	popup.get_ok_button().text = "Cast"
	popup.add_cancel_button("Cancel")
	add_child(popup)
	var body := VBoxContainer.new()
	popup.add_child(body)
	choices = OptionButton.new()
	choices.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(choices)
	quantity = SpinBox.new()
	quantity.min_value = 1
	quantity.max_value = 1
	quantity.step = 1
	quantity.prefix = "Quantity: "
	body.add_child(quantity)
	description = Label.new()
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.custom_minimum_size = Vector2(480, 100)
	body.add_child(description)
	choices.item_selected.connect(func(_index: int) -> void: _update_quote())
	quantity.value_changed.connect(func(_value: float) -> void: _update_quote())
	popup.confirmed.connect(_confirm)
	popup.canceled.connect(cancel)
	AppState.magic_state_received.connect(_receive)
	AppState.state_changed.connect(func(path: StringName) -> void:
		if path == &"map": cancel())
	Network.magic_selection_completed.connect(func() -> void:
		AppState.pending_spell_target = ""
		pending.clear()
		_feedback_until = 0
		selection_changed.emit())
	Network.connection_state_changed.connect(func(state: String) -> void:
		if state == "disconnected": cancel(false))
	Network.coordinate_intents_invalidated.connect(func() -> void: cancel(false))
	Network.movement_requested.connect(func(_tile: Vector2i) -> void: _end_target_cast())

func _process(_delta: float) -> void:
	var aiming := not pending.is_empty() and not AppState.pending_spell_target.is_empty()
	_hint.visible = aiming or not active_target_cast.is_empty() or Time.get_ticks_msec() < _feedback_until
	if not _hint.visible: return
	var previous_text := _hint.text
	if aiming and pending.get("op") == "passage":
		_hint.text = "Stone of Passage · Choose a location within 15 tiles · Esc cancels"
	else:
		_hint.text = ("%s · P%d\n%s · Esc / right click cancels" % [
			catalog.spell(int(pending.id)).get("name", "Spell"), int(pending.power),
			_recipient_prompt() if AppState.pending_spell_target == "actor" else "Click a location"]) if aiming else _feedback
	if not aiming and not active_target_cast.is_empty():
		_hint.text = "%s · P%d\n%s · Esc / right click cancels" % [
			catalog.spell(int(active_target_cast.id)).get("name", "Spell"), int(active_target_cast.power),
			"Channeling" if _target_cast_phase == "channel" else "Moving into spell range"]
	if previous_text != _hint.text:
		_hint.reset_size()
	_position_hint(get_global_mouse_position())

func _position_hint(mouse: Vector2) -> void:
	var margin := Vector2(8, 8)
	var limit := get_viewport_rect().size - _hint.size - margin
	var point := mouse + Vector2(18, 22)
	var panel := party_panel.get_global_rect() if is_instance_valid(party_panel) and party_panel.is_visible_in_tree() else Rect2()
	# The party window can be docked on either edge or scaled to fill most
	# of the screen. Keep the name legible above the HUD and off the row.
	var on_party := panel.has_point(mouse)
	_hint.z_as_relative = not on_party
	_hint.z_index = WindowStack.MODAL_Z - 1 if on_party else 0
	if on_party:
		var right := panel.end.x + 12
		var left := panel.position.x - _hint.size.x - 12
		if right <= limit.x or left >= margin.x:
			point = Vector2(right if right <= limit.x else left, mouse.y - _hint.size.y * 0.5)
		elif point.y > limit.y:
			point.y = mouse.y - _hint.size.y - 22
	_hint.global_position = point.min(limit).max(margin)

func _party_recipient() -> String:
	var hovered := get_viewport().gui_get_hovered_control()
	return str(hovered.get_meta("party_spell_name", "")) if hovered != null else ""

func _recipient_prompt() -> String:
	var recipient := _party_recipient()
	if Time.get_ticks_msec() < _feedback_until and recipient == _feedback_recipient:
		return _feedback
	if not recipient.is_empty():
		return "Party target · %s" % recipient
	if not world_recipient.is_empty():
		return "Target · %s" % world_recipient
	return "Click a character or party member" if AppState.party.get("in_party", false) else "Click a recipient"

func begin_passage() -> void:
	cancel()
	pending = {"op": "passage", "id": 0, "power": 1}
	_coordinate_token = Network.coordinates.token()
	Network.begin_magic_selection(pending, "location")
	AppState.pending_spell_target = "location"
	selection_changed.emit()

func begin(spell_id: int, power: int, selected_target_id := -1) -> void:
	cancel()
	var spell: Dictionary = catalog.spell(spell_id)
	if spell.is_empty(): return
	pending = {"op": "cast", "id": spell_id, "power": catalog.normalized_power(spell_id, power)}
	_coordinate_token = Network.coordinates.token()
	var scope := str(spell.get("scope", "self"))
	if scope in ["inventory", "destination"]:
		_send({"op": "options", "id": spell_id})
	elif scope in ["target", "burst", "location"]:
		Network.begin_magic_selection(pending, scope)
		AppState.pending_spell_target = "actor" if scope == "target" else "location"
		# Every target cast is aimed by the player's own click: a selected or
		# faced creature is never picked for them (`selected_target_id` is
		# kept for callers, not used).
		status_changed.emit("Select %s for %s. Escape cancels." % [
			"an actor" if scope == "target" else "a location", spell.name])
		_feedback_until = 0 # The cursor already shows the aiming prompt.
		if scope != "target":
			AppState.actor_animation_requested.emit({"actor_id": AppState.local_actor_id,
				"action": &"cast_channel_enter", "power": power})
	else:
		_send(pending)
		pending.clear()
	selection_changed.emit()

func confirm_actor(actor_id: int) -> void:
	if pending.is_empty() or Network.magic_scope != "target": return
	AppState.select_actor(actor_id)
	_finish({"target_id": actor_id})

func confirm_location(tile: Vector2i) -> void:
	if pending.is_empty() or Network.magic_scope not in ["burst", "location"]: return
	_finish({"x": tile.x, "y": tile.y})

func _finish(selection: Dictionary) -> void:
	var request := pending.duplicate()
	request.merge(selection, true)
	pending.clear()
	Network.magic_pending.clear()
	Network.magic_scope = ""
	AppState.pending_spell_target = ""
	_feedback_until = 0
	if request.has("target_id") and not request_sender.is_valid():
		active_target_cast = request.duplicate()
		_target_cast_phase = "approach"
	if _send(request) != OK:
		active_target_cast.clear()
	selection_changed.emit()

func _end_target_cast() -> void:
	if not active_target_cast.is_empty():
		active_target_cast.clear()
		selection_changed.emit()

func cancel(notify_server := true) -> void:
	if notify_server and (not pending.is_empty() or not Network.magic_pending.is_empty() or not active_target_cast.is_empty()):
		_send({"op":"cancel"})
		AppState.actor_animation_requested.emit({"actor_id": AppState.local_actor_id, "action": &"cast_exit"})
	pending.clear()
	active_target_cast.clear()
	world_recipient = ""
	Network.magic_pending.clear()
	Network.magic_scope = ""
	AppState.pending_spell_target = ""
	_feedback_until = 0
	if popup != null: popup.hide()
	selection_changed.emit()

func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and (not pending.is_empty() or not Network.magic_pending.is_empty() or not active_target_cast.is_empty()):
		cancel()
		get_viewport().set_input_as_handled()

func _receive(data: Dictionary) -> void:
	if data.get("kind") == "target_cast":
		if int(data.get("actor_id", -1)) != AppState.local_actor_id or active_target_cast.is_empty(): return
		if int(data.get("id", -1)) != int(active_target_cast.id): return
		_target_cast_phase = str(data.get("phase", ""))
		match str(data.get("phase", "")):
			"approach": status_changed.emit("Moving into spell range. Escape cancels.")
			"channel": status_changed.emit("Channeling %s. Escape cancels." % catalog.spell(int(data.id)).name)
			"finished", "cancelled":
				_end_target_cast()
				_feedback_until = 0
		return
	if data.get("kind") == "error":
		_end_target_cast()
		status_changed.emit(str(data.get("message", "Spell rejected")))
		return
	if pending.is_empty() or int(data.get("id", -1)) != int(pending.id): return
	kind = str(data.get("kind", ""))
	if kind not in ["transmute", "recall"]: return
	entries = data.get("entries", [])
	choices.clear()
	for entry: Dictionary in entries:
		choices.add_item("%s — %s" % [entry.name, entry.rarity] if kind == "transmute"
			else "%s — entrance (%d, %d)" % [entry.name, entry.x, entry.y])
	quantity.visible = kind == "transmute"
	popup.title = "Transmute items to gold" if kind == "transmute" else "Recall destination"
	_update_quote()
	popup.popup_centered()

func _update_quote() -> void:
	popup.get_ok_button().disabled = entries.is_empty()
	if entries.is_empty():
		description.text = "No eligible items or portal entrances available."
		return
	var entry: Dictionary = entries[maxi(0, choices.selected)]
	if kind == "transmute":
		quantity.max_value = int(entry.available)
		var required := int(entry.required_power)
		popup.get_ok_button().disabled = int(pending.get("power", 1)) < required
		description.text = "%s requires Power %d. Selected power: %d.\nConsume %d %s → %d Gold Coins." % [
			entry.rarity, required, int(pending.get("power", 1)), int(quantity.value),
			entry.name, int(quantity.value) * int(entry.unit_gold)]
	else:
		description.text = "Recall to %s at (%d, %d).\nYour items travel with you." % [
			entry.name, entry.x, entry.y]

func _confirm() -> void:
	if entries.is_empty() or pending.is_empty(): return
	var entry: Dictionary = entries[maxi(0, choices.selected)]
	if kind == "transmute":
		pending.merge({"slot": int(entry.slot), "item_id": int(entry.item_id), "instance_id": int(entry.get("instance_id", 0)), "quantity": int(quantity.value)}, true)
	else:
		pending["entry"] = str(entry.key)
	_send(pending)
	pending.clear()
	selection_changed.emit()
