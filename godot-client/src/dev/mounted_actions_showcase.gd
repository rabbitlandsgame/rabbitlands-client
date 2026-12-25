extends Control
## Offline review using the same rider, mount, action router and props as play.
const Profiles := preload("res://src/mounts/mount_profiles.gd")
const Designs := preload("res://src/ui/appearance_designs.gd")
const DEMOS := [
	["SWORD & SHIELD", "luminous_female", "golden_plains_horse", "Sorrel", 0, {0: 115, 1: 111}, 30.0],
	["PAIRED BLADES", "luminous_male", "jadefeather_raptor", "Halden", 2, {0: 114, 1: 161}, -34.0],
	["POLEARM", "luminous_male", "lantern_stag", "Silas", 3, {0: 134}, -43.0],
	["MOUNT STRIKE", "luminous_male", "moor_pony", "Taran", 0, {}, 56.0],
	["TWO-HANDED", "luminous_female", "rabbit", "Osa", 2, {0: 144}, -30.0],
	["CUT AT A TROT", "luminous_female", "cheetah", "Linn", 1, {0: 119}, -34.0],
]
const PANELS := [
	["BOW · STANDING", "luminous_male", "cruise", "ranged_draw", false],
	["BOW · TROT + CAPE", "luminous_female", "cruise", "ranged_draw", true],
	["OFFENSIVE SPELL · TROT", "luminous_male", "cruise", "cast_aggressive", true],
	["WARD · GALLOP", "luminous_female", "burst", "cast_defensive", true],
	["HEAL · WALK", "luminous_female", "walk", "heal", true],
	["CHANNEL · GALLOP", "luminous_male", "burst", "cast_channel_enter", true]]
var actors: Array[ReplicatedActor3D] = []
var clock := 0.0
var released := false
var paused := false
var manual := false
var melee := false
var _beat := 0
var _cameras: Array[Camera3D] = []
var _grid: GridContainer
var _focus := -1

