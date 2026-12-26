extends RefCounted
## Samples the existing player clips above the pelvis. The seat solver remains
## the sole owner of the pelvis, thighs, knees and feet, even during recovery.
const Melee := preload("res://src/mounts/mounted_melee.gd")
const Bolt := preload("res://src/actors/human_bolt_pose.gd")
const ACTIONS := [&"ranged_draw", &"ranged_hold", &"ranged_attack", &"cast",
	&"cast_channel_enter", &"cast_channel", &"cast_aggressive", &"cast_defensive",
	&"heal", &"cast_exit"]
const BLEND_SECONDS := 0.12
const RETURN_SECONDS := 0.18
const MAX_RUN_IN := .56
# Flurry gives each strike 350 ms, including its 190 ms windup.
const MAX_TECHNIQUE_DELAY := .13
var actor: ReplicatedActor3D
var skeleton: Skeleton3D
var bones: Array[int] = []
var clips: Dictionary = {}
var tracks: Dictionary = {}
var melee: Melee
var opponent_height := -1.0
var _contact_sequence := -2
var _technique_revision := -1
var _diagonal := false
var _contact_height := -1.0
var _contact_diagonal := false
var _offset := Vector2.ZERO
var _contact_offset := Vector2.ZERO
var _contact_target := -1
var _pending_contact: WeakRef
var _run_in := 0.0
var _seat_rise := 0.0
var _was_in_combat := false
var action: StringName = &""
var ground_action: StringName = &"idle"
var time := 0.0
var pose_time := 0.0
var weight := 0.0
var grip_weight := 0.0
var _blend_time := 0.0
var _return_time := 0.0
var _returning := false
var _return_grip := 0.0
var _from: Dictionary = {}
var _capture_revision := 0
var _clip_revision := 0
var _neutral_spine := Quaternion.IDENTITY
var _spine := -1
var _parent_chain: Array[int] = []
var _parent_tracks: Dictionary = {}
var _parent_rest_rotations: Dictionary = {}
var _reference_parent := Basis.IDENTITY

func configure(player: ReplicatedActor3D, seat_rise: float) -> void:
	actor = player
	_seat_rise = seat_rise
	skeleton = actor.get_skeleton()
	_spine = skeleton.find_bone("spine_01")
	_neutral_spine = skeleton.get_bone_pose_rotation(_spine)
	var parent := skeleton.get_bone_parent(_spine)
	while parent >= 0:
		_parent_chain.push_front(parent)
		_parent_rest_rotations[parent] = skeleton.get_bone_pose_rotation(parent)
		parent = skeleton.get_bone_parent(parent)
	for bone: int in _parent_chain:
		_reference_parent = (_reference_parent * skeleton.get_bone_rest(bone).basis \
			* Basis(_parent_rest_rotations[bone])).orthonormalized()
	for bone: int in skeleton.get_bone_count():
		var ancestor := bone
		while ancestor >= 0 and ancestor != _spine:
			ancestor = skeleton.get_bone_parent(ancestor)
		if ancestor == _spine:
			bones.append(bone)
	for key: StringName in ACTIONS:
		var name := actor.resolver.clip_for_action(key)
		if not actor.animation_player.has_animation(name):
			continue
		_cache_clip(key, actor.animation_player.get_animation(name))

func _cache_clip(key: StringName, clip: Animation) -> void:
	_clip_revision += 1
	clips[key] = clip
	var rotations: Array = []
	var parents := {}
	for track: int in clip.get_track_count():
		if clip.track_get_type(track) != Animation.TYPE_ROTATION_3D:
			continue
		var bone := skeleton.find_bone(str(clip.track_get_path(track).get_concatenated_subnames()))
		if bone in bones:
			rotations.append([bone, track])
		elif bone in _parent_chain:
			parents[bone] = track
	tracks[key] = rotations
	_parent_tracks[key] = parents

func _across_corner(opponent: ReplicatedActor3D) -> bool:
	if not is_instance_valid(opponent) or opponent.footprint != Vector2i.ONE:
		return false
	# Use the committed tiles. A visual step or a gait blend must never
	# drag the rider back and forth while the target stands still.
	var gap := opponent.server_target - actor.server_target
	var span := Vector2(gap.x, gap.z).length() / actor._metres_per_tile
	return absf(span - sqrt(2.0)) < .01

