extends SkeletonModifier3D
## How a held weapon sits for what the body is doing.
##
## Walking and running aim the wrists after locomotion, keeping each weapon in
## its grip. Wide heads, long shafts, shields, and bows need extra clearance
## when the leading hand swings toward the center of the chest.
## The Human arms share the turn between shoulder, elbow and wrist.
## Start from the clip's own wrist roll so the fingers stay around
## the hilt as the elbow lifts. The skeleton restores the animation
## pose after modifiers, leaving the shared clips unchanged.
##
## At ease every rigid held weapon stays in its fighting socket, with the
## fingers closed around that grip. The wrist lowers it ahead by up to 45
## degrees, limited by the piece's reach to keep its far end above the floor.
## Long staves and blades use the same rule. The bow follows its own
## palm fit, with finger closure and a small shoulder spread at ease.
## A two-handed melee grip or shouldered stock drives both palms together.

const TRAVEL_ACTIONS: Array[StringName] = [&"walk", &"run"]
const HUMAN_GRIP := preload("res://src/actors/human_grip.gd")
const BOLT := preload("res://src/actors/human_bolt_pose.gd")
const TWO_HAND := preload("res://src/actors/human_two_hand_pose.gd")
const SHIELD_GRIP := preload("res://src/actors/human_shield_grip.gd")
const BOW_POSE := preload("res://src/actors/human_bow_pose.gd")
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
var _bolt: BOLT
var _human := false
var _grip_weight := 0.0
var _weight := 0.0
var _armor := 0.0
var _paired := 0.0
var _relaxed := 0.0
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
			if carry.has("standing"):
				(carry.prop as Node3D).transform = carry.standing
			kept[carry.prop] = carry
	_hands.clear()
	var guard := float(_shield.get("guard", _guard_target()))
	if not _shield.is_empty() and is_instance_valid(_shield.prop):
		(_shield.prop as Node3D).transform = _shield.socket
		if is_instance_valid(_shield.strap):
			(_shield.strap as MeshInstance3D).hide()
	_shield.clear()
	_human = HumanLocomotionPolish.supports(actor._model_config)
	var mounted := is_instance_valid(actor._mount_visual)
	var skeleton := get_skeleton()
	var bow_equipped := false
	for part: int in [0, 1]:
		var visual: int = int(actor._equipment_visuals.get(part, 0))
		if visual == 0:
			continue
		var model := actor._equipment_model_config(part, visual)
		# Shields are strapped to the arm, outside the rigid weapon blend.
		if part == 1 and visual < 160:
			if not bow_equipped and (_human or mounted):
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
					var handle := visual if part == 0 else visual - 160 + 114
					# The off-hand registry is the set of one-handed weapons.
					var single := part == 1 or not actor._equipment_model_config(1, handle - 114 + 160).is_empty()
					var entry := _hand_entry(skeleton, hand, side, prop, single)
					if mounted and not _human:
						# All rider templates share the same palm landmarks. Their
						# standing sockets and idle rotations can differ.
						var rest := skeleton.get_bone_global_rest(hand)
						var fit := actor.rig_fit_scale(str(model.get("fitProfile", "")))
						var scale := fit * float(model.get("scale", 1.0))
						var socket := actor._equipment_socket(part, model)
						var seated := rest.affine_inverse() * actor._socket_placement(socket, rest, fit, scale, true, true)
						seated.basis *= Basis(Vector3.UP, deg_to_rad(HUMAN_GRIP.roll_degrees(part, visual)))
						entry["standing"] = prop.transform
						entry["mounted"] = seated
					if part == 1 and visual in [220, 224]:
						# Swing the two coiled off-hand blades outward around the
						# handle. Keep their old placement for walking and storage.
						var pivot := HUMAN_GRIP.LEFT_PALM
						var turn := Basis(Vector3.BACK, deg_to_rad(-54.0 if visual == 220 else 36.0))
						var placed: Transform3D = entry.get("mounted", prop.get_meta(&"fighting_grip", prop.transform))
						entry["standing"] = prop.transform
						entry["mounted"] = Transform3D(turn, pivot - turn * pivot) * placed
					entry["handle"] = handle
					var before: Dictionary = kept.get(prop, {})
					for key: String in ["anchor", "end", "toward", "floor", "reach"]:
						if before.has(key):
							entry[key] = before[key]
					_hands.append(entry)
	# A shield still occupies the support arm on bodies without a shield modifier.
	var both: bool = not bow_equipped and _hands.size() == 1 and _hands[0].side == "r" \
			and int(actor._equipment_visuals.get(1, 0)) == 0
	# All player cultures share the wrist and shoulder landmarks used by the stock.
	var template := str(actor._model_config.get("bodyTemplate", ""))
	if both and template in ["luminous_male", "luminous_female"] and _hands[0].handle in BOLT.STOCKS:
		var id: int = _hands[0].handle
		if _bolt == null or not is_instance_valid(_bolt.prop) or _bolt.prop != _hands[0].prop or _bolt.visual != id:
			_bolt = BOLT.new(skeleton, id, _hands[0].prop, template == "luminous_male")
			_bolt.resume(_bolt.engaged(actor, actor.current_action in GUARD_ACTIONS))
		else:
			_bolt.fit_stock()
	else:
		if _bolt != null:
			_bolt.resume(false)
		_bolt = null
	if _human and both and _hands[0].handle in TWO_HAND.SUPPORT:
		var id: int = _hands[0].handle
		if _two_hand == null or _two_hand.visual != id:
			_two_hand = TWO_HAND.new(skeleton, id, actor._model_config.bodyTemplate == "luminous_male")
			_two_hand.resume(_two_hand.engaged(actor, actor.current_action in GUARD_ACTIONS))
	else:
		_two_hand = null
	if not bow_equipped:
		_aim = null
	_sync_cape()
	_armor_target = 1.0 if int(actor._equipment_visuals.get(5, 0)) > 0 else 0.0
	_paired_target = 1.0 if _human and not bow_equipped and _hands.size() == 2 else 0.0
	if was_empty:
		_armor = _armor_target
		_paired = _paired_target
		_idle_weight = _idle_target()
		_relaxed = _relaxed_target()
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
				"rim": -_bounds(prop).position.y * prop.basis.get_scale().y, "visual": visual,
				"strap": SHIELD_GRIP.attach(prop, visual),
				"prop": prop, "socket": prop.transform, "fit": actor.rig_fit_scale("legacy")}
			return