func _ready() -> void:
	var mount := ""
	melee = "--melee" in OS.get_cmdline_user_args()
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--mount=") and arg.trim_prefix("--mount=") in Profiles.PATHS:
			mount = arg.trim_prefix("--mount=")
	var panels := DEMOS if melee else PANELS
	var background := ColorRect.new()
	background.color = Color("111b23")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 18)
	add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)
	var title := Label.new()
	title.text = "RABBIT LANDS   /   MOUNTED MELEE" if melee else "RABBIT LANDS   /   MOUNTED BOW & SPELL ANIMATIONS"
	title.add_theme_font_size_override("font_size", 23)
	title.add_theme_color_override("font_color", Color("e6d3a7"))
	column.add_child(title)
	_grid = GridContainer.new()
	_grid.columns = 3
	_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_grid)
	var models: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json")).models
	var mapping: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/animations/luminous.json"))
	var equipment: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/equipment.json"))
	for index: int in panels.size():
		var panel: Array = panels[index]
		var id: String = (panel[2] if mount.is_empty() else mount) if melee else "moor_pony"
		var box := VBoxContainer.new()
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_grid.add_child(box)
		var label := Label.new()
		label.text = panel[0]
		if melee:
			label.text = str(panel[0]) + "   ·   " + Profiles.display_name(id)
			label.add_theme_color_override("font_color", Color("e0d8c7"))
		label.add_theme_font_size_override("font_size", 17)
		box.add_child(label)
		var container := SubViewportContainer.new()
		container.stretch = true
		if melee:
			container.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			container.gui_input.connect(_choose_panel.bind(index))
		container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		container.size_flags_vertical = Control.SIZE_EXPAND_FILL
		box.add_child(container)
		var viewport := SubViewport.new()
		viewport.own_world_3d = true
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		viewport.msaa_3d = Viewport.MSAA_4X
		container.add_child(viewport)
		var stage := Node3D.new()
		viewport.add_child(stage)
		var environment := WorldEnvironment.new()
		environment.environment = Environment.new()
		environment.environment.background_mode = Environment.BG_COLOR
		environment.environment.background_color = Color("29353b")
		environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		environment.environment.ambient_light_color = Color("d0dcf0")
		environment.environment.ambient_light_energy = .65
		stage.add_child(environment)
		var light := DirectionalLight3D.new()
		light.rotation_degrees = Vector3(-45, -35, 0)
		light.light_energy = 1.2
		stage.add_child(light)
		var ground := MeshInstance3D.new()
		var mesh := CylinderMesh.new()
		mesh.top_radius = 2.0
		mesh.bottom_radius = 2.0
		mesh.height = .06
		ground.mesh = mesh
		ground.position.y = -.03
		var material := StandardMaterial3D.new()
		material.albedo_color = Color("46504a")
		ground.material_override = material
		stage.add_child(ground)
		var camera := Camera3D.new()
		camera.fov = 43
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.size = 3.3
		camera.cull_mask = 3
		stage.add_child(camera)
		camera.position = Vector3(3.8, 3.0, -5.7) if index != 1 else Vector3(3.8, 3.0, 5.7)
		camera.look_at(Vector3(0, 1.15, .15))
		var actor := ReplicatedActor3D.new()
		stage.add_child(actor)
		var worn := {0: 164} if index < 2 else {}
		if index in [1, 5]:
			worn[2] = 1
		var look := {"hair": 0}
		var gait: String = "cruise" if melee else panel[2]
		if melee:
			camera.near = .2
			camera.far = 15.0
			ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_cameras.append(camera)
			_frame(index, deg_to_rad(panel[6]))
			camera.size = 4.1 if index in [1, 2, 4] else 3.68
			mesh.top_radius = 2.4
			mesh.bottom_radius = 2.45
			material.albedo_color = Color("3e4e51")
			environment.environment.background_color = Color("203239")
			environment.environment.ambient_light_energy = .52
			light.rotation_degrees = Vector3(-38, 150, 0)
			light.shadow_enabled = true
			light.directional_shadow_max_distance = 15.0
			light.shadow_bias = .065
			light.shadow_normal_bias = .55
			light.light_angular_distance = .7
			light.light_color = Color("ffefd6")
			light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
			var rim := DirectionalLight3D.new()
			rim.rotation_degrees = Vector3(-26, 30, 0)
			rim.light_energy = .72
			rim.light_color = Color("ffe3bc")
			stage.add_child(rim)
			var fill := DirectionalLight3D.new()
			fill.light_color = Color("cadaef")
			fill.light_energy = .45
			fill.rotation_degrees = Vector3(-14, -120, 0)
			stage.add_child(fill)
			actor.apply_render_quality(ActorRenderQuality.Quality.HIGH, true)
			worn = CreationArchetypes.loadout_at(panel[4])
			for slot in [0, 1, 3, 8]:
				worn.erase(slot)
			worn.merge(panel[5])
			look = Designs.portrait(panel[3])
		var errors := actor.configure({"actor_id": 900 + index, "x": 0, "y": 0,
			"rotation": 0, "kind": 1, "name": "", "appearance": look,
			"equipment_visuals": worn},
			CoordinateAdapter.new({"walkingHeight": 0.0}), models[panel[1]], mapping, equipment)
		if not errors.is_empty():
			push_error(str(errors))
		actor.set_physics_process(false)
		actor.set_process(false)
		actor._presentation_speed = 5.0 if gait == "cruise" else (7.5 if gait == "burst" else 1.67)
		if melee:
			actor.position = Vector3.ZERO
			actor.rotation.y = 0.0
			actor.server_target = actor.global_position
			if index == 5:
				actor._segment_start = actor.server_target + Vector3.BACK
		actor.set_mount_state({"mode": "mounted", "mount_id": id, "gait": gait, "step_us": 200000}, models)
		for child: Node in actor.get_children():
			if child is Node3D and child.name not in ["NativeModel", "MountedPony", "CombatPresentation"]:
				(child as Node3D).hide()
		actors.append(actor)
	var instructions := Label.new()
	instructions.text = "SPACE  pause / resume     R  restart     •     Seated legs remain driven by the riding pose"
	if melee:
		instructions.text = "Click a rider to enlarge or return       SPACE   Pause / resume       .   Step while paused       ← →   Orbit       R   Restart"
	instructions.add_theme_font_size_override("font_size", 14)
	column.add_child(instructions)
	restart()

