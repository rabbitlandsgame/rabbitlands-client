extends Node3D
## A preview keeps its own viewport while the active tab borrows the actors.
## The floor uses their positions for soft shadows without a shadow map.
const FloorShader := preload("res://src/ui/action_preview_floor.gdshader")
var camera: Camera3D
var _floor := ShaderMaterial.new()

func setup(container: SubViewportContainer, label: String) -> SubViewport:
	var viewport := SubViewport.new()
	viewport.name = label
	viewport.own_world_3d = true
	viewport.handle_input_locally = false
	viewport.gui_disable_input = true
	viewport.msaa_3d = Viewport.MSAA_2X
	container.add_child(viewport)
	viewport.add_child(self)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color("111c29")
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color("ced9df")
	world.environment.ambient_light_energy = 0.75
	add_child(world)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-40, -30, 0)
	light.light_energy = 1.1
	add_child(light)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	# Gameplay labels use a separate camera with different billboard scaling.
	camera.cull_mask = 1
	add_child(camera)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(28, 56)
	ground.mesh = plane
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ground.position.y = -0.035
	_floor.shader = FloorShader
	_floor.set_shader_parameter("backdrop", world.environment.background_color)
	ground.material_override = _floor
	add_child(ground)
	return viewport

# With orthographic projection we can move back without changing framing.
# Keep the near plane clear of the ground in a tall window.
func aim(eye: Vector3, focus: Vector3) -> void:
	camera.position = eye
	camera.look_at(focus)
	camera.position += camera.basis.z * 14.0

func place_shadows(first: Node3D = null, second: Node3D = null) -> void:
	const OFF_STAGE := Vector3(32, 0, 0)
	_floor.set_shader_parameter("first", first.position if first != null and first.visible else OFF_STAGE)
	_floor.set_shader_parameter("second", second.position if second != null and second.visible else OFF_STAGE)
