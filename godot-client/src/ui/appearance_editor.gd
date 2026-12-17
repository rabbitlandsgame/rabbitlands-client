extends PanelContainer
## Existing-player dressing room. Nothing changes in-world until the server
## accepts the explicit Apply command. Closing frees the preview actor.
## The dressing room and new characters share one workspace. The host owns
## its one preview, the server connection and the original palette bytes.

const STYLE := preload("res://src/ui/appearance_style.gd")
const STAGE := preload("res://src/ui/oldcraft_entry_style.gd")
const PREVIEW := preload("res://src/ui/appearance_preview.gd")
const WORKSPACE := preload("res://src/ui/appearance_workspace.gd")
const FORM = preload("res://src/ui/portrait_customization_form.gd")
const CHOICES = preload("res://src/actors/appearance_choices.gd")
const CUSTOMIZATION = preload("res://src/actors/portrait_customization.gd")
const COLOURS = preload("res://src/actors/appearance_colours.gd")
const COLOUR_PANEL = preload("res://src/ui/appearance_colour_panel.gd")
var _form
var _colours
var _grid: GridContainer
var _version: Callable
var _closeup_before := false
var _pickers: Dictionary = {}
var _viewport: SubViewport
var _stage: Node3D
var _camera: Camera3D
var _actor: ReplicatedActor3D
var _dto: Dictionary
var _model: Dictionary
var _animations: Dictionary
var _equipment: Dictionary
var _send: Callable
var _status: Label
var _workspace: WORKSPACE
var _preview_controls: PREVIEW
var _panel: VBoxContainer
var _hair_module := -1
var _show_equipment := false
var quality_level := -1
var _browser_asset_pending := false
var _browser_asset_poll := 0
var _preview_equipment: Dictionary = {}
var _browser_selection: Array = []
var _browser_owner := ""
var _browser_active_owner := ""
var _browser_owner_serial := 0
var _browser_retry: Button

func _asset_owner() -> String:
	return "appearance_preview:%d" % get_instance_id()

func set_preview_quality(level: int) -> void:
	quality_level = clampi(level, 0, 2)
	refresh_render_quality()

func refresh_render_quality() -> void:
	if OS.has_feature("web"):
		_refresh()
		return
	if is_instance_valid(_actor):
		var level := quality_level if quality_level >= 0 else LookProfile.quality()
		_actor.apply_render_quality(level, true)
		_preview_controls.set_quality(level)

