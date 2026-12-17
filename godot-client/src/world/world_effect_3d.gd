class_name WorldEffect3D
extends Node3D
## One short-lived effect the server said happened in the world.
##
## `SEND_SPECIAL_EFFECT(79)` names an effect id and the actor it happened to,
## plus a second actor when the effect travels between two. The client had no
## decoder for it and no particle system of any kind, so a swarm of bees
## interrupting a harvest, a lucky find, or a spell landing on someone all
## happened with nothing on screen.
##
## Palettes and motion follow the server's effect_by_spell mapping: healing
## rises, wards orbit, harmful impacts scatter. Thin runes and soft particles
## read at gameplay distance without covering the actor in an opaque ring.

## The visual layer the gameplay camera renders. Effects are not navigation
## aids, so unlike map markers they belong in the world view.
const GAMEPLAY_LAYER := 1
const LIFETIME_SECONDS := 1.1
const RING_RADIUS := 0.72
const PARTICLE_COUNT := 32
const Accent = preload("res://src/world/spell_accent.gd")
const SpellFlight = preload("res://src/world/spell_flight_3d.gd")
const SPELL_MATERIALS = preload("res://src/world/spell_visual_material.gd")
const NativeCrowd := preload("res://src/runtime/native_crowd.gd")

## The effect classes the server actually uses, by the palette they draw in.
## Everything else is neutral rather than guessed at.
const HARM_EFFECTS: Array[int] = [0, 2, 5, 10, 17, 73, 83, 84, 85, 86, 87, 88, 89, 90, 91]
const BLESSING_EFFECTS: Array[int] = [1, 4, 9, 12, 14, 79, 19]
const WARD_EFFECTS: Array[int] = [3, 6, 72, 74, 75, 76, 77, 78, 80, 81, 82, 18, 92]
const EFFECT_PALETTES := {75: Color("a18bff"), 76: Color("ff9a42"),
	77: Color("8ce5ff"), 78: Color("d5fa65"), 79: Color("fff0b5"),
	80: Color("ccbaff"), 81: Color("e8c878"), 82: Color("b6dcff"),
	83: Color("a67dff"), 84: Color("76dbff"), 85: Color("d5f54b"),
	86: Color("ec467d"), 87: Color("b777ad"), 88: Color("9b69d4"),
	89: Color("ed7544"), 90: Color("68b4ce"), 91: Color("a6b951"),
	92: Color("f1dfba"), 18: Color("6bcddb"), 19: Color("ffd370")}

var effect_id: int = -1
var power_level := 1
var elapsed: float = 0.0
var _presentation_guard: Callable

func _presentation_valid() -> bool:
	return is_instance_valid(self) and not is_queued_for_deletion() and (
		_presentation_guard.is_null() or (_presentation_guard.is_valid() and bool(_presentation_guard.call())))

var _accent: Accent
var _ring: MeshInstance3D
var flight: Node3D
var release_delay := 0.0
var impact_started := false
var _source_actor: WeakRef
var _target_actor: WeakRef
var _launched := false
var _burst: GPUParticles3D
var _material: StandardMaterial3D
var _details := ImmediateMesh.new()
var _native_details: ArrayMesh
var _details_node: MeshInstance3D
var _detail_material: ShaderMaterial
var _impact := Vector3.ZERO
var _native_geometry: RefCounted
static var _native_build_attempts := 0
static var _native_build_successes := 0
static var _native_build_fallbacks := 0


func _init() -> void:
	_initialize_native_presentation()
	if _native_geometry != null:
		_native_details = ArrayMesh.new()


## ELORIA_NATIVE_PRESENTATION (world, all) or the feature's default; the
## builder comes from the verified client_runtime payload (native_crowd.gd).
func _initialize_native_presentation() -> void:
	_native_geometry = NativeCrowd.kernel("world").object as RefCounted


func native_presentation_active() -> bool:
	return _native_geometry != null


static func native_presentation_stats() -> Dictionary:
	return {
		"buildAttempts": _native_build_attempts,
		"buildSuccesses": _native_build_successes,
		"buildFallbacks": _native_build_fallbacks,
	}

