class_name MapMarker3D
extends Node3D
const WORLD_LABEL_STYLE := preload("res://src/ui/world_label_style.gd")
const SPELL_MATERIALS = preload("res://src/world/spell_visual_material.gd")
const TextColors := preload("res://src/ui/text_colors.gd")
## A navigation marker on the map and in the gameplay viewport. The world
## effect is a green ground glow, rising sparks and a floating label; the
## full map keeps its larger gold pin. Personal annotations use a slim,
## segmented green beacon and a named cross on the Tab map.
## This presentation never decides that a server marker has been reached.

## The visual layer the full-map camera renders, shared with world objects.
const MAP_MARKER_LAYER := 4
## Server questline_marker.MARKER. Only the server knows if a stage can
## be shown. Riddles and quarry grounds have no marker.
const DISPATCH_ID := 537
const STORY_ID := 560
const RUMOUR_ID := 561
const TRAINING_ID := 536
const VISIT_ID := 539
## Signed Ashore, Watchpost, Nash, field dispatch, local job, story and rumour.
const QUEST_PINS := [534, 535, TRAINING_ID, DISPATCH_ID, VISIT_ID, STORY_ID, RUMOUR_ID]
const RUMOUR_SYMBOL := "✦"
const RUMOUR_COLOUR := Color("83efe0")
const MARKER_COLOUR := Color(0.98, 0.78, 0.22)
const GAMEPLAY_LAYER := 2
const WORLD_COLOUR := Color(0.4, 1.0, 0.08)
const RING_COLOUR := Color("169b45")
const WORLD_RANGE := 90.0
const REDRAPE_METRES := 0.15
const LABEL_HEIGHT := 3.7
const PERSONAL_RANGE := 48.0
static var _beacon_mesh: ArrayMesh

var marker_id: int = -1
var server_tile: Vector2i = Vector2i.ZERO
var label: String = ""
var target_actor_id: int = -1
var positional_dispatch := false
var quarry_unavailable := false
var _ground_glow: MeshInstance3D
var _flat_glow: ArrayMesh
var _quarry := false
var _world_label: Label3D
var _sparks: GPUParticles3D
var _personal_light: StandardMaterial3D
var _draped_at := Vector3(NAN, NAN, NAN)

## This pin is a one-visit offer. Only show a route while the player
## can actually click its destination on the current map.
static func training_marked(state: Node) -> bool:
	var pin: Dictionary = state.map_markers.get(TRAINING_ID, {})
	return not pin.is_empty() and not str(state.current_map).is_empty() \
		and str(pin.get("map_id", "")) == EloriaProtocol.map_id_from_reference(state.current_map)


static func visit_label(state: Node) -> String:
	var pin: Dictionary = state.map_markers.get(VISIT_ID, {})
	if not pin.is_empty() and not str(state.current_map).is_empty() \
			and pin.get("map_id") == EloriaProtocol.map_id_from_reference(state.current_map):
		return str(pin.get("label", ""))
	return ""


func configure(dto: Dictionary, adapter: CoordinateAdapter, draw_map_pin := true) -> void:
	marker_id = int(dto.get("marker_id", -1))
	server_tile = Vector2i(int(dto.get("x", 0)), int(dto.get("y", 0)))
	label = str(dto.get("label", ""))
	var previous_actor := target_actor_id
	target_actor_id = int(dto.get("actor_id", -1))
	positional_dispatch = marker_id == DISPATCH_ID and target_actor_id < 0
	quarry_unavailable = false
	name = "MapMarker_%d" % marker_id
	position = adapter.tile_center(server_tile.x, server_tile.y)
	if _world_label == null:
		_build_world_visual(not draw_map_pin and marker_id < 0)
	# Tracked stories use the fixed-size quest glyph at every map zoom.
	if draw_map_pin and marker_id not in QUEST_PINS and not has_node("Pin"):
		_build_map_pin()
	if target_actor_id < 0 or target_actor_id != previous_actor:
		set_quarry_height(0.0)
	var symbol := RUMOUR_SYMBOL + "  " if marker_id == RUMOUR_ID else "!  " if marker_id in QUEST_PINS else ""
	_world_label.text = symbol + (label if not label.is_empty() else "Marker")

