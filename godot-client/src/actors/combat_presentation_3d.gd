class_name CombatPresentation3D
extends Node3D
const SPELL_MATERIALS = preload("res://src/world/spell_visual_material.gd")
const ACTOR_RENDER_QUALITY := preload("res://src/actors/actor_render_quality.gd")
## Limit smearing across low frame rates, changes of pose and interruptions.
## A sample stores both endpoints, so the fan turns with the posed hand.
class TrailSample:
	var tip: Vector3
	var inside: Vector3
	var at: float

	func _init(point: Vector3, hand: Vector3, time: float) -> void:
		tip = point
		inside = point.lerp(hand, 0.33)
		at = time

const TRAIL_SECONDS := 0.115

## Visual cues use the AnimationPlayer clock, including speed changes and LOD.
## Skeletal attachments update after the skeleton evaluates, avoiding hand lag.
var actor: ReplicatedActor3D
const HUMAN_GRIP := preload("res://src/actors/human_grip.gd")
var bow: RangerBow3D
var effects_enabled := true:
	set(enabled):
		effects_enabled = enabled
		if not enabled:
			_clear_trail()
			_clear_effects()
## Whether this body draws its hand cues: the spell arcs and sparks round the
## hands, the melee trail and the bow's release flash. The crowd gate turns
## them off for bodies off the full animation rate at Low (`cues_wanted`).
## Off keeps every carried-prop decision (the bow's carry, draw and release
## pose, which hand props show) and skips only the cue geometry and the hand
## reads that nothing else needs. On, the update is exactly as before.
var cues_allowed := true
var _mesh := ImmediateMesh.new()
var _material := CombatEffectMesh.material()
var _trail: Array[TrailSample] = []
var _trail_contact := 0.0
var _trail_left := false
var _trail_color := Color(0.77, 0.88, 1.0)
var _last_action: StringName
var _last_time := -1.0
var _hand_l := -1
var _hand_r := -1
var _equipped_bow := false
var _spell_color := Color.TRANSPARENT
var _spell_action: StringName
var spell_power := 1
var _power_action: StringName

const CHANNEL := [&"cast_channel_enter", &"cast_channel", &"cast_exit"]
const RELEASE := [&"cast", &"cast_aggressive", &"cast_defensive", &"heal"]
var _orbit_offset := 0.0
var _held_light := 0.0

func set_spell_palette(color: Color, power := 1) -> void:
	_spell_color = color
	_spell_action = actor.current_action
	set_spell_power(power)

func set_spell_power(power: int) -> void:
	spell_power = clampi(power, 1, 10)
	_power_action = actor.current_action
	update_pose()

## Whether a body's hand cues are drawn at graphics `quality`
## (ActorRenderQuality.Quality, which LookProfile.Quality shares). Where the
## quality keeps cues to the full rate (Low), only a body on the full animation
## rate or a priority actor (Main's `_crowd_priority_actor`: the player, their
## target or selection, a campaign actor) draws them; at Medium and High every
## body does, as before the Low actor tier.
static func cues_wanted(quality: int, full_rate: bool, priority: bool) -> bool:
	return priority or full_rate or not ACTOR_RENDER_QUALITY.combat_cues_full_rate_only(quality)

## Turning cues off removes the cue drawn now, so a body the gate then pauses
## (no skeleton update, so no update_pose) is not left with a frozen arc, and
## forgets the melee trail, so a trail resumed mid-swing does not join the
## points from before. Turning them on draws from the next skeleton update.
func set_cues_allowed(on: bool) -> void:
	if cues_allowed == on:
		return
	cues_allowed = on
	if not on:
		_clear_trail()
		_clear_effects()

## A weapon swap can arrive between skeleton updates. Retire the old
## ribbon immediately without disturbing a spell or bow cue.
func cancel_weapon_trail() -> void:
	if not _trail.is_empty():
		_clear_effects()
	_clear_trail()

func _clear_trail() -> void:
	_trail.clear()
	_trail_contact = 0.0

