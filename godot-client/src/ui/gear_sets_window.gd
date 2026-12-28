extends PanelContainer
## The server resolves actual copies and swaps the complete outfit as one move.
const Parts := preload("res://src/ui/crafting_window_parts.gd")
const HINT := "Wear a set outside combat. Keep the exact pieces in your pack."
const PACK_HINT := "Wear a set outside combat. Open storage nearby to use stored gear."
const STORAGE_HINT := "For sets marked Storage, gear you take off goes into storage."
var _bank: Control
var _pack: Control
var _current: Label
var _status: Label
var _row_list: VBoxContainer
var _confirm: HBoxContainer
var _prompt: Label
var _pending := ""
var _placed := false
var _refresh_timer := Timer.new()
var send_command: Callable = func(command: String) -> Error: return Network.send_chat(command)

func configure(main: Control) -> void:
	name = "GearSetsWindow"
	_bank = main.storage_panel
	_pack = main.inventory_panel
	hide()
	theme = main.theme.duplicate() as Theme if main.theme != null else Theme.new()
	theme.set_color("font_color", "Label", Color.WHITE)
	add_theme_stylebox_override("panel", Parts.style(Parts.BRONZE, Color("171510"), 10))
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 6)
	add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	var title := Parts.label(header, "Equipment loadouts")
	title.add_theme_font_size_override("font_size", 16)
	title.modulate = Parts.AMBER
	Parts.button(header, "×", hide).tooltip_text = "Close loadouts"
	var drag := WindowDrag.attach(self, header)
	drag.reserved_bottom = 88
	drag.moved.connect(func(_pos: Vector2) -> void: _placed = true)
	_current = Parts.label(body, "", 12)
	_current.modulate = Parts.IVORY
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	_row_list = VBoxContainer.new()
	_row_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_row_list.add_theme_constant_override("separation", 5)
	scroll.add_child(_row_list)
	_confirm = HBoxContainer.new()
	body.add_child(_confirm)
	_prompt = Parts.label(_confirm, "", 12)
	Parts.button(_confirm, "Cancel", _cancel)
	Parts.button(_confirm, "Confirm", _submit, true)
	_status = Parts.label(body, HINT, 12)
	_status.custom_minimum_size.y = 28
	_cancel()
	main.window_stack.register(self)
	get_viewport().size_changed.connect(_fit)
	# Wrapped labels first measure at the old width. Fit again after layout
	# settles, including when a confirmation or a longer outfit appears.
	minimum_size_changed.connect(_fit, CONNECT_DEFERRED)
	_row_list.minimum_size_changed.connect(_fit, CONNECT_DEFERRED)
	_refresh_timer.one_shot = true
	_refresh_timer.timeout.connect(_refresh)
	add_child(_refresh_timer)
	AppState.inventory_contents_changed.connect(_inventory_updated)
	AppState.state_changed.connect(_changed)
	visibility_changed.connect(_cancel)
	visibility_changed.connect(_refresh_timer.stop)

func _fit() -> void:
	if not visible: return
	var room := get_viewport_rect().size - Vector2(112, 104)
	var height := get_combined_minimum_size().y + _row_list.get_combined_minimum_size().y + 6
	var width := minf(480, room.x)
	var center := room * 0.5 + Vector2(8, 8)
	# Keep both sides of a storage swap visible when the windows are apart.
	if not _placed and _bank.visible and _pack.visible and _pack.get_parent() == get_parent():
		var left := _bank.get_rect() if _bank.position.x < _pack.position.x else _pack.get_rect()
		var right := maxf(_bank.position.x, _pack.position.x)
		var gap := right - left.end.x - 16
		if gap >= 380:
			width = minf(width, gap)
			center.x = (left.end.x + right) * 0.5
	size = Vector2(width, minf(clampf(height, 360, 520), room.y))
	if not _placed: position = center - size * 0.5
	position = position.clamp(Vector2(8, 8), (room - size + Vector2(8, 8)).max(Vector2(8, 8)))

