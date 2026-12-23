extends Control
## Orbit, light and animate the host's one existing SubViewport. Nothing
## here references the live player, alters equipment data or sends commands.
const STYLE := preload("res://src/ui/appearance_style.gd")
const LAYERS := preload("res://src/ui/appearance_layers.gd")
const EXPRESSIONS := preload("res://src/ui/appearance_expressions.gd")
const FRAME_TIME := 1.0 / 30.0
const LIGHT := preload("res://src/ui/appearance_lighting.gd")
enum View { FRONT, LEFT, BACK, RIGHT, FACE, CHEST, CAPE, LEGS }
const VIEWS := {
	View.FRONT: "Front", View.LEFT: "Left side", View.BACK: "Back", View.RIGHT: "Right side",
	View.FACE: "Face", View.CHEST: "Chest & shoulders", View.CAPE: "Cape & back", View.LEGS: "Legs & boots",
}
const MOTIONS := [&"idle", &"walk", &"run", &"combat_idle", &"emote_greet",
	&"attack_primary", &"cast", &"emote_dance", &"attack_secondary", &"attack_flurry",
	&"defend", &"emote_cheer"]
const MOTION_NAMES := ["Idle", "Walk", "Run", "Guard", "Wave", "Attack", "Cast", "Dance",
	"Backhand", "Flurry", "Block", "Cheer"]
const MELEE := [&"attack_secondary", &"attack_flurry"]
const ATTACKS := [&"attack_primary", &"attack_secondary", &"attack_flurry"]
const ONE_SHOTS := [&"emote_greet", &"cast", &"emote_cheer", &"defend",
	&"ranged_draw", &"ranged_attack", &"attack_flurry_secondary"]
var expression: EXPRESSIONS
var inspect: CheckButton
var gear: CheckBox
var layers: LAYERS
var pause: Button
var step: Button
var views: MenuButton
var _view: int = View.FRONT
var _center_button: Button
var _original: Label
var motion: OptionButton
var light: OptionButton
var _viewport: SubViewport
var _camera: Camera3D
var _environment: Environment
var _key: DirectionalLight3D
var _rim: DirectionalLight3D
var _actor: ReplicatedActor3D
var _trials := {}
var _timer: Timer
var _playback_mode := Node.PROCESS_MODE_INHERIT
var _yaw := PI + 0.18
var _pitch := 0.065
var _zoom := 1.0
var _section := ""
var _prior_gear := false
var _picking := false
var _crest := false
var _active_motion := 0
var _phase: StringName
var _quality := -1
var _wide_pose := false
var _compact := false
var _top: PanelContainer
var _bottom: PanelContainer
var _footer: HBoxContainer


