extends PanelContainer
## The server resolves actual copies and swaps the complete outfit as one move.
const Parts := preload("res://src/ui/crafting_window_parts.gd")
const HINT := "Wear a set outside combat. Keep the exact pieces in your pack."
var _current: Label
var _status: Label
var _row_list: VBoxContainer
var _confirm: HBoxContainer
var _prompt: Label
var _pending := ""
var _placed := false
var _refresh_queued := false
var send_command: Callable = func(command: String) -> Error: return Network.send_chat(command)

func configure(main: Control) -> void:
	name = "GearSetsWindow"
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
	AppState.state_changed.connect(_changed)
	visibility_changed.connect(_cancel)

func _fit() -> void:
	if not visible: return
	var room := get_viewport_rect().size - Vector2(112, 104)
	var height := get_combined_minimum_size().y + _row_list.get_combined_minimum_size().y + 6
	size = Vector2(minf(480, room.x), minf(clampf(height, 360, 520), room.y))
	if not _placed: position = (room - size) * 0.5 + Vector2(8, 8)
	position = position.clamp(Vector2(8, 8), (room - size + Vector2(8, 8)).max(Vector2(8, 8)))

func _changed(path: StringName) -> void:
	if path == &"connection" and AppState.gear_sets.is_empty():
		hide()
	elif path == &"inventory" and visible:
		_cancel()
		if not _refresh_queued:
			_refresh_queued = true
			_refresh.call_deferred()
	elif path == &"gear_sets":
		var data: Dictionary = AppState.gear_sets
		if not data.has("rows"): return
		_refresh_queued = false
		if data.show: show()
		if visible: _display(data)

func _refresh() -> void:
	if not _refresh_queued: return
	_refresh_queued = false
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
			var update := Parts.button(line, "Update", _ask.bind("replace " + key, "Replace %s with your current gear?" % entry.label))
			update.disabled = data.current.is_empty() or entry.active
			Parts.button(line, "Clear", _ask.bind("clear " + key, "Forget %s? You keep every item." % entry.label))
		var items := Parts.label(card, ", ".join(entry.items) if entry.items else "Empty", 12)
		items.modulate = Parts.IVORY if entry.items else Parts.MUTED
		if entry.reason: Parts.label(card, entry.reason, 12).modulate = Color("f5ac87")
	_status.text = data.notice if data.notice else HINT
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