## One held prop: the hand, its fighting grip and the mesh corners used
## to predict floor clearance when lowering the wrist.
func _hand_entry(skeleton: Skeleton3D, hand: int, side: String, prop: Node3D, single: bool) -> Dictionary:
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
			# A bare wrist hangs closer to the hip. Keep the pommel
			# outside the side seam as the cape swings around a step.
			entry["width"] = (maxf(width, 0.389) + 0.071 * smoothstep(0.127, 0.205, reach)) * fit
			entry["sleeve_width"] = room * fit
			entry["span"] = width
			# At rest a short hilt can sit beside the thigh. Keep the
			# backswing allowance for broad heads and long counterweights.
			entry["compact"] = 1.0 - smoothstep(0.13, 0.22, reach)
			if single:
				# A wide axe or pick head is well in front of the thigh at
				# rest. Give the fist room for its cuff and the part beside
				# the leg. Rings and trailing chains still need more room.
				var trailing := smoothstep(.17, .31, bounds.size.z)
				entry["idle_width"] = Vector2(.295, .34) * fit + Vector2.ONE * .068 * trailing
				entry["forward"] = smoothstep(.13, .19, reach)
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
		var wrap_thumb := true
		for hand: Dictionary in _hands:
			if hand.side == side:
				visual = hand.handle
				wrap_thumb = not hand.has("bow") and visual not in BOLT.STOCKS
				break
		var male: bool = actor._model_config.bodyTemplate == "luminous_male"
		var profile := HUMAN_GRIP.pose_for(male, side, visual, wrap_thumb)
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
	active = (not _hands.is_empty() or not _shield.is_empty()) and not is_instance_valid(actor._mount_visual) \
		and actor.animation_tier() != AnimationGate.Tier.PAUSED
	# Off screen nothing is blended. An actor whose action changed meanwhile
	# comes back in the grip that action asks for, rather than seen easing
	# its weapon there late, and sets a planted piece down afresh.
	if active and resumed:
		_armor = _armor_target
		_paired = _paired_target
		_idle_weight = _idle_target()
		_relaxed = _relaxed_target()
		_grip_weight = _grip_target()
		_weight = 1.0 if actor.current_action in TRAVEL_ACTIONS else 0.0
		if not _shield.is_empty():
			_shield.guard = _guard_target()
		if _aim != null:
			_aim.weight = 1.0 if actor.current_action in BOW_POSE.ACTIONS else 0.0
		if _bolt != null:
			_bolt.resume(_bolt.engaged(actor, actor.current_action in GUARD_ACTIONS))
		_sync_cape()
		if _two_hand != null:
			_two_hand.resume(_two_hand.engaged(actor, actor.current_action in GUARD_ACTIONS))
		_at_ease_for = 0.0
		for carry: Dictionary in _hands:
			carry.erase("anchor")
		_place_idle_grips()

