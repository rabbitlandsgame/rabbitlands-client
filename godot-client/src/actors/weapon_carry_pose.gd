extends SkeletonModifier3D
## How a held weapon sits for what the body is doing.
##
## Walking and running aim the wrists after locomotion, keeping each weapon in
## its grip. Wide heads, long shafts, shields, and bows need extra clearance
## when the leading hand swings toward the center of the chest.
## The skeleton restores the animation pose after modifiers, so
## this never changes shared clips or leaves a wrist correction behind in
## another action. Each wrist is turned the least way that points its weapon
## ahead, so the hand keeps the roll the stride gives it: hanging palm to the
## thigh with the thumb forward, which is the side the fist grip's blade
## leaves by. Writing one roll for the weapon instead - its edge out to the
## right, as this did while every weapon shared the old socket - lays the
## knuckles of a fist grip out flat, palm down over the hilt.
##
## At ease every rigid held weapon stays in its fighting socket, with the
## fingers closed around that grip. The wrist lowers it ahead by up to 45
## degrees, limited by the piece's reach to keep its far end above the floor.
## Long staves and blades use the same rule; the ranged bow follows its native
## palm fit, with finger closure and a small shoulder spread at ease.
## Two-handed melee weapons use a separate path through both palms.

const TRAVEL_ACTIONS: Array[StringName] = [&"walk", &"run"]
const HUMAN_GRIP := preload("res://src/actors/human_grip.gd")
const TWO_HAND := preload("res://src/actors/human_two_hand_pose.gd")
const SHIELD_GRIP := preload("res://src/actors/human_shield_grip.gd")
const BOW_POSE := preload("res://src/actors/human_bow_pose.gd")
const HUMAN_CAPE := preload("res://src/actors/human_cape_fit.gd")
const GUARD_ACTIONS: Array[StringName] = [&"combat_idle", &"attack_primary", &"attack_secondary",
	&"attack_flurry", &"attack_flurry_secondary"]

## A resting staff can slide through the palm as the hand moves during
## an emote. A sword can move only a little before the hand leaves the hilt.
const PLANT_SLIDE := 0.25
const LEAN_SLIDE := 0.02
## Wait until the pose puts the lower end near the floor. An actor can
## briefly be in its bind pose before the first frame of an idle loop.
const SET_DOWN_HEIGHT := 0.15
## Match the minimum clearance of the whole idle, independent of the
## current frame (import_generated_weapons.FLOOR_CLEARANCE).
const REST_HEIGHTS := {&"plant": 0.01, &"lean": 0.02}
const GUARD_HEIGHT := 0.01
## Let a swing finish before anchoring the lower end of the weapon.
const SET_DOWN_AFTER := 0.1
## Allow the hand to drop 20 cm during a reel without resetting the anchor.
const SET_DOWN_STRAY := 0.35
## Every rigid weapon stays in its fighting grip at ease. The standing
## idle opens the fingers, so close them and lower the piece at the wrist.
const LOWERED_DEGREES := 45.0
## Less for a piece long enough to reach the floor that low: its far end is
## kept this far above the floor.
const LOWERED_CLEARANCE := 0.08
## The action whose clip holds the fist a held weapon is closed in.
const FIST_ACTION := &"combat_idle"
const FINGERS: Array[String] = ["thumb", "index", "middle", "ring", "pinky"]

var actor: ReplicatedActor3D
var _hands: Array[Dictionary] = []
var _shield: Dictionary = {}
var _aim: BOW_POSE
var _two_hand: TWO_HAND
var _aim_cape: MeshInstance3D
var _human := false
var _grip_weight := 0.0
var _weight := 0.0
var _armor := 0.0
var _paired := 0.0
var _armor_target := 0.0
var _paired_target := 0.0
var _bow_idle_turn := Quaternion.IDENTITY
var _bow_upper_turn := Quaternion.IDENTITY
var _bow_idle_socket := RangerBow3D.CARRY_SOCKET_BASIS
## 1 when every weapon is in its idle grip, 0 when every weapon is in its
## fighting grip. It starts at ease, which is how an actor arrives.
var _idle_weight := 1.0
## Seconds the grip has been wholly at ease (SET_DOWN_AFTER).
var _at_ease_for := 0.0

func refresh_equipment() -> void:
	# A weapon drawn while nothing was held takes the grip of the moment;
	# one kept through an equipment change keeps the blend it was part of,
	# and the place it was set down, and a weapon added beside it joins that
	# blend where it stands.
	var was_empty := _hands.is_empty() and _shield.is_empty()
	var kept := {}
	for carry: Dictionary in _hands:
		if carry.has("prop") and is_instance_valid(carry.prop):
			kept[carry.prop] = carry
	_hands.clear()
	var guard := float(_shield.get("guard", _guard_target()))
	if not _shield.is_empty() and is_instance_valid(_shield.prop):
		(_shield.prop as Node3D).transform = _shield.socket
		if is_instance_valid(_shield.strap):
			(_shield.strap as MeshInstance3D).hide()
	_shield.clear()
	_human = HumanLocomotionPolish.supports(actor._model_config)
	var skeleton := get_skeleton()
	var bow_equipped := false
	for part: int in [0, 1]:
		var visual: int = int(actor._equipment_visuals.get(part, 0))
		if visual == 0:
			continue
		var model := actor._equipment_model_config(part, visual)
		# Shields are strapped to the arm, outside the rigid weapon blend.
		if part == 1 and visual < 160:
			if not bow_equipped and _human:
				_register_shield(skeleton, guard)
			continue
		if not actor._ranged_bow_path(model).is_empty():
			bow_equipped = true
			var bow_hand := skeleton.find_bone("hand_l")
			if bow_hand >= 0:
				# Replacing clothing or headgear during a draw must not
				# restart the raise or disturb either hand on the string.
				if _human and _aim == null:
					_aim = BOW_POSE.new(skeleton)
				var rest := skeleton.get_bone_global_rest(bow_hand)
				_bow_idle_socket = _idle_bow_socket(skeleton, bow_hand)
				_hands.append({"hand": bow_hand, "side": "l", "finger_only": true, "handle": visual,
					"bow": true, "grip": rest.basis.inverse() * _bow_travel_socket(),
					"elbow": skeleton.find_bone("lowerarm_l"), "fit": actor.rig_fit_scale("legacy"),
					"upperarm": skeleton.find_bone("upperarm_l"),
					"across": skeleton.find_bone("upperarm_r"), "spread": deg_to_rad(7.0)})
			continue
		if model.get("attach", "socket") != "socket":
			continue
		var side := "r" if part == 0 else "l"
		var hand := skeleton.find_bone("hand_" + side)
		if hand < 0:
			continue
		for attachment: Node in actor._equipment_nodes.get(part, []):
			if attachment is BoneAttachment3D and attachment.get_child_count() > 0:
				var prop := attachment.get_child(0) as Node3D
				if prop != null:
					var entry := _hand_entry(skeleton, hand, side, prop)
					entry["handle"] = visual if part == 0 else visual - 160 + 114
					var before: Dictionary = kept.get(prop, {})
					for key: String in ["anchor", "end", "toward", "floor", "reach"]:
						if before.has(key):
							entry[key] = before[key]
					_hands.append(entry)
	if _human and not bow_equipped and _hands.size() == 1 and _hands[0].side == "r" \
			and _shield.is_empty() and _hands[0].handle in TWO_HAND.SUPPORT:
		var id: int = _hands[0].handle
		if _two_hand == null or _two_hand.visual != id:
			_two_hand = TWO_HAND.new(skeleton, id, actor._model_config.bodyTemplate == "luminous_male")
			_two_hand.resume(_two_hand.engaged(actor, actor.current_action in GUARD_ACTIONS))
	else:
		_two_hand = null
	if not bow_equipped:
		_set_cape_draw(0.0)
		_aim = null
	_aim_cape = null
	if _aim != null:
		for node: Node in actor._equipment_nodes.get(2, []):
			if node is MeshInstance3D and node.has_meta("cape_approved_profile"):
				_aim_cape = node as MeshInstance3D
				_set_cape_draw(_aim.weight)
				break
	_armor_target = 1.0 if int(actor._equipment_visuals.get(5, 0)) > 0 else 0.0
	_paired_target = 1.0 if _human and not bow_equipped and _hands.size() == 2 else 0.0
	if was_empty:
		_armor = _armor_target
		_paired = _paired_target
		_idle_weight = _idle_target()
		_grip_weight = _grip_target()
	_place_idle_grips()
	update_activity()
	if _hands.is_empty() and _shield.is_empty():
		_weight = 0.0