func _ready() -> void:
	name = "AppearanceEditor"
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	z_index = 50
	theme = STYLE.controls()
	add_theme_stylebox_override("panel", STYLE.frame(14, 2))
	var columns := STYLE.row(self, 16)
	var stage_frame := PanelContainer.new()
	stage_frame.add_theme_stylebox_override("panel", STYLE.box(STYLE.FIELD, STYLE.LINE, 1, 1))
	stage_frame.custom_minimum_size = Vector2(214, 250)
	stage_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(stage_frame)
	var backdrop := TextureRect.new()
	backdrop.texture = PREVIEW.LIGHT.backdrop()
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_frame.add_child(backdrop)
	var preview := SubViewportContainer.new()
	preview.stretch = true
	stage_frame.add_child(preview)
	_viewport = SubViewport.new()
	_viewport.transparent_bg = true
	_viewport.own_world_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	preview.add_child(_viewport)
	_stage = Node3D.new()
	_viewport.add_child(_stage)
	STAGE.install_stage(_stage)
	_camera = Camera3D.new()
	_camera.cull_mask = 3
	_camera.current = true
	_stage.add_child(_camera)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	_stage.add_child(environment)
	var key := DirectionalLight3D.new()
	var rim := DirectionalLight3D.new()
	_stage.add_child(key)
	_stage.add_child(rim)
	_preview_controls = PREVIEW.new()
	var gear := CheckBox.new()
	_preview_controls.setup(preview, _viewport, _camera, environment.environment, key, rim, gear)
	_preview_controls.layers.selection_changed.connect(_refresh)
	gear.toggled.connect(func(enabled: bool) -> void:
		_show_equipment = enabled
		_refresh())
	preview.gui_input.connect(func(event: InputEvent) -> void:
		if _preview_controls.input(event):
			preview.accept_event())

	_panel = VBoxContainer.new()
	columns.add_child(_panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_panel.add_child(scroll)
	var options := VBoxContainer.new()
	options.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(options)
	var grid := GridContainer.new()
	grid.columns = 2
	options.add_child(grid)
	_grid = grid
	for category: String in ["skin", "hair", "hair_color", "eyes", "shirt", "pants", "boots"]:
		var label := Label.new()
		label.text = category.replace("_", " ").capitalize()
		grid.add_child(label)
		var picker := OptionButton.new()
		picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(picker)
		_pickers[category] = picker
		picker.item_selected.connect(func(_index: int) -> void:
			if category == "hair":
				_form.set_hair_style(picker.get_selected_id(), true)
			_refresh())
	_colours = COLOUR_PANEL.new()
	options.add_child(_colours)
	_colours.setup(_pickers, grid)
	_colours.changed.connect(_refresh)
	_colours.face_focus.connect(func(enabled: bool) -> void:
		if enabled:
			_closeup_before = _preview_controls.inspect.button_pressed
		_preview_controls.inspect.button_pressed = enabled or _closeup_before)
	_form = FORM.new()
	options.add_child(_form)
	_form.changed.connect(_refresh)
	_form.preset_selected.connect(_apply_preset)
	_workspace = WORKSPACE.new()
	add_child(_workspace)
	_workspace.setup(_panel, scroll, _form, _colours, _preview_controls, _values, _restore_look)
	_status = STYLE.label(_panel, "", 14)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var actions := STYLE.row(_panel)
	var close := STYLE.button(actions, "Close", "Leave the editor without sending changes")
	close.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close.pressed.connect(_close)
	var apply := STYLE.button(actions, "Apply appearance", "Send this look to the server")
	apply.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	STYLE.primary(apply)
	apply.pressed.connect(_apply)
	get_viewport().size_changed.connect(_fit)
	visibility_changed.connect(func() -> void:
		if not is_visible_in_tree():
			_release_preview())
	hide()
	set_process(false)

## `version` returns the negotiated appearance protocol (Network's
## appearance_protocol_version); without one the editor behaves as offline (1).
func open_for(dto: Dictionary, model: Dictionary, animations: Dictionary,
		equipment: Dictionary, send: Callable, version: Callable = Callable()) -> void:
	_release_preview()
	_show_equipment = false
	_preview_controls.reset(false)
	_dto = dto.duplicate(true)
	_model = model
	_animations = animations
	_equipment = equipment
	_send = send
	_version = version
	var appearance: Dictionary = _dto.get("appearance", {})
	var culture := AppearanceVariants.culture_for_actor_type(int(dto.get("actor_type", 0)))
	for category: String in _pickers:
		var part: int = {"shirt": 5, "pants": 4, "boots": 6}.get(category, 0)
		var choices := CHOICES.options("wardrobe" if int(part) > 0 else category, culture, part)
		if category == "skin" and culture == "luminous" and appearance.has("skin") and int(appearance.get("skin", -1)) == 0:
			# A Human save with Soft tan (skin 0, which the list does not offer
			# as a new pick) shows and keeps it.
			choices.insert(mini(1, choices.size()), CHOICES.soft_tan_option())
		CHOICES.populate(_pickers[category], choices)
	_colours.select_palette(appearance)
	_form.set_values(appearance)
	_form.set_body(int(dto.get("actor_type", 0)))
	_form.set_hair_style(AppearanceVariants.hair_style(int(appearance.get("hair", 0))))
	_colours.set_body("female" if int(dto.get("actor_type", 0)) == 0 else "male", model)
	_colours.set_values(appearance)
	set_protocol_version(protocol_version())
	_status.text = "Only Apply appearance sends your changes to the server."
	_workspace.start(int(dto.get("actor_type", 0)), protocol_version())
	show()
	_fit()
	_refresh()
	_fit.call_deferred()

## The negotiated version; 1 (offline) without a version source.
func protocol_version() -> int:
	return int(_version.call()) if _version.is_valid() else 1

## PC/3 controls follow the negotiated version (and its changes while open).
func set_protocol_version(version: int) -> void:
	var human := int(_dto.get("actor_type", -1)) in [0, 1]
	var enabled := version >= 3 and human
	set_detail_enabled(enabled)
	_form.set_age_enabled(version >= 4 and human)
	_colours.set_custom_colours_enabled(enabled)
	if is_instance_valid(_workspace):
		_workspace.protocol(int(_dto.get("actor_type", 0)), version)

func set_detail_enabled(enabled: bool) -> void:
	_form.set_detail_enabled(enabled)

func _apply_preset(look: Dictionary) -> void:
	_colours.select_palette(look)
	_colours.apply_preset(look.get("colours", {}) as Dictionary)

func _fit() -> void:
	if not is_visible_in_tree():
		return
	var window := get_viewport_rect().size
	var bounds := Vector2(1130, 808).min(window - Vector2(28, 28))
	_panel.custom_minimum_size.x = clampf(bounds.x * 0.497, 380, 552)
	size = bounds
	position = ((window - size) * 0.5).round()

func _restore_look(actor_type: int, look: Dictionary) -> void:
	if actor_type != int(_dto.get("actor_type", -1)):
		return
	_colours.select_palette(look)
	_form.set_values(look)
	_colours.set_values(look)
	_refresh()

func _values() -> Dictionary:
	var result: Dictionary = _form.values()
	for category: String in ["skin", "eyes", "shirt", "pants", "boots"]:
		result[category] = (_pickers[category] as OptionButton).get_selected_id()
	result.hair = AppearanceVariants.pack_hair((_pickers.hair as OptionButton).get_selected_id(), (_pickers.hair_color as OptionButton).get_selected_id())
	# The color panel adds the skin tone and color fields in saved form.
	result = _colours.values(result)
	# A palette pick replaces a custom color or slider position it opened with.
	return COLOURS.clear_replaced(_dto.get("appearance", {}) as Dictionary, result)

func _refresh() -> void:
	if not is_visible_in_tree():
		return
	var visuals := _preview_controls.layers.visuals(_dto.get("equipment_visuals", {}), _show_equipment, _equipment)
	var look := _values()
	_workspace.observe(int(_dto.get("actor_type", 0)), look)
	var level := quality_level if quality_level >= 0 else LookProfile.quality()
	if OS.has_feature("web"):
		var selection := [look, visuals, level]
		if _browser_owner.is_empty() or _browser_selection != selection:
			if not _browser_owner.is_empty() and _browser_owner != _browser_active_owner:
				WebPrototype.retire_groups(_browser_owner)
			_browser_owner_serial += 1
			_browser_owner = "%s:%d" % [_asset_owner(), _browser_owner_serial]
			_browser_selection = selection.duplicate(true)
		var groups := WebPrototype.scene_groups(str(_model.get("scene", ""))).duplicate()
		groups.append_array(WebPrototype.equipment_groups(visuals))
		groups.append_array(WebPrototype.appearance_groups(_model, look, level))
		_browser_asset_pending = not WebPrototype.ensure_groups(groups, _browser_owner, 1)
		set_process(_browser_asset_pending)
		if _browser_asset_pending:
			_status.text = "Preparing selected look…"
			if not WebPrototype.group_failure(groups).is_empty():
				_status.text = "The selected look could not be prepared. Retry or choose another look."
				if not is_instance_valid(_browser_retry):
					_browser_retry = Button.new()
					_browser_retry.text = "Retry selected look"
					_status.get_parent().add_child(_browser_retry)
					_browser_retry.pressed.connect(func() -> void: WebPrototype.retry_failed(); _refresh())
				_browser_retry.show()
				set_process(false)
			return
		if is_instance_valid(_browser_retry): _browser_retry.hide()
		_status.text = ""
		if not _browser_active_owner.is_empty() and _browser_active_owner != _browser_owner:
			WebPrototype.retire_groups(_browser_active_owner)
		_browser_active_owner = _browser_owner
	_form.set_hair_style(AppearanceVariants.hair_style(int(look.get("hair", 0))))
	_form.update_derived(look)
	_colours.update_context(look, _model)
	# A different High haircut can switch between native and fitted meshes.
	# Retain the browser asset lease throughout the swap.
	var module := int(look.get("hair_module", 0))
	if is_instance_valid(_actor) and module != _hair_module:
		_actor.queue_free()
		_actor = null
	_hair_module = module
	if not is_instance_valid(_actor):
		_actor = ReplicatedActor3D.new()
		_stage.add_child(_actor)
		_actor.apply_render_quality(level, true)
		var dto := _dto.duplicate(true)
		dto.x = 0
		dto.y = 0
		dto.rotation = 0
		dto.appearance = look
		dto.equipment_visuals = visuals.duplicate()
		dto.equipment_fallback_parts = []
		_actor.configure(dto, CoordinateAdapter.new({"walkingHeight": 0.0}), _model, _animations, _equipment)
		STAGE.center_stage(_stage, _actor.position)
		_actor.set_nameplate_visible(false)
		_preview_equipment = visuals.duplicate(true)
	else:
		_actor.apply_appearance_variants(look)
		if _preview_equipment != visuals:
			_preview_controls.equipment_changed(visuals)
			_actor.apply_equipment_visuals(visuals)
			_preview_equipment = visuals.duplicate(true)
	if OS.has_feature("web"): _actor.apply_render_quality(level, true)
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_preview_controls.set_quality(level)
	_preview_controls.set_actor(_actor)

func _process(_delta: float) -> void:
	if not _browser_asset_pending: return
	var now := Time.get_ticks_msec()
	if now < _browser_asset_poll: return
	_browser_asset_poll = now + 100
	_refresh()

## Sends the palette bytes and every field the negotiated version carries;
## a value the server cannot save is refused here, with the gate's message.
## Without a version source (the local preview lab) every field is sent, as
## before.
func _apply() -> void:
	var look := _values()
	var version := protocol_version() if _version.is_valid() else PortraitCustomization.LATEST
	var validation := PortraitCustomization.validate(look, version)
	var error: int = OK
	if not validation.ok:
		error = ERR_UNAVAILABLE if validation.error == "unsupported" else ERR_INVALID_DATA
	else:
		var entries := PackedStringArray()
		for field: String in look:
			var carried := PortraitCustomization.field_version(field)
			if carried == 0 or carried <= version:
				entries.append("%s=%d" % [field, look[field]])
		error = _send.call("#appearance " + " ".join(entries))
	if error == OK:
		_status.text = "Appearance requested. The server will confirm in chat."
	elif error == ERR_UNAVAILABLE:
		var reason := str(validation.get("message", "")) if not validation.ok else ""
		_status.text = (reason if not reason.is_empty() else "This server needs an update to save the new face, eye and hair controls.") \
			+ " Your preview is still available."
	else:
		_status.text = "Could not send. Reconnect and try again."

func _release_preview() -> void:
	if is_instance_valid(_workspace):
		_workspace.stop()
	if is_instance_valid(_preview_controls):
		_preview_controls.clear()
	_hair_module = -1
	_browser_asset_pending = false
	set_process(false)
	_preview_equipment.clear()
	if is_instance_valid(_actor):
		_actor.queue_free()
		_actor = null
	if OS.has_feature("web"):
		if not _browser_active_owner.is_empty(): WebPrototype.retire_groups(_browser_active_owner)
		if not _browser_owner.is_empty() and _browser_owner != _browser_active_owner:
			WebPrototype.retire_groups(_browser_owner)
		_browser_active_owner = ""
		_browser_owner = ""
		_browser_selection.clear()
		if is_instance_valid(_browser_retry): _browser_retry.hide()
	if is_instance_valid(_viewport):
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED

func _close() -> void:
	hide()

func _exit_tree() -> void:
	if OS.has_feature("web"): _release_preview()
