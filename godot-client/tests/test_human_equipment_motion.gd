extends SceneTree
## Exercise the player, skeleton modifiers, attachments and live string together
## without a render loop. Run with --headless --script res://tests/test_human_equipment_motion.gd.

const Fit := preload("res://src/actors/human_cape_fit.gd")

var checks := 0
var failures := 0

func _init() -> void:
	run.call_deferred()

func expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures <= 12:
			push_error(message)

func run() -> void:
	var models: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json")).models
	var equipment: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/equipment.json"))
	var animations: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/animations/luminous.json"))
	for sex: String in ["male", "female"]:
		var actor := ReplicatedActor3D.new()
		actor.apply_render_quality(ActorRenderQuality.Quality.MEDIUM, true)
		root.add_child(actor)
		var errors := actor.configure({"actor_id": 901, "kind": 1, "x": 0, "y": 0, "rotation": 0,
			"appearance": {}, "equipment_visuals": {}}, CoordinateAdapter.new({"walkingHeight": 0.0}),
			models["luminous_" + sex], animations, equipment)
		expect(errors.is_empty(), "Human " + sex + " configures")
		actor.set_physics_process(false)
		actor.set_process(false)
		actor.animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		actor.rotation.y = 1.35
		_check_low_strikes(actor, models.stoat)
		_check_guard(actor)
		_check_interrupted_cut(actor)
		_check_paired_blades(actor)
		_check_travel(actor)
		_check_idle_tools(actor)
		_check_ground_gear(actor)
		_check_two_hands(actor)
		for visual: int in [164, 165, 170, 183, 188]:
			_check_archery(actor, visual)
		for visual: int in [139, 166, 167, 168, 185]:
			_check_stock(actor, visual)
		actor.apply_equipment_visuals({})
		expect(not actor._weapon_carry.active and (actor.combat_presentation.bow == null or not actor.combat_presentation.bow.visible),
			"unequip stops the modifier and hides the bow immediately")
		actor.free()
		await process_frame
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	print("Human equipment motion: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))

func _apply(actor: ReplicatedActor3D, delta: float) -> void:
	actor._advance_facing_offset(delta)
	actor._weapon_carry.call("_process_modification_with_delta", delta)
	actor.combat_presentation.update_pose()

## A shoulder adjustment and shared forearm roll are part of the weapon
## carry. A shield on the opposite arm must leave that correction intact.
func _solo_arm(actor: ReplicatedActor3D) -> Dictionary:
	var tracks := {}
	var sk := actor.get_skeleton()
	var player := actor.animation_player
	actor.apply_equipment_visuals({0: 114})
	for action: StringName in [&"idle", &"walk", &"run"]:
		actor.play_action(action, true)
		player.advance(0.0)
		tracks[action] = []
		for i: int in 64:
			player.seek(player.current_animation_length * i / 64.0, true)
			_apply(actor, 1.0)
			tracks[action].append(sk.get_bone_pose(sk.find_bone("lowerarm_r")))
	return tracks

func _check_loop(shield: Node3D, strap: MeshInstance3D, depth: float) -> void:
	var loop := shield.transform * strap.transform
	var along := loop.basis.x
	var palm := preload("res://src/actors/human_grip.gd").LEFT_PALM
	expect(strap.visible and loop.origin.distance_to(palm) < 0.0001, "strap runs through the fitted palm")
	expect(along.distance_to(Vector3.BACK) < 0.001, "strap lies across the fingers")
	expect(loop.basis.is_conformal(), "shield grip stays round as the wrist turns")
	var seat := strap.transform * Vector3(strap.get_blend_shape_value(0) * 0.15,
		0.1 + strap.get_blend_shape_value(1) * 0.15, 0.0)
	expect(seat.distance_to(Vector3(0, 0, depth + 0.0015)) < 0.0001, "strap stays seated in the shield boss")

func _check_guard(actor: ReplicatedActor3D) -> void:
	var solo := _solo_arm(actor)
	actor.apply_equipment_visuals({0: 114, 1: 106})
	var sk := actor.get_skeleton()
	var player := actor.animation_player
	var hand := sk.find_bone("hand_l")
	var other := sk.find_bone("hand_r")
	var shield := actor._equipment_nodes[1][0].get_child(0) as Node3D
	var sword := actor._equipment_nodes[0][0].get_child(0) as Node3D
	var state: Dictionary = actor._weapon_carry.get("_shield")
	var original: Transform3D = state.socket
	var strap := shield.get_node("Shield_GeneratedGrip") as MeshInstance3D
	for action: StringName in [&"idle", &"walk", &"run", &"combat_idle", &"attack_primary", &"attack_secondary",
			&"attack_flurry", &"attack_flurry_secondary"]:
		actor.play_action(action, true)
		player.advance(0.0)
		if action in [&"attack_flurry", &"attack_flurry_secondary"]:
			expect(player.get_animation(player.assigned_animation).has_meta(&"human_guarded_flurry"),
				"shield follows its compatible combination")
		var duration := player.current_animation_length
		for i: int in 64:
			player.seek(duration * i / 64.0, true)
			var wrist := sk.get_bone_pose(hand)
			var elbow: Transform3D = solo[action][i] if solo.has(action) else sk.get_bone_pose(sk.find_bone("lowerarm_r"))
			_apply(actor, 1.0)
			expect(sk.get_bone_pose(hand).is_equal_approx(wrist), "shield keeps the wrist in its cuff")
			expect(sk.get_bone_pose(sk.find_bone("lowerarm_r")).is_equal_approx(elbow),
				"shield does not modify the sword swing in %s at %d" % [action, i])
			_check_loop(shield, strap, state.back)
			var guard := sk.get_bone_global_pose(hand) * shield.transform
			var blade := sk.get_bone_global_pose(other) * sword.transform
			expect(guard.basis.y.normalized().dot(Vector3.UP) > 0.90, "crest stays above the boss")
			expect(blade.origin.distance_to(sk.get_bone_global_pose(other) * Vector3(-.032, .081, 0)) < .001,
				"hilt stays in the right palm")
			# The 106 shield fits inside a 249.1 mm sphere. Test the whole
			# longitudinal axis of the 114 sword in the shield's frame.
			var relative := guard.affine_inverse() * blade
			var closest := Geometry3D.get_closest_point_to_segment(Vector3.ZERO,
				relative * Vector3(0, -.14, 0), relative * Vector3(0, .791, 0))
			expect(closest.length() > .25, "blade clears the shield in %s at %d" % [action, i])
	actor.play_action(&"emote_greet", true)
	player.advance(.1)
	var animated := sk.get_bone_pose(sk.find_bone("index_02_l"))
	_apply(actor, 1.0)
	expect(shield.transform.is_equal_approx(original), "non-guard actions restore the authored socket")
	expect(animated.is_equal_approx(sk.get_bone_pose(sk.find_bone("index_02_l"))),
		"the emote owns the fingers again")
	for loadout: Dictionary in [{0: 114}, {1: 160}, {}]:
		actor.apply_equipment_visuals(loadout)
		var combos := HumanAttackLibrary.flurry_clips(loadout.has(0), loadout.has(1))
		expect(actor.resolver.clip_for_action(&"attack_flurry") == combos[0] and
			actor.resolver.clip_for_action(&"attack_flurry_secondary") == combos[1],
			"single weapons use the equipped hand and empty hands recover the original combinations")

## Playing a faster stride must not speed up the outgoing swing. Measure
## the shield over the first six frames, including the mixer's zero frame.
func _check_interrupted_cut(actor: ReplicatedActor3D) -> void:
	actor.apply_equipment_visuals({0: 114, 1: 106})
	var sk := actor.get_skeleton()
	var player := actor.animation_player
	var wrist := sk.find_bone("hand_l")
	var prop := actor._equipment_nodes[1][0].get_child(0) as Node3D
	for action: StringName in [&"attack_primary", &"attack_secondary", &"attack_flurry", &"attack_flurry_secondary"]:
		for phase: float in [0.05, 0.10, 0.35, 0.6]:
			actor.play_action(action, true)
			var clip := player.assigned_animation
			player.stop(true)
			player.play(clip, 0.0)
			player.advance(0.0)
			player.seek(player.current_animation_length * phase, true)
			_apply(actor, 1.0)
			var previous := (sk.get_bone_global_pose(wrist) * prop.transform).origin
			var rate := player.get_playing_speed()
			actor.play_action(&"walk")
			expect(player.speed_scale > rate, "first step is faster than the interrupted swing")
			for tick: int in 6:
				player.advance(1.0 / 120.0)
				_apply(actor, 1.0 / 120.0)
				var center := (sk.get_bone_global_pose(wrist) * prop.transform).origin
				expect(previous.distance_to(center) < 0.11, "shield jumps in %s at %.2f step %d" % [action, phase, tick])
				previous = center

func _check_paired_blades(actor: ReplicatedActor3D) -> void:
	actor.apply_equipment_visuals({0: 114, 1: 160})
	var hands := {&"attack_primary": "r", &"attack_secondary": "l", &"attack_flurry": "l", &"attack_flurry_secondary": "r"}
	for action: StringName in [&"idle", &"walk", &"run", &"combat_idle", &"attack_primary", &"attack_secondary",
			&"attack_flurry", &"attack_flurry_secondary"]:
		actor.play_action(action, true)
		if hands.has(action):
			var selected := actor.animation_player.assigned_animation
			expect(actor.animation_player.get_animation(selected).get_meta(&"attack_hand") == hands[action],
				"dual blades alternate the leading hand")
		actor.animation_player.advance(.4)
		_apply(actor, 1.0)
		for slot: int in [0, 1]:
			var prop := actor._equipment_nodes[slot][0].get_child(0) as Node3D
			var center := Vector3(-.032 if slot == 0 else .032, .081, 0)
			expect(prop.position.distance_to(center) < .001, "both hilts stay in the palms")
			expect(prop.basis.y.normalized().dot(Vector3.BACK) > .9999,
				"both hilts run straight across the four fingers")

## Sample the full stride on both sides of a fitted shirt and a cuirass.
## A high running elbow used to twist the wrist down, especially at the
## outer turn. Check the final hand against the actual posed sleeve.
func _check_travel(actor: ReplicatedActor3D) -> void:
	var sk := actor.get_skeleton()
	var player := actor.animation_player
	for gear: Dictionary in [{0: 114, 1: 160}, {0: 114, 1: 160, 2: 5, 5: 184}]:
		actor.apply_equipment_visuals(gear)
		for action: StringName in [&"idle", &"walk", &"run"]:
			actor.play_action(action, true)
			player.advance(0.0)
			for i: int in 64:
				player.seek(player.current_animation_length * i / 64.0, true)
				_apply(actor, 1.0)
				for side: String in ["r", "l"]:
					var shoulder := sk.get_bone_global_pose(sk.find_bone("upperarm_" + side)).origin
					var elbow := sk.get_bone_global_pose(sk.find_bone("lowerarm_" + side)).origin
					var wrist := sk.get_bone_global_pose(sk.find_bone("hand_" + side))
					var direction := wrist.origin - elbow
					var label := "%s %s %d " % [action, side, i]
					expect(wrist.basis.y.angle_to(direction) < deg_to_rad(30.0),
						label + "wrist follows the forearm inside its cuff")
					expect((elbow - shoulder).angle_to(direction) > deg_to_rad(8.0),
						label + "elbow keeps a small bend")
					var palm := wrist.basis.x.normalized() * (1.0 if side == "l" else -1.0)
					expect(palm.y > -0.5, label + "palm stays turned toward the body")
					if action == &"idle":
						expect(wrist.origin.z > -0.11, label + "hilt rests beside the hip")

func _check_idle_tools(actor: ReplicatedActor3D) -> void:
	var sk := actor.get_skeleton()
	var player := actor.animation_player
	for gear: Dictionary in [{0: 194}, {0: 194, 1: 170, 5: 202}, {0: 124, 1: 240}, {0: 125, 1: 172}]:
		actor.apply_equipment_visuals(gear)
		actor.play_action(&"idle", true)
		player.advance(0.0)
		for i: int in 24:
			player.seek(player.current_animation_length * i / 24.0, true)
			_apply(actor, 1.0)
			for entry: Dictionary in actor._weapon_carry.get("_hands"):
				var wrist := sk.get_bone_global_pose(entry.hand)
				var shoulder := sk.get_bone_global_pose(entry.upperarm).origin
				var elbow := sk.get_bone_global_pose(entry.elbow).origin
				var forearm := wrist.origin - elbow
				var gap := absf(wrist.origin.x) - absf(shoulder.x)
				var shaft := actor.global_basis.inverse() * sk.global_basis * wrist.basis * (entry.grip as Basis) * Vector3.UP
				var label := "idle %s %s %d " % [entry.handle, entry.side, i]
				expect(gap > .045 and gap < .17, label + "hand beside hip, gap %.3f" % gap)
				expect(shaft.normalized().dot(Vector3.FORWARD) > .98 and shaft.y < 0.0,
					label + "tool points forward and slightly down")
				expect(wrist.basis.y.angle_to(forearm) < deg_to_rad(30.0),
					label + "wrist stays aligned with the cuff")
				var bend := rad_to_deg((elbow - shoulder).angle_to(forearm))
				expect(bend > 8.0 and bend < 25.0, label + "soft elbow bend %.1f" % bend)

func _check_low_strikes(actor: ReplicatedActor3D, model: Dictionary) -> void:
	var target := ReplicatedActor3D.new()
	root.add_child(target)
	var mapping: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(model.animationMap))
	var errors := target.configure({"actor_id": 902, "kind": 5, "name": "Stoat",
		"x": 0, "y": 1, "rotation": 0, "health": 15, "max_health": 15},
		CoordinateAdapter.new({"walkingHeight": 0.0}), model, mapping)
	expect(errors.is_empty(), "live stoat loads")
	target.set_physics_process(false)
	actor.set_melee_opponent(target)
	var player := actor.animation_player
	var rig := actor.get_skeleton()
	var boot := rig.find_bone("foot_l")
	var plant := rig.find_bone("foot_r")
	var ball := rig.find_bone("ball_l")
	var hip := rig.find_bone("thigh_l")
	var knee := rig.find_bone("calf_l")
	var upper := rig.get_bone_rest(knee).origin.length()
	var lower := rig.get_bone_rest(boot).origin.length()
	for kick: bool in [true, false]:
		var action := &"attack_primary" if kick else &"attack_secondary"
		var hand := rig.find_bone("hand_l" if kick else "hand_r")
		var arm := rig.find_bone("upperarm_l" if kick else "upperarm_r")
		actor.play_action(action, true)
		player.advance(.22)
		player.advance(.10)
		actor._advance_facing_offset(1.0)
		target.global_position = rig.to_global(Vector3(0, 0, 1.0))
		var time := player.current_animation_length * (.52 if kick else .42)
		player.seek(time, true)
		var raised := rig.get_bone_global_pose(hand)
		var standing := rig.get_bone_global_pose(plant).origin
		var top := Vector3.ZERO
		var contact := Vector3.ZERO
		for n in 101:
			player.seek(player.current_animation_length * n / 100.0, true)
			actor._low_strike.call("_process_modification_with_delta", 1.0 / 60.0)
			var ankle := rig.get_bone_global_pose(boot).origin
			var shin := rig.get_bone_global_pose(knee).origin
			var thigh := rig.get_bone_global_pose(hip).origin
			var toe := rig.get_bone_global_pose(ball).origin
			var fixed := rig.get_bone_global_pose(plant).origin
			expect(fixed.distance_to(standing) < .04 and absf(fixed.y - .099) < .012,
				"supporting boot stays planted through " + str(action))
			expect(absf(thigh.distance_to(shin) - upper) < .0001 and absf(shin.distance_to(ankle) - lower) < .0001,
				"height targeting preserves leg lengths")
			expect(toe.y > .006 and ankle.y > .096, "striking foot clears its floor")
			if n == (37 if kick else 30):
				top = ankle
			if n == (52 if kick else 42):
				contact = ankle
				expect(toe.y > .15 and toe.y < target.head_height() and toe.z > .9 and absf(toe.x) < .08,
					"%s reaches the stoat's visible height: %s" % [action, toe])
				var fist := rig.get_bone_global_pose(hand).origin
				expect(fist.y > .92 and fist.distance_to(rig.get_bone_global_pose(arm).origin) < .42,
					"the arm stays bent in guard as the body moves forward")
				if kick:
					expect(ankle.z - top.z > .55 and toe.y < ankle.y - .10,
						"lead attack snaps out with the instep")
				else:
					expect(top.y - ankle.y > .32 and absf(ankle.z - top.z) < .22 and toe.y > ankle.y - .08,
						"second attack lands heel first from a high knee")
		target.global_position = rig.to_global(Vector3(0, 0, sqrt(2.0)))
		for n in 101:
			player.seek(player.current_animation_length * n / 100.0, true)
			actor._low_strike.call("_process_modification_with_delta", 1.0 / 60.0)
			var fixed := rig.get_bone_global_pose(plant).origin
			var toe := rig.get_bone_global_pose(ball).origin
			expect(fixed.distance_to(standing) < .04 and absf(fixed.y - .099) < .012,
				"support boot stays planted on a diagonal lunge")
			expect(toe.y > .006, "foot stays clear through the wider swing")
			if n == (52 if kick else 42):
				expect(toe.y > .15 and toe.y < target.head_height() and toe.z > (1.17 if kick else 1.26),
					"%s reaches the near side of a diagonal stoat: %s" % [action, toe])
		target.global_position = rig.to_global(Vector3(0, .17, 1.0))
		player.seek(time, true)
		actor._low_strike.call("_process_modification_with_delta", 1.0)
		expect(rig.get_bone_global_pose(boot).origin.y > contact.y + .12, "strike tracks the terrain step")
		target.set_server_scale(15.0)
		player.seek(time, true)
		actor._low_strike.call("_process_modification_with_delta", 1.0)
		expect(rig.get_bone_global_pose(hand).is_equal_approx(raised), "tall opponent keeps the full jab")
		target.set_server_scale(1.0)
	actor.set_melee_opponent(null)
	actor._low_strike.call("_process_modification_with_delta", 1.0)
	expect(not actor._low_strike.active, "no lingering leg modifier after combat")
	target.free()