# Facing packets use eight headings. For a broad opponent the centre of
# the occupied tiles can lie to one side of that heading. Turn the saddle
# through the remaining angle and reach toward the near side of the box.
func _target_offset(opponent: ReplicatedActor3D) -> Vector2:
	if not is_instance_valid(opponent):
		return Vector2.ZERO
	if opponent.footprint == Vector2i.ONE:
		# Some guards are well in front of the animal even before it
		# attacks. Make room once on entering the stance, including the
		# long pincers that sit in the rat's path on a low strike.
		var id: String = actor.mount_state.get("mount_id", "")
		match opponent._wild_id:
			"walrus":
				if id in ["crystalback_tortoise", "cave_salamander"]:
					return Vector2(.0, -.209 if id == "cave_salamander" else -.158)
				if id in ["jadefeather_raptor", "rabbit"]:
					return Vector2(.0, .173 if id == "jadefeather_raptor" else .115)
			"burrowing_landshark":
				if id in ["jadefeather_raptor", "rabbit"]:
					return Vector2(.0, .148)
			"slime", "stalactite_maw", "crawling_hand":
				if id in ["giant_rat", "cave_salamander"]:
					return Vector2(.0, -.093)
			"sapling_sprite":
				if id in ["cave_salamander", "crystalback_tortoise"]:
					return Vector2(.0, -.148)
			"arcane_crystal_automaton":
				# Its long front legs stay planted while the crystal
				# rotates over them. Leave the full sweep clear.
				if id == "moor_pony":
					return Vector2(.0, -.209)
				if id == "jadefeather_raptor" and int(actor._equipment_visuals.get(1, 0)) in [0, 11]:
					return Vector2(.0, -.063)
				if id == "cave_salamander":
					return Vector2(.0, -.467)
				return Vector2(.0, -.36)
			"iron_eater":
				if id == "giant_rat":
					return Vector2(.0, -.214)
			"hippopotamus", "cockatrice":
				if id == "giant_rat":
					return Vector2(.0, -.085)
			"delta_mud_crab":
				if id == "giant_rat":
					return Vector2(.0, -.241)
			"giant_amber_moth":
				if id in ["giant_rat", "lantern_stag"]:
					return Vector2(.0, -.118)
		return Vector2.ZERO
	var gap := opponent.server_target - actor.server_target
	var span := Vector2(gap.x, gap.z).length() / actor._metres_per_tile
	if span < 1.0:
		return Vector2.ZERO
	var angle := atan2(gap.x, gap.z)
	var yaw := angle - snappedf(angle, PI / 4.0)
	var width := minf(opponent.footprint.x, opponent.footprint.y)
	# Leave room for the enemy's guard at the edge of its box.
	# The angle is measured after the saddle has stepped in.
	# The bugbear keeps its fists close. An ogre carries a hand
	# in front of its chest even between blows.
	var guard := 1.0
	match opponent._wild_id:
		"moss_bugbear": guard = .862
		"crag_ogre": guard = 1.11
		"gnoll":
			# The muzzle swings past the far gill even in guard.
			var mount_id: String = actor.mount_state.get("mount_id", "")
			guard = 1.11 if mount_id == "cave_salamander" else 1.035
	# At the far corner, short weapons can use the remaining space
	# between a tucked guard and the usual front of the target.
	var reserve := maxf(0.0, 1.0 - guard) if is_zero_approx(yaw) else .0
	var step := clampf(span - guard - .35 * (width - 1.0), .0, Melee.Reach.FRONT_STEP + reserve)
	return Vector2(atan2(span * sin(yaw), span * cos(yaw) - step), step)

func set_opponent(opponent: ReplicatedActor3D) -> void:
	opponent_height = opponent.banner_head_height() if is_instance_valid(opponent) else -1.0
	_diagonal = _across_corner(opponent)
	_offset = _target_offset(opponent)

