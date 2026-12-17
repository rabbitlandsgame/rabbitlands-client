class_name CombatPresentation3D
extends Node3D
const SPELL_MATERIALS = preload("res://src/world/spell_visual_material.gd")
const ACTOR_RENDER_QUALITY := preload("res://src/actors/actor_render_quality.gd")
## Visual cues use the AnimationPlayer clock, including speed changes and LOD.
## Skeletal attachments update after the skeleton evaluates, avoiding hand lag.
var actor: ReplicatedActor3D
const HUMAN_GRIP := preload("res://src/actors/human_grip.gd")
var bow: RangerBow3D
var effects_enabled := true
## Whether this body draws its hand cues: the spell arcs and sparks round the
## hands, the melee trail and the bow's release flash. The crowd gate turns
## them off for bodies off the full animation rate at Low (`cues_wanted`).
## Off keeps every carried-prop decision (the bow's carry, draw and release
## pose, which hand props show) and skips only the cue geometry and the hand
## reads that nothing else needs. On, the update is exactly as before.
var cues_allowed := true
var _mesh := ImmediateMesh.new()
var _material := CombatEffectMesh.material()
var _trail: Array[Vector3] = []
var _last_action: StringName
var _last_time := -1.0
var _hand_l := -1
var _hand_r := -1
var _equipped_bow := false
var _spell_color := Color.TRANSPARENT
var _spell_action: StringName
var spell_power := 1
var _power_action: StringName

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
		_trail.clear()
		_clear_effects()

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

