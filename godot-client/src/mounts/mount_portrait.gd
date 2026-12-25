extends SubViewportContainer
## The card displays the actual approved runtime model, including horse tack.
const Profiles := preload("res://src/mounts/mount_profiles.gd")
var viewport: SubViewport
var actor: ReplicatedActor3D
var coat := preload("res://src/mounts/mount_coat_visual.gd").new()
var _id := ""
var _active := false
var _allow_download := false
var _coat_id := "original"
var _next_poll := 0
static var _build_frame := -1
static var _models: Dictionary = {}
var _warm_jobs: Array[Dictionary] = []
var _camera: Camera3D
var yaw := 0.0
const BACKDROP := Color("1b262b")
const FLOOR := preload("res://src/ui/action_preview_floor.gdshader")

# Rest-space measurements of the approved meshes, including ears, hooves,
# tails and tack. Yaw and tilt in degrees, pivot, full orbit width/height,
# ground contact and stance. Holding the same size throughout a turn keeps a
# head-on view from zooming into the animal. No vertex readback in the HUD.
const FRAMES := {
	"moor_pony": [60, 11, Vector3(-0.004, 0.869, 0.0), Vector2(2.724, 2.223),
		Vector3(-0.001, -0.003, 0.110), Vector2(0.613, 1.330)],
	"golden_plains_horse": [60, 11, Vector3(-0.001, 0.869, 0.0), Vector2(2.601, 2.141),
		Vector3(-0.001, -0.003, 0.140), Vector2(0.614, 1.205)],
	"crystalback_tortoise": [57, 12, Vector3(0.0, 0.828, -0.003), Vector2(3.092, 2.293),
		Vector3(0.004, -0.003, 0.041), Vector2(1.850, 1.906)],
	"rabbit": [51, 10, Vector3(-0.002, 0.490, 0.0), Vector2(1.088, 1.180),
		Vector3(0.001, -0.003, 0.041), Vector2(0.557, 0.609)],
	"jadefeather_raptor": [53, 11, Vector3(-0.314, 0.821, -0.203), Vector2(2.838, 2.192),
		Vector3(-0.314, -0.059, 0.238), Vector2(1.120, 0.515)],
	"giant_rat": [51, 8, Vector3(-.018, .875, -.526), Vector2(5.075, 2.48),
		Vector3(-.008, -.003, .033), Vector2(1.232, 1.945)],
	"cave_salamander": [54, 11, Vector3(0.001, 0.866, -0.010), Vector2(5.268, 2.587),
		Vector3(0.001, -0.003, 0.581), Vector2(1.998, 2.115)],
	"lantern_stag": [56, 10, Vector3(0.0, 0.875, -0.002), Vector2(1.594, 2.028),
		Vector3(-0.001, -0.003, 0.059), Vector2(0.652, 0.623)],
	"cheetah": [59, 10, Vector3(-0.002, 0.258, 0.0), Vector2(1.087, 0.688),
		Vector3(0.0, -0.003, 0.128), Vector2(0.260, 0.478)],
}

static func _model_catalog() -> Dictionary:
	if _models.is_empty():
		_models = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json")).models
	return _models

func _owner() -> String:
	return "mount_portrait:%d" % get_instance_id()

## A card renders its still once after each build, resize or show. The browser
## builds a card when it scrolls into view and releases it when it leaves;
## desktop builds it here and keeps it, so a card never opens empty.
func configure(id: String) -> void:
	_id = id
	if not resized.is_connected(_resize_view): resized.connect(_resize_view)
	if not visibility_changed.is_connected(_shown): visibility_changed.connect(_shown)
	if OS.has_feature("web"):
		set_process(false)
		return
	_build(id)
	set_process(false)

func _build(id: String) -> void:
	viewport = SubViewport.new()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	stretch = true
	if custom_minimum_size == Vector2.ZERO:
		custom_minimum_size = Vector2(220, 215)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	viewport.own_world_3d = true
	viewport.size = Vector2i(2, 2)
	viewport.msaa_3d = Viewport.MSAA_2X
	# The pose is a paused rest frame: one render shows exactly what every
	# later frame would, until the card is resized or its coat changes.
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(viewport)
	var stage := Node3D.new()
	viewport.add_child(stage)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = BACKDROP
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("d0dcf0")
	environment.environment.ambient_light_energy = .54
	stage.add_child(environment)
	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	stage.add_child(_camera)
	# Keep the face in soft, warm key light as the view turns. The blue
	# edge light separates dark manes from the background without glow.
	_light(Vector3(-32, -29, 0), Color("fff0d6"), 1.02)
	_light(Vector3(-23, 136, 0), Color("b9dfff"), 1.18)
	var profile := Profiles.read(id)
	var models := _model_catalog()
	var config: Dictionary = models[id].duplicate(true)
	config.import.scale = float(config.import.scale) * float(profile.get("visualScale", 1.0))
	actor = ReplicatedActor3D.new()
	stage.add_child(actor)
	var errors := actor.configure({"actor_id": 0, "x": 0, "y": 0, "rotation": 0, "kind": 5, "name": ""},
		CoordinateAdapter.new({"walkingHeight": 0.0}), config,
		JSON.parse_string(FileAccess.get_file_as_string(config.animationMap)))
	if not errors.is_empty():
		push_warning("Mount portrait: " + str(errors))
		return
	var offset: Array = profile.get("visualOffsetMetres", [0.0, 0.0, 0.0])
	actor.position += Vector3(float(offset[0]), float(offset[1]), float(offset[2]))
	actor.set_physics_process(false)
	actor.set_process(false)
	for child: Node in actor.get_children():
		if child is Node3D and child.name != "NativeModel":
			(child as Node3D).hide()
	if profile.has("borrowedTack"):
		var tack := preload("res://src/mounts/borrowed_mount_tack.gd").new()
		stage.add_child(tack)
		var tack_errors := tack.configure(actor.get_skeleton(), profile.borrowedTack, profile)
		if not tack_errors.is_empty():
			push_warning("Mount portrait tack: " + str(tack_errors))
		# Static portrait uses the native rest frame; its saddle stays aligned.
		actor.animation_player.pause()
	_frame()
	_ground(stage)
	coat.configure(actor,id,profile)
	coat.apply(_coat_id)
	if actor.animation_player != null:
		# A still card avoids a second animation/attachment clock in the HUD.
		actor.animation_player.pause()
		actor.process_mode = Node.PROCESS_MODE_DISABLED
	set_active(true)