func _check_free_hand(rig: Skeleton3D, side: String, padded: bool) -> void:
	var sign := 1. if side == "l" else -1.
	var wrist := rig.get_bone_global_pose(rig.find_bone("hand_" + side))
	var knee := rig.get_bone_global_pose(rig.find_bone("calf_" + side)).origin
	var tip := rig.get_bone_global_pose(rig.find_bone("middle_03_" + side)).origin
	var fore := wrist.origin - rig.get_bone_global_pose(rig.find_bone("lowerarm_" + side)).origin
	var rest := wrist.origin - knee
	expect(absf(rest.x) < .04 and absf(rest.z) < .04 and rest.y > .07 and rest.y < .11,
		"wrist stays over the matching knee throughout seated breathing")
	expect((rest.y > .09) == padded, "the hand clears the higher surface of leg armour")
	expect(wrist.basis.x.y * sign < -.75 and tip.y < knee.y + .02 and tip.z > knee.z + .08,
		"free palm faces down with relaxed fingers over the knee")
	expect(fore.angle_to(wrist.basis.y) < deg_to_rad(38), "resting wrist flexes naturally")

# A tilted shield corner and a curved whip tip can both be much lower than
# the grip. Use mesh vertices so empty corners of a rotated box do not count.
func _held_vertices(prop: Node3D) -> PackedVector3Array:
	var points := PackedVector3Array()
	for item: MeshInstance3D in prop.find_children("*", "MeshInstance3D", true, false):
		if item.mesh == null or item.name == &"Shield_GeneratedGrip":
			continue
		var local := prop.global_transform.affine_inverse() * item.global_transform
		for surface in item.mesh.get_surface_count():
			points.append_array(local * (item.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX] as PackedVector3Array))
	return points