func update_pose() -> void:
	if not is_instance_valid(actor) or _hand_l < 0 or _hand_r < 0:
		return
	var action := actor.current_action
	var mounted := is_instance_valid(actor._mount_visual)
	if action != _power_action:
		if not (action == &"cast_channel" and _power_action == &"cast_channel_enter"):
			spell_power = 1
		_power_action = action
	if action not in [&"cast", &"cast_channel_enter", &"cast_channel", &"cast_aggressive", &"cast_defensive", &"heal"]:
		spell_power = 1
	# Set only when it changes: update_pose runs on every skeleton update, and
	# setting a material parameter queues the material's uniforms for upload
	# whether or not the value changed.
	var brightness := Color(1.0, 1.0, 1.0, SpellPresentation.power_intensity(spell_power))
	if _material.albedo_color != brightness:
		_material.albedo_color = brightness
	var has_cue := action in [&"cast", &"cast_channel_enter", &"cast_channel", &"cast_aggressive",
		&"cast_defensive", &"heal", &"attack_primary", &"attack_secondary", &"ranged_draw", &"ranged_hold", &"ranged_attack"]
	if not has_cue and (not _equipped_bow or mounted):
		_spell_color = Color.TRANSPARENT
		if mounted:
			if bow != null:
				bow.hide()
			actor.set_hand_props_visible(false)
		if action != _last_action:
			_clear_effects()
			_trail.clear()
			if bow != null:
				bow.hide()
			actor.set_hand_props_visible(not mounted)
		_last_action = action
		return
	var time := actor.presentation_action_time()
	var advanced := not is_equal_approx(time, _last_time)
	if action != _last_action or time < _last_time:
		_trail.clear()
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
		if fitted and aim < 1.0:
			# Keep the bow braced until the fingers reach the string. Blend
			# the turn back into the palm when a shot ends or is interrupted.
			var grip := carried_bow_grip()
			grip.basis = grip.basis.orthonormalized().slerp(actor.global_basis.orthonormalized(), aim)
			bow.carry(grip, size, skeleton_size)
		elif ranging:
			if fitted:
				var rig := actor.get_skeleton()
				left = rig.global_transform * (rig.get_bone_global_pose(_hand_l) * HUMAN_GRIP.LEFT_PALM)
				right = rig.global_transform * (rig.get_bone_global_pose(_hand_r) * HUMAN_GRIP.NOCK)
			bow.pose(left, right,
				actor.global_basis.y.normalized(), -actor.global_basis.z.normalized(),
				drawing, time if action == &"ranged_attack" else -1.0, size, skeleton_size)
		else:
			bow.carry(carried_bow_grip(), size, skeleton_size)
	actor.set_hand_props_visible(not mounted and (not ranging or not _equipped_bow))
	_clear_effects()
	if not cues_allowed or not effects_enabled or not actor.is_visible_in_tree():
		return
	var casting := action in [&"cast", &"cast_channel_enter", &"cast_channel", &"cast_aggressive", &"cast_defensive", &"heal"]
	var melee := action in [&"attack_primary", &"attack_secondary"]
	if not casting and not melee and action != &"ranged_attack":
		return
	if melee:
		var tip_world: Variant = actor.weapon_trail_tip()
		if not tip_world is Vector3:
			return
		if advanced:
			if time >= 0.20 and time <= 0.48:
				_trail.append(to_local(tip_world as Vector3))
				if _trail.size() > 7:
					_trail.pop_front()
			elif not _trail.is_empty():
				_trail.pop_front()
		if _trail.size() < 2:
			return
	if action == &"ranged_attack" and time >= 0.15:
		return
	var l := to_local(left)
	var r := to_local(right)
	var duration := maxf(0.01, actor.presentation_action_length())
	var progress := time / duration
	var fade := 1.0 if action == &"cast_channel" else smoothstep(0.0, 0.12, time) * (1.0 - smoothstep(0.72, 1.0, progress))
	var color := Color(0.40, 0.72, 1.0, fade)
	if action == &"heal":
		color = Color(0.34, 0.92, 0.62, fade)
	elif action in [&"cast", &"cast_aggressive"]:
		color = Color(1.0, 0.43, 0.16, fade)
	if casting and action == _spell_action and _spell_color.a > 0.0:
		color = Color(_spell_color, fade)
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES,
		SPELL_MATERIALS.geometry(color, spell_power) if casting else _material)
	if casting:
		var size := SpellPresentation.power_scale(spell_power)
		var radius := SpellPresentation.power_radius(spell_power)
		var high := actor.render_quality() == ACTOR_RENDER_QUALITY.Quality.HIGH
		if high:
			size *= 1.25
			radius *= 1.15
		for hand: Vector3 in [l, r]:
			CombatEffectMesh.arc(_mesh, hand, (0.105 + sin(time*7.0)*0.012) * radius, 0.012 * size, color,
				time*2.0, TAU*0.8)
			CombatEffectMesh.spark(_mesh, hand, 0.07 * size, Color(0.86, 0.95, 1.0, fade*0.8))
			var count := SpellPresentation.power_count(6, spell_power)
			if high:
				count = ceili(count * 1.5)
				# Counter-rotating tilted rings make gathering energy readable
				# at the gameplay camera, even over pale terrain.
				CombatEffectMesh.arc(_mesh, hand, 0.15 * radius, 0.009 * size, color,
					-time * 3.5, TAU * 0.72, Basis(Vector3.RIGHT, PI * 0.4))
				CombatEffectMesh.arc(_mesh, hand, 0.19 * radius, 0.007 * size, color,
					time * 2.7, TAU * 0.6, Basis(Vector3.FORWARD, PI * 0.35))
			for i: int in count:
				var angle := float(i)*TAU/count + time*3.0
				var point := hand + Vector3(cos(angle), sin(angle*1.5)*0.65, sin(angle))*0.19*radius
				CombatEffectMesh.spark(_mesh, point, 0.025 * size, color)
		if action == &"cast_defensive":
			var centre := (l+r)*0.5 + Vector3(0, 0, -0.16)
			var shield_basis := Basis(Vector3.RIGHT, PI*0.5)
			for ring_radius: float in [0.34, 0.43, 0.46]:
				CombatEffectMesh.arc(_mesh, centre, ring_radius * radius * smoothstep(0.0, 0.22, time),
					0.014 * size, color, time*0.3, TAU, shield_basis)
			for i: int in 6:
				var a := i*TAU/6.0 + PI/6.0
				var b := (i+1)*TAU/6.0 + PI/6.0
				CombatEffectMesh.line(_mesh, centre+Vector3(cos(a),sin(a),0)*0.30*radius,
					centre+Vector3(cos(b),sin(b),0)*0.30*radius, 0.018*size, color, Vector3.FORWARD)
		elif action == &"heal" or action == &"cast_channel":
			CombatEffectMesh.arc(_mesh, Vector3(0, 0.045, 0), 0.43*radius, 0.013*size, color, -time, TAU*0.88)
			var count := SpellPresentation.power_count(18, spell_power)
			for i: int in count:
				var phase := fposmod(time*0.55 + float(i)/count, 1.0)
				var angle := float(i)*2.4 + time*1.7
				var c := color
				c.a *= sin(phase*PI)*0.75
				CombatEffectMesh.spark(_mesh, Vector3(cos(angle)*0.42*radius, phase*1.65,
					sin(angle)*0.42*radius), 0.035*size, c)
	if melee:
		for i: int in range(1, _trail.size()):
			var weight := float(i)/_trail.size()
			CombatEffectMesh.line(_mesh, _trail[i-1], _trail[i], 0.075*weight,
				Color(0.77, 0.88, 1.0, weight*0.45), Vector3.FORWARD)
	if action == &"ranged_attack" and time < 0.15:
		CombatEffectMesh.spark(_mesh, l, 0.08*(1.0-time/0.15), Color(0.94,0.78,0.43,0.7))
	_mesh.surface_end()

## Clearing an empty mesh still tells the renderer its mesh changed, and every
## instance of it is updated again: the cue mesh is cleared only when drawn.
func _clear_effects() -> void:
	if _mesh.get_surface_count() > 0:
		_mesh.clear_surfaces()