func configure(effect: int, origin: Vector3, target: Variant = null, power := 1) -> void:
	effect_id = effect
	power_level = clampi(power, 1, 10)
	global_position = origin
	_impact = Vector3.ZERO
	if target is Vector3:
		_impact = target as Vector3 - origin
	var palette: Color = _palette()
	_detail_material = SPELL_MATERIALS.geometry(palette, power_level)
	_material = StandardMaterial3D.new()
	_material.albedo_color = SPELL_MATERIALS.body_tint(palette)
	if not is_instance_valid(self) or not _presentation_valid():
		return
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	var ring_glow := _material.duplicate() as StandardMaterial3D
	ring_glow.albedo_color = Color(palette, 0.40)
	ring_glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	ring_glow.render_priority = 1
	_material.next_pass = ring_glow
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = (RING_RADIUS - 0.014) * SpellPresentation.power_radius(power_level)
	ring_mesh.outer_radius = RING_RADIUS * SpellPresentation.power_radius(power_level)
	ring_mesh.rings = 48
	ring_mesh.ring_segments = 6
	ring_mesh.material = _material
	_ring = MeshInstance3D.new()
	_ring.name = "EffectRing"
	if not is_instance_valid(self) or not _presentation_valid():
		return
	_ring.mesh = ring_mesh
	if not is_instance_valid(self) or not _presentation_valid():
		return
	_ring.position = _impact + Vector3.UP * 0.055
	if not is_instance_valid(self) or not _presentation_valid():
		return
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if not is_instance_valid(self) or not _presentation_valid():
		return
	add_child(_ring)
	if not is_instance_valid(self) or not _presentation_valid():
		return
	_details_node = MeshInstance3D.new()
	_details_node.name = "EffectRunes"
	_details_node.mesh = _native_details if _native_geometry != null else _details
	if not is_instance_valid(self) or not _presentation_valid():
		return
	_details_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_details_node)
	if not is_instance_valid(self) or not _presentation_valid():
		return
	if LookProfile.quality() != LookProfile.Quality.LOW:
		var grid := Accent.layout(effect_id)
		if grid != Vector2i.ZERO:
			_accent = Accent.new()
			_accent.configure(effect_id, grid, palette, power_level)
			add_child(_accent)
			if not is_instance_valid(self) or not _presentation_valid():
				return
	_add_burst(palette)
	if target is Vector3 and _impact.length_squared() > 0.0025:
		flight = SpellFlight.new()
		flight.name = "SpellFlight"
		add_child(flight)
		if not is_instance_valid(self) or not _presentation_valid():
			return
		var from := Vector3.UP
		var to := _impact + Vector3.UP
		# Effect 10 is mana stolen from the target, returning to the caster.
		flight._presentation_guard = _presentation_guard
		flight.configure(effect_id, palette, to if effect_id in [10, 86] else from,
			from if effect_id in [10, 86] else to, power_level)
		if not is_instance_valid(self) or not _presentation_valid():
			return
		if effect_id in [10, 86]:
			_impact = Vector3.ZERO
		_ring.hide()
		if not is_instance_valid(self) or not _presentation_valid():
			return
		_burst.emitting = false
		if not is_instance_valid(self) or not _presentation_valid():
			return
	else:
		_start_impact()
		if not is_instance_valid(self) or not _presentation_valid():
			return

## Weak references keep removal/teleport packets safe during a visual flight.
## Bind before its first frame; geometry stays in this effect's local space.
func bind_actors(source: Node3D, target_actor: Node3D) -> void:
	if is_instance_valid(source) and source is ReplicatedActor3D and source.combat_presentation != null:
		if SpellPresentation.action_for_effect(effect_id) == source.current_action:
			source.combat_presentation.set_spell_palette(_palette(), power_level)
	if flight == null:
		return
	if is_instance_valid(source):
		_source_actor = weakref(source)
		if source is ReplicatedActor3D and source.animation_player != null:
			var release_time := SpellPresentation.release_marker(source.current_action)
			release_delay = clampf(release_time - source.animation_player.current_animation_position, 0.0, release_time)
	if is_instance_valid(target_actor):
		_target_actor = weakref(target_actor)
	_update_anchors()