## Sample the actual character library and sockets. The original sitting
## pose held equipment in open, upturned palms and put bows through the legs.
func _check_ground_gear(actor: ReplicatedActor3D) -> void:
	var rig := actor.get_skeleton()
	var player := actor.animation_player
	var left := rig.find_bone("hand_l")
	var right := rig.find_bone("hand_r")
	var elbow := rig.find_bone("lowerarm_l")
	for kit: Dictionary in [{}, {4:191}, {0:115, 1:116}, {0:114, 1:106}, {1:110}, {0:118, 1:108},
			{0:194}, {0:194, 4:185}, {0:124, 1:240}, {1:220}, {0:114, 1:224}, {0:164}, {0:134}]:
		var vertices := {}
		actor.apply_equipment_visuals(kit)
		actor.play_action(&"idle", true)
		player.advance(0.0)
		_apply(actor, 1.0)
		for action: StringName in [&"sit", &"seated_idle", &"stand"]:
			actor.play_action(action, true)
			player.advance(0.0)
			for tick in 11:
				player.seek(player.current_animation_length * tick / 10.01, true)
				_apply(actor, 1.0)
				var l := rig.get_bone_global_pose(left)
				var r := rig.get_bone_global_pose(right)
				var palm := l * Vector3(.032, .081, 0.0)
				var seated := actor.ground_sit_phase() >= .83
				if action == &"seated_idle" and kit.get(0) != 134:
					if not kit.has(0) or kit.get(0) == 164:
						_check_free_hand(rig, "r", kit.has(4))
					if not kit.has(1) and kit.get(0) != 164:
						_check_free_hand(rig, "l", kit.has(4))
				if kit.get(0) == 164:
					var bow := actor.combat_presentation.bow
					var t := rig.global_transform.affine_inverse() * bow.global_transform
					var fore := l.origin - rig.get_bone_global_pose(elbow).origin
					expect(fore.angle_to(l.basis.y) < deg_to_rad(34), "natural wrist during bow sit")
					expect(t.origin.distance_to(palm) < .001, "bow stays in the left palm")
					if seated:
						expect(t.basis.y.normalized().x > .85 and t.basis.z.z < 0,
							"bow lies across the knees with string toward the body")
				elif kit.get(0) == 134:
					var shaft := r.basis.z.normalized()
					var grip := r * Vector3(-.032, .081, 0.0)
					expect(palm.distance_to(grip - shaft * .283) < .001, "both hands keep the polearm")
				else:
					for part: int in kit:
						if part == 4:
							continue
						var attachment := actor._equipment_nodes[part][0] as BoneAttachment3D
						var prop := attachment.get_child(0) as Node3D
						var hand := r if part == 0 else l
						var held := hand * prop.transform
						if not vertices.has(part):
							vertices[part] = _held_vertices(prop)
						var low := INF
						for point: Vector3 in held * (vertices[part] as PackedVector3Array):
							low = minf(low, point.y)
						expect(low > 0.0 and low < INF, "held equipment stays above the floor %s %s" % [kit, action])
						if part == 1 and kit[part] < 160:
							expect(held.origin.distance_to(palm) < .19, "shield stays on strap")
							if seated:
								var face := held.basis.z.normalized()
								expect(held.origin.y < .45 and held.origin.x > .44 and face.y > .65 and face.z > .30,
									"shield rests low and faces up and forward beside the knee")
								expect(absf(face.dot(l.basis.z.normalized())) < .03, "grip lies across the shield back")
						else:
							var grip := hand * Vector3(-.032 if part == 0 else .032, .081, 0.0)
							var along := held.basis.y.normalized()
							expect((grip - held.origin).cross(along).length() < .001, "tool in palm")
							if seated:
								expect(absf(grip.x) > .33 and grip.y < .40 and grip.x * along.x < -.25 and along.z > .35,
									"weapon points across the folded legs from the outside knee")
								if part == 0:
									expect(grip.y < .33 and along.y < -.10, "main blade slopes down in front of the boots")
	actor.play_action(&"idle", true)