func _choose_panel(event: InputEvent, index: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_focus = -1 if _focus == index else index
		_grid.columns = 3 if _focus < 0 else 1
		for i in _grid.get_child_count():
			_grid.get_child(i).visible = _focus < 0 or i == _focus

func _frame(index: int, angle: float) -> void:
	var camera := _cameras[index]
	var aim := Vector3(0, 1.32, 0)
	camera.position = aim + Vector3(sin(angle) * 6.0, 2.48, -cos(angle) * 6.0)
	camera.look_at(aim)

func restart() -> void:
	clock = 0.0
	released = false
	_beat = 0
	if melee:
		for i in actors.size():
			var actor := actors[i]
			actor._in_combat = true
			actor._segment_duration = .2 if i == 5 else 0.0
			actor._mount_visual.state.gait = "cruise" if i == 5 else "idle"
			actor.play_action(&"combat_idle", true)
		return
	for index: int in actors.size():
		if index == 2:
			actors[index].set_spell_variant(2)
		elif index == 3:
			actors[index].set_spell_variant(75)
		elif index == 4:
			actors[index].set_spell_variant(3)
		actors[index].play_action(&"run" if PANELS[index][4] else &"idle")
		actors[index].play_action(StringName(PANELS[index][3]), true)

func _process(delta: float) -> void:
	if not paused and not manual:
		advance_sequence(delta)

func _strike(actor: ReplicatedActor3D, technique := "") -> void:
	actor.play_action(actor._next_melee_action(), true)
	if not technique.is_empty():
		actor.play_technique(technique, "strike")

func _melee_beat(beat: int) -> void:
	match beat:
		0:
			for actor: ReplicatedActor3D in actors:
				actor.play_action(&"attack_primary", true)
		1:
			_strike(actors[0], "shield_bash")
			_strike(actors[1], "flurry")
			_strike(actors[2], "lunge")
			for i in [3, 4, 5]:
				actors[i].play_action(&"attack_secondary", true)
		2, 3:
			_strike(actors[1], "flurry")
		4:
			for i in actors.size():
				actors[i].play_action(&"pain" if i % 2 else &"defend", true)
		5:
			for actor: ReplicatedActor3D in actors:
				actor._in_combat = false
				actor.play_action(&"idle")

func advance_sequence(delta: float) -> void:
	clock += delta
	if melee:
		const BEATS := [.5, 1.7, 2.05, 2.4, 3.35, 4.3]
		while _beat < BEATS.size() and clock >= BEATS[_beat]:
			_melee_beat(_beat)
			_beat += 1
		if clock >= 5.0:
			restart()
		return
	if clock >= 1.0 and not released:
		released = true
		actors[0].play_action(&"ranged_attack", true)
		actors[1].play_action(&"ranged_attack", true)
	if clock > 3.2 and actors[5]._mount_visual.upper.action == &"cast_channel":
		actors[5].play_action(&"cast_exit", true)
	if clock > 4.5:
		restart()

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE:
			paused = not paused
			for actor: ReplicatedActor3D in actors:
				actor._mount_visual.set_process(not paused)
		elif melee and event.keycode in [KEY_LEFT, KEY_RIGHT]:
			for i in _cameras.size():
				var pos := _cameras[i].position
				_frame(i, atan2(pos.x, -pos.z) + (.26 if event.keycode == KEY_RIGHT else -.26))
		elif melee and paused and event.keycode == KEY_PERIOD:
			advance_sequence(1.0 / 60.0)
			for actor: ReplicatedActor3D in actors:
				actor._mount_visual._process(1.0 / 60.0)
		elif event.keycode == KEY_R:
			restart()