func _inventory_updated() -> void:
	if visible:
		_cancel()
		if _refresh_timer.is_stopped():
			_refresh_timer.start(0.15)

func _changed(path: StringName) -> void:
	if path == &"connection" and AppState.gear_sets.is_empty():
		hide()
	elif path == &"gear_sets":
		var data: Dictionary = AppState.gear_sets
		if not data.has("rows"): return
		_refresh_timer.stop()
		if data.show:
			show()
			WindowStack.activate(self)
		if visible: _display(data)

func _refresh() -> void:
	if visible: _send("sync")

func _display(data: Dictionary) -> void:
	_cancel()
	_current.text = "Wearing  ·  " + (", ".join(data.current) if data.current else "No equipment")
	for child: Node in _row_list.get_children():
		_row_list.remove_child(child)
		child.queue_free()
	for index: int in data.rows.size():
		var entry: Dictionary = data.rows[index]
		var card := Parts.card(_row_list)
		var line := HBoxContainer.new()
		card.add_child(line)
		var caption := Parts.label(line, "%d   %s" % [index + 1, entry.label])
		caption.modulate = Color("b0d99d") if entry.active else Parts.AMBER
		var key := str(index + 1)
		if entry.items.is_empty():
			var save := Parts.button(line, "Save current", _send.bind("save " + key))
			save.disabled = data.current.is_empty()
			save.tooltip_text = "Put on your gear first" if save.disabled else "Remember exactly what you are wearing"
		else:
			var wear := Parts.button(line, "Worn" if entry.active else "Wear", _send.bind("wear " + key), true)
			wear.disabled = entry.active or not entry.reason.is_empty()
			wear.tooltip_text = entry.reason if entry.reason else "Wear this set  ·  #gear wear " + key
			var stored: Array = entry.get("from_storage", [])
			var returned: Array = entry.get("to_storage", [])
			if not wear.disabled and (not stored.is_empty() or not returned.is_empty()):
				caption.text += "  ·  Storage"
				var lines: PackedStringArray = []
				if not stored.is_empty():
					lines.append("From storage  ·  " + ", ".join(stored))
				if not returned.is_empty():
					lines.append("To storage  ·  " + ", ".join(returned))
				wear.tooltip_text = "\n".join(lines)
			var update := Parts.button(line, "Update", _ask.bind("replace " + key, "Replace %s with your current gear?" % entry.label))
			update.disabled = data.current.is_empty() or entry.active
			Parts.button(line, "Clear", _ask.bind("clear " + key, "Forget %s? You keep every item." % entry.label))
		var names := PackedStringArray(entry.items)
		if not str(entry.get("companion", "")).is_empty():
			names.append("Companion · " + str(entry.companion))
		var items := Parts.label(card, ", ".join(names) if entry.items else "Empty", 12)
		items.modulate = Parts.IVORY if entry.items else Parts.MUTED
		if entry.reason: Parts.label(card, entry.reason, 12).modulate = Color("f5ac87")
	var hint := HINT
	if data.has("at_storage"):
		hint = STORAGE_HINT if data.at_storage else PACK_HINT
	_status.text = data.notice if data.notice else hint
	_status.modulate = Color("f5ac87") if data.failed else Parts.IVORY
	_fit()

func _ask(command: String, message: String) -> void:
	_pending = command
	_prompt.text = message
	_status.hide()
	_confirm.show()

func _cancel() -> void:
	_pending = ""
	_confirm.hide()
	_status.show()

func _submit() -> void:
	if not _pending.is_empty(): _send(_pending)

func _send(command: String) -> void:
	_cancel()
	if send_command.call("#gear " + command) != OK:
		_status.text = "Could not reach the server. Reopen loadouts when connected."
	elif command.begins_with("wear "):
		# Wear sends inventory first, then the full set list. Wait for that
		# reply across slow frames and only sync if it fails to arrive.
		_refresh_timer.start(5.0)