func _register_shield(skeleton: Skeleton3D, guard: float) -> void:
	var wrist := skeleton.find_bone("hand_l")
	var elbow := skeleton.find_bone("lowerarm_l")
	var shoulder := skeleton.find_bone("upperarm_l")
	if mini(wrist, mini(elbow, shoulder)) < 0:
		return
	for node: Node in actor._equipment_nodes.get(1, []):
		var socket := node as BoneAttachment3D
		if socket == null or socket.bone_idx != wrist or not socket.get_child_count():
			continue
		var prop := socket.get_child(0) as Node3D
		if prop != null:
			var room := 0.0
			for carry: Dictionary in _hands:
				if carry.side == "r":
					room = float(carry.get("span", 0.0))
			var visual := int(actor._equipment_visuals.get(1, 0))
			var seat: Vector2 = SHIELD_GRIP.SEATS.get(visual, Vector2(85, 0))
			_shield = {"hand": wrist, "side": "l", "elbow": elbow, "upperarm": shoulder,
				"sword_hand": skeleton.find_bone("hand_r"),
				"opening": deg_to_rad(4.0 + 11.0 * smoothstep(0.23, 0.34, room)),
				"guard": guard, "stand_off": seat.x * 0.001, "back": seat.y * 0.001,
				"strap": SHIELD_GRIP.attach(prop, visual),
				"prop": prop, "socket": prop.transform, "fit": actor.rig_fit_scale("legacy")}
			return

## One held prop: the hand, its fighting grip and the mesh corners used
## to predict floor clearance when lowering the wrist.
func _hand_entry(skeleton: Skeleton3D, hand: int, side: String, prop: Node3D) -> Dictionary:
	var fighting: Transform3D = prop.get_meta(&"fighting_grip", prop.transform)
	var entry := {"hand": hand, "side": side, "prop": prop,
		"grip": fighting.basis.orthonormalized()}
	if prop.has_meta(&"idle_grip"):
		# Held in the fist at ease too, and lowered from the wrist: no second
		# grip to ease into, so the piece is put back in the fist it may have
		# been eased out of before the equipment changed.
		prop.transform = fighting
		entry["lowered"] = true
		entry["fist"] = _crossing(fighting, prop.get_meta(&"idle_grip"))
		var bounds := _bounds(prop)
		if _human:
			# A blade needs little space behind the grip. A wide head or
			# long butt can sweep across the shield or into the rib cage.
			var radius := maxf(absf(bounds.position.x), bounds.end.x)
			radius = maxf(radius, maxf(absf(bounds.position.z), bounds.end.z))
			var reach := maxf(radius, -0.70 * bounds.position.y)
			var width := 0.115 + 0.23 * smoothstep(0.10, 0.18, reach)
			width += 0.052 * smoothstep(0.22, 0.37, reach)
			var fit := actor.rig_fit_scale("legacy")
			var room := 0.435 + 0.079 * smoothstep(0.11, 0.27, reach)
			# The wide limb of a folding bow can swing around a raised
			# cuff and catch the belt as the arm passes behind the hip.
			room += 0.014 * smoothstep(0.299, 0.346, radius)
			entry["width"] = maxf(width, 0.315) * fit
			entry["sleeve_width"] = room * fit
			entry["span"] = width
			# Leave room for the bell of a sleeve behind the pommel.
			# A wide guard needs extra clearance even on a short sword.
			var bulk := smoothstep(0.098, 0.205, reach)
			entry["sleeve_angle"] = lerpf(24.0, 12.5, bulk)
			entry["tail"] = -bounds.position.y
			entry["elbow"] = skeleton.find_bone("lowerarm_" + side)
			entry["upperarm"] = skeleton.find_bone("upperarm_" + side)
		var corners: Array[Vector3] = []
		for x: float in [bounds.position.x, bounds.end.x]:
			for y: float in [bounds.position.y, bounds.end.y]:
				for z: float in [bounds.position.z, bounds.end.z]:
					corners.append(fighting * Vector3(x, y, z))
		entry["corners"] = corners

		# Read from the combat idle on the first frame it is needed: the
		# equipment can be attached before the clips are installed.
		entry["side"] = side
		return entry
	return entry