## Keep measurements for one command without retaining a despawned actor.
func remember_contact(sequence: int, opponent: ReplicatedActor3D) -> void:
	_technique_revision = -1
	_contact_sequence = sequence
	_contact_height = opponent.banner_head_height() if is_instance_valid(opponent) else opponent_height
	_contact_diagonal = _across_corner(opponent) if is_instance_valid(opponent) else _diagonal
	_contact_offset = _target_offset(opponent) if is_instance_valid(opponent) else _offset
	_contact_target = opponent.actor_id if is_instance_valid(opponent) else -1
	# A hit can precede the actor batch containing the last step. Keep the
	# packet-time aim as a fallback if the victim leaves before that batch.
	_pending_contact = weakref(opponent) if _contact_target >= 0 and sequence > actor._last_command_sequence else null

## A technique effect names its victim directly. Its swing can precede
## the step and ENTER_COMBAT, so bind the measurements to this playback
## instead of the most recent movement command.
func remember_technique(opponent: ReplicatedActor3D) -> void:
	remember_contact(-1, opponent)
	_technique_revision = _capture_revision
	_pending_contact = weakref(opponent)
	actor.finish_mounted_step(opponent)

func melee_active() -> bool:
	return action in Melee.ACTIONS

func bolt_active() -> bool:
	return action in Bolt.RANGED and actor._holds_bolt_weapon()

func fitted_action() -> bool:
	return melee_active() or bolt_active()

func shows_weapons() -> bool:
	if grip_weight <= (.7 if _returning else .45):
		return false
	return bolt_active() or (melee_active() and not actor._hand_prop_uses_ranged_animation() and not actor._holds_bolt_weapon())

func _wants_guard() -> bool:
	return (actor._in_combat or ground_action == &"combat_idle") \
		and not actor._hand_prop_uses_ranged_animation() and not actor._holds_bolt_weapon()

func request(next: StringName, restart := false) -> void:
	if next in [&"walk", &"run", &"idle", &"combat_idle", &"turn"]:
		ground_action = next if next != &"turn" else &"idle"
		# Travel and end-of-fight packets can overtake a strike. Let it finish.
		if next in [&"idle", &"combat_idle"] and action in [&"ranged_draw", &"ranged_hold", &"cast_channel_enter", &"cast_channel"]:
			begin_return()
		if action == &"combat_idle" and not _wants_guard():
			begin_return()
		if next != &"combat_idle" or not _wants_guard() or (not action.is_empty() and not _returning and time < duration()):
			if action.is_empty():
				actor.current_action = next
			return
	if next not in ACTIONS and next not in Melee.ACTIONS:
		if action.is_empty():
			actor.current_action = next
		return
	if next == action and not restart and not _returning:
		return
	# Techniques and spell variants temporarily remap their clips immediately
	# before play_action. Keep both the timing and the identity of this one.
	var name := actor.resolver.clip_for_action(next)
	if not actor.animation_player.has_animation(name):
		return
	var clip := actor.animation_player.get_animation(name)
	if next in Melee.ACTIONS:
		if melee == null:
			melee = Melee.new()
			melee.configure(actor, _seat_rise)
		melee.begin(next, name, clip, melee_active() and not _returning and grip_weight >= 1.0)
		clips[next] = clip
	elif clips.get(next) != clip:
		_cache_clip(next, clip)
	_capture()
	action = next
	actor.current_action = next
	_run_in = 0.0
	time = 0.0
	pose_time = 0.0
	_blend_time = 0.0
	_return_time = 0.0
	_returning = false

func _capture() -> void:
	_capture_revision += 1
	_from.clear()
	for bone: int in bones:
		_from[bone] = skeleton.get_bone_pose_rotation(bone)

func begin_return() -> void:
	if action.is_empty() or _returning:
		return
	_capture()
	_return_time = 0.0
	_returning = true
	_return_grip = grip_weight

