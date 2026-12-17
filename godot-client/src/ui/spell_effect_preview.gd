extends VBoxContainer
## A local demonstration of the catalog's production effect, in its own world.
## The thumbnail uses simple markers. The expanded view borrows the technique
## book's offline pair. Neither sends packets or changes gameplay actors.
signal selection_changed

const PreviewRigs = preload("res://src/ui/action_preview_rigs.gd")
const PreviewStage := preload("res://src/ui/action_preview_stage.gd")
const LOOP_SECONDS := 2.1

var viewport: SubViewport
var stage: PreviewStage
var effects: Node3D
var power_level := 1
var definition: Dictionary = {}
var clock := 0.0
var _camera: Camera3D
var _figures: Node3D
var _performers: Node3D
var rigs: PreviewRigs
var _expanded := false
var _caption: Label
var _empty: Label
var _view: SubViewportContainer

func _ready() -> void:
	name = "SpellEffectPreview"
	custom_minimum_size = Vector2(208, 180)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view = SubViewportContainer.new()
	_view.name = "EffectView"
	_view.stretch = true
	_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.hide()
	add_child(_view)
	_empty = Label.new()
	_empty.text = "Select a spell\nto preview its effect"
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_empty)
	_caption = Label.new()
	_caption.name = "PreviewCaption"
	_caption.text = "Effect preview"
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.add_theme_font_size_override("font_size", 12)
	add_child(_caption)
	visibility_changed.connect(_update_visibility)
	set_process(false)

func set_spell(spell: Dictionary, power: int) -> void:
	var tier := clampi(power, 1, 10)
	if definition == spell and power_level == tier:
		return
	definition = spell.duplicate(true)
	power_level = tier
	selection_changed.emit()
	_empty.visible = definition.is_empty()
	_view.visible = not definition.is_empty()
	_caption.text = "Effect preview" if definition.is_empty() else "%s · Power %d" % [
		str(definition.get("scope", "self")).capitalize(), power_level]
	if int(definition.get("max_power", 10)) == 1: _caption.text = "Choose destination"
	_update_visibility()

# The pane calls this during the transfer, before the view becomes visible.
func set_expanded(value: bool) -> void:
	_expanded = value and rigs != null
	if not _expanded and _performers != null:
		_performers.hide()
		_performers.process_mode = Node.PROCESS_MODE_DISABLED

func _update_visibility() -> void:
	var active := is_visible_in_tree() and not definition.is_empty()
	set_process(active)
	if active and viewport == null:
		_build_stage()
	if viewport == null:
		return
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	stage.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
	_clear_effects()
	if active:
		_arrange_stage()
		replay()

func _build_stage() -> void:
	stage = PreviewStage.new()
	viewport = stage.setup(_view, "PreviewWorld")
	_camera = stage.camera
	_view.resized.connect(_fit_cast)
	_figures = Node3D.new()
	_figures.name = "PreviewFigures"
	stage.add_child(_figures)
	_performers = Node3D.new()
	_performers.name = "PreviewActors"
	stage.add_child(_performers)
	effects = Node3D.new()
	effects.name = "PreviewEffects"
	stage.add_child(effects)

func _arrange_stage() -> void:
	for child in _figures.get_children():
		child.free()
	var scope := str(definition.get("scope", "self"))
	if _expanded:
		rigs.attach(_performers)
		_performers.show()
		_performers.process_mode = Node.PROCESS_MODE_INHERIT
		rigs.source.apply_equipment_visuals({})
		_fit_cast()
		return
	stage.place_shadows()
	stage.aim(Vector3(0, 5.8, 9), Vector3(0, 0.6, 0))
	_camera.size = maxf(6.8, 4.8 + SpellPresentation.power_radius(power_level) * 2.0)
	if scope == "target":
		_add_figure(Vector3(-1.7, 0, 0), Color("93bbd1"))
		_add_figure(Vector3(1.7, 0, 0), Color("ccab82"))
	elif scope == "burst":
		_camera.size = maxf(_camera.size, 10.8)
		_add_figure(Vector3(-3.8, 0, 0), Color("93bbd1"))
		for point: Vector3 in [Vector3(0.3, 0, 0.4), Vector3(2.0, 0, -0.6), Vector3(2.8, 0, 0.7)]:
			_add_figure(point, Color("ccab82"))
	elif scope == "allies":
		for point: Vector3 in [Vector3.ZERO, Vector3(-1.5, 0, -0.6), Vector3(1.5, 0, -0.6)]:
			_add_figure(point, Color("93bbd1"))
	else:
		_add_figure(Vector3.ZERO, Color("93bbd1"))

func _add_mesh(parent: Node3D, mesh: Mesh, at: Vector3, color: Color) -> void:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	instance.material_override = material
	parent.add_child(instance)