## Use the fitted finger rotations on Humans and sample the first frame
## of the combat idle on other rigs. All rotations are local to the joints.
func _fist(skeleton: Skeleton3D, side: String) -> Array:
	var fist: Array = []
	if _human:
		var visual := 0 # A shield strap unless this hand holds a weapon.
		for hand: Dictionary in _hands:
			if hand.side == side:
				visual = hand.handle
				break
		var profile := HUMAN_GRIP.pose_for(actor._model_config.bodyTemplate == "luminous_male", side, visual)
		for key: String in profile:
			var index := skeleton.find_bone(key)
			if index >= 0:
				fist.append([index, profile[key]])
		return fist
	if actor.resolver == null or actor.animation_player == null:
		return fist
	var clip := actor.resolver.clip_for_action(FIST_ACTION)
	if clip == &"" or not actor.animation_player.has_animation(clip):
		return fist
	var animation := preload("res://src/actors/crowd_animation_library.gd").full_animation(actor.animation_player, clip)
	var tracks := {}
	for track: int in animation.get_track_count():
		if animation.track_get_type(track) == Animation.TYPE_ROTATION_3D:
			tracks[str(animation.track_get_path(track).get_concatenated_subnames())] = track
	for finger: String in FINGERS:
		for joint: int in range(1, 4):
			var bone_name := "%s_%02d_%s" % [finger, joint, side]
			var bone := skeleton.find_bone(bone_name)
			if bone >= 0 and tracks.has(bone_name):
				var closed := animation.rotation_track_interpolate(tracks[bone_name], 0.0)
				fist.append([bone, closed])
	return fist

## The box the piece's meshes fill, in the piece's own space, where its length
## runs along Y.
static func _bounds(prop: Node3D) -> AABB:
	var bounds := AABB()
	var first := true
	for node: Node in prop.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		var to_prop := Transform3D.IDENTITY
		var walk: Node = mesh
		while walk != prop and walk is Node3D:
			to_prop = (walk as Node3D).transform * to_prop
			walk = walk.get_parent()
		var box := to_prop * mesh.get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
	return bounds

## Where the lengths of a piece held by two grips come nearest each other,
## which for two grips that both close on the same fist is that fist. Two
## lengths too nearly parallel to cross anywhere useful turn about the first
## grip's origin; the slide along the length still lands the second.
static func _crossing(a: Transform3D, b: Transform3D) -> Vector3:
	var u := a.basis.y.normalized()
	var v := b.basis.y.normalized()
	var apart := a.origin - b.origin
	var cosine := u.dot(v)
	var sine_squared := 1.0 - cosine * cosine
	if sine_squared < 0.0001:
		return a.origin
	var along_a := (cosine * v.dot(apart) - u.dot(apart)) / sine_squared
	var along_b := (v.dot(apart) - cosine * u.dot(apart)) / sine_squared
	return ((a.origin + u * along_a) + (b.origin + v * along_b)) * 0.5

func update_activity() -> void:
	var resumed := not active
	active = (not _hands.is_empty() or not _shield.is_empty()) and actor.animation_tier() != AnimationGate.Tier.PAUSED
	# Off screen nothing is blended. An actor whose action changed meanwhile
	# comes back in the grip that action asks for, rather than seen easing
	# its weapon there late, and sets a planted piece down afresh.
	if active and resumed:
		_armor = _armor_target
		_paired = _paired_target
		_idle_weight = _idle_target()
		_grip_weight = _grip_target()
		_weight = 1.0 if actor.current_action in TRAVEL_ACTIONS else 0.0
		if not _shield.is_empty():
			_shield.guard = _guard_target()
		if _aim != null:
			_aim.weight = 1.0 if actor.current_action in BOW_POSE.ACTIONS else 0.0
		if _two_hand != null:
			_two_hand.resume(_two_hand.engaged(actor, actor.current_action in GUARD_ACTIONS))
		_at_ease_for = 0.0
		for carry: Dictionary in _hands:
			carry.erase("anchor")
		_place_idle_grips()

func _at_ease() -> bool:
	return actor.resolver != null and actor.resolver.is_at_ease(actor.current_action)

func _idle_target() -> float:
	return 1.0 if _at_ease() else 0.0

func _guard_target() -> float:
	return 1.0 if actor.current_action in GUARD_ACTIONS and int(actor._equipment_visuals.get(0, 0)) > 0 else 0.0

func _grip_target() -> float:
	if _at_ease():
		return 1.0
	if not _human:
		return 0.0
	return 1.0 if actor.current_action in TRAVEL_ACTIONS or actor.current_action in GUARD_ACTIONS \
		or (_aim != null and actor.current_action in BOW_POSE.ACTIONS) else 0.0

## Use the same activity blend as the fist and shoulder when leaving idle.
## Both socket frames remain owned by the anatomical wrist.
func _bow_travel_socket() -> Basis:
	return RangerBow3D.HUMAN_CARRY_SOCKET if _human else RangerBow3D.CARRY_SOCKET_BASIS

func bow_carry_socket_basis() -> Basis:
	var socket := _bow_travel_socket().slerp(_bow_idle_socket, minf(_idle_weight, 1.0 - bow_aim_weight()))
	if _aim != null and _aim.weight > 0.0:
		socket *= Basis(Vector3.UP, _aim.carry_turn(actor.current_action))
	return socket

func bow_nocking() -> bool:
	return _aim != null and _aim.nocking(actor.current_action)

func bow_aim_weight() -> float:
	return _aim.weight if _aim != null else 0.0