func _ground_pose() -> bool:
	return _human and actor.current_action in TWO_HAND.GROUND and not is_instance_valid(actor._mount_visual)

func _at_ease() -> bool:
	return _ground_pose() or actor.resolver != null and actor.resolver.is_at_ease(actor.current_action)

func _idle_target() -> float:
	return 1.0 if _at_ease() else 0.0

## Lower the blade farther during conversation and the longer resting
## idle. The regular idle stays ready for the first step or attack.
func _relaxed_target() -> float:
	return 1.0 if not _ground_pose() and _at_ease() and actor.current_action not in [&"idle", &"turn"] else 0.0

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

func enter_saddle() -> void:
	if _bolt != null:
		_bolt.resume(false)
	if not _human:
		refresh_equipment()

func leave_saddle() -> void:
	# Equipment may have changed with the normal skeleton modifier paused.
	# Restore the stock, shield mount and any standing-only sockets first.
	active = false
	if _bolt != null:
		_bolt.resume(false)
	refresh_equipment()

func fit_mounted_bolt(action: StringName, phase: float) -> void:
	if _bolt != null:
		_bolt.apply_mounted(actor, get_skeleton(), action, phase)

func holds_bolt_weapon() -> bool:
	return _bolt != null

func bolt_origin() -> Variant:
	return _bolt.release_origin(get_skeleton(), is_instance_valid(actor._mount_visual)) if _bolt != null else null

func bolt_length() -> float:
	return _bolt.projectile_length(get_skeleton()) if _bolt != null else 0.0

## The string hand reaches across the chest. A stock lifts both elbows.
## Follow the same blend as the arms, including a mid-shot outfit change.
func _sync_cape() -> void:
	if actor.wears_cape_cloth():
		var draw := _aim.weight if _aim != null else 0.0
		var stock := smoothstep(0.0, 1.0, _bolt.weight) if _bolt != null else 0.0
		actor._cape_cloth.call("set_cape_draw", draw, stock)

func _process_modification_with_delta(delta: float) -> void:
	var crossfade := actor.action_crossfade_seconds
	var idle_target := _idle_target()
	# Changing a sleeve or drawing a second weapon should move a held
	# weapon into the new space over several frames.
	_armor = _eased(_armor, _armor_target, delta, crossfade)
	_paired = _eased(_paired, _paired_target, delta, crossfade)
	_relaxed = _eased(_relaxed, _relaxed_target(), delta, crossfade)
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
	var aiming := _bolt != null and _bolt.engaged(actor, actor.current_action in GUARD_ACTIONS)
	if aiming and _bolt.weight == 1.0:
		_bolt.apply(actor, skeleton, delta, true)
		_sync_cape()
		return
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
	var seated := smoothstep(.045, .42, actor.ground_sit_phase()) if _ground_pose() else 0.0
	if not _shield.is_empty():
		_shield.guard = _eased(_shield.guard, _guard_target(), delta, crossfade)
		_carry_shield(skeleton, holding, seated)
	if _human and seated < 1.0:
		for carry: Dictionary in _hands:
			if not carry.has("width") or carry.upperarm < 0 or carry.elbow < 0:
				continue
			if holding > 0.0:
				_make_room(skeleton, carry, holding)
				if _weight > 0.0:
					var elbow := skeleton.get_bone_global_pose(carry.elbow)
					var palm := skeleton.get_bone_global_pose(carry.hand).origin
					var arm := (palm - elbow.origin).normalized()
					var slope := atan2(arm.z, -arm.y)
					# Round off the top of the backswing without locking the elbow.
					var high := maxf(0.0, slope - .68)
					var relax := high - .782 * tanh(high / .782)
					var basis := Basis(Vector3.RIGHT, _weight * relax) * elbow.basis.orthonormalized()
					_set_basis(skeleton, carry.elbow, basis, 1.0)
			if _grip_weight > holding:
				_brace(skeleton, carry, _grip_weight - holding)
	if seated < 1.0 and _idle_weight > 0.0:
		_hold_lowered(skeleton)
	if seated < 1.0 and easing:
		_ease(skeleton)
	# Keep the animation's wrist aligned with its forearm and cuff. The bow's
	# native grip follows that hand; forcing it upright by turning only the
	# wrist bent the hand ninety degrees through long sleeves.
	if seated < 1.0 and holding > 0.0:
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
	if seated > 0.0:
		for carry: Dictionary in _hands:
			if carry.has("upperarm"):
				_seated_grip(skeleton, carry, seated)
	if _aim != null:
		_aim.apply(actor, skeleton, delta)
		_sync_cape()
	if _weight > 0.0:
		_aim_travel(skeleton)
	if _human and _grip_weight > holding and _bolt == null:
		_lift_clear(skeleton, holding)
	if _two_hand != null:
		_two_hand.apply(actor, skeleton, delta, supported)
	if _bolt != null:
		_bolt.apply(actor, skeleton, delta, aiming)
		_sync_cape()