## The server owns the impact clock, including spells cast at the same tile.
## Keep it fixed while following moving actor anchors.
func configure_timing(release_seconds: float, flight_seconds: float) -> void:
	release_delay = maxf(0.0, release_seconds)
	if flight != null:
		flight.duration = maxf(0.001, flight_seconds)
	else:
		release_delay += maxf(0.0, flight_seconds)
	impact_started = false
	_ring.hide()
	if not is_instance_valid(self) or not _presentation_valid():
		return
	_burst.emitting = false
	if not is_instance_valid(self) or not _presentation_valid():
		return

func _update_anchors() -> void:
	var from: Vector3 = flight.destination if effect_id in [10, 86] else flight.start
	var to: Vector3 = flight.start if effect_id in [10, 86] else flight.destination
	var source: Node3D = _source_actor.get_ref() as Node3D if _source_actor != null else null
	var receiver: Node3D = _target_actor.get_ref() as Node3D if _target_actor != null else null
	if is_instance_valid(source) and (not _launched or effect_id in [10, 86]):
		from = to_local(SpellAnimationLibrary.release_origin(source, effect_id) if source is ReplicatedActor3D
			else source.global_position + Vector3.UP)
	if is_instance_valid(receiver) and (not _launched or effect_id not in [10, 86]):
		to = to_local(receiver.spell_target_position() if receiver is ReplicatedActor3D
			else receiver.global_position + Vector3.UP)
	flight.set_endpoints(to if effect_id in [10, 86] else from, from if effect_id in [10, 86] else to)
	var impact_actor := source if effect_id in [10, 86] else receiver
	if is_instance_valid(impact_actor) and area_radius <= 0.0:
		_impact = to_local(impact_actor.global_position)
	_ring.position = _impact + Vector3.UP * 0.055
	if not is_instance_valid(self) or not _presentation_valid():
		return
	_burst.position = _impact + Vector3.UP * 0.9 if area_radius > 0.0 else flight.destination
	if not is_instance_valid(self) or not _presentation_valid():
		return

func _start_impact() -> void:
	impact_started = true
	_ring.show()
	if not is_instance_valid(self) or not _presentation_valid():
		return
	_burst.restart()
	if not is_instance_valid(self) or not _presentation_valid():
		return
	_burst.emitting = true
	if not is_instance_valid(self) or not _presentation_valid():
		return

## The particles themselves. A harmful effect falls inwards and a beneficial
## one rises, which is the one piece of meaning the server's own grouping
## supports; everything else drifts.
func _add_burst(palette: Color) -> void:
	var size := SpellPresentation.power_scale(power_level)
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.38 * SpellPresentation.power_radius(power_level)
	process.direction = Vector3(0.0, 1.0, 0.0)
	process.spread = 110.0 if effect_id in HARM_EFFECTS else 24.0
	process.initial_velocity_min = 0.5
	process.initial_velocity_max = 2.0 if effect_id in HARM_EFFECTS else 1.3
	process.gravity = Vector3(0.0, -3.0 if effect_id in HARM_EFFECTS else 0.25, 0.0)
	process.scale_min = 0.30 * sqrt(size)
	process.scale_max = 0.86 * sqrt(size)
	process.angle_min = -45.0
	process.angle_max = 45.0
	process.angular_velocity_min = -95.0
	process.angular_velocity_max = 95.0
	process.color = Color.WHITE
	var fade := Gradient.new()
	fade.set_color(0, Color.WHITE)
	fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	process.color_ramp = ramp

	var dot := SPELL_MATERIALS.particle(palette, power_level, true)
	var quad := QuadMesh.new()
	quad.size = Vector2(0.15, 0.15)
	quad.material = dot

	_burst = GPUParticles3D.new()
	_burst.name = "EffectBurst"
	if not is_instance_valid(self) or not _presentation_valid():
		return
	_burst.amount = SpellPresentation.power_count(PARTICLE_COUNT, power_level)
	if not is_instance_valid(self) or not _presentation_valid():
		return
	_burst.lifetime = LIFETIME_SECONDS * 0.8
	if not is_instance_valid(self) or not _presentation_valid():
		return
	_burst.one_shot = true
	if not is_instance_valid(self) or not _presentation_valid():
		return
	_burst.explosiveness = 0.96 if effect_id in HARM_EFFECTS else 0.48
	if not is_instance_valid(self) or not _presentation_valid():
		return
	_burst.process_material = process
	if not is_instance_valid(self) or not _presentation_valid():
		return
	_burst.draw_pass_1 = quad
	if not is_instance_valid(self) or not _presentation_valid():
		return
	_burst.layers = GAMEPLAY_LAYER
	if not is_instance_valid(self) or not _presentation_valid():
		return
	_burst.position = _impact + Vector3.UP * 0.9
	if not is_instance_valid(self) or not _presentation_valid():
		return
	_burst.visibility_aabb = AABB(Vector3(-4, -2, -4), Vector3(8, 8, 8))
	if not is_instance_valid(self) or not _presentation_valid():
		return
	_burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if not is_instance_valid(self) or not _presentation_valid():
		return
	add_child(_burst)
	if not is_instance_valid(self) or not _presentation_valid():
		return
	_burst.emitting = false
	if not is_instance_valid(self) or not _presentation_valid():
		return