func _light(angles: Vector3, colour: Color, energy: float) -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = angles
	light.light_color = colour
	light.light_energy = energy
	_camera.add_child(light)


func turn(degrees: float) -> void:
	yaw = wrapf(degrees, -180.0, 180.0)
	_resize_view()


func _frame() -> void:
	if not is_instance_valid(_camera) or not is_instance_valid(actor):
		return
	var rig := actor.get_skeleton()
	if rig == null: return
	var view: Array = FRAMES.get(_id, [48, 11, Vector3(0, .8, 0), Vector2(3, 2.4)])
	var up := Vector3.UP
	var tilt := deg_to_rad(float(view[1]))
	var direction := Vector3(0.0, sin(tilt), cos(tilt)).rotated(up, -deg_to_rad(float(view[0]) + yaw))
	var focus := rig.global_transform * (view[2] as Vector3)
	var window: Vector2 = view[3]
	var aspect := maxf(0.2, size.x / maxf(size.y, 1.0))
	_camera.size = maxf(window.y, window.x / aspect) * rig.global_basis.y.length()
	_camera.global_position = focus + (rig.global_basis * direction).normalized() * 7.0
	_camera.look_at(focus)


func _ground(stage: Node3D) -> void:
	if not FRAMES.has(_id): return
	var view: Array = FRAMES[_id]
	var span: Vector2 = view[5]
	var rig := actor.get_skeleton()
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(32, 32)
	floor_mesh.mesh = plane
	floor_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = FLOOR
	material.set_shader_parameter("backdrop", BACKDROP)
	material.set_shader_parameter("slate", Color("435557"))
	material.set_shader_parameter("first", Vector3(0.0, 0.0, -.24))
	material.set_shader_parameter("second", Vector3(0.0, 0.0, .24))
	floor_mesh.material_override = material
	stage.add_child(floor_mesh)
	floor_mesh.global_transform = rig.global_transform * Transform3D(
		Basis.from_scale(Vector3(maxf(span.x, span.y * .54) * 1.54, 1.0, span.y * 1.55)), view[4])


func _resize_view() -> void:
	_frame()
	_redraw()


func _redraw() -> void:
	if _active and is_instance_valid(viewport):
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

## SubViewportContainer turns its viewport back to UPDATE_ALWAYS whenever it
## (or a parent window) is shown again; the still needs only one more render.
func _shown() -> void:
	if is_visible_in_tree(): _redraw.call_deferred()

func set_coat(coat_id: String) -> void:
	if _coat_id == coat_id: return
	_coat_id = coat_id
	if actor != null:
		coat.apply(coat_id)
		_redraw()

func set_browser_preview(active: bool, allow_download: bool) -> void:
	_allow_download = allow_download
	set_active(active)

func set_active(active: bool) -> void:
	if OS.has_feature("web"):
		if _active == active: return
		_active = active
		set_process(active)
		if not active:
			WebPrototype.release_groups(_owner())
			# Offscreen cards retain no model, animation library or GPU stage.
			if is_instance_valid(viewport): viewport.queue_free()
			viewport = null
			_camera = null
			actor = null
			coat = preload("res://src/mounts/mount_coat_visual.gd").new()
		return
	_active = active
	if is_instance_valid(viewport):
		# The still is kept while closed and rendered once more on opening.
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE if active else SubViewport.UPDATE_DISABLED

func _process(_delta: float) -> void:
	if not _active or not _allow_download or viewport != null or _id.is_empty(): return
	var now := Time.get_ticks_msec()
	if now < _next_poll: return
	_next_poll = now + 100
	if not WebPrototype.ensure_groups(WebPrototype.mount_groups(_id), _owner(), 1): return
	if not _browser_resources_ready(): return
	var frame := Engine.get_process_frames()
	if _build_frame == frame: return
	_build_frame = frame
	_build(_id)
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	set_process(false)

func _browser_resources_ready() -> bool:
	var main := get_node_or_null("/root/Main")
	var warmer: Variant = main.get("actor_resource_warmup") if main != null else null
	if warmer == null: return true
	if _warm_jobs.is_empty():
		var models := _model_catalog()
		var config: Dictionary = models.get(_id, {})
		_warm_jobs.append({"model":config, "animation":JSON.parse_string(FileAccess.get_file_as_string(config.animationMap))})
		var borrowed := str((Profiles.read(_id).get("borrowedTack", {}) as Dictionary).get("source", ""))
		if not borrowed.is_empty() and borrowed != str(config.get("scene", "")):
			for model: Dictionary in models.values():
				if str(model.get("scene", "")) == borrowed:
					_warm_jobs.append({"model":model, "animation":JSON.parse_string(FileAccess.get_file_as_string(model.animationMap))})
					break
	var ready := true
	for job: Dictionary in _warm_jobs:
		if not warmer.request(job.model, job.animation): ready = false
	return ready

func _exit_tree() -> void:
	if OS.has_feature("web"): WebPrototype.release_groups(_owner())