## The shortest wrist blend swings a pommel through the hip. Guide the
## whole arm around it while entering or leaving guard. A long second
## blade needs the widest part of the arc near the upright end.
func _lift_clear(skeleton: Skeleton3D, holding: float) -> void:
	var sweep := 4.0 * holding * (_grip_weight - holding)
	for carry: Dictionary in _hands:
		if not carry.has("width") or carry.upperarm < 0:
			continue
		var side := -1.0 if carry.side == "r" else 1.0
		var length := float(carry.tail)
		var counterblade := smoothstep(0.486, 0.865, length)
		var arc := lerpf(0.245, 0.498, smoothstep(0.14, 0.56, length))
		var bend := sweep * (1.0 + counterblade * (1.11 - 2.07 * holding)) * arc
		if counterblade > 0.0:
			# A strike out of a run can finish its crossfade with the
			# back blade still alongside the knees. Clear the trailing
			# hem until the hand reaches the front of the swing.
			var wrist := skeleton.get_bone_global_pose(carry.hand).origin
			var swing := smoothstep(0.234, 0.39, wrist.x * side)
			swing *= 1.0 - smoothstep(0.419, 0.623, wrist.x * side)
			swing *= smoothstep(0.037, 0.204, wrist.z) * (1.0 - smoothstep(1.01, 1.21, wrist.y))
			bend += 0.166 * swing * counterblade * _grip_weight * (1.0 - smoothstep(0.0, 0.351, holding))
		if bend > 0.00001:
			var joint := skeleton.get_bone_global_pose(carry.upperarm)
			var roll := Basis(Vector3.BACK, side * bend)
			_set_basis(skeleton, carry.upperarm, roll * joint.basis.orthonormalized(), 1.0)


func _aim_travel(skeleton: Skeleton3D) -> void:
	var to_skeleton := skeleton.global_basis.orthonormalized().inverse() * actor.global_basis.orthonormalized()
	var point := (to_skeleton * Vector3(0.0, 0.10, -1.0)).normalized()
	for carry: Dictionary in _hands:
		if carry.has("finger_only"):
			continue
		var hand := skeleton.get_bone_global_pose(carry.hand).basis.orthonormalized()
		var length := (hand * (carry.grip as Basis) * Vector3.UP).normalized()
		if not carry.has("width"):
			_set_basis(skeleton, carry.hand, Basis(Quaternion(length, point)) * hand, _weight)
			continue
		var heading := _travel_axis(skeleton, carry, to_skeleton)
		var aimed := Basis(Quaternion(length, heading)) * hand
		aimed = _follow_arm(skeleton, carry, aimed, heading)
		aimed = _steer_palm(carry, aimed, heading, to_skeleton * Vector3.RIGHT)
		_align_elbow(skeleton, carry, aimed)
		# Use one wrist turn. Applying the two partial turns in sequence
		# swings the rear blade across the cape on the first step.
		var weight := _weight + _idle_weight
		if _idle_weight > 0.0:
			var low: Basis = carry.resting
			aimed = low.slerp(aimed, _weight / weight)
			weight = minf(1.0, weight)
		_set_basis(skeleton, carry.hand, aimed, weight)
		_share_roll(skeleton, carry, weight)