func _palette() -> Color:
	return palette_for(effect_id)

static func palette_for(visual: int) -> Color:
	if EFFECT_PALETTES.has(visual): return EFFECT_PALETTES[visual]
	if visual in [0, 73]:
		return Color(0.64, 0.88, 0.20)
	if visual in [10, 86]:
		return Color(0.70, 0.42, 1.0)
	if visual in HARM_EFFECTS:
		return Color(1.0, 0.42, 0.18)
	if visual in BLESSING_EFFECTS:
		return Color(0.46, 0.86, 0.52)
	return Color(0.62, 0.74, 0.98)

func _process(delta: float) -> void:
	elapsed += delta
	var impact_time := elapsed
	if flight != null:
		if not impact_started:
			_update_anchors()
			if not is_instance_valid(self) or not _presentation_valid():
				return
		if elapsed >= release_delay:
			_launched = true
		flight.draw_at(elapsed - release_delay)
		if not is_instance_valid(self) or not _presentation_valid():
			return
		impact_time -= release_delay + float(flight.duration)
		if impact_time < 0.0:
			return
		if not impact_started:
			_start_impact()
			if not is_instance_valid(self) or not _presentation_valid():
				return
	else:
		impact_time -= release_delay
		if impact_time < 0.0:
			return
		if not impact_started:
			_start_impact()
			if not is_instance_valid(self) or not _presentation_valid():
				return
	var progress: float = clampf(impact_time / LIFETIME_SECONDS, 0.0, 1.0)
	if is_instance_valid(_ring):
		var scale_factor: float = 0.55 + (1.0-pow(1.0-progress, 3.0)) * 0.6
		if area_radius > 0.0:
			# The last wave settles on the server's boundary at every power.
			scale_factor = minf(scale_factor, 1.0) * _area_scale()
		_ring.scale = Vector3(scale_factor, 1.0, scale_factor)
		if not is_instance_valid(self) or not _presentation_valid():
			return
	if _material != null:
		_material.albedo_color.a = (1.0 - progress) * 0.65 * SpellPresentation.power_intensity(power_level)
		if not is_instance_valid(self) or not _presentation_valid():
			return
		(_material.next_pass as StandardMaterial3D).albedo_color.a = _material.albedo_color.a * 0.40
		if not is_instance_valid(self) or not _presentation_valid():
			return
	_draw_details(progress)
	if not is_instance_valid(self) or not _presentation_valid():
		return
	if progress >= 1.0:
		queue_free()

func _draw_details(progress: float) -> void:
	# Both the native batch and the fallback pass the same impact progress.
	if _accent != null:
		_accent.sample(_impact, progress)
		if not is_instance_valid(self) or not _presentation_valid():
			return
	if _native_geometry == null:
		_draw_details_gdscript(progress)
		if not is_instance_valid(self) or not _presentation_valid():
			return
		return
	_native_build_attempts += 1
	var color := _palette()
	var size := SpellPresentation.power_scale(power_level)
	var radius := SpellPresentation.power_radius(power_level)
	color.a = sin(progress * PI) * 0.7
	var contact: Vector3 = flight.destination if flight != null else Vector3.ZERO
	var built: Variant = _native_geometry.call("build", effect_id, power_level,
		elapsed, progress, _impact, color, size, radius, area_radius,
		flight != null, contact)
	if _native_output_valid(built):
		_commit_native_details(built as Array)
		if not is_instance_valid(self) or not _presentation_valid():
			return
		_native_build_successes += 1
		return
	_native_build_fallbacks += 1
	_native_geometry = null
	_native_details.clear_surfaces()
	_details_node.mesh = _details
	if not is_instance_valid(self) or not _presentation_valid():
		return
	_draw_details_gdscript(progress)
	if not is_instance_valid(self) or not _presentation_valid():
		return