func setup(view: SubViewportContainer, viewport: SubViewport, camera: Camera3D,
		environment: Environment, key: DirectionalLight3D, rim: DirectionalLight3D,
		gear_button: CheckBox) -> void:
	name = "AppearancePreview"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = STYLE.controls()
	view.add_child(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_viewport = viewport
	_camera = camera
	_environment = environment
	_key = key
	_rim = rim
	gear = gear_button
	var header := _bar(true)
	if gear.get_parent() != null:
		gear.reparent(header, false)
	else:
		header.add_child(gear)
	gear.text = "Gear"
	gear.custom_minimum_size = Vector2(0, 32)
	gear.accessibility_name = "Show equipment"
	gear.tooltip_text = "Preview equipment over your outfit"
	layers = LAYERS.new()
	layers.setup(header, gear)
	motion = _choice(header, "Motion", "Preview animation", MOTION_NAMES)
	motion.item_selected.connect(_perform)
	light = _choice(header, "Light", "Preview lighting", LIGHT.NAMES)
	light.item_selected.connect(_light)
	_timer = Timer.new()
	_timer.one_shot = true
	add_child(_timer)
	_timer.timeout.connect(_advance)
	_footer = _bar(false)
	pause = STYLE.button(_footer, "", "Pause preview", "Pause")
	pause.name = "PausePreview"
	pause.toggle_mode = true
	pause.toggled.connect(_pause)
	step = STYLE.button(_footer, "", "Next frame (1/30 second)", "NextFrame")
	step.name = "NextFrame"
	step.hide()
	step.pressed.connect(_next_frame)
	var left := STYLE.button(_footer, "", "Turn left", "Left")
	left.pressed.connect(_turn.bind(-PI / 4.0))
	inspect = CheckButton.new()
	inspect.name = "InspectFace"
	inspect.text = "Face"
	inspect.custom_minimum_size.y = 34
	inspect.accessibility_name = "Inspect face"
	inspect.tooltip_text = "Switch between face and full body"
	_footer.add_child(inspect)
	inspect.toggled.connect(_focus)
	var right := STYLE.button(_footer, "", "Turn right", "Right")
	right.pressed.connect(_turn.bind(PI / 4.0))
	_center_button = STYLE.button(_footer, "", "Center the camera and reset zoom", "Center")
	_center_button.pressed.connect(_center)
	views = MenuButton.new()
	views.name = "CameraViews"
	views.icon = STYLE.icon("Camera")
	views.flat = false
	views.custom_minimum_size = Vector2(34, 34)
	views.add_theme_constant_override("icon_max_width", 19)
	views.accessibility_name = "Camera views"
	views.tooltip_text = "View the front, sides, back or a close-up"
	_footer.add_child(views)
	var menu := views.get_popup()
	for id: int in VIEWS:
		if id == View.FACE:
			menu.add_separator()
		menu.add_item(VIEWS[id], id)
	menu.id_pressed.connect(_select_view)
	menu.visibility_changed.connect(_place_views)
	expression = EXPRESSIONS.new()
	_footer.add_child(expression)
	_original = STYLE.label(self, "Starting look", 14, STYLE.PAPER)
	_original.add_theme_stylebox_override("normal", STYLE.box(STYLE.PANEL, STYLE.BRASS, 1, 6))
	_original.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_original.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_original.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_original.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_original.hide()
	resized.connect(_resize)
	_light(0)
	_resize()


func _bar(top: bool) -> HBoxContainer:
	var panel := PanelContainer.new()
	add_child(panel)
	panel.add_theme_stylebox_override("panel", STYLE.box(Color("10161de8"), STYLE.BRASS, 1, 4, 6))
	if top:
		_top = panel
		panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		panel.grow_vertical = Control.GROW_DIRECTION_END
	else:
		_bottom = panel
		panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	var row := STYLE.row(panel, 4)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	return row


func _choice(parent: Control, symbol: String, description: String, options: Array) -> OptionButton:
	var menu := OptionButton.new()
	menu.name = symbol
	menu.add_theme_constant_override("icon_max_width", 18)
	menu.accessibility_name = description
	menu.tooltip_text = description
	for label: String in options:
		menu.add_icon_item(STYLE.icon(symbol), label)
	menu.select(0)
	parent.add_child(menu)
	return menu


func _resize() -> void:
	if not is_instance_valid(light):
		return
	# Drop the decorative icons first on narrow previews.
	var compact := size.x < 420
	var footer_width := size.x - (38.0 if step.visible else 0.0)
	var narrow := footer_width < 375
	var caption := footer_width >= (495.0 if expression.visible else 410.0)
	views.text = "View" if caption else ""
	views.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT if caption else HORIZONTAL_ALIGNMENT_CENTER
	_center_button.visible = footer_width >= (328.0 if expression.visible else 256.0)
	var gap := 2 if footer_width < 307 and expression.visible else 4
	if _footer.get_theme_constant("separation") != gap:
		_footer.add_theme_constant_override("separation", gap)
	# Keep the camera and expression controls on one line beside the
	# class rail. The highlighted face icon is still a toggle.
	if narrow != inspect.text.is_empty():
		inspect.text = "" if narrow else "Face"
		for key: StringName in [&"checked", &"unchecked"]:
			if narrow:
				inspect.add_theme_icon_override(key, STYLE.icon("Face"))
			else:
				inspect.remove_theme_icon_override(key)
	gear.add_theme_font_size_override("font_size", 12 if narrow else 14)
	for menu: OptionButton in [motion, light, expression]:
		menu.add_theme_font_size_override("font_size", 12 if narrow else (13 if compact else 14))
		if compact != _compact:
			var symbol := STYLE.icon(menu.name) if not compact else null
			for index: int in menu.item_count:
				menu.set_item_icon(index, symbol)
		menu.fit_to_longest_item = not compact
	_compact = compact
	for panel: PanelContainer in [_top, _bottom]:
		var minimum := panel.get_combined_minimum_size()
		panel.size = minimum
		panel.position = Vector2(roundf((size.x - minimum.x) / 2.0),
			8 if panel == _top else size.y - minimum.y - 8)
	var box := _original.get_combined_minimum_size()
	_original.size = box
	_original.position = Vector2(roundf((size.x - box.x) * .5), _bottom.position.y - box.y - 6)
	frame()


func set_quality(level: int) -> void:
	level = clampi(level, 0, 2)
	if _quality == level:
		return
	_quality = level
	_viewport.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][level]
	_key.shadow_enabled = level == 2
	_light(light.selected)