## Rotation about the shaft moves the knuckles without changing the
## direction of the weapon. Ease into a limit as the palm turns down,
## and retain some of the wrist roll from the original animation.
static func _steer_palm(carry: Dictionary, aimed: Basis, heading: Vector3, across: Vector3) -> Basis:
	var lean := aimed.x.slide(heading).signed_angle_to(across, heading)
	var squeeze := maxf(0.0, absf(lean) - .232)
	aimed = Basis(heading, signf(lean) * (squeeze - .228 * tanh(squeeze / .228))) * aimed
	var reference: Basis = carry.travel
	var from := (reference * (carry.grip as Basis) * Vector3.UP).normalized()
	var straight := Basis(Quaternion(from, heading)) * reference
	var roll := straight.y.slide(heading).signed_angle_to(aimed.y.slide(heading), heading)
	var room := minf(.812, .257 + .62 * from.angle_to(heading))
	var excess := maxf(0.0, absf(roll) - room + .114)
	return Basis(heading, -signf(roll) * (excess - .114 * tanh(excess / .114))) * aimed


## Roll the bend plane toward the raised fist without moving the
## endpoints. Let a nearly straight arm keep its original bend plane.
func _align_elbow(skeleton: Skeleton3D, carry: Dictionary, aimed: Basis) -> void:
	var shoulder := skeleton.get_bone_global_pose(carry.upperarm)
	var elbow := skeleton.get_bone_global_pose(carry.elbow).origin
	var wrist := skeleton.get_bone_global_pose(carry.hand)
	var axis := (wrist.origin - shoulder.origin).normalized()
	var arm := (wrist.origin - elbow).normalized()
	var bend := arm.slide(axis)
	var pull := maxf(arm.angle_to(aimed.y) - .336, 0.0) * smoothstep(.175, .515, bend.length())
	if pull <= .001:
		return
	var turn := bend.signed_angle_to(aimed.y.slide(axis), axis)
	var share := .425 * tanh(turn / .565) * _weight * smoothstep(0.0, .26, pull)
	_set_basis(skeleton, carry.upperarm, Basis(axis, share) * shoulder.basis.orthonormalized(), 1.0)
	_set_basis(skeleton, carry.hand, wrist.basis.orthonormalized(), 1.0)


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
	var slope := atan2(arm.dot(to_skeleton * Vector3.FORWARD), arm.dot(to_skeleton * Vector3.DOWN))
	# Let the point rise with the forearm but round off the lower
	# limit at 0.30 radians to clear the ground through the stride.
	var rise := slope - .644
	var pitch := .30 + .5 * (rise + sqrt(rise * rise + .0081))
	# The hand comes forward late on the first running step. Start
	# lifting the point while the elbow is still beside the hip.
	if actor.current_action == &"run" and _idle_weight > 0.0:
		var lead := smoothstep(0.0, .124, _idle_weight) * smoothstep(0.0, .68, _weight)
		var first_step := lerpf(.842, 1.042, smoothstep(.54, .97, pitch))
		pitch = lerpf(pitch, first_step, lead)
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
	var frame := skeleton.get_bone_global_pose(carry.hand)
	if _weight > 0.0:
		carry["travel"] = frame.basis.orthonormalized()
	var hand := frame.origin
	var width := lerpf(carry.width, carry.sleeve_width, _armor)
	if carry.has("idle_width"):
		var idle: Vector2 = carry.idle_width
		width = lerpf(width, lerpf(idle.x, idle.y, _armor), _idle_weight)
	else:
		width *= 1.0 - 0.18 * _idle_weight * float(carry.compact)
	var gap := width - hand.x * side
	if gap <= 0.0:
		return
	# Preserve part of the original side-to-side motion through the stride.
	# A fixed X position makes the thumb slide along a straight line.
	# The hand can come back toward the center once it clears the ribs.
	var front := smoothstep(.19, .382, hand.z)
	var target := width - gap * (.172 + .185 * front)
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
	# Dampen the extremes of the unladen arm swing. At the rear of a
	# walk the upper tip otherwise drops below the lower one, and at the
	# front of a run the string sweeps across the sleeve. Keep the wrist
	# animation intact by moving the forearm and wood together.
	var fore := hand.origin - elbow.origin
	var pitch := atan2(fore.z, -fore.y)
	var carried := .88 + .47 * tanh((pitch - .88) / .65)
	var tilt := Basis(Vector3.RIGHT, (pitch - carried) * _weight)
	var axis := (tilt * fore).normalized()
	var across := axis.cross(Vector3.RIGHT)
	var along := (tilt * hand.basis * (carry.grip as Basis).y).slide(axis)
	if across.length_squared() < 0.001 or along.length_squared() < 0.001:
		return
	var roll := clampf(along.signed_angle_to(across, axis), -0.85, 0.85)
	_set_basis(skeleton, carry.elbow, Basis(axis, roll * _weight) * tilt * elbow.basis.orthonormalized(), 1.0)