func _native_output_valid(built: Variant) -> bool:
	if typeof(built) != TYPE_ARRAY:
		return false
	var packed := built as Array
	if packed.size() != 2 \
			or typeof(packed[0]) != TYPE_PACKED_VECTOR3_ARRAY \
			or typeof(packed[1]) != TYPE_PACKED_COLOR_ARRAY:
		return false
	var vertices := packed[0] as PackedVector3Array
	var colors := packed[1] as PackedColorArray
	return not vertices.is_empty() and vertices.size() % 3 == 0 \
		and colors.size() == vertices.size()


func _commit_native_details(packed: Array) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = packed[0]
	arrays[Mesh.ARRAY_COLOR] = packed[1]
	_native_details.clear_surfaces()
	_native_details.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if not is_instance_valid(self) or not _presentation_valid():
		return
	_native_details.surface_set_material(0, _detail_material)
	if not is_instance_valid(self) or not _presentation_valid():
		return


func _draw_details_gdscript(progress: float) -> void:
	_details.clear_surfaces()
	_details.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _detail_material)
	var color := _palette()
	var size := SpellPresentation.power_scale(power_level)
	var radius := SpellPresentation.power_radius(power_level)
	color.a = sin(progress * PI) * 0.7
	var centre := _impact + Vector3.UP * 0.065
	for i: int in 8:
		var angle := i*TAU/8.0 + elapsed*0.3
		var direction := Vector3(cos(angle), 0, sin(angle))
		CombatEffectMesh.line(_details, centre+direction*0.56*radius, centre+direction*0.66*radius,
			0.022*size, color)
	if effect_id in BLESSING_EFFECTS:
		var count := SpellPresentation.power_count(20, power_level)
		for i: int in count:
			var height := fposmod(float(i)/count + elapsed*0.6, 1.0)
			var angle := i*2.4 + elapsed*2.0
			var tint := color.lerp(Color(1.0, 0.84, 0.40, color.a), float(i%3)/3.0)
			tint.a *= sin(height*PI)
			CombatEffectMesh.spark(_details, _impact+Vector3(cos(angle)*0.45*radius,
				height*1.9, sin(angle)*0.45*radius), 0.047*size, tint)
	elif effect_id in WARD_EFFECTS:
		for i: int in 3:
			CombatEffectMesh.arc(_details, _impact+Vector3.UP*(0.6+i*0.35),
				0.56*radius, 0.018*size, color, elapsed*(1.0 if i%2 == 0 else -1.0)+i, TAU*0.75)
	else:
		for i: int in SpellPresentation.power_count(14, power_level):
			var angle := float(i)*2.399
			var direction := Vector3(cos(angle), sin(i*1.7)*0.6, sin(angle))
			var point := _impact+Vector3.UP*0.95+direction*(0.12+progress*0.7)*radius
			CombatEffectMesh.line(_details, point, point+direction*0.10*(1.0-progress)*size,
				0.014*size, color)
	if flight != null:
		# A brief contact star and expanding fragments punctuate the arrival.
		var contact: Vector3 = flight.destination
		var flash := 1.0 - smoothstep(0.0, 0.22, progress)
		CombatEffectMesh.spark(_details, contact, 0.22 * flash * size,
			Color(1.0, 0.91, 0.70, flash * 0.85))
	_draw_spell_identity(progress, color, size, radius)
	_details.surface_end()
	if not is_instance_valid(self) or not _presentation_valid():
		return

var area_radius := 0.0
var area_scope := ""

func configure_area(radius: float, scope: String) -> void:
	area_radius = radius
	area_scope = scope
	if flight != null and effect_id in [10, 86]:
		_impact = flight.start - Vector3.UP
		_ring.position = _impact + Vector3.UP * 0.055
	_burst.position = _impact + Vector3.UP * 0.9
	_burst.amount = SpellPresentation.power_count(24, power_level)
	var process := _burst.process_material as ParticleProcessMaterial
	process.emission_sphere_radius = radius
	if _accent != null:
		_accent.set_area(radius)
	_ring.scale = Vector3(_area_scale(), 1, _area_scale())