## Once the player reaches a story, leave the glow at their feet and
## give the NPC, character bars and any local scenery the space above it.
func clear_nearby_label(viewer: Vector3, unit: float, show_name := true) -> void:
	if marker_id not in QUEST_PINS:
		return
	var distance := viewer - global_position
	distance.y = 0.0
	# Talking range includes diagonal tiles. Leave the foot ring visible
	# without streaming particles across a nearby speaker's face.
	var speaker := target_actor_id >= 0 and not _quarry
	var showing := _sparks.visible if speaker else _world_label.visible
	var limit := unit * (5.0 if showing else 6.0)
	var far := (maxf(absf(distance.x), absf(distance.z)) > limit if speaker
		else distance.length_squared() > limit * limit)
	_world_label.visible = far and show_name
	_sparks.visible = far or not speaker


func follows_quarry() -> bool:
	return _quarry

## Never move the actual beacon. Displace the label in screen pixels only
## when another name or the player's resource banner covers its anchor.
func place_personal_name(camera: Camera3D, extent: Vector2, occupied: Array[Rect2], viewer: Vector3) -> void:
	# Keep the foot ring bright but let the player stand on their own mark
	# without painting green bands across their clothes.
	var alpha := lerpf(.14, 1.0, smoothstep(.30, 1.0, viewer.distance_to(global_position)))
	if not is_equal_approx(_personal_light.albedo_color.a, alpha):
		_personal_light.albedo_color = Color(1, 1, 1, alpha)
	var anchor := global_position + Vector3.UP * LABEL_HEIGHT
	if camera.is_position_behind(anchor):
		return
	var point := camera.unproject_position(anchor)
	var bounds := camera.get_viewport().get_visible_rect()
	if not bounds.has_point(point):
		_world_label.position = Vector3.UP * LABEL_HEIGHT
		return
	var area := Rect2(point - extent * .5, extent)
	for other: Rect2 in occupied:
		if not area.intersects(other):
			continue
		var left := other.position.x - extent.x
		var right := other.end.x
		var side := left if point.x < other.get_center().x else right
		var above := other.position.y - extent.y
		if (absf(area.position.y - above) < absf(area.position.x - side) and above >= 0.0) \
				or side < 0.0 or side + extent.x > bounds.end.x:
			area.position.y = above
		else:
			area.position.x = side
	occupied.append(area)
	if area.get_center().is_equal_approx(point):
		_world_label.position = Vector3.UP * LABEL_HEIGHT
	else:
		var depth := -camera.to_local(anchor).z
		_world_label.global_position = camera.project_position(area.get_center(), depth)

## A small animal needs a marker at its own height. A sign at the height
## of a street beacon projects several tiles beyond a rabbit at low pitch.
func set_quarry_height(height: float) -> void:
	var attached := height > 0.0
	if attached != _quarry:
		_quarry = attached
		_draped_at = Vector3(NAN, NAN, NAN)
		_sparks.position.y = 0.12 if attached else 0.4
		_sparks.lifetime = 0.95 if attached else 2.4
		# Short-lived sparks cluster near a small animal's face. Keep
		# the ground glow readable without covering the target.
		var spark := _sparks.draw_pass_1 as QuadMesh
		spark.size = Vector2(.137, .174) if attached else Vector2(.32, .40)
		_ground_glow.scale = Vector3(0.74, 1.0, 0.74) if attached else Vector3.ONE
	_world_label.position.y = height + 0.88 if attached else LABEL_HEIGHT

func set_surface_height(height: float) -> void:
	global_position.y = height
	_ground_glow.position.y = 0.0
	var draped: ArrayMesh = (GroundDrape.drape_target(_ground_glow, _flat_glow)
		if _quarry else GroundDrape.drape(_ground_glow, _flat_glow))
	_ground_glow.mesh = draped if draped != null else _flat_glow
	_ground_glow.position.y = 0.0 if draped != null else GroundDrape.CLEARANCE
	_draped_at = global_position if draped != null else Vector3(NAN, NAN, NAN)