## Sample the native idle reference without seeking or modifying the live rig.
## Race rest frames differ even when they share an animation library.
func _idle_bow_socket(skeleton: Skeleton3D, hand: int) -> Basis:
	_bow_idle_turn = Quaternion.IDENTITY
	_bow_upper_turn = Quaternion.IDENTITY
	if actor.resolver == null or actor.animation_player == null:
		return _bow_travel_socket()
	var clip := actor.resolver.clip_for_action(&"idle")
	if clip == &"" or not actor.animation_player.has_animation(clip):
		return _bow_travel_socket()
	var animation := actor.animation_player.get_animation(clip)
	var time := minf(.7, animation.length)
	var poses: Array[Transform3D] = []
	for bone: int in skeleton.get_bone_count():
		poses.append(skeleton.get_bone_rest(bone))
	for track: int in animation.get_track_count():
		var bone := skeleton.find_bone(str(animation.track_get_path(track).get_concatenated_subnames()))
		if bone < 0:
			continue
		var pose := poses[bone]
		match animation.track_get_type(track):
			Animation.TYPE_POSITION_3D:
				pose.origin = animation.position_track_interpolate(track, time)
			Animation.TYPE_ROTATION_3D:
				pose.basis = Basis(animation.rotation_track_interpolate(track, time)).scaled(pose.basis.get_scale())
			Animation.TYPE_SCALE_3D:
				pose.basis = pose.basis.orthonormalized().scaled(animation.scale_track_interpolate(track, time))
		poses[bone] = pose
	var reference := _reference_pose(skeleton, poses, hand)
	var upper := skeleton.find_bone("upperarm_l")
	var across := skeleton.find_bone("upperarm_r")
	# Remove the temporary action-facing offset when equipping during aiming.
	var neutral := (skeleton.global_basis.inverse() * actor.global_basis * Basis(Vector3.UP, actor._facing_offset)).orthonormalized()
	var idle := neutral * RangerBow3D.IDLE_CARRY_BASIS
	if upper >= 0 and across >= 0:
		var shoulder := _reference_pose(skeleton, poses, upper)
		var lower := skeleton.find_bone("lowerarm_l")
		if _human and lower >= 0:
			# Relax the elbow in front of the hip. Turn the entire sleeve so
			# the string stays behind the wood and clear of the bracer.
			var elbow := _reference_pose(skeleton, poses, lower)
			var bend := neutral * Vector3(-0.762, -0.557, -0.331).normalized()
			_bow_upper_turn = Quaternion((elbow.origin - shoulder.origin).normalized(), bend)
			reference.basis = Basis(_bow_upper_turn) * reference.basis
			idle *= Basis(Vector3.RIGHT, deg_to_rad(-5)) * Basis(Vector3.BACK, deg_to_rad(-12)) * Basis(Vector3.UP, deg_to_rad(37.5))
			var palm := Basis(Vector3.RIGHT, PI * .5) * Basis(Vector3.UP, deg_to_rad(51.5))
			_bow_idle_turn = (idle * palm.inverse() * reference.basis.inverse()).orthonormalized().get_rotation_quaternion()
			return (skeleton.get_bone_global_rest(hand).basis * palm).orthonormalized()
		var out := shoulder.origin - _reference_pose(skeleton, poses, across).origin
		out.y = 0.0
		var axis := (reference.origin - shoulder.origin).cross(out)
		if axis.length_squared() > 1e-10:
			reference.basis = Basis(axis.normalized(), deg_to_rad(7.0)) * reference.basis
	return (skeleton.get_bone_global_rest(hand).basis * reference.basis.inverse() * idle).orthonormalized()

static func _reference_pose(skeleton: Skeleton3D, poses: Array[Transform3D], bone: int) -> Transform3D:
	var result := poses[bone]
	var parent := skeleton.get_bone_parent(bone)
	while parent >= 0:
		result = poses[parent] * result
		parent = skeleton.get_bone_parent(parent)
	return result

## Writes the current idle blend onto every prop that has an idle grip, as it
## stands in the registry. Used where no pose is to hand - an equipment change,
## coming back on screen - and refined by the next frame's pass.
func _place_idle_grips() -> void:
	for carry: Dictionary in _hands:
		if carry.has("idle") and is_instance_valid(carry.prop):
			(carry.prop as Node3D).transform = _blend(carry, carry.idle)

## The piece `idle_weight` of the way from its fighting grip to `rest` (in the
## hand's space), turned about the fist and slid through it. Also keeps the
## grip the wrist correction uses in step, so a weapon caught between the two
## while a walk starts is still aimed straight ahead.
func _blend(carry: Dictionary, rest: Transform3D) -> Transform3D:
	var turned := Basis((carry.fighting as Quaternion).slerp(
		rest.basis.get_rotation_quaternion(), _idle_weight))
	carry.grip = turned
	var pivot: Vector3 = carry.pivot
	var placed := turned.scaled(Vector3.ONE * float(carry.size))
	var held := (carry.fighting_hold as Vector3).lerp(rest.affine_inverse() * pivot, _idle_weight)
	return Transform3D(placed, pivot - placed * held)

static func _eased(value: float, target: float, delta: float, crossfade: float) -> float:
	if crossfade <= 0.0:
		return target
	return move_toward(value, target, maxf(delta, 0.0) / crossfade)

func _set_cape_draw(value: float) -> void:
	# Riding swaps in another mesh on this node. Only the fitted on-foot
	# cape has a draw shape, including when it carries an embroidered emblem.
	if not is_instance_valid(_aim_cape) or _aim_cape.get_blend_shape_count() == 0:
		return
	if _aim_cape.find_blend_shape_by_name(HUMAN_CAPE.DRAW) == 0 \
			and not is_equal_approx(_aim_cape.get_blend_shape_value(0), value):
		# Keep normalized corrections inside the triangle even when the
		# cloth modifier is asleep or runs before the weapon in this frame.
		if _aim_cape.get_blend_shape_count() == 2 and _aim_cape.get_blend_shape_value(1) > 1.0 - value:
			_aim_cape.set_blend_shape_value(1, 1.0 - value)
		_aim_cape.set_blend_shape_value(0, value)