func _area_scale() -> float:
	return area_radius / (RING_RADIUS * SpellPresentation.power_radius(power_level))

func _draw_spell_identity(progress: float, color: Color, size: float, radius: float) -> void:
	var centre := _impact + Vector3.UP * 0.08
	if area_radius > 0.0:
		for wave: int in 3:
			var phase := clampf(progress * 1.6 - wave * 0.13, 0.0, 1.0)
			var tint := Color(color, sin(phase * PI) * 0.55)
			CombatEffectMesh.arc(_details, centre, area_radius * phase, 0.025 * size, tint, wave, TAU)
		return
	if effect_id in [84, 77]:
		for i: int in 6:
			var ray := Vector3(cos(i*TAU/6), 0.18, sin(i*TAU/6))
			CombatEffectMesh.line(_details, centre, centre + ray * radius * (0.3+progress), 0.026*size, color)
	elif effect_id in [85, 78]:
		for i: int in 3:
			CombatEffectMesh.arc(_details, centre + Vector3.UP*0.8, radius*0.6,
				0.014*size, color, elapsed+i, TAU, Basis(Vector3.RIGHT, i*PI/3))
	elif effect_id == 19:
		for i: int in SpellPresentation.power_count(10, power_level):
			var phase := fposmod(progress + i*0.073, 1.0)
			var angle := i*2.399 + progress*2.0
			var coin := centre + Vector3(cos(angle)*(1.0-phase)*0.5, phase*1.5, sin(angle)*(1.0-phase)*0.5)
			CombatEffectMesh.arc(_details, coin, 0.055*size, 0.019*size, color, 0, TAU, Basis(Vector3.RIGHT, PI/2))
	elif effect_id == 18:
		for i: int in 5:
			CombatEffectMesh.arc(_details, centre+Vector3.UP*(i*0.35+progress*0.5),
				(0.7-progress*0.3)*radius, 0.016*size, color, elapsed*3+i, TAU*0.7)
	elif effect_id == 79:
		for i: int in 8:
			var ray := Vector3(cos(i*TAU/8), 0.4, sin(i*TAU/8))
			CombatEffectMesh.spark(_details, centre+ray*progress*radius, 0.06*size*(1-progress), color)
	elif effect_id == 74:
		for i: int in 3:
			var tint: Color = [Color("ff9a42"),Color("8ce5ff"),Color("d5fa65")][i]
			tint.a = color.a
			CombatEffectMesh.arc(_details, centre+Vector3.UP*(0.4+i*0.4), radius*0.65, 0.028*size, tint, elapsed+i*TAU/3, TAU*0.6)

	elif effect_id == 76:
		for i: int in SpellPresentation.power_count(12, power_level):
			var phase := fposmod(elapsed*0.85+i*0.13, 1.0)
			var angle := i*2.399
			var flame := centre+Vector3(cos(angle)*0.5*radius,phase*1.7,sin(angle)*0.5*radius)
			CombatEffectMesh.line(_details, flame, flame+Vector3.UP*0.14, 0.025*size, Color(color, color.a*(1-phase)))
	elif effect_id in [75, 80]:
		for i: int in (6 if effect_id == 80 else 4):
			CombatEffectMesh.arc(_details, centre+Vector3.UP*0.85, radius*0.6,
				0.012*size, color, elapsed+i, TAU*0.85, Basis(Vector3.RIGHT, i*PI/6))
	elif effect_id == 81:
		var aim := centre+Vector3.UP
		for i: int in 4:
			var ray := Vector3(cos(i*PI/2), sin(i*PI/2), 0)
			CombatEffectMesh.line(_details, aim+ray*0.3*radius, aim+ray*0.55*radius, 0.025*size, color, Vector3.FORWARD)
	elif effect_id == 82:
		for i: int in 4:
			var tint: Color = [Color("ff9a42"),Color("8ce5ff"),Color("a18bff"),Color("d5fa65")][i]
			tint.a = color.a
			CombatEffectMesh.arc(_details, centre+Vector3.UP*(0.5+i*0.2), radius*0.5, 0.025*size, tint, elapsed*2+i*PI/2, PI/2)