func set_actor(actor: ReplicatedActor3D, picking := false) -> void:
	var changed := not is_instance_valid(_actor) or _actor != actor or _picking != picking
	if changed:
		pause.button_pressed = false
	_actor = actor
	_picking = picking
	if changed and is_instance_valid(_actor):
		_actor.try_portrait_details({} if _picking or _original.visible else _trials)
	_crest = is_instance_valid(actor) and actor.preview_has_crest()
	_update_choices()
	visible = not picking
	if is_instance_valid(_actor):
		_actor.set_outfit_preview_paused(pause.button_pressed)
	if picking:
		_timer.stop()
		if is_instance_valid(_actor) and _active_motion != 0:
			_actor.end_cinematic_presentation()
	elif changed:
		_perform(0 if motion.is_item_disabled(motion.selected) else motion.selected)
	frame()


func _update_choices() -> void:
	var ready := is_instance_valid(_actor) and not _picking
	var ranged := ready and _actor.preview_attack_action() == &"ranged_draw"
	for action: StringName in MELEE:
		motion.set_item_disabled(MOTIONS.find(action), ranged)
	var show_face := ready and inspect.button_pressed and motion.visible
	var was_visible := expression.visible
	expression.bind_preview(_actor.rl_head() if show_face else null)
	if was_visible != expression.visible:
		_resize()


func clear() -> void:
	try_details({})
	expression.bind_preview(null)
	expression.reset()
	pause.button_pressed = false
	_timer.stop()
	if is_instance_valid(_actor) and _active_motion != 0:
		_actor.end_cinematic_presentation()
	_actor = null
	_active_motion = 0
	_phase = &"idle"
	_section = ""


func reset(show_gear: bool) -> void:
	try_details({})
	_section = ""
	_prior_gear = show_gear
	gear.set_pressed_no_signal(show_gear)
	layers.reset()
	inspect.set_pressed_no_signal(false)
	expression.bind_preview(null)
	expression.reset()
	light.select(0)
	_light(0)
	_perform(0)
	_center()


func section_changed(section: String) -> void:
	if _section == section:
		return
	var before := _section in ["Hair", "Face", "Outfit"]
	var uncover := section in ["Hair", "Face", "Outfit"]
	if not before and uncover:
		_prior_gear = gear.button_pressed
	if uncover:
		gear.button_pressed = false
	elif before:
		gear.button_pressed = _prior_gear
	_section = section
	inspect.button_pressed = section in ["Face", "Hair"]
	if inspect.button_pressed:
		_perform(0)
	_center()


func _place_views() -> void:
	var menu := views.get_popup()
	if not menu.visible:
		return
	# PopupMenu may already have shifted up to fit in the window.
	# Align with the actual button, including in the narrow class layout.
	var anchor := views.get_global_rect().position if menu.is_embedded() else views.get_screen_position()
	var edge := get_global_rect().end.x if menu.is_embedded() else get_screen_position().x + size.x
	menu.position = Vector2i(mini(menu.position.x, roundi(edge) - menu.size.x - 4),
		roundi(anchor.y) - menu.size.y - 6)