## Use the actual palm positions and the prop axis, including the
## quarterstaff's offset socket. Neither hand should slide during a blend.
func _check_two_hands(actor: ReplicatedActor3D) -> void:
	var sk := actor.get_skeleton()
	var player := actor.animation_player
	var r := sk.find_bone("hand_r")
	var l := sk.find_bone("hand_l")
	var poses := preload("res://src/actors/human_two_hand_pose.gd")
	expect(poses.SUPPORT.size() == 38, "every two-handed melee weapon has a path")
	for id: int in [132, 134, 145, 158]:
		var pose := poses.new(sk, id, actor._model_config.get("bodyTemplate", "") == "luminous_male")
		var path: Dictionary = poses.SUPPORT[id][0]
		var contact: Array = path.stroke[2 if id in [132, 145] else 1][1]
		for reverse: bool in [false, true]:
			var action := &"attack_secondary" if reverse else &"attack_primary"
			pose._sample(action, .236 / HumanAttackLibrary.DURATION)
			var start: float = pose._angles.x
			pose._sample(action, HumanAttackLibrary.CONTACT / HumanAttackLibrary.DURATION)
			expect(pose._position.is_equal_approx(contact[0]) and pose._angles.is_equal_approx(contact[1]),
				"two-hand contact stays at the hit marker")
			pose._sample(action, .468 / HumanAttackLibrary.DURATION)
			expect(absf(pose._angles.x - start) > (160.0 if id in [132, 145] else 59.0),
				"two-handed stroke drives through in under a quarter second")
	for item: int in poses.SUPPORT:
		actor.apply_equipment_visuals({0: item, 5: 245})
		var prop := actor._equipment_nodes[0][0].get_child(0) as Node3D
		var gap: float = poses.SUPPORT[item][0].gap
		for action: StringName in [&"idle", &"walk", &"run", &"combat_idle", &"attack_primary",
				&"attack_secondary", &"attack_flurry", &"attack_flurry_secondary"]:
			actor.play_action(action, true)
			player.advance(0.0)
			for n: int in 20:
				player.seek(player.current_animation_length * n / 20.0, true)
				_apply(actor, 1.0)
				var right := sk.get_bone_global_pose(r)
				var left := sk.get_bone_global_pose(l)
				var grip := right * Vector3(-.032, .081, 0.0)
				var haft := right * prop.transform
				var along := haft.basis.y.normalized()
				expect((grip - haft.origin).cross(along).length() < .0001, "right palm on %d" % item)
				expect((left * Vector3(.032, .081, 0.0)).distance_to(grip - gap * along) < .0002,
					"rear grip on %d in %s frame %d" % [item, action, n])
				expect(left.basis.z.normalized().dot(along) > .9999, "rear fingers wrap across the shaft")
	# Interrupt a swing and then change the armor while moving. The support
	# point should follow the same side of the pommel at every frame rate.
	for item: int in [134, 148, 179, 192]:
		var gap: float = poses.SUPPORT[item][0].gap
		for hz: int in [30, 60, 120]:
			actor.apply_equipment_visuals({0: item})
			actor.play_action(&"idle", true)
			player.advance(0.0)
			_apply(actor, 1.0)
			actor.play_action(&"attack_primary", true)
			# Advance through the incoming blend. One long advance would
			# leave the shoulders on the first frame of the outgoing clip.
			for tick: int in roundi(.47 * hz):
				player.advance(1.0 / hz)
				_apply(actor, 1.0 / hz)
			var before := sk.get_bone_global_pose(r).origin
			for next: StringName in [&"run", &"attack_secondary", &"attack_flurry", &"idle"]:
				actor.play_action(next)
				for frame: int in ceili(.22 * hz):
					if frame == 2 and next == &"run":
						actor.apply_equipment_visuals({0: item, 2: 5, 5: 195})
					player.advance(1.0 / hz)
					_apply(actor, 1.0 / hz)
					var right := sk.get_bone_global_pose(r)
					var palm := sk.get_bone_global_pose(l) * Vector3(.032, .081, 0.0)
					expect(palm.distance_to(right * Vector3(-.032, .081, -gap)) < .0002,
						"%d retains both grips into %s at %d Hz" % [item, next, hz])
					var speed := before.distance_to(right.origin) * hz
					expect(speed < 9.5, "wrist speed %.2f in %s at %d Hz frame %d for %d" % [speed, next, hz, frame, item])
					before = right.origin
	actor.apply_equipment_visuals({0: 134, 1: 106})
	expect(actor._weapon_carry.get("_two_hand") == null, "shield keeps the left hand")
	actor.apply_equipment_visuals({0: 134, 1: 160})
	expect(actor._weapon_carry.get("_two_hand") == null, "offhand blade keeps the left hand")