## Clear the folded legs before the hips descend. Work from each shoulder
## so a change of posture leaves the palm on the same part of the handle.
func _seated_grip(skeleton: Skeleton3D, carry: Dictionary, weight: float, shield := false) -> void:
	var arm := Vector3i(carry.upperarm, carry.elbow, carry.hand)
	if arm[arm.min_axis_index()] < 0:
		return
	var side := -1.0 if carry.side == "r" else 1.0
	var palm := TWO_HAND.RIGHT_PALM if side < 0.0 else HUMAN_GRIP.LEFT_PALM
	var shoulder := skeleton.get_bone_global_pose(arm.x).origin
	# Set the fist just forward of the knee. Roll the palm over the hilt
	# so the blade points down and across the space in front of the boots.
	var offset := Vector3(side * .20, -.30, .484)
	var shaft := Vector3(-side * .87, -.207, .446)
	if shield:
		# Rest the lower rim beside the knee. Tall shields need a little
		# extra height at the fist to keep the far corner off the floor.
		if float(carry.rim) > .42:
			# The lower point of the kite and full corners of the tower
			# reach farther down than the clipped edges of the other rims.
			var drop := .276 if carry.visual in [108, 110] else .333
			offset = Vector3(.311, -drop, .437)
			shaft = Vector3(-.87, .405, .26)
		else:
			offset = Vector3(.233, -.366, .424)
			shaft = Vector3(-.85, .40, .29)
	elif carry.get("bow", false):
		# Across the knees with the string facing back toward the body.
		offset = Vector3(-.035, -.23, .54)
		shaft = Vector3(1.0, .05, .31)
	elif float(carry.get("tail", 0.0)) > .23:
		# Long counterweights need room behind the fist.
		offset = Vector3(side * .26, -.19, .47)
		shaft = Vector3(side * .80, .50, -.25)
	elif side > 0.0 and carry.handle in [174, 178]:
		# The two whip blades hang below the left hand after rolling
		# over the grip. Lift the tip to keep the coil off the ground.
		offset = Vector3(.208, -.221, .466)
		shaft = Vector3(-.884, .158, .44)
	elif side > 0.0 and _hands.size() == 2:
		# Cross the second blade higher, leaving both edges visible.
		offset = Vector3(.20, -.22, .477)
		shaft = Vector3(-.855, -.024, .52)
	TWO_HAND.place(skeleton, arm, shoulder, palm, shoulder + offset, shaft.normalized(), deg_to_rad(30), weight)