## Dedicated close-ups keep their anchor while orbiting or changing gear.
## Pick a new view without interrupting playback or disturbing a held pose.
func _select_view(id: int) -> void:
	if id not in VIEWS:
		return
	_view = id
	inspect.set_pressed_no_signal(id == View.FACE)
	_zoom = 1.0
	_pitch = .025 if id == View.FACE else .065
	match id:
		View.LEFT: _yaw = PI * .5
		View.RIGHT: _yaw = PI * 1.5
		View.BACK, View.CAPE: _yaw = 0.0
		_: _yaw = PI
	_update_choices()
	frame()


func original_visible(enabled: bool) -> void:
	_original.visible = enabled
	if is_instance_valid(_actor) and not _picking:
		_actor.try_portrait_details({} if enabled else _trials)


func try_details(values: Dictionary) -> void:
	_trials = values
	if is_instance_valid(_actor) and not _picking and not _original.visible:
		_actor.try_portrait_details(values)


func _focus(closeup: bool) -> void:
	_view = View.FACE if closeup else View.FRONT
	_zoom = 1.0
	_pitch = 0.025 if closeup else 0.065
	_update_choices()
	frame()


func _center() -> void:
	_yaw = PI + (0.13 if inspect.button_pressed else 0.18)
	_focus(inspect.button_pressed)


func _turn(delta: float) -> void:
	_yaw += delta
	frame()


func set_front_view() -> void:
	_yaw = PI
	_focus(inspect.button_pressed)


## The offline workshop has a separate pose picker and can hold an attack.
## Leave headshots close, and frame the full upper reach on every resize.
func set_workshop_pose(armed: bool) -> void:
	motion.hide()
	pause.hide()
	layers.hide()
	_update_choices()
	_wide_pose = armed
	_resize()


## Hold the whole preview rig, including cloth, expressions, and the timer
## between draw, hold and release. Orbit and lighting live outside this node.
func _pause(enabled: bool) -> void:
	if is_instance_valid(_actor):
		if enabled:
			_playback_mode = _actor.process_mode
		_actor.process_mode = Node.PROCESS_MODE_DISABLED if enabled else _playback_mode
		_actor.set_outfit_preview_paused(enabled)
	_timer.paused = enabled
	pause.icon = STYLE.icon("Play" if enabled else "Pause")
	pause.tooltip_text = "Resume preview" if enabled else "Pause preview"
	pause.accessibility_name = pause.tooltip_text
	pause.accessibility_description = pause.tooltip_text
	step.visible = enabled and pause.visible
	_resize()


## The animation and the timer between clips share one clock while paused.
## Crossing a boundary uses only the rest of this frame on the next clip.
func _next_frame() -> void:
	if not pause.button_pressed or not is_instance_valid(_actor) or _picking:
		return
	var delta := FRAME_TIME
	if not _timer.is_stopped():
		var left := _timer.time_left
		if left <= delta:
			_actor.step_outfit_preview(left)
			delta -= left
			_timer.stop()
			_advance()
		if not _timer.is_stopped():
			_timer.start(_timer.time_left - delta)
	if delta > 0.0:
		_actor.step_outfit_preview(delta)


func _perform(index: int, resume := true) -> void:
	if resume:
		pause.button_pressed = false
	_timer.stop()
	motion.select(index)
	if is_instance_valid(_actor) and not _picking:
		var action: StringName = MOTIONS[index]
		if action == &"attack_primary":
			action = _actor.preview_attack_action()
		if action == &"idle":
			if _active_motion != 0:
				_actor.end_cinematic_presentation()
			_phase = action
		else:
			_play(action)
	_active_motion = index
	_resize()