func _check_stock(actor: ReplicatedActor3D, visual: int) -> void:
	var profiles := preload("res://src/actors/human_bolt_pose.gd")
	var profile: Array = profiles.STOCKS[visual]
	actor.apply_equipment_visuals({0: visual, 2: 5})
	var player := actor.animation_player
	var rig := actor.get_skeleton()
	var prop := actor._equipment_nodes[0][0].get_child(0) as Node3D
	var right := rig.find_bone("hand_r")
	var left := rig.find_bone("hand_l")
	var angle: Vector2 = profile[0] * (PI / 180.0)
	var radial := Vector3(cos(angle.x), 0, sin(angle.x))
	var axis := Vector3.UP * cos(angle.y) + radial * sin(angle.y)
	var up := radial * cos(angle.y) - Vector3.UP * sin(angle.y)
	var step := 1.0 / 60.0
	expect(actor.preview_attack_action() == &"ranged_draw", "try %d as a ranged weapon" % visual)
	var spring := prop.get_child(0) as MeshInstance3D
	var crossbow := visual in [139, 166, 167]
	var fired := false
	var cocking := false
	var max_lift := Vector3.ZERO
	expect(spring != null and spring.get_blend_shape_count() == (2 if crossbow else 0),
		"crossbows have loaded and unloaded limb poses")
	var previous := Vector3.ZERO
	for part: Array in [[&"idle", 24], [&"run", 36], [&"walk", 23], [&"combat_idle", 21],
			[&"ranged_draw", 32], [&"ranged_hold", 29], [&"ranged_attack", 14], [&"run", 24],
			[&"ranged_draw", 3], [&"ranged_attack", 24], [&"idle", 16]]:
		actor.play_action(part[0], part[0] == &"ranged_attack")
		if part[0] == &"ranged_attack":
			expect(actor.action_crossfade_seconds > 0.0, "a fired bolt keeps the outgoing pose")
		for frame: int in part[1]:
			if part[0] == &"ranged_hold" and frame == 9:
				actor.apply_equipment_visuals({0: visual, 2: 5, 5: 218})
			player.advance(step)
			_apply(actor, step)
			var wrist := rig.get_bone_global_pose(right)
			var cape := actor._equipment_nodes[2][0] as MeshInstance3D
			expect(cape.get_blend_shape_count() == Fit.CORRECTIONS.size() and
				is_equal_approx(Fit.stock_amount(cape), 1.0) and is_zero_approx(Fit.bow_amount(cape) +
					cape.get_blend_shape_value(1) + cape.get_blend_shape_value(2)),
				"stock clears the cape throughout %s" % part[0])
			var lift := Vector3(cape.get_blend_shape_value(4), cape.get_blend_shape_value(5),
				cape.get_blend_shape_value(6))
			max_lift = max_lift.max(lift)
			expect(lift[lift.min_axis_index()] >= 0.0 and lift.x + lift.y + lift.z <= 1.00001,
				"the cape moves with each elbow and their sweep across the chest")
			if crossbow and spring.get_blend_shape_count() == 2:
				var empty := spring.get_blend_shape_value(0)
				var loose := spring.get_blend_shape_value(1)
				var spent := empty + loose
				expect(empty >= 0.0 and loose >= 0.0 and spent <= 1.00001, "one bolt at a time")
				if actor.current_action == &"ranged_attack":
					var phase := player.current_animation_position / player.current_animation_length
					if phase < .83:
						expect(is_equal_approx(spent, 1.0), "no loaded bolt during recoil")
					if phase >= .1 and phase <= .36:
						fired = fired or is_equal_approx(loose, 1.0)
					if phase > .56 and phase < .86:
						cocking = cocking or empty > .25
				else:
					expect(is_zero_approx(spent), "new shot or interruption resets the stock")
			var model := wrist * prop.transform
			var forward := (model.basis * axis).normalized()
			var top := (model.basis * up).normalized()
			var line := Basis(top.cross(forward), top, forward)
			var size := model.basis.get_scale().y / profiles.SCALE
			var stock := Transform3D(line.scaled(Vector3.ONE * size), model.origin)
			var tip := rig.global_transform * (stock * (profile[1] as Vector3))
			expect((stock * (profile[2][0] as Vector3)).distance_to(wrist.origin) < .0002,
				"trigger hand around %d" % visual)
			expect((stock * (profile[3][0] as Vector3)).distance_to(rig.get_bone_global_pose(left).origin) < .0002,
				"support hand stays on %d during %s" % [visual, part[0]])
			expect(prop.is_visible_in_tree() and (actor.combat_presentation.bow == null or not actor.combat_presentation.bow.visible),
				"only the equipped stock is visible")
			expect(actor.ranged_release_origin().distance_to(tip) < .0002,
				"release follows this frame's barrel or bolt")
			if part[0] == &"ranged_hold" and frame > 12:
				expect((rig.global_basis * forward).normalized().dot(-actor.global_basis.z.normalized()) > .999,
					"rail or barrel aimed at the target")
			if previous != Vector3.ZERO and part[0] != &"idle":
				expect(previous.distance_to(tip) < .18, "smooth transition for %d in %s" % [visual, part[0]])
			previous = tip
	if crossbow:
		expect(fired and cocking, "limbs run forward and recock for %d" % visual)
	expect(max_lift.x > .7 and max_lift.y > .5 and max_lift.z > .65,
		"both individual sleeves and the lift between them move for %d" % visual)
	var length := actor.ranged_bolt_length()
	expect(length > .18 and length < .60, "shorter projectile for %d" % visual)
	actor.apply_equipment_visuals({0: visual, 1: 106, 2: 5})
	var drape := actor._equipment_nodes[2][0] as MeshInstance3D
	expect(is_zero_approx(Fit.stock_amount(drape)) and is_equal_approx(drape.get_blend_shape_value(2), 1.0),
		"freeing the support arm immediately settles the cape")
	expect(not actor._holds_bolt_weapon(), "a shield occupies the support arm")
	actor.apply_equipment_visuals({})
	expect(not actor._holds_bolt_weapon() and is_zero_approx(actor.ranged_bolt_length())
		and actor.preview_attack_action() == &"attack_primary",
		"remove stock and clear the preview")