func configure(owner_actor: ReplicatedActor3D) -> void:
	actor = owner_actor
	name = "CombatPresentation"
	var skeleton := actor.get_skeleton()
	_hand_l = skeleton.find_bone("hand_l")
	_hand_r = skeleton.find_bone("hand_r")
	var mesh_node := MeshInstance3D.new()
	mesh_node.name = "ActionEffects"
	mesh_node.mesh = _mesh
	mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh_node)
	skeleton.skeleton_updated.connect(update_pose)

func set_equipped_bow(path: String) -> void:
	_equipped_bow = not path.is_empty()
	if not _equipped_bow:
		# Unequipping while already idle used to leave the previous class bow
		# visible: update_pose's idle fast path only hid it when the action also
		# changed. Hide it as part of the equipment transition itself so class
		# previews and live equipment swaps cannot retain a stale ranged prop.
		if bow != null:
			bow.hide()
		if actor != null:
			actor.set_hand_props_visible(true)
		return
	_ensure_bow()
	bow.set_asset(path)
	update_pose()

func _ensure_bow() -> void:
	if bow == null:
		bow = RangerBow3D.new()
		add_child(bow)

func hand_position(index: int) -> Vector3:
	var skeleton := actor.get_skeleton()
	return (skeleton.global_transform * skeleton.get_bone_global_pose(index)) * Vector3(0, 0.035, 0)

## Native palm fit measured in the imported left-hand rest frame.
## Its frame follows the wrist while relaxed; aiming still uses both hands.
func carried_bow_grip() -> Transform3D:
	var skeleton := actor.get_skeleton()
	var rest := skeleton.get_bone_global_rest(_hand_l)
	var fit := actor.rig_fit_scale("legacy")
	# The visible bow replaces the registry prop. Its grip must still pass
	# through the closed fingers, including while the carry angle blends.
	var carry_basis := RangerBow3D.CARRY_SOCKET_BASIS
	if is_instance_valid(actor._weapon_carry):
		carry_basis = actor._weapon_carry.bow_carry_socket_basis()
	var socket := Transform3D(carry_basis,
		rest.origin + RangerBow3D.CARRY_SOCKET_OFFSET * fit)
	if HumanLocomotionPolish.supports(actor._model_config):
		socket.origin = rest * HUMAN_GRIP.LEFT_PALM
	var held := skeleton.global_transform * skeleton.get_bone_global_pose(_hand_l) * rest.affine_inverse() * socket
	# The wrist owns the complete grip frame, including the animation's natural
	# forearm angle. The handle stays inside the closed fingers through movement.
	return held

## The technique and the normal attack share the posed trail. If this
## actor has no visible tip, the technique uses its analytic cue instead.
func begin_technique_trail(contact: float, tint: Color) -> bool:
	if not effects_enabled or not cues_allowed or not is_instance_valid(actor) \
			or actor.current_action not in [&"attack_primary", &"attack_secondary"] \
			or actor.weapon_trail_tip() is not Vector3:
		return false
	_trail.clear()
	_trail_contact = contact
	_trail_color = tint
	_last_action = actor.current_action
	_last_time = actor.presentation_action_time()
	return true

func _trace(tip: Vector3, hand: Vector3, time: float, beat := 0.0) -> void:
	var contact := _trail_contact if _trail_contact > 0.0 else beat
	var from := maxf(.045, contact - .16) if contact > 0.0 else .20
	var until := contact + .14 if contact > 0.0 else .48
	while not _trail.is_empty() and time - _trail[0].at >= TRAIL_SECONDS:
		_trail.pop_front()
	if time < from or time > until:
		return
	# Never bridge a discontinuity in the sampled pose.
	if not _trail.is_empty() and tip.distance_squared_to(_trail.back().tip) > 1.44:
		_trail.clear()
	_trail.append(TrailSample.new(tip, hand, time))
	if _trail.size() > 12:
		_trail.pop_front()