## A runner normally swings the left hand in front of the chest, through
## the path of the sword. Open the elbow first, then move the shoulder just
## enough to clear the ribs. The wrist and sleeve keep their relative pose.
func _carry_shield(skeleton: Skeleton3D, weight: float, seated: float) -> void:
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
	if seated < 1.0 and weight > 0.0:
		var wrist := skeleton.get_bone_global_pose(_shield.hand).origin
		var room := lerpf(0.37, 0.421, _armor)
		room = lerpf(room, lerpf(0.32, 0.359, _armor), _idle_weight)
		room -= 0.26 * maxf(room - wrist.x / fit, 0.0)
		_clear_arm(skeleton, _shield, weight, room)
		var elbow := skeleton.get_bone_global_pose(_shield.elbow)
		# The rim follows the elbow out of the cape on the back step.
		var rise := .526 * (1.0 - smoothstep(.020, .402, wrist.z / fit))
		# Let the elbow hang when standing. Lifting it as for the back
		# step holds the fist out in front of the belt throughout idle.
		rise = lerpf(rise, 0.095, _idle_weight)
		_set_basis(skeleton, _shield.elbow, Basis(Vector3.RIGHT, -rise) * elbow.basis.orthonormalized(), weight)
	# The cuts already clear the guard. Give a little with the elbow as
	# the sword rises, keeping the shield up through a quick reversal.
	if guard > 0.0 and _shield.sword_hand >= 0:
		var high := skeleton.get_bone_global_pose(_shield.sword_hand).origin.y / fit
		var drop := smoothstep(1.10, 1.54, high) * deg_to_rad(15.0) * guard
		var elbow := skeleton.get_bone_global_pose(_shield.elbow)
		var turn := Basis(Vector3.UP, float(_shield.opening) * guard) * Basis(Vector3.RIGHT, drop)
		_set_basis(skeleton, _shield.elbow, turn * elbow.basis.orthonormalized(), 1.0)
	if seated > 0.0:
		_seated_grip(skeleton, _shield, seated, true)
	var hand := skeleton.get_bone_global_pose(_shield.hand)
	var forearm := (hand.origin - skeleton.get_bone_global_pose(_shield.elbow).origin).normalized()
	# A strapped shield follows the forearm, with a little of the wrist's
	# roll. Keep the boss outside the knuckles and the crest above the grip.
	var outward := Vector3(1.0, -0.29, 0.404).lerp(Vector3(1.0, -0.32, 0.40), guard)
	outward = outward.lerp(Vector3(1.0, -0.12, 0.65), _idle_weight)
	var normal := (outward - hand.basis.x * 0.42).normalized()
	# Raise the near rim off the sleeve at the back of a running stride.
	var gap := maxf(0.616 - normal.dot(forearm), 0.0)
	var pitch := gap * smoothstep(0.0, 0.105, gap) * _armor
	normal = (normal + forearm.slide(normal) * pitch).normalized()
	var up := (Vector3.UP + forearm * 0.24).normalized()
	if seated > 0.0:
		# Turn the face up and forward as the shield comes to rest.
		var tall := float(_shield.rim) > .42
		var face := Vector3(.49, .797, .354) if tall else Vector3(.50, .733, .458)
		var crest := Vector3(-.72, .55, -.42) if tall else Vector3(-.73, .65, -.24)
		normal = normal.slerp(face.normalized(), seated)
		up = up.slerp(crest.normalized(), seated)
	_fit_shield(prop, socket, hand, normal, up, fit, influence)

## The normal walking modifier is paused while mounted. Reuse its calibrated
## weapon sockets and shield boss/strap fit without applying a standing pose.
func fit_mounted_guard(block: float, bash: float, turn: Basis) -> void:
	for carry: Dictionary in _hands:
		var prop := carry.get("prop") as Node3D
		if is_instance_valid(prop):
			if carry.has("mounted"):
				prop.transform = carry.mounted
			elif prop.has_meta(&"fighting_grip"):
				prop.transform = prop.get_meta(&"fighting_grip")
	if _shield.is_empty() or not is_instance_valid(_shield.prop):
		return
	var hand := get_skeleton().get_bone_global_pose(_shield.hand)
	var outward := Vector3(.86, -.16, .51).lerp(Vector3(.60, .05, .80), block)
	var normal := outward.lerp(Vector3(.39, -.25, .89), bash).normalized()
	var up := Vector3(-.12, 1.0, .05)
	_fit_shield(_shield.prop, _shield.socket, hand, turn * normal, turn * up, _shield.fit, 1.0)

func _fit_shield(prop: Node3D, socket: Transform3D, hand: Transform3D, normal: Vector3,
		up: Vector3, fit: float, influence: float) -> void:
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