func _advance_attack(delta: float, travelling: bool) -> float:
	var command := actor._last_command_sequence
	var technique := _technique_revision == _capture_revision
	var cue := technique or (_contact_sequence >= 0 and (command == _contact_sequence \
		or (command == _contact_sequence + 1 and not actor._in_combat)))
	var final_step := .0
	if _pending_contact != null and (technique or command >= _contact_sequence):
		var victim := _pending_contact.get_ref() as ReplicatedActor3D
		if not technique or time >= melee.contact:
			_pending_contact = null
		if cue and is_instance_valid(victim) and victim.actor_id == _contact_target and not victim.is_queued_for_deletion():
			_contact_diagonal = _across_corner(victim)
			_contact_offset = _target_offset(victim)
			if technique and travelling and time < melee.contact:
				final_step = actor.finish_mounted_step(victim)

	# Spectators can still be interpolating the approach when the attack
	# arrives. Ease into the brace while the legs finish the stride. Only
	# stretch the windup, and fall back to a moving cut for continued travel.
	var planted := not travelling and actor._charge_leap == null
	var early := time < melee.contact * .55
	var closing := early and cue and _contact_target >= 0 and travelling and _run_in < MAX_RUN_IN \
		and actor._charge_leap == null and not actor._cinematic_active and not melee.clip_name.begins_with("Technique_")
	var bracing := closing and _run_in + delta <= MAX_RUN_IN
	var arriving := final_step > .0 and final_step <= melee.contact - time + MAX_TECHNIQUE_DELAY - _run_in
	if early or not planted or not melee.ground_strike():
		if not cue and _run_in > .0 and travelling and melee.ground_strike():
			melee.release_stance()
		melee.aim(_contact_height if cue else opponent_height,
			_contact_diagonal if cue else _diagonal, delta, arriving or (early and (planted or bracing)),
			_contact_offset if cue else _offset)
	if arriving:
		# Give a hoof or paw time to unfold after planting. Use only
		# the missing part of the windup and never stall the clip.
		var reach := .08 if melee.mount_strike() else .0
		var extra := final_step + delta + reach - (melee.contact - time)
		var budget := MAX_TECHNIQUE_DELAY
		if melee.clip_name == &"Technique_Flurry":
			# Leave the nearest sample clear of the next strike.
			budget = minf(budget, .35 - melee.contact - .5 * delta)
		var delay := clampf(extra, .0, minf(delta * .66, maxf(.0, budget - _run_in)))
		_run_in += delay
		return delta - delay
	if not closing:
		return delta
	var step := minf(delta, MAX_RUN_IN - _run_in)
	_run_in += step
	return delta - step * (.72 if melee.mount_strike() else .50)

func advance(delta: float) -> void:
	if _was_in_combat and not actor._in_combat and ground_action == &"combat_idle":
		ground_action = &"idle"
	_was_in_combat = actor._in_combat
	if action == &"combat_idle" and not _wants_guard():
		begin_return()
	elif action.is_empty() and _wants_guard():
		request(&"combat_idle")
	if action.is_empty():
		weight = 0.0
		grip_weight = 0.0
		return
	# An upper-body action owns current_action when the last buffered step finishes,
	# so ordinary walk/run cleanup may never send idle to this layer. Retire
	# its remembered travel action once interpolation/coasting really stops.
	# Do not request idle: that would also cancel held aim and spell channels.
	var travelling := actor._segment_duration > 0.0 or actor._movement_coast_remaining > 0.0 \
		or (actor._cinematic_active and actor._cinematic_speed > 0.0)
	if not travelling and ground_action in [&"walk", &"run"]:
		ground_action = &"idle"
	if _returning:
		_return_time += delta
		weight = 1.0 - smoothstep(0.0, RETURN_SECONDS, _return_time)
		grip_weight = _return_grip * weight
		if weight <= 0.0:
			action = &""
			_returning = false
			actor.current_action = ground_action
		return
	_blend_time += delta
	var fade := BLEND_SECONDS
	var stroke_delta := delta
	if melee_active() and action in Melee.ATTACKS:
		fade = minf(fade, melee.contact * .46)
		stroke_delta = _advance_attack(delta, travelling)
	elif action == &"combat_idle" and opponent_height > 0.0:
		melee.prepare(opponent_height, _diagonal, true, _offset)
	weight = smoothstep(0.0, fade, _blend_time)
	grip_weight = move_toward(grip_weight, 1.0, delta / BLEND_SECONDS)
	var clip: Animation = clips[action]
	# The server's aim packet leads release by 250 ms. Reach a full draw in
	# that window, while keeping the existing 80 ms release/recoil timing.
	var rate := clip.length / 0.25 if action == &"ranged_draw" else actor.resolver.playback_speed_for_action(action)
	if melee_active() and melee.clip_name == &"Technique_Charge_Leap" and actor._charge_leap != null:
		rate = clip.length / actor._charge_leap.duration
	var span := stroke_delta * rate
	time += span
	var previous := pose_time
	pose_time = time
	# Sparse steps can straddle contact when approach speed or visibility
	# changes. Catch a missed beat once, without rewinding on a faster frame.
	if action in Melee.ATTACKS:
		pose_time = maxf(previous, time)
		if span > .05:
			var hit := melee.trail_beat(action, time, clip.length)
			if previous < hit and hit <= time + minf(.125, .5 * span):
				pose_time = hit
	if action == &"combat_idle" or (not melee_active() and clip.loop_mode != Animation.LOOP_NONE):
		time = fposmod(time, clip.length)
		pose_time = time
	elif time >= clip.length:
		time = clip.length
		if action == &"ranged_draw":
			request(&"ranged_hold")
		elif action == &"cast_channel_enter":
			request(&"cast_channel")
		elif _wants_guard():
			request(&"combat_idle")
		else:
			begin_return()