func _draw_trail(time: float) -> void:
	var tint := _trail_color if _trail_contact > 0.0 else Color(0.77, 0.88, 1.0)
	# Fill in fast turns between poses at 30/60 FPS. Both edges pass
	# through every sampled position, including the current attachment.
	var tail := _trail[0].tip
	var inside := _trail[0].inside
	var strength := 1.0 - smoothstep(0.0, TRAIL_SECONDS, time - _trail[0].at)
	for i in range(1, _trail.size()):
		var before := _trail[maxi(0, i - 2)]
		var a := _trail[i - 1]
		var b := _trail[i]
		var after := _trail[mini(i + 1, _trail.size() - 1)]
		var distance := a.tip.distance_to(b.tip)
		var steps := clampi(ceili(distance / .065), 1, 6)
		for step in range(1, steps + 1):
			var t := float(step) / steps
			var tip := a.tip.cubic_interpolate(b.tip, before.tip, after.tip, t)
			var hand := a.inside.cubic_interpolate(b.inside, before.inside, after.inside, t)
			var fade := 1.0 - smoothstep(0.0, TRAIL_SECONDS, time - lerpf(a.at, b.at, t))
			# Taper a narrow highlight into the softer transparent edge. Reuse
			# the previous colour at every seam, even at low animation tiers.
			var first := tint.lerp(Color.WHITE, .52 * strength)
			var last := tint.lerp(Color.WHITE, .52 * fade)
			CombatEffectMesh.ribbon(_mesh, tail.lerp(inside, strength * .84), tail, tip.lerp(hand, fade * .84), tip,
				Color(first, strength * .28), Color(last, fade * .28))
			CombatEffectMesh.ribbon(_mesh, tail.move_toward(inside, .018 * strength), tail,
				tip.move_toward(hand, .018 * fade), tip, Color(first, strength * .48), Color(last, fade * .48))
			inside = hand
			tail = tip
			strength = fade

# Entry, hold and cancellation are separate clips. Keep the orbit moving
# on the animation clock across a loop or a change of clip. Re-evaluating
# a paused pose must leave both the lights and their opacity unchanged.
func _channel_transition(action: StringName, time: float) -> void:
	if action == _last_action and time >= _last_time: return
	if action == &"cast_channel" and _last_action == action:
		_orbit_offset += actor.presentation_action_length()
	elif action != _last_action and action != &"cast_channel_enter" and _last_action in [&"cast_channel_enter", &"cast_channel"]:
		_orbit_offset += _last_time
		_held_light = 1.0 if _last_action == &"cast_channel" else smoothstep(0.0, 0.22, _last_time)
	else:
		_orbit_offset = 0.0
		_held_light = 0.0