func _process_modification_with_delta(delta: float) -> void:
	var crossfade := actor.action_crossfade_seconds
	var idle_target := _idle_target()
	# Changing a sleeve or drawing a second weapon should move a held
	# weapon into the new space over several frames.
	_armor = _eased(_armor, _armor_target, delta, crossfade)
	_paired = _eased(_paired, _paired_target, delta, crossfade)
	# At ease, or leaving it: the last step of the way out still has to be
	# written. Once in the fist and staying there, nothing is.
	var easing := _idle_weight > 0.0 or idle_target > 0.0
	_idle_weight = _eased(_idle_weight, idle_target, delta, crossfade)
	_at_ease_for = _at_ease_for + maxf(delta, 0.0) if _idle_weight >= 1.0 and idle_target >= 1.0 else 0.0
	var moving := actor.current_action in TRAVEL_ACTIONS
	_weight = _eased(_weight, 1.0 if moving else 0.0, delta, crossfade)
	var skeleton := get_skeleton()
	# A change in stance or a stride transition should never let go.
	_grip_weight = _eased(_grip_weight, _grip_target(), delta, crossfade)
	var holding := minf(_idle_weight + _weight, 1.0)
	if _grip_weight > 0.0 and actor.hand_detail_full():
		for carry: Dictionary in _hands:
			_close_grip(skeleton, carry, _grip_weight)
		if not _shield.is_empty():
			_close_grip(skeleton, _shield, _grip_weight)
	var supported := _two_hand != null and _two_hand.engaged(actor, actor.current_action in GUARD_ACTIONS)
	# A two-handed stance owns the wrist and elbow path. Skip the
	# single-hand floor and sleeve corrections once both hands are on it.
	if supported and _two_hand.weight >= 1.0:
		_two_hand.apply(actor, skeleton, delta, true)
		return
	if not _shield.is_empty():
		_shield.guard = _eased(_shield.guard, _guard_target(), delta, crossfade)
		_carry_shield(skeleton, holding)
	if _human:
		for carry: Dictionary in _hands:
			if not carry.has("width") or carry.upperarm < 0 or carry.elbow < 0:
				continue
			if holding > 0.0:
				_make_room(skeleton, carry, holding)
				if _weight > 0.0:
					var elbow := skeleton.get_bone_global_pose(carry.elbow)
					var palm := skeleton.get_bone_global_pose(carry.hand).origin
					var arm := (palm - elbow.origin).normalized()
					var relax := 0.35 * smoothstep(-0.29, 0.57, arm.y)
					var basis := Basis(Vector3.RIGHT, _weight * relax) * elbow.basis.orthonormalized()
					_set_basis(skeleton, carry.elbow, basis, 1.0)
			if _grip_weight > holding:
				_brace(skeleton, carry, _grip_weight - holding)
	if _idle_weight > 0.0:
		_hold_lowered(skeleton)
	if easing:
		_ease(skeleton)
	# Keep the animation's wrist aligned with its forearm and cuff. The bow's
	# native grip follows that hand; forcing it upright by turning only the
	# wrist bent the hand ninety degrees through long sleeves.
	if holding > 0.0:
		for carry: Dictionary in _hands:
			if not carry.get("bow", false):
				continue
			if _idle_weight > 0.0 and carry.upperarm >= 0 and carry.elbow >= 0 and _human:
				var upper := skeleton.get_bone_global_pose(carry.upperarm)
				_set_basis(skeleton, carry.upperarm, Basis(_bow_upper_turn) * upper.basis.orthonormalized(), _idle_weight)
				var elbow := skeleton.get_bone_global_pose(carry.elbow)
				_set_basis(skeleton, carry.elbow, Basis(_bow_idle_turn) * elbow.basis.orthonormalized(), _idle_weight)
			elif carry.upperarm >= 0 and carry.across >= 0:
				_spread(skeleton, carry)
			if _weight > 0.0 and carry.elbow >= 0 and carry.upperarm >= 0 and _human:
				_carry_bow(skeleton, carry)
	if _aim != null:
		_aim.apply(actor, skeleton, delta)
		_set_cape_draw(_aim.weight)
	if _weight > 0.0:
		_aim_travel(skeleton)
	if _two_hand != null:
		_two_hand.apply(actor, skeleton, delta, supported)

func _aim_travel(skeleton: Skeleton3D) -> void:
	var to_skeleton := skeleton.global_basis.orthonormalized().inverse() * actor.global_basis.orthonormalized()
	# A slight lift keeps the point clear of the ground while aiming ahead.
	var point := (to_skeleton * Vector3(0.0, 0.10, -1.0)).normalized()
	for carry: Dictionary in _hands:
		if carry.has("finger_only"):
			continue
		# Aim last by the shortest arc so the wrist keeps the roll of the
		# animated arm, including partway through raising a lowered blade.
		var hand := skeleton.get_bone_global_pose(carry.hand).basis.orthonormalized()
		var length := (hand * (carry.grip as Basis) * Vector3.UP).normalized()
		var heading := point
		if carry.has("width"):
			heading = _travel_axis(skeleton, carry, to_skeleton)
		_set_basis(skeleton, carry.hand, Basis(Quaternion(length, heading)) * hand, _weight)

		if carry.has("width"):
			_share_roll(skeleton, carry, _weight)

## Turn the sleeve with the fist, keeping the palm and prop exactly
## where the reach and floor checks placed them. The forearm can roll
## around the elbow-to-wrist line without moving either joint.
func _share_roll(skeleton: Skeleton3D, carry: Dictionary, weight: float) -> void:
	var hand: int = carry.hand
	var elbow: int = carry.elbow
	var rest := skeleton.get_bone_rest(hand)
	var axis := rest.origin.normalized()
	var pose := skeleton.get_bone_pose_rotation(hand)
	var turn := (pose * rest.basis.orthonormalized().get_rotation_quaternion().inverse()).normalized()
	var along := Vector3(turn.x, turn.y, turn.z).dot(axis)
	var twist := wrapf(2.0 * atan2(along, turn.w), -PI, PI)
	var amount := 0.68 * weight * smoothstep(0.09, 0.42, absf(twist))
	var roll := Quaternion(axis, clampf(twist, -0.92, 0.92) * amount)
	skeleton.set_bone_pose_rotation(elbow, (skeleton.get_bone_pose_rotation(elbow) * roll).normalized())
	skeleton.set_bone_pose_rotation(hand, (roll.inverse() * pose).normalized())

func _travel_axis(skeleton: Skeleton3D, carry: Dictionary, to_skeleton: Basis) -> Vector3:
	var forearm := skeleton.get_bone_global_pose(carry.elbow)
	var hand := skeleton.get_bone_global_pose(carry.hand)
	var arm := (hand.origin - forearm.origin).normalized()
	var lift := smoothstep(-0.62, 0.61, arm.y)
	var pitch := 0.34 + 0.96 * lift
	return (to_skeleton * Vector3(0.0, sin(pitch), -cos(pitch))).normalized()

func _brace(skeleton: Skeleton3D, carry: Dictionary, weight: float) -> void:
	# The butt of a long weapon reaches past the elbow. Give it room in
	# guard, easing out as the arm extends into a strike.
	var back := lerpf(0.40 * _armor, 1.0, smoothstep(0.165, 0.30, float(carry.tail)))
	var hand := skeleton.get_bone_global_pose(carry.hand)
	var amount := (1.0 - smoothstep(0.32, 0.53, hand.origin.z)) * smoothstep(0.03, 0.22, hand.origin.z)
	amount *= 1.0 - smoothstep(0.272, 0.458, absf(hand.origin.x))
	var pitch := -0.363 * weight * back * amount
	var turn := Basis(Vector3.RIGHT, pitch)
	# In a paired guard, turn the primary point away from the left
	# blade's return path. Let the arm extend freely on contact.
	if _paired > 0.0 and carry.side == "r":
		var reach := (1.0 - smoothstep(0.30, 0.52, hand.origin.z)) * smoothstep(0.07, 0.18, hand.origin.z)
		reach *= _paired * (1.0 - smoothstep(0.135, 0.37, absf(hand.origin.x)))
		turn = Basis(Vector3.UP, -0.588 * weight * reach) * Basis(Vector3.BACK, 0.038 * weight * reach) * turn
	var shoulder := skeleton.get_bone_global_pose(carry.upperarm)
	_set_basis(skeleton, carry.upperarm, turn * shoulder.basis.orthonormalized(), 1.0)