func _play(action: StringName) -> void:
	var rate := 0.0
	if action in [&"walk", &"run"] and _actor.resolver != null:
		# In place, the normal travel clock has no displacement to measure.
		# Pass the clip's authored ground speed, accounting for body scale.
		var stride := _actor.resolver.stride_speed_for_action(action)
		rate = stride * _actor.resolver.playback_speed_for_action(action)
	_phase = action
	_actor.set_cinematic_presentation(_actor.global_position, _actor.rotation.y, action, rate)
	if action == &"ranged_hold":
		_timer.start(0.65)
	elif action in ONE_SHOTS or action in ATTACKS:
		_timer.start(maxf(_actor.cinematic_action_duration(action), 0.1))


func _advance() -> void:
	if not is_instance_valid(_actor) or _picking:
		return
	if _phase == &"ranged_draw":
		_play(&"ranged_hold")
	elif _phase == &"ranged_hold":
		_play(&"ranged_attack")
	elif _phase == &"attack_flurry":
		_play(&"attack_flurry_secondary")
	else:
		_perform(0, false)


func equipment_changed(visuals: Dictionary) -> void:
	if MOTIONS[_active_motion] not in ATTACKS or not is_instance_valid(_actor):
		return
	for slot: int in [0, 1, 8]:
		if int(visuals.get(slot, visuals.get(str(slot), 0))) != int(_actor._equipment_visuals.get(slot, 0)):
			_perform(0)
			return


func _light(index: int) -> void:
	LIGHT.apply(_environment, _key, _rim, index)
	_resize()


func input(event: InputEvent) -> bool:
	if _picking or not is_visible_in_tree():
		return false
	var drag := Vector2.ZERO
	if event is InputEventMouseButton and event.pressed and event.button_index in [
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_zoom = clampf(_zoom * (0.88 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 0.88), 0.45, 1.65)
	elif event is InputEventMouseMotion and event.button_mask & (MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT):
		drag = event.relative
	elif event is InputEventScreenDrag:
		drag = event.relative
	else:
		return false
	_yaw -= drag.x * 0.01
	_pitch = clampf(_pitch + drag.y * 0.006, -0.32, 0.55)
	frame()
	return true


func frame() -> void:
	if not is_instance_valid(_actor) or _picking or size.x <= 1.0 or size.y <= 1.0:
		return
	var closeup := inspect.button_pressed
	var height := maxf(_actor.head_height(), 0.8)
	var anchor := ReplicatedActor3D.PORTRAIT_HEIGHT_RATIO if closeup else 0.515
	# Fit both dimensions. Leave room for the top and bottom controls
	# at short heights, and for the shield at narrow aspect ratios.
	var room := maxf(0.5, 1.0 - 118.0 / size.y)
	var vertical := (0.315 if closeup else 1.11) / room
	var action: StringName = MOTIONS[_active_motion]
	var reach := 1.22 if action in ATTACKS or action in [&"cast", &"emote_dance", &"emote_cheer"] else 0.79
	if _view in [View.CHEST, View.CAPE]:
		anchor = .808
		vertical = .64 / room
		reach = .58
	elif _view == View.LEGS:
		anchor = .272
		vertical = .595 / room
		reach = .51
	elif _wide_pose and not closeup:
		vertical = maxf(vertical, 1.5 / room)
		reach = 1.68
	# Keep the entire height range in a fixed frame. Pulling the camera
	# back as the player drags would disguise the change in length.
	var side_room := 0.285
	var back := 0.0
	if _crest and _view != View.LEGS:
		anchor += .022
		vertical += .034 / room
		if closeup:
			back = .031
			side_room = .302
	var focus := _actor.position + Vector3(0.0, anchor, back) * height
	var across := (side_room if closeup else reach) * size.y / size.x
	_camera.fov = 30.0
	var distance := height * maxf(vertical, across) * _zoom / (2.0 * tan(deg_to_rad(_camera.fov * 0.5)))
	var horizontal := cos(_pitch) * distance
	_camera.position = focus + Vector3(sin(_yaw) * horizontal, sin(_pitch) * distance, cos(_yaw) * horizontal)
	_camera.look_at(focus)
	LIGHT.aim(_key, _rim, _yaw, _pitch)
