extends VBoxContainer
## Borrow the inspector's live viewport while the list is folded away.
## One stage serves both sizes. No second set of rigs or effects is loaded.
const UI := preload("res://src/ui/action_book_ui.gd")
var _list: Control
var _home: Control
var _preview: Control
var _expand: Button
var _back: Button
var _pause: Button
var _vertical_flags: int

func setup(list: Control, preview: Control, header: HBoxContainer, search: LineEdit) -> void:
	name = "ActionPreview"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list = list
	_preview = preview
	_home = preview.get_parent() as Control
	_vertical_flags = preview.size_flags_vertical
	hide()
	var panes := list.get_parent()
	panes.add_child(self)
	panes.move_child(self, list.get_index() + 1)
	_expand = UI.button("Preview")
	_expand.name = "ExpandPreview"
	_expand.tooltip_text = "Show the animation in place of the list"
	_expand.disabled = true
	_expand.pressed.connect(expand)
	header.add_child(_expand)
	header.move_child(_expand, 1)
	var controls := HBoxContainer.new()
	add_child(controls)
	_back = UI.button("Back to list")
	_back.pressed.connect(collapse)
	controls.add_child(_back)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls.add_child(spacer)
	var replay := UI.button("Replay")
	replay.pressed.connect(_restart)
	controls.add_child(replay)
	_pause = UI.button("Pause")
	_pause.toggle_mode = true
	_pause.toggled.connect(_set_paused)
	controls.add_child(_pause)
	search.text_changed.connect(func(_query: String): collapse())

func set_available(available: bool) -> void:
	_expand.disabled = not available
	if not available:
		collapse()

func expand() -> void:
	if visible or _expand.disabled: return
	_list.hide()
	_expand.hide()
	# Visibility can propagate before the viewport's 3D children reenter
	# the tree. Keep it hidden until the whole stage is attached.
	_preview.hide()
	_preview.reparent(self, false)
	if _preview.has_method("set_expanded"):
		_preview.call("set_expanded", true)
	move_child(_preview, 0)
	_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_preview.show()
	show()
	_back.grab_focus()

func collapse() -> void:
	if not visible: return
	_pause.button_pressed = false
	hide()
	if _preview.has_method("set_expanded"):
		_preview.call("set_expanded", false)
	_preview.hide()
	_preview.reparent(_home, false)
	_preview.size_flags_vertical = _vertical_flags
	_preview.show()
	_list.show()
	_expand.show()

func resume() -> void:
	_pause.button_pressed = false

func _restart() -> void:
	resume()
	_preview.call("replay")

func _set_paused(paused: bool) -> void:
	_pause.text = "Resume" if paused else "Pause"
	_preview.process_mode = Node.PROCESS_MODE_DISABLED if paused else Node.PROCESS_MODE_INHERIT
	var viewport := _preview.get("viewport") as SubViewport
	if viewport == null: return
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED if paused else SubViewport.UPDATE_ALWAYS
	for emitter: Node in viewport.find_children("*", "GPUParticles3D", true, false):
		(emitter as GPUParticles3D).speed_scale = 0.0 if paused else 1.0