func _make_room(skeleton: Skeleton3D, carry: Dictionary, weight: float) -> void:
	var side := -1.0 if carry.side == "r" else 1.0
	var hand := skeleton.get_bone_global_pose(carry.hand).origin
	var width := lerpf(carry.width, carry.sleeve_width, _armor)
	var gap := width - hand.x * side
	if gap <= 0.0:
		return
	# Preserve part of the original side-to-side motion through the stride.
	# A fixed X position makes the thumb slide along a straight line.
	var target := width - gap * 0.24
	gap = target - hand.x * side
	# Rotate the bend plane around the upper arm first. The elbow stays
	# hinged and the forearm keeps both its length and its flexion. Finish
	# the outward reach at the shoulder for the longest hafts.
	var shoulder := skeleton.get_bone_global_pose(carry.upperarm)
	var elbow := skeleton.get_bone_global_pose(carry.elbow).origin
	var axis := (elbow - shoulder.origin).normalized()
	var leverage := axis.cross(hand - elbow).x * side
	if absf(leverage) > 0.0001:
		var roll := minf(gap * 3.2, 0.57) * clampf(leverage / 0.14, -1.0, 1.0)
		var turn := Basis(axis, roll * weight)
		_set_basis(skeleton, carry.upperarm, turn * shoulder.basis.orthonormalized(), 1.0)
	_clear_side(skeleton, carry.hand, carry.upperarm, target, weight, side)

func _close_grip(skeleton: Skeleton3D, carry: Dictionary, weight: float) -> void:
	if not carry.has("fingers"):
		var fist := _fist(skeleton, carry.side)
		if fist.is_empty():
			return
		carry["fingers"] = fist
	for finger: Array in carry.fingers:
		var bone: int = finger[0]
		var closed: Quaternion = finger[1]
		skeleton.set_bone_pose_rotation(bone, closed if weight >= 1.0 else
			skeleton.get_bone_pose_rotation(bone).slerp(closed, weight))

## Align the bow with the stride by rolling the forearm, leaving the wrist
## in its sleeve. Both tips should pass the thigh on the same side.
func _carry_bow(skeleton: Skeleton3D, carry: Dictionary) -> void:
	_clear_arm(skeleton, carry, _weight, 0.458)
	var elbow := skeleton.get_bone_global_pose(carry.elbow)
	var hand := skeleton.get_bone_global_pose(carry.hand)
	var axis := (hand.origin - elbow.origin).normalized()
	var across := axis.cross(Vector3.RIGHT)
	var along := (hand.basis * (carry.grip as Basis).y).slide(axis)
	if across.length_squared() < 0.001 or along.length_squared() < 0.001:
		return
	var roll := clampf(along.signed_angle_to(across, axis), -0.85, 0.85)
	_set_basis(skeleton, carry.elbow, Basis(axis, roll * _weight) * elbow.basis.orthonormalized(), 1.0)

## A runner normally swings the left hand in front of the chest, through
## the path of the sword. Open the elbow first, then move the shoulder just
## enough to clear the ribs. The wrist and sleeve keep their relative pose.
func _carry_shield(skeleton: Skeleton3D, weight: float) -> void:
	var prop := _shield.prop as Node3D
	if not is_instance_valid(prop):
		return
	var guard: float = _shield.guard
	var influence := minf(guard + weight, 1.0)
	var socket: Transform3D = _shield.socket
	if influence <= 0.0:
		if prop.transform != socket:
			prop.transform = socket
		if is_instance_valid(_shield.strap):
			SHIELD_GRIP.fit(_shield.strap, prop, _shield.back)
		return
	var fit: float = _shield.fit
	if weight > 0.0:
		var wrist := skeleton.get_bone_global_pose(_shield.hand).origin
		var room := lerpf(0.37, 0.421, _armor)
		room -= 0.26 * maxf(room - wrist.x / fit, 0.0)
		_clear_arm(skeleton, _shield, weight, room)
	# The cuts already clear the guard. Give a little with the elbow as
	# the sword rises, keeping the shield up through a quick reversal.
	if guard > 0.0 and _shield.sword_hand >= 0:
		var high := skeleton.get_bone_global_pose(_shield.sword_hand).origin.y / fit
		var drop := smoothstep(1.10, 1.54, high) * deg_to_rad(15.0) * guard
		var elbow := skeleton.get_bone_global_pose(_shield.elbow)
		var turn := Basis(Vector3.UP, float(_shield.opening) * guard) * Basis(Vector3.RIGHT, drop)
		_set_basis(skeleton, _shield.elbow, turn * elbow.basis.orthonormalized(), 1.0)
	var hand := skeleton.get_bone_global_pose(_shield.hand)
	var forearm := (hand.origin - skeleton.get_bone_global_pose(_shield.elbow).origin).normalized()
	# A strapped shield follows the forearm, with a little of the wrist's
	# roll. Keep the boss outside the knuckles and the crest above the grip.
	var outward := Vector3(1.0, -0.29, 0.32).lerp(Vector3(1.0, -0.32, 0.40), guard)
	var normal := (outward - hand.basis.x * 0.42).normalized()
	# Raise the near rim off the sleeve at the back of a running stride.
	var gap := maxf(0.616 - normal.dot(forearm), 0.0)
	var pitch := gap * smoothstep(0.0, 0.105, gap) * _armor
	normal = (normal + forearm.slide(normal) * pitch).normalized()
	var up := (Vector3.UP + forearm * 0.24).normalized()
	var across := up.cross(normal).normalized()
	var basis := Basis(across, normal.cross(across), normal).scaled(socket.basis.get_scale())
	var center := hand * HUMAN_GRIP.LEFT_PALM + normal * (float(_shield.stand_off) * fit)
	var fitted := hand.affine_inverse() * Transform3D(basis, center)
	prop.transform = fitted if influence >= 1.0 else socket.interpolate_with(fitted, influence)
	if is_instance_valid(_shield.strap):
		SHIELD_GRIP.fit(_shield.strap, prop, _shield.back)