func update_pose() -> void:
	if not is_instance_valid(actor) or _hand_l < 0 or _hand_r < 0:
		return
	var action := actor.current_action
	var mounted := is_instance_valid(actor._mount_visual)
	var show_hands: bool = not mounted or actor._mount_visual.upper.shows_weapons()
	var channel := action in CHANNEL
	var casting := channel or action in RELEASE
	if action != _power_action:
		if not (channel and action != &"cast_channel_enter" and _power_action in CHANNEL):
			spell_power = 1
		_power_action = action
	if not casting:
		spell_power = 1
		_spell_color = Color.TRANSPARENT
	# Set only when it changes: update_pose runs on every skeleton update, and
	# setting a material parameter queues the material's uniforms for upload
	# whether or not the value changed.
	var brightness := Color(1.0, 1.0, 1.0, SpellPresentation.power_intensity(spell_power))
	if _material.albedo_color != brightness:
		_material.albedo_color = brightness
	var melee := action in [&"attack_primary", &"attack_secondary"] \
		or (mounted and action in [&"attack_flurry", &"attack_flurry_secondary"])
	var has_cue := casting or melee or action in [&"ranged_draw", &"ranged_hold", &"ranged_attack"]
	if not has_cue and (not _equipped_bow or mounted):
		if mounted:
			if bow != null:
				bow.hide()
			actor.set_hand_props_visible(show_hands)
		if action != _last_action:
			_clear_effects()
			_clear_trail()
			if bow != null:
				bow.hide()
			actor.set_hand_props_visible(show_hands)
		_last_action = action
		return
	var time := actor.presentation_action_time()
	if casting: _channel_transition(action, time)
	var advanced := not is_equal_approx(time, _last_time)
	if action != _last_action or time < _last_time:
		_clear_trail()
	_last_action = action
	_last_time = time
	var drawing := action in [&"ranged_draw", &"ranged_hold"]
	var ranging := drawing or action == &"ranged_attack"
	# The hands are read only for a cue: a bow carried at ease follows the
	# fist's grip frame alone. With cues off they are read only to aim a bow.
	var read_hands := has_cue and (cues_allowed or (ranging and _equipped_bow))
	var left := hand_position(_hand_l) if read_hands else Vector3.ZERO
	var right := hand_position(_hand_r) if read_hands else Vector3.ZERO
	if ranging and _equipped_bow:
		_ensure_bow()
	if bow != null:
		bow.visible = _equipped_bow and (ranging or not mounted)
	if bow != null and bow.visible:
		# Relaxed carrying follows the closed fist; active draw/release keeps
		# the authored aiming frame and nock positions from both hands.
		bow.set_idle_fit(false)
		var skeleton_size := actor.get_skeleton().global_basis.get_scale().y
		var size := actor.rig_fit_scale() * skeleton_size
		var fitted := not mounted and is_instance_valid(actor._weapon_carry) and HumanLocomotionPolish.supports(actor._model_config)
		var aim: float = actor._weapon_carry.bow_aim_weight() if fitted else 0.0
		if fitted and (aim < 1.0 or not ranging or (drawing and actor._weapon_carry.bow_nocking())):
			# Keep the bow braced until the fingers reach the string. Blend
			# the turn back into the palm when a shot ends or is interrupted.
			bow.carry(carried_bow_grip(), size, skeleton_size)
		elif ranging:
			if fitted:
				var rig := actor.get_skeleton()
				left = rig.global_transform * (rig.get_bone_global_pose(_hand_l) * HUMAN_GRIP.LEFT_PALM)
				right = rig.global_transform * (rig.get_bone_global_pose(_hand_r) * HUMAN_GRIP.NOCK)
			bow.pose(left, right,
				actor.global_basis.y.normalized(), -actor.global_basis.z.normalized(),
				drawing, time if action == &"ranged_attack" else -1.0, size, skeleton_size, fitted)
		else:
			bow.carry(carried_bow_grip(), size, skeleton_size)
	actor.set_hand_props_visible(show_hands and (not ranging or not _equipped_bow))
	_clear_effects()
	if not cues_allowed or not effects_enabled or not actor.is_visible_in_tree():
		return
	if not casting and not melee and action != &"ranged_attack":
		return
	if melee:
		var tip_world: Variant = actor.weapon_trail_tip()
		if not tip_world is Vector3:
			_clear_trail()
			return
		if advanced:
			var from_left := actor.weapon_trail_from_left()
			if from_left != _trail_left:
				_trail.clear()
				_trail_left = from_left
			var beat := 0.0
			if mounted and actor._mount_visual.upper.melee_active():
				var swing: RefCounted = actor._mount_visual.upper.melee
				beat = swing.trail_beat(action, time, actor.presentation_action_length())
			_trace(to_local(tip_world as Vector3), to_local(left if from_left else right), time, beat)
		if _trail.size() < 2:
			return
	if action == &"ranged_attack" and time >= 0.15:
		return
	if casting:
		_draw_spell(action, channel, time, to_local(left), to_local(right))
		return
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _material)
	if melee:
		_draw_trail(time)
	else:
		var origin := actor.ranged_release_origin() if actor._holds_bolt_weapon() else left
		CombatEffectMesh.spark(_mesh, to_local(origin), 0.08 * (1.0 - time / 0.15), Color(0.94, 0.78, 0.43, 0.7))
	_mesh.surface_end()