## Native upper-body samples cover only the original ten ranged/cast clips.
## Fit hand-held weapons on either backend after solving the seat.
func apply_equipment() -> void:
	if not fitted_action():
		return
	if _returning:
		_apply_return()
	else:
		var shaft_held := false
		if bolt_active():
			actor._weapon_carry.call("fit_mounted_bolt", action, time / duration())
		else:
			shaft_held = melee.apply(action, pose_time, duration(), weight)
		if weight < 1.0 and not shaft_held:
			for bone: int in bones:
				var target := skeleton.get_bone_pose_rotation(bone)
				var from: Quaternion = _from.get(bone, target)
				skeleton.set_bone_pose_rotation(bone, from.slerp(target, weight).normalized())
	if melee_active() and shows_weapons():
		melee.fit_props()
	skeleton.force_update_all_bone_transforms()

func _apply_return() -> void:
	for bone: int in bones:
		var base := skeleton.get_bone_pose_rotation(bone)
		skeleton.set_bone_pose_rotation(bone, base.slerp(_from.get(bone, base), weight))

func apply() -> void:
	if action.is_empty() or fitted_action():
		return
	if _returning:
		_apply_return()
	else:
		var clip: Animation = clips[action]
		var source_parent := Basis.IDENTITY
		var parents: Dictionary = _parent_tracks[action]
		for ancestor: int in _parent_chain:
			var rotation: Quaternion = clip.rotation_track_interpolate(parents[ancestor], time) \
				if parents.has(ancestor) else _parent_rest_rotations[ancestor]
			source_parent = (source_parent * skeleton.get_bone_rest(ancestor).basis * Basis(rotation)).orthonormalized()
		var facing := Basis(Vector3.UP, deg_to_rad(actor.resolver.facing_offset_for_action(action)))
		var parent_delta := _reference_parent.inverse() * facing * source_parent
		var spine_rest := skeleton.get_bone_rest(_spine).basis.orthonormalized()
		for entry: Array in tracks[action]:
			var bone: int = entry[0]
			var base := skeleton.get_bone_pose_rotation(bone)
			var target := clip.rotation_track_interpolate(int(entry[1]), time)
			if bone == _spine:
				# Transfer the donor's pelvis/root orientation into the torso,
				# never into the seated pelvis or legs. This retains the bow's
				# aiming direction while preserving saddle stabilization.
				target = (Basis(base * _neutral_spine.inverse()) * spine_rest.inverse() \
					* parent_delta * spine_rest * Basis(target)).get_rotation_quaternion()
			var from: Quaternion = _from.get(bone, base)
			skeleton.set_bone_pose_rotation(bone, from.slerp(target, weight).normalized())
	skeleton.force_update_all_bone_transforms()

func duration() -> float:
	return (clips[action] as Animation).length if clips.has(action) else 0.0