func _clear_arm(skeleton: Skeleton3D, carry: Dictionary, weight: float, width: float) -> void:
	var elbow := skeleton.get_bone_global_pose(carry.elbow)
	_clear_side(skeleton, carry.hand, carry.elbow, elbow.origin.x + 0.018 * float(carry.fit), weight)
	_clear_side(skeleton, carry.hand, carry.upperarm, width * float(carry.fit), weight)

func _clear_side(skeleton: Skeleton3D, hand: int, bone: int, minimum: float, weight: float, side := 1.0) -> void:
	var joint := skeleton.get_bone_global_pose(bone)
	var reach := skeleton.get_bone_global_pose(hand).origin - joint.origin
	var length := reach.length()
	if side * (joint.origin.x + reach.x) >= minimum or length < 0.001:
		return
	var axis := reach.cross(Vector3.RIGHT * side)
	if axis.length_squared() < 1e-10:
		return
	var angle := asin(clampf((minimum - side * joint.origin.x) / length, -1.0, 1.0))
	angle -= asin(clampf(side * reach.x / length, -1.0, 1.0))
	var turn := Basis(axis.normalized(), minf(angle, deg_to_rad(36.0)) * weight)
	_set_basis(skeleton, bone, turn * joint.basis.orthonormalized(), 1.0)

## Aims a rigid piece ahead and slightly outward,
## mirrored on the left. The wrist lowers it by up to 45 degrees, reduced
## when any mesh corner would cross the floor-clearance plane.
func _hold_lowered(skeleton: Skeleton3D) -> void:
	var to_skeleton := skeleton.global_basis.orthonormalized().inverse() * actor.global_basis.orthonormalized()
	var down := (to_skeleton * Vector3.DOWN).normalized()
	var to_actor := actor.global_transform.affine_inverse() * skeleton.global_transform
	for carry: Dictionary in _hands:
		if not carry.has("lowered"):
			continue
		var hand := skeleton.get_bone_global_pose(carry.hand)
		var basis := hand.basis.orthonormalized()
		var length := (basis * (carry.grip as Basis) * Vector3.UP).normalized()
		var outward := 0.10 if carry.side == "r" else -0.10
		if carry.has("width"):
			outward = 0.0
		var level := (to_skeleton * Vector3(outward, 0.0, -1.0)).normalized()
		var low_angle := 0.0
		var high_angle := deg_to_rad(LOWERED_DEGREES)
		if carry.has("width"):
			# A short hilt can hang low without levering the butt into
			# the elbow. A long haft rests closer to level.
			var tilt := lerpf(41.0, 21.0, smoothstep(.16, .28, carry.tail))
			high_angle = deg_to_rad(lerpf(tilt, minf(tilt, carry.sleeve_angle), _armor))
		var angle := high_angle
		# Predict the lowest point after the turn about the wrist. A length
		# measured from the hilt misses broad spearheads and mauls.
		for attempt: int in 9:
			var wanted := level * cos(angle) + down * sin(angle)
			var wanted_basis := Basis(Quaternion(length, wanted)) * basis
			var pose := Transform3D(wanted_basis, hand.origin)
			var lowest := INF
			for corner: Vector3 in carry.corners:
				lowest = minf(lowest, (to_actor * (pose * corner)).y)
			if lowest >= LOWERED_CLEARANCE:
				low_angle = angle
				if attempt == 0:
					break
			else:
				high_angle = angle
			angle = (low_angle + high_angle) * 0.5
		var wanted := level * cos(low_angle) + down * sin(low_angle)
		_set_basis(skeleton, carry.hand, Basis(Quaternion(length, wanted)) * basis, _idle_weight)
		if carry.has("width"):
			_share_roll(skeleton, carry, _idle_weight)

## Places every weapon with an idle grip for this frame's pose: the arms held
## out first, since that moves the hands the pieces are placed from.
func _ease(skeleton: Skeleton3D) -> void:
	if _idle_weight > 0.0:
		for carry: Dictionary in _hands:
			if carry.has("idle") and float(carry.spread) > 0.0 and carry.upperarm >= 0:
				_spread(skeleton, carry)
	else:
		for carry: Dictionary in _hands:
			carry.erase("anchor")
	var to_actor := actor.global_transform.affine_inverse() * skeleton.global_transform
	for carry: Dictionary in _hands:
		if not carry.has("idle") or not is_instance_valid(carry.prop):
			continue
		var hand := to_actor * skeleton.get_bone_global_pose(carry.hand)
		(carry.prop as Node3D).transform = _blend(carry, _rest(carry, hand))

## Holds the upper arm of a hand with an off-hand weapon out from the body,
## about the line the arm hangs along crossed with the way out, as far as the
## piece asks while it is at ease.
func _spread(skeleton: Skeleton3D, carry: Dictionary) -> void:
	var shoulder := skeleton.get_bone_global_pose(carry.upperarm)
	var hand := skeleton.get_bone_global_pose(carry.hand)
	var out := shoulder.origin - skeleton.get_bone_global_pose(carry.across).origin
	out.y = 0.0
	var axis := (hand.origin - shoulder.origin).cross(out)
	if axis.length_squared() < 1e-10:
		return
	var turn := Basis(axis.normalized(), float(carry.spread) * _idle_weight)
	_set_basis(skeleton, carry.upperarm, turn * shoulder.basis.orthonormalized(), 1.0)

## Where the piece is held at ease this frame, in the hand's space: `hand` is
## the hand bone in the actor's own space, whose floor is y = 0.
func _rest(carry: Dictionary, hand: Transform3D) -> Transform3D:
	var idle: Transform3D = carry.idle
	if carry.style == &"plant" or carry.style == &"lean":
		if not carry.has("anchor"):
			# Set down once the grip has settled, from the registry's grip,
			# and the pose has put its end at the floor; until then it is held
			# as the registry has it.
			if _at_ease_for < SET_DOWN_AFTER or not _at_ease() or not _set_down(carry, hand):
				return idle
		return _stood(carry, hand)
	return _lifted(carry, hand, idle)