func _draw_spell(action: StringName, channel: bool, time: float, left: Vector3, right: Vector3) -> void:
	var fade := 1.0
	if action == &"cast_channel_enter":
		fade = smoothstep(0.0, 0.22, time)
	elif action == &"cast_exit":
		fade = _held_light * (1.0 - smoothstep(0.0, 0.34, time))
	elif not channel:
		var progress := time / maxf(0.01, actor.presentation_action_length())
		fade = lerpf(_held_light, 1.0, smoothstep(0.0, 0.12, time)) * (1.0 - smoothstep(0.72, 1.0, progress))
	if fade <= 0.0: return
	var marker := SpellPresentation.release_marker(action)
	var release := 0.0 if channel else smoothstep(marker, marker + 0.22, time)
	var ground := fade if channel or action == &"heal" else _held_light * (1.0 - smoothstep(0.0, 0.24, time))
	var glyph := ""
	if action == &"cast_defensive":
		glyph = SpellAnimationLibrary.family_of(actor.resolver.clip_for_action(action))
		if glyph.is_empty(): glyph = "ward"
		if glyph in ["transmute", "recall"] or (glyph not in ["shield", "ward"] and time >= 0.76):
			glyph = ""
	# Recovery often outlasts all the visible geometry. Skip rebuilding
	# the mesh once the last hand light, spell glyph and foot ring are gone.
	if release >= 1.0 and glyph.is_empty() and ground <= 0.0: return
	var color := Color(0.40, 0.72, 1.0, fade)
	if _spell_color.a > 0.0 and (action == _spell_action or (channel and _spell_action == &"cast_channel_enter")):
		color = Color(_spell_color, fade)
	elif action == &"heal":
		color = Color(0.34, 0.92, 0.62, fade)
	elif action in [&"cast", &"cast_aggressive"]:
		color = Color(1.0, 0.43, 0.16, fade)
	var high := actor.render_quality() == ACTOR_RENDER_QUALITY.Quality.HIGH
	var size := SpellPresentation.power_scale(spell_power) * (1.25 if high else 1.0)
	var radius := SpellPresentation.power_radius(spell_power) * (1.15 if high else 1.0)
	var clock := _orbit_offset + time
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, SPELL_MATERIALS.geometry(color, spell_power))
	if release < 1.0:
		var gather := 0.0 if channel else smoothstep(0.10, marker, time)
		_draw_hands(left, right, color, clock, gather, release, size, radius, high)
	if not glyph.is_empty():
		_draw_sign(glyph, left, right, color, time, size, radius)
	if ground > 0.0:
		_draw_aura(Color(color, ground), clock, size, radius)
	_mesh.surface_end()

func _draw_aura(color: Color, clock: float, size: float, radius: float) -> void:
	CombatEffectMesh.arc(_mesh, Vector3(0, 0.045, 0), 0.43 * radius, 0.013 * size, color, -clock, TAU * 0.88)
	var count := SpellPresentation.power_count(18, spell_power)
	var width := 0.014 * sqrt(size)
	for i in count:
		var phase := fposmod(clock * 0.55 + float(i) / count, 1.0)
		var angle := i * 2.399963 + clock * 1.7
		var wave := sin(phase * PI)
		var span := radius * (0.39 + 0.085 * sin(i * 1.7 + TAU * phase))
		var point := Vector3(cos(angle) * span, phase * 1.65, sin(angle) * span)
		CombatEffectMesh.glint(_mesh, point, 0.035 * size, width, Color(color, color.a * wave * wave * 0.75))