## Let a hanging weapon settle with the forearm. Keep the original lateral
## spacing around the hips. Share the turn with the shoulder, leaving a small
## bend in the elbow even when a blade hangs well below the fist.
func _drop_forearm(skeleton: Skeleton3D, carry: Dictionary, down: Vector3, ahead: Vector3) -> void:
	var wrist := skeleton.get_bone_global_pose(carry.hand).origin
	var elbow := skeleton.get_bone_global_pose(carry.elbow)
	var arm := (wrist - elbow.origin).normalized()
	var angle := atan2(arm.dot(ahead), arm.dot(down))
	var ready := lerpf(.14, .052, _armor)
	var rest := lerpf(ready, lerpf(-.156, -.069, _armor), _relaxed)
	var compact := float(carry.compact)
	rest = lerpf(rest, lerpf(.136, .064, _relaxed), compact)
	rest = lerpf(rest, .095, float(carry.get("forward", 0.0)))
	var amount := clampf(angle - rest, 0.0, .897) * .94 * _idle_weight
	if amount <= 0.0:
		return
	var axis := ahead.cross(down).normalized()
	var shoulder := skeleton.get_bone_global_pose(carry.upperarm)
	var upper := elbow.origin - shoulder.origin
	var shoulder_pitch := atan2(upper.dot(ahead), upper.dot(down))
	var flex := maxf(0.0, angle - shoulder_pitch - .175)
	var share := amount - minf(amount * .72, flex)
	# A slouch already puts the elbow behind the hip. Allow the upper
	# arm to settle alongside the body as the forearm comes down.
	share -= clampf(share - shoulder_pitch - .105, 0.0, .38) * compact * _idle_weight
	_set_basis(skeleton, carry.upperarm, Basis(axis, share) * shoulder.basis.orthonormalized(), 1.0)
	_set_basis(skeleton, carry.elbow, Basis(axis, amount) * elbow.basis.orthonormalized(), 1.0)


## Once the blade direction is fixed, roll around it to align the
## wrist with the forearm. This leaves the tip and pommel in place.
func _follow_arm(skeleton: Skeleton3D, carry: Dictionary, grip: Basis, axis: Vector3) -> Basis:
	var wrist := skeleton.get_bone_global_pose(carry.hand).origin
	var elbow := skeleton.get_bone_global_pose(carry.elbow).origin
	var arm := (wrist - elbow).normalized()
	var projected := arm.slide(axis)
	if projected.length_squared() < .01:
		return grip
	var along := grip.y.slide(axis).normalized()
	var roll := along.signed_angle_to(projected.normalized(), axis)
	return Basis(axis, clampf(roll, -.54, .54) * .95) * grip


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
		if carry.has("width"):
			_drop_forearm(skeleton, carry, down, to_skeleton * Vector3.FORWARD)
		var hand := skeleton.get_bone_global_pose(carry.hand)
		var basis := hand.basis.orthonormalized()
		var length := (basis * (carry.grip as Basis) * Vector3.UP).normalized()
		var outward := 0.10 if carry.side == "r" else -0.10
		if carry.has("width"):
			outward *= 1.9 * float(carry.compact)
		var level := (to_skeleton * Vector3(outward, 0.0, -1.0)).normalized()
		var low_angle := 0.0
		var high_angle := deg_to_rad(LOWERED_DEGREES)
		if carry.has("width"):
			# A short hilt can hang low without levering the butt into
			# the elbow. A long haft rests closer to level.
			var short := lerpf(19.5 - 2.5 * float(carry.compact), 39.5, _relaxed)
			var tilt := lerpf(short, 17.0, smoothstep(.16, .28, carry.tail))
			tilt = lerpf(tilt, 8.0, float(carry.get("forward", 0.0)))
			high_angle = deg_to_rad(lerpf(tilt, minf(tilt, carry.sleeve_angle), _armor))
		var angle := high_angle
		# Predict the lowest point after the turn about the wrist. A length
		# measured from the hilt misses broad spearheads and mauls.
		for attempt: int in 9:
			var wanted := level * cos(angle) + down * sin(angle)
			var wanted_basis := Basis(Quaternion(length, wanted)) * basis
			if carry.has("width"):
				wanted_basis = _follow_arm(skeleton, carry, wanted_basis, wanted)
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
		var turned := Basis(Quaternion(length, wanted)) * basis
		if carry.has("width"):
			turned = _follow_arm(skeleton, carry, turned, wanted)
			if _weight > 0.0:
				carry["resting"] = turned
				continue
		_set_basis(skeleton, carry.hand, turned, _idle_weight)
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
