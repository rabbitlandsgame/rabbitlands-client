extends RefCounted
## Portraits and the two dressing stages share a neutral key and cool rim.
## The other settings are inspection lights only, never part of a saved look.
const NAMES := ["Daylight", "Sunset", "Moonlight"]
const SKY := Color("233039")
const LIGHTS := [
	[Color("dae2f3"), 0.46, Color("fff4e8"), 1.0, Color("cdf2ff"), 1.09],
	[Color("d2bbca"), 0.44, Color("ffb975"), 1.35, Color("ffd99d"), 1.38],
	[Color("acb5db"), 0.38, Color("badbff"), 0.92, Color("acdeff"), 1.45],
]
# Compatibility lights the preview in sRGB. Match the three illustrated
# setups with a softer key so light skin and pale hair retain their detail.
const COMPATIBILITY_LIGHTS := [
	[Color("d8e6ff"), 0.54, Color("fffaf4"), 0.24, Color("cdf2ff"), 0.316, 0.90],
	[Color("d8c3cc"), 0.545, Color("ffc67d"), 0.392, Color("ffdda9"), 0.386, 0.85],
	[Color("a8b9e2"), 0.525, Color("b1d5ff"), 0.23, Color("b9deff"), 0.348, 0.82],
]


static func apply(environment: Environment, key: DirectionalLight3D, rim: DirectionalLight3D,
		index: int = 0) -> void:
	var lights: Array = LIGHTS[clampi(index, 0, LIGHTS.size() - 1)]
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		lights = COMPATIBILITY_LIGHTS[clampi(index, 0, COMPATIBILITY_LIGHTS.size() - 1)]
		key.light_specular = lights[6]
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = lights[0]
	environment.ambient_light_energy = lights[1]
	key.light_color = lights[2]
	key.light_energy = lights[3]
	rim.light_color = lights[4]
	rim.light_energy = lights[5]
	# A rear specular highlight shines straight through open hair cards
	# at grazing angles. Keep the cool edge on the silhouette and let the
	# front light own the highlights on skin, eyes, teeth and metal.
	rim.light_specular = 0.0
	if key.shadow_enabled:
		key.shadow_opacity = 0.55
		key.shadow_blur = 3.5
		key.directional_shadow_max_distance = 8.0
		key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL


static func aim(key: DirectionalLight3D, rim: DirectionalLight3D, yaw: float, pitch: float) -> void:
	key.rotation = Vector3(-clampf(pitch + 0.42, 0.24, 1.05), yaw + 0.60, 0.0)
	rim.rotation = Vector3(-0.56, yaw + PI + 0.45, 0.0)


## A diffuse pool of light behind the shoulders keeps dark hair readable.
static func backdrop() -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.58, 1.0])
	gradient.colors = PackedColorArray([Color("50656b"), Color("293d47"), Color("17212e")])
	var texture := GradientTexture2D.new()
	texture.width = 256
	texture.height = 256
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.54)
	texture.fill_to = Vector2(1.05, 0.98)
	return texture