# Converge on the palms just before release. A channel keeps circulating.
func _draw_hands(l: Vector3, r: Vector3, color: Color, clock: float, gather: float,
		release: float, size: float, radius: float, high: bool) -> void:
	var orbit := radius * (1.32 - 0.74 * gather + 1.12 * release)
	var hand_color := Color(color, color.a * (1.0 - release))
	# Keep the full power curve along the spark. Grow its width more
	# slowly so the higher count leaves space between the strokes.
	var width := sqrt(size)
	var count := SpellPresentation.power_count(6, spell_power)
	if high: count = ceili(count * 1.5)
	var phase_angle := clock * 2.5 + 1.65 * gather
	var stroke := pow(size, 0.80)
	var direction := 1.0
	for hand: Vector3 in [l, r]:
		direction = -direction
		var spin := direction * phase_angle
		CombatEffectMesh.orbit(_mesh, hand, (0.105 + sin(clock * 7.0) * 0.012) * orbit, 0.018 * stroke, hand_color,
			spin, direction * TAU * 0.80)
		CombatEffectMesh.glint(_mesh, hand, (0.06 + 0.05 * gather) * size, 0.026 * width,
			Color(0.86, 0.95, 1.0, hand_color.a * 0.8))
		if high:
			# Counter-rotate on shallower planes to leave room above
			# the wrists for the caster's face as the hands rise.
			CombatEffectMesh.orbit(_mesh, hand, 0.141 * orbit, 0.015 * stroke, hand_color,
				-spin * 1.4, -direction * TAU * 0.72, Basis(Vector3.RIGHT, PI * 0.26))
			CombatEffectMesh.orbit(_mesh, hand, 0.156 * orbit, 0.012 * stroke, hand_color,
				spin + PI, direction * TAU * 0.6, Basis(Vector3.FORWARD, PI * 0.23))
		for i: int in count:
			# Offset neighboring orbits by the golden angle. The sparks
			# move above and below the palms with staggered highlights.
			var phase := i * 2.399963 + clock * 3.0
			var angle := float(i) * TAU / count + spin
			var axis := Vector3(cos(angle), 0, sin(angle))
			var point := axis * (1.0 + 0.26 * cos(phase)) + Vector3.UP * (sin(phase) * 0.68)
			var pulse := 0.62 + 0.38 * sin(phase + angle)
			CombatEffectMesh.glint(_mesh, hand + point * (0.19 * orbit), 0.025 * size, 0.011 * width,
				Color(hand_color, hand_color.a * pulse))

# Only a shield or ward draws a barrier. Aiming and enchanting follow
# the actual wrists. Veils and speed cues echo the motion at impact.
func _draw_sign(family: String, left: Vector3, right: Vector3, color: Color, time: float,
		size: float, radius: float) -> void:
	if time <= 0.04 and family not in ["shield", "ward"]: return
	var open := smoothstep(0.04, 0.36, time)
	var finish := smoothstep(0.46, 0.76, time)
	var ink := Color(color, color.a * open * (1.0 - finish))
	var front := Basis(Vector3.RIGHT, PI * 0.5)
	match family:
		"focus":
			var center := left + Vector3.FORWARD * 0.18
			var span := lerpf(0.24, 0.11, open) * radius
			for i in 4:
				var angle := i * PI * 0.5
				var ray := Vector3(cos(angle), sin(angle), 0)
				CombatEffectMesh.arc(_mesh, center, span, 0.012 * size, ink, angle + 0.30, 0.97, front)
				CombatEffectMesh.line(_mesh, center + ray * span * 0.65, center + ray * span * 1.33,
					0.012 * size, ink, Vector3.FORWARD)
		"imbue":
			# Wind two strands around the changing line between the palms.
			var axis := (right - left).normalized()
			var across := axis.cross(Vector3.FORWARD).normalized()
			var up := axis.cross(across)
			for strand in 2:
				var last := left
				for i in range(1, 17):
					var t := i / 16.0
					var phase := TAU * t + 11.0 * time + PI * strand
					var wave := (across * cos(phase) + up * sin(phase)) * sin(t * PI)
					var point := left.lerp(right, t) + wave * 0.067 * radius
					CombatEffectMesh.line(_mesh, last, point, 0.014 * size, ink, Vector3.FORWARD)
					last = point
		"conceal", "reveal":
			var rise := -1.0 if family == "conceal" else 1.0
			for hand: Vector3 in [left, right]:
				for i in 3:
					var end := hand + Vector3.RIGHT * (i - 1) * 0.046 * radius
					var tail := end - Vector3.UP * rise * (0.27 - 0.05 * i) * radius
					CombatEffectMesh.ribbon(_mesh, tail, end, tail + Vector3.RIGHT * 0.036 * size,
						end + Vector3.RIGHT * 0.012 * size, ink, ink)
		"haste":
			for hand: Vector3 in [left, right]:
				for i in 3:
					var tip := hand + Vector3.UP * (i - 1) * 0.052 * radius
					var tail := tip + Vector3.BACK * (0.36 - 0.065 * i) * radius
					CombatEffectMesh.ribbon(_mesh, tail, tip, tail + Vector3.UP * 0.03 * size,
						tip + Vector3.UP * 0.012 * size, ink, ink)
		"shield", "ward":
			var center := left if family == "shield" else (left + right) * 0.5
			_draw_barrier(family == "shield", center + Vector3.FORWARD * 0.16, color, time, size, radius)