## Remembers where the lower end of a planted or leaned piece meets the floor,
## in the actor's space, and how far it is from the fist - if the registry's
## grip puts it there in this pose (SET_DOWN_HEIGHT); says whether it did.
func _set_down(carry: Dictionary, hand: Transform3D) -> bool:
	var placed := hand * (carry.idle as Transform3D)
	var ends: Array = carry.ends
	var lower := 0 if (placed * (ends[0] as Vector3)).y <= (placed * (ends[1] as Vector3)).y else 1
	var end: Vector3 = ends[lower]
	var anchor := placed * end
	# The end of the piece's length is not always what touches: a maul rests
	# on the rim of its head, a whip on the curl of its last link, up to a
	# head's width below the line of the haft.
	var lowest := minf(anchor.y, (placed * _floor_point(carry, lower)).y)
	if absf(lowest) > SET_DOWN_HEIGHT:
		return false
	var fist := hand * (carry.pivot as Vector3)
	var reach := fist.distance_to(anchor)
	var height: float = REST_HEIGHTS.get(carry.style, lowest) + anchor.y - lowest
	if anchor.y > height:
		# A haft is let down through the hand to the floor; a blade is held
		# by its hilt, so it is leaned over instead until its tip reaches it.
		if carry.style == &"plant":
			anchor.y = height
			reach = fist.distance_to(anchor)
		else:
			anchor = _on_floor(fist, anchor - fist, reach, height)
	carry["end"] = end
	carry["toward"] = ((ends[1 - lower] as Vector3) - end).normalized()
	carry["anchor"] = anchor
	carry["floor"] = anchor.y
	carry["reach"] = reach
	return true

## The point of the piece that touches the floor: the registry's, or the end
## of its length that is lower.
static func _floor_point(carry: Dictionary, lower: int) -> Vector3:
	var point: Vector3 = carry.floor_point
	return (carry.ends as Array)[lower] if point == Vector3.INF else point

## The piece stood on its set-down end and leaned through the fist, turned the
## least way from how the registry holds it, and slid along its length as far
## as that takes; beyond the slide it allows, the end is dragged after the fist.
func _stood(carry: Dictionary, hand: Transform3D) -> Transform3D:
	var fist := hand * (carry.pivot as Vector3)
	var anchor: Vector3 = carry.anchor
	var reach := fist.distance_to(anchor)
	var slide := (PLANT_SLIDE if carry.style == &"plant" else LEAN_SLIDE) * float(carry.size)
	if absf(reach - float(carry.reach)) > slide:
		anchor = _dragged(carry, fist, anchor, clampf(reach,
			float(carry.reach) - slide, float(carry.reach) + slide))
		carry.anchor = anchor
	var placed := hand * (carry.idle as Transform3D)
	var held := placed * (carry.end as Vector3)
	if Vector2(held.x - anchor.x, held.z - anchor.z).length() > SET_DOWN_STRAY * float(carry.size):
		carry.erase("anchor")
		return carry.idle
	var length := (placed.basis * (carry.toward as Vector3)).normalized()
	var wanted := (fist - anchor).normalized()
	var basis := Basis(Quaternion(length, wanted)) * placed.basis
	return hand.affine_inverse() * Transform3D(basis, anchor - basis * (carry.end as Vector3))

## Where the set-down end goes when the fist has moved farther than the piece
## can slide: along the length to `reach` from the fist, but never under the
## floor it was set down on - there it skids out across the floor instead.
static func _dragged(carry: Dictionary, fist: Vector3, anchor: Vector3, reach: float) -> Vector3:
	var along := (anchor - fist).normalized()
	var moved := fist + along * reach
	if moved.y >= float(carry.floor):
		return moved
	return _on_floor(fist, along, reach, carry.floor)

## The point `height` above the floor and `reach` from the fist, out from under
## it the way `toward` leans.
static func _on_floor(fist: Vector3, toward: Vector3, reach: float, height: float) -> Vector3:
	var drop := fist.y - height
	var flat := Vector3(toward.x, 0.0, toward.z)
	if flat.length_squared() < 1e-8:
		flat = Vector3.FORWARD
	return Vector3(fist.x, height, fist.z) + flat.normalized() * sqrt(maxf(reach * reach - drop * drop, 0.0))

## The idle grip, tilted up about the fist by as little as keeps the piece off
## the floor: the registry's grip clears it through the idle, but a reel drops
## the hand lower than the idle ever does. Measured by the point the grip
## brings nearest the floor, which keeps it nearest through the small turns
## an emote gives the hand; a box round the piece would not do, as the corners
## of a crescent's hang well below its tip and tipped it up and down through
## an idle in which nothing came near the floor.
func _lifted(carry: Dictionary, hand: Transform3D, idle: Transform3D) -> Transform3D:
	var placed := hand * idle
	var ends: Array = carry.ends
	var lower := 0 if (placed * (ends[0] as Vector3)).y <= (placed * (ends[1] as Vector3)).y else 1
	var low := placed * _floor_point(carry, lower)
	if low.y >= GUARD_HEIGHT:
		return idle
	var fist := hand * (carry.pivot as Vector3)
	var reach := low - fist
	var lean := Vector3(reach.x, 0.0, reach.z)
	if lean.length_squared() < 1e-8:
		lean = Vector3.FORWARD
	# Turning about this lifts the low point the way it already leans: the
	# height of a point turned about a level axis through the fist runs
	# fist.y + a cos(turn) + b sin(turn), and the least turn that brings it to
	# GUARD_HEIGHT is solved for directly.
	var axis := lean.normalized().cross(Vector3.UP).normalized()
	var across := reach - axis * axis.dot(reach)
	var a := across.y
	var b := axis.cross(across).y
	var length := sqrt(a * a + b * b)
	if length < 1e-6:
		return idle
	var start := atan2(b, a)
	var swing := acos(clampf((GUARD_HEIGHT - fist.y) / length, -1.0, 1.0))
	var turn := minf(fposmod(start - swing, TAU), fposmod(start + swing, TAU))
	var tilt := Basis(axis, turn)
	return hand.affine_inverse() * (Transform3D(tilt, fist - tilt * fist) * placed)

func _set_basis(skeleton: Skeleton3D, bone: int, basis: Basis, weight: float) -> void:
	var parent := skeleton.get_bone_global_pose(skeleton.get_bone_parent(bone)).basis.orthonormalized()
	var target := (parent.inverse() * basis).get_rotation_quaternion()
	skeleton.set_bone_pose_rotation(bone,
		skeleton.get_bone_pose_rotation(bone).slerp(target, weight))