## Follow the actor's rendered feet, including interpolation between packets.
## Keep the marker in world space so facing and model scale cannot distort it.
func follow_actor(feet: Vector3) -> void:
	global_position = feet
	if not _draped_at.is_finite() or feet.distance_to(_draped_at) >= REDRAPE_METRES:
		set_surface_height(feet.y)

func _build_map_pin() -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = MARKER_COLOUR
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.no_depth_test = true
	# Sized to read on the full map, which covers a whole map at once: a pin
	# scaled for the gameplay view is a single pixel there.
	# A full map frames 1600 metres in under a thousand pixels, so 2.6 metres
	# of pin was a pixel and a half and read as nothing at all.
	var pin_mesh := CylinderMesh.new()
	pin_mesh.top_radius = 0.0
	pin_mesh.bottom_radius = 9.0
	pin_mesh.height = 6.0
	pin_mesh.radial_segments = 4
	pin_mesh.material = material
	var pin := MeshInstance3D.new()
	pin.name = "Pin"
	pin.mesh = pin_mesh
	pin.layers = MAP_MARKER_LAYER
	pin.position.y = 5.0
	pin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(pin)

func _build_world_visual(personal: bool) -> void:
	var reach := PERSONAL_RANGE if personal else WORLD_RANGE
	var glow_material := StandardMaterial3D.new()
	glow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow_material.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	glow_material.vertex_color_use_as_albedo = true
	glow_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_flat_glow = _glow_mesh()
	_ground_glow = MeshInstance3D.new()
	_ground_glow.name = "GroundGlow"
	_ground_glow.mesh = _flat_glow
	_ground_glow.material_override = glow_material
	_ground_glow.layers = GAMEPLAY_LAYER
	_ground_glow.visibility_range_end = reach
	_ground_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ground_glow)
	if personal:
		_ground_glow.scale = Vector3(.56, 1, .56)
		var beacon := MeshInstance3D.new()
		beacon.name = "PersonalBeacon"
		beacon.mesh = _personal_beacon()
		_personal_light = glow_material.duplicate() as StandardMaterial3D
		beacon.material_override = _personal_light
		beacon.layers = GAMEPLAY_LAYER
		beacon.visibility_range_end = reach
		beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(beacon)
	else:
		_build_sparks()

	_world_label = Label3D.new()
	_world_label.name = "WorldLabel"
	_world_label.position.y = LABEL_HEIGHT
	_world_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_world_label.fixed_size = true
	# Match the actor labels' pixel calibration for the 50-degree game camera.
	WORLD_LABEL_STYLE.apply(_world_label, 16, 0.0012953, 5)
	TextColors.bind_property(_world_label, "map_marker", "modulate")
	_world_label.no_depth_test = true
	_world_label.layers = WORLD_LABEL_STYLE.RENDER_LAYER
	_world_label.visibility_range_end = reach
	add_child(_world_label)

## One static mesh shared by all notes. The bright foot identifies the exact
## tile. Higher bands fade so nearby actors and terrain remain legible.
static func _personal_beacon() -> ArrayMesh:
	if _beacon_mesh != null:
		return _beacon_mesh
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for band: int in range(14):
		var t := band / 14.0
		var radius := lerpf(.145, .07, t)
		var height := lerpf(.14, .04, t)
		surface.set_color(Color(.30, 1.0, .08, .55 * (1.0 - t)))
		for side: int in range(10):
			var a := Vector2.from_angle(TAU * side / 10.0) * radius
			var b := Vector2.from_angle(TAU * (side + 1) / 10.0) * radius
			var bottom := Vector3(a.x, .03 + band * .20, a.y)
			var next := Vector3(b.x, bottom.y, b.y)
			var rise := Vector3.UP * height
			for corner: Vector3 in [bottom, next, next + rise, bottom, next + rise, bottom + rise]:
				surface.add_vertex(corner)
	_beacon_mesh = surface.commit()
	return _beacon_mesh