func _add_figure(at: Vector3, color: Color) -> void:
	var figure := Node3D.new()
	figure.position = at
	_figures.add_child(figure)
	var body := CapsuleMesh.new()
	body.radius = 0.19
	body.height = 0.85
	_add_mesh(figure, body, Vector3.UP * 0.65, color)
	var head := SphereMesh.new()
	head.radius = 0.16
	head.height = 0.32
	_add_mesh(figure, head, Vector3.UP * 1.28, color.lightened(0.15))
	var base := CylinderMesh.new()
	base.top_radius = 0.4
	base.bottom_radius = 0.44
	base.height = 0.06
	_add_mesh(figure, base, Vector3.UP * 0.015, color.darkened(0.6))

func _clear_effects() -> void:
	if effects != null:
		for child in effects.get_children():
			child.free()

func replay() -> void:
	clock = 0.0
	if viewport == null or not is_visible_in_tree() or definition.is_empty():
		return
	_clear_effects()
	var scope := str(definition.get("scope", "self"))
	var visual := int(definition.get("visual", -1))
	if visual < 0:
		return
	if _expanded:
		_cast(visual, scope)
	elif scope == "target":
		_add_effect(visual, Vector3(-1.7, 0, 0), Vector3(1.7, 0, 0))
	elif scope == "burst":
		var effect := _add_effect(visual, Vector3(1.5, 0, 0))
		effect.configure_area(2.5, scope)
	elif scope == "allies":
		for figure: Node3D in _figures.get_children():
			_add_effect(visual, figure.position)
	else:
		_add_effect(visual, Vector3.ZERO)

func _fit_cast() -> void:
	if not _expanded or _camera == null or not is_visible_in_tree(): return
	var scope := str(definition.get("scope", "self"))
	var radius := SpellPresentation.power_radius(power_level)
	var width := 2.0 + 2.2 * radius
	if scope == "target": width = 5.2 + 2.0 * radius
	if scope == "burst": width = 9.0
	if scope == "allies": width = 3.8 + 2.0 * radius
	_camera.size = maxf(width, 3.1 * _view.size.x / maxf(1.0, _view.size.y))
	stage.aim(Vector3(0.65, 3.4, 7), Vector3(0, 0.85, 0))

func _cast(visual: int, scope: String) -> void:
	var caster := rigs.source
	var receiver := rigs.target
	var paired := scope in ["target", "burst", "allies"]
	receiver.visible = paired
	var spread := 1.45 if scope == "allies" else 2.1
	caster.position = Vector3.LEFT * spread if paired else Vector3.ZERO
	receiver.position = Vector3.RIGHT * spread
	if scope == "burst":
		caster.position.x = -2.9
		receiver.position.x = 1.25
	for actor in [caster, receiver]:
		actor.server_target = actor.position
		actor.rotation.y = actor.desired_facing_yaw()
	# A three-quarter view separates both boots and the two wrist paths.
	if not paired: caster.rotation.y = -2.08
	if scope == "allies":
		caster.rotation.y = -2.6
		receiver.rotation.y = 2.6
	stage.place_shadows(caster, receiver)
	var action := SpellPresentation.action_for_effect(visual)
	caster.set_spell_variant(visual)
	caster.play_action(action if not action.is_empty() else &"idle", true)
	rigs.reset_target()
	for actor in [caster, receiver]:
		actor.animation_player.advance(0.0)
		actor._advance_facing_offset(1.0)
		actor.set_physics_process(false)
	if scope in ["target", "burst"]:
		var exchange := _add_effect(visual, caster.global_position, receiver.global_position)
		if scope == "burst": exchange.configure_area(2.5, scope)
		exchange.bind_actors(caster, receiver)
		if visual in WorldEffect3D.HARM_EFFECTS and exchange.flight != null:
			# Drain starts at the opponent. Its arrival belongs to the caster.
			var travel := 0.0 if visual in [10, 86] else float(exchange.flight.duration)
			rigs.queue_reaction(exchange.release_delay + travel)
	else:
		var local := _add_effect(visual, caster.global_position)
		local.bind_actors(caster, null)
		local.configure_timing(SpellPresentation.release_marker(action), 0.0)
		if scope == "allies":
			var ally := _add_effect(visual, receiver.global_position)
			ally.configure_timing(SpellPresentation.release_marker(action), 0.0)

func _add_effect(visual: int, origin: Vector3, target: Variant = null) -> WorldEffect3D:
	var effect := WorldEffect3D.new()
	effects.add_child(effect)
	effect.configure(visual, origin, target, power_level)
	return effect

func _process(delta: float) -> void:
	clock += delta
	if _expanded:
		rigs.advance_reaction(clock)
	if clock >= LOOP_SECONDS:
		replay()