# Shield assembles a faceted guard on the forward palm. A ward winds
# around the space between both hands. Both crest at the release marker.
func _draw_barrier(shield: bool, center: Vector3, color: Color, time: float, size: float, radius: float) -> void:
	var open := smoothstep(0.02, 0.34, time)
	if open <= 0.0: return
	var marker := SpellPresentation.release_marker(&"cast_defensive")
	var pulse := sin(PI * smoothstep(marker - 0.11, marker + 0.11, time))
	var scale := sqrt(radius) * (0.12 + 0.88 * open) * (1.0 + 0.12 * pulse)
	var stroke := pow(size, 0.74)
	var plane := Basis(Vector3.RIGHT, -PI * 0.5)
	var twist := (open - 1.0) * 0.55 if shield else time * 1.6
	var ink := Color(color, color.a * open)
	for i in 2:
		var angle := i * PI + time * (4.2 if shield else -3.5)
		var sweep := 2.8 if shield else -2.8
		CombatEffectMesh.orbit(_mesh, center, 0.43 * scale, 0.023 * stroke, ink, angle, sweep * open, plane)
	for i in 6:
		var angle := twist + i * TAU / 6.0 + PI / 6.0
		var progress := smoothstep(0.04 + i * 0.032, 0.24 + i * 0.032, time)
		if progress <= 0.0: continue
		var ray := Vector3(cos(angle), sin(angle), 0.0)
		var point := center + ray * 0.365 * scale
		if shield:
			var end := angle + PI / 3.0
			var edge := point.lerp(center + Vector3(cos(end), sin(end), 0.0) * 0.365 * scale, progress)
			var light := Color(ink, ink.a * (0.34 + 0.50 * pulse))
			CombatEffectMesh.ribbon(_mesh, point.lerp(center, 0.45), point, edge.lerp(center, 0.45), edge, light, light)
			CombatEffectMesh.line(_mesh, point, edge, 0.015 * stroke, ink, Vector3.FORWARD)
		else:
			# Each arc grows inward from a traveling light, leaving the
			# center open so both wrists remain visible.
			var pivot := center + ray * 0.218 * scale
			CombatEffectMesh.orbit(_mesh, pivot, 0.147 * scale, 0.016 * stroke, ink, angle, 2.48 * progress, plane)
			CombatEffectMesh.orbit(_mesh, pivot, 0.147 * scale, 0.016 * stroke, ink, angle, -2.48 * progress, plane)
		var height := (0.033 + 0.038 * pulse) * stroke
		CombatEffectMesh.glint(_mesh, point, height, height * 0.42, Color(ink, ink.a * progress))

## Clearing an empty mesh still tells the renderer its mesh changed, and every
## instance of it is updated again: the cue mesh is cleared only when drawn.
func _clear_effects() -> void:
	if _mesh.get_surface_count() > 0:
		_mesh.clear_surfaces()