func _build_sparks() -> void:
	var spark_material := StandardMaterial3D.new()
	spark_material.albedo_texture = SPELL_MATERIALS.particle_texture(Color("17a649"))
	spark_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	spark_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	spark_material.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	spark_material.vertex_color_use_as_albedo = true
	spark_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	var halo := spark_material.duplicate() as StandardMaterial3D
	halo.albedo_texture = _spark_texture()
	halo.albedo_color = Color(0.40, 1.0, 0.46, 0.35)
	halo.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	halo.render_priority = 1
	spark_material.next_pass = halo
	var spark_mesh := QuadMesh.new()
	# A slightly elongated glow reads as rising magic rather than square confetti.
	# Its transparent skirt needs a larger quad to retain a visible centre.
	spark_mesh.size = Vector2(0.32, 0.40)
	spark_mesh.material = spark_material
	var particles := ParticleProcessMaterial.new()
	particles.direction = Vector3.UP
	particles.spread = 8.0
	particles.gravity = Vector3.ZERO
	particles.initial_velocity_min = 1.0
	particles.initial_velocity_max = 1.4
	particles.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	particles.emission_sphere_radius = 0.35
	particles.scale_min = 0.65
	particles.scale_max = 1.2
	var gradient := Gradient.new()
	var colours := PackedColorArray()
	var offsets := PackedFloat32Array()
	# Ease into and out of each spark's life with zero opacity and slope
	# at the wrap. Overlapping ages keep the stream continuously populated.
	for sample: int in range(65):
		var age: float = float(sample) / 64.0
		var alpha: float = smoothstep(0.0, 0.16, age) * (1.0 - smoothstep(0.35, 1.0, age))
		colours.append(Color(1.0, 1.0, 1.0, alpha))
		offsets.append(age)
	gradient.colors = colours
	gradient.offsets = offsets
	var ramp := GradientTexture1D.new()
	ramp.gradient = gradient
	particles.color_ramp = ramp
	var sparks := GPUParticles3D.new()
	_sparks = sparks
	sparks.name = "RisingSparks"
	sparks.amount = 24
	sparks.lifetime = 2.4
	sparks.preprocess = 2.4
	sparks.one_shot = false
	sparks.explosiveness = 0.0
	sparks.randomness = 0.0
	sparks.fixed_fps = 60
	sparks.interpolate = true
	sparks.local_coords = true
	sparks.position.y = 0.4
	sparks.process_material = particles
	sparks.draw_pass_1 = spark_mesh
	sparks.layers = GAMEPLAY_LAYER
	sparks.visibility_range_end = WORLD_RANGE
	sparks.visibility_aabb = AABB(Vector3(-1.5, -0.5, -1.5), Vector3(3, 4.5, 3))
	sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sparks)

## Match the soft radial falloff of spell_energy.gdshader. Share the texture
## across markers; billboarding and the lifetime ramp still run on the GPU.
static func _spark_texture() -> GradientTexture2D:
	return SPELL_MATERIALS.glow_texture()

## A soft ring, with transparent edges. The ground draper lifts each vertex
## onto slopes once the map's navigation surface is ready.
static func _glow_mesh() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var colours := PackedColorArray()
	var radii := [0.35, 0.6, 0.85]
	var alpha := [0.0, 0.75, 0.0]
	for band: int in range(2):
		for segment: int in range(32):
			for corner: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1),
					Vector2i(0, 0), Vector2i(1, 1), Vector2i(0, 1)]:
				var angle: float = TAU * float(segment + corner.x) / 32.0
				var radius: float = radii[band + corner.y]
				vertices.append(Vector3(cos(angle) * radius, 0.0, sin(angle) * radius))
				colours.append(Color(RING_COLOUR, alpha[band + corner.y]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colours
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