func _check_archery(actor: ReplicatedActor3D, visual: int) -> void:
	actor.apply_equipment_visuals({0: visual})
	var player := actor.animation_player
	var bow := actor.combat_presentation.bow
	var sk := actor.get_skeleton()
	var left := sk.find_bone("hand_l")
	var right := sk.find_bone("hand_r")
	var head := sk.find_bone("Head")
	var shoulder := sk.find_bone("upperarm_l")
	var elbow := sk.find_bone("lowerarm_l")
	var rest := bow.bow.find_child("RestString", true, false) as Node3D
	var limbs := bow.get("_limbs") as MeshInstance3D
	expect(rest == null if visual == 170 else rest != null and not rest.visible,
		"only the live string is visible")
	expect(limbs != null and limbs.get_blend_shape_count() == 3, "three rigged limb shapes")
	var grip_x := -.0203 if visual == 164 else (-.0315 if visual == 165 else 0.0)
	# Compare actual live-string positions at the widest parts of each swing.
	for stride: StringName in [&"walk", &"run"]:
		actor.play_action(stride, true)
		player.advance(0.0)
		for frame in 32:
			player.seek(player.current_animation_length * frame / 32.0, true)
			var wrist := sk.get_bone_pose(left)
			_apply(actor, .35)
			var back := (sk.global_basis.inverse() * bow.global_basis.z).normalized()
			expect(back.x < -.35 and back.z < -.025, "%s string stays inboard and behind the grip at %d" % [stride, frame])
			var axis := bow.global_basis.y.normalized()
			var line := bow.nock_position()
			var forearm := sk.global_transform * sk.get_bone_global_pose(elbow).origin
			var cuff := sk.global_transform * sk.get_bone_global_pose(left).origin
			var points := Geometry3D.get_closest_points_between_segments(line - axis * .58,
				line + axis * .58, forearm, cuff)
			expect(points[0].distance_to(points[1]) > .05, "live string clears the forearm")
			expect(sk.get_bone_pose(left).is_equal_approx(wrist), "carrying the bow does not twist the wrist")
	var step := 1.0 / 60.0
	for start: StringName in [&"idle", &"run", &"walk", &"combat_idle"]:
		var previous := Basis.IDENTITY
		for segment: Array in [[start, 24], [&"ranged_draw", 36], [&"ranged_hold", 62],
				[&"ranged_attack", 26], [start, 21]]:
			actor.play_action(segment[0], segment[0] == &"ranged_attack")
			for i: int in segment[1]:
				if start == &"run" and segment[0] == &"ranged_hold":
					# A replicated outfit update can arrive during a shot.
					if i == 27:
						actor.apply_equipment_visuals({0: visual, 3: 115})
					elif i == 37:
						actor.apply_equipment_visuals({0: visual})
				player.advance(step)
				var wrist := sk.get_bone_pose(left)
				var off_wrist := sk.get_bone_pose(right)
				_apply(actor, step)
				expect(wrist.is_equal_approx(sk.get_bone_pose(left)) and off_wrist.is_equal_approx(sk.get_bone_pose(right)),
					"arming, aiming and recovering keep both wrist rotations")
				var grip := sk.global_transform * (sk.get_bone_global_pose(left) * Vector3(.032, .081, 0))
				var nock := sk.global_transform * (sk.get_bone_global_pose(right) * Vector3(-.046, .098, .030))
				expect(grip.distance_to(bow.bow.global_transform * Vector3(grip_x, 0, 0)) < .001,
					"wood stays in the bow hand")
				var basis := bow.global_basis.orthonormalized()
				var across := (sk.global_basis * sk.get_bone_global_pose(left).basis.z).normalized()
				if i > 14:
					expect(basis.y.dot(across) > .999, "handle follows the bow hand through " + segment[0])
				if segment[0] == &"ranged_draw" or (segment[0] == start and i > 0):
					var change := previous.get_rotation_quaternion().angle_to(basis.get_rotation_quaternion())
					expect(change < deg_to_rad(30.0), "no one-frame carry flip in %s at %d (%.1f deg)" %
						[segment[0], i, rad_to_deg(change)])
				previous = basis
				var draw: bool = segment[0] == &"ranged_draw" and i >= 10
				if draw or segment[0] == &"ranged_hold":
					expect(bow.nock_position().distance_to(nock) < .001, "draw hand is on the live string")
					expect(bow.arrow.visible and bow.arrow.global_position.distance_to(nock) < .001,
						"the nocked arrow stays with the drawing fingers")
					var shelf := bow.global_transform * bow.arrow_rest()
					var shaft := -bow.arrow.global_basis.z.normalized()
					expect((shelf - nock).cross(shaft).length() < .001, "shaft runs along the shelf")
					var drawing := (sk.global_basis * sk.get_bone_global_pose(right).basis).orthonormalized()
					var local := drawing.inverse() * shaft
					expect(local.y > .90 and local.x > .06 and absf(local.z) < .26,
						"arrow exits between the pads of the drawing fingers (%s)" % local)
					expect(-basis.z.dot(-actor.global_basis.z) > .99, "the string stays within the aiming plane")
					var tips: Array = bow.get("_notches")
					var notch: Vector2 = tips[0]
					for k: int in 3:
						notch += (tips[k + 1] - tips[0]) * limbs.get_blend_shape_value(k)
					var distance := bow.nock_position().distance_to(bow.global_transform * Vector3(0, notch.x, notch.y))
					expect(absf(distance / bow.global_basis.get_scale().y - .58) < .0002,
						"string length held through interpolated shapes")
				if segment[0] == &"ranged_hold":
					var face := sk.global_transform * sk.get_bone_global_pose(head)
					expect(bow.arrow.global_basis.z.normalized().dot(actor.global_basis.z.normalized()) > .9999,
						"the arrow points down the line of the shot")
					expect(absf(grip.distance_to(nock) - .756) < .002, "repeatable full draw")
					var joint := sk.get_bone_global_pose(elbow).origin
					var extension := (joint - sk.get_bone_global_pose(shoulder).origin).angle_to(
						sk.get_bone_global_pose(left).origin - joint)
					expect(extension > deg_to_rad(7.0) and extension < deg_to_rad(41.0),
						"extended bow arm keeps a soft elbow (%.1f deg)" % rad_to_deg(extension))
					expect(nock.distance_to(face.origin) < .15, "draw anchors beside the jaw")
					expect(face.basis.z.normalized().dot(-actor.global_basis.z) > .995, "head looks along the shot")
				if segment[0] == &"ranged_attack" and i == 8:
					expect(not bow.arrow.visible, "no duplicate in-hand arrow after release")
					expect(grip.distance_to(nock) > .77 and bow.nock_position().distance_to(nock) > .55,
						"release follows through as the string recoils")
		for k: int in 3:
			expect(is_zero_approx(limbs.get_blend_shape_value(k)), "limb shape resets on return to carry")

	# A viewer can join during a hold, or the archer can retarget
	# before the last release finishes. Measure the real hand path.
	var last := Vector3.ZERO
	var last_turn := Quaternion.IDENTITY
	for stage: Array in [[&"walk", 31], [&"ranged_hold", 22], [&"ranged_draw", 23],
			[&"ranged_attack", 15], [&"ranged_hold", 22], [&"run", 23],
			[&"ranged_attack", 18], [&"walk", 22]]:
		actor.play_action(stage[0], stage[0] == &"ranged_attack")
		if stage[0] == &"ranged_attack":
			expect(actor.action_crossfade_seconds > 0.0, "a late arrow keeps the outgoing pose")
		for tick: int in stage[1]:
			player.advance(step)
			_apply(actor, step)
			var turn := bow.global_basis.orthonormalized().get_rotation_quaternion()
			var palm := sk.get_bone_global_pose(right).origin
			if not last.is_zero_approx():
				expect(palm.distance_to(last) < .19, "no teleport on a late %s tick %d" % [stage[0], tick])
				expect(turn.angle_to(last_turn) < deg_to_rad(32.0),
					"no snap on a late %s tick %d (%.1f deg)" % [stage[0], tick, rad_to_deg(turn.angle_to(last_turn))])
			last = palm
			last_turn = turn
			if stage[0] == &"ranged_hold" and tick == 0:
				expect(not bow.arrow.visible, "allow time to nock the next arrow")
			if stage[0] == &"ranged_hold" and tick >= 14:
				var fingers := sk.global_transform * (sk.get_bone_global_pose(right) * Vector3(-.046, .098, .030))
				expect(bow.arrow.visible and bow.nock_position().distance_to(fingers) < .001,
					"next shot is ready in the archer's hand")
			if stage[0] == &"ranged_attack":
				expect(not bow.arrow.visible, "no nocked arrow during an interrupted shot")
