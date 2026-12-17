extends SceneTree
## Exercise the player, skeleton modifiers, attachments and live string together
## without a render loop. Run with --headless --script res://tests/test_human_equipment_motion.gd.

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
		_check_guard(actor)
		for visual: int in [164, 165]:
			_check_archery(actor, visual)
		actor.apply_equipment_visuals({})
		expect(not actor._weapon_carry.active and not actor.combat_presentation.bow.visible,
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

func _check_guard(actor: ReplicatedActor3D) -> void:
	actor.apply_equipment_visuals({0: 114, 1: 106})
	var sk := actor.get_skeleton()
	var player := actor.animation_player
	var hand := sk.find_bone("hand_l")
	var other := sk.find_bone("hand_r")
	var shield := actor._equipment_nodes[1][0].get_child(0) as Node3D
	var sword := actor._equipment_nodes[0][0].get_child(0) as Node3D
	var original: Transform3D = actor._weapon_carry.get("_shield").socket
	for action: StringName in [&"idle", &"walk", &"run", &"combat_idle", &"attack_primary", &"attack_secondary"]:
		actor.play_action(action, true)
		player.advance(0.0)
		var duration := player.current_animation_length
		for i: int in 64:
			player.seek(duration * i / 64.0, true)
			var wrist := sk.get_bone_pose(hand)
			var elbow := sk.get_bone_pose(sk.find_bone("lowerarm_r"))
			_apply(actor, 1.0)
			expect(sk.get_bone_pose(hand).is_equal_approx(wrist), "shield keeps the wrist in its cuff")
			expect(sk.get_bone_pose(sk.find_bone("lowerarm_r")).is_equal_approx(elbow),
				"shield does not modify the sword swing")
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

func _check_archery(actor: ReplicatedActor3D, visual: int) -> void:
	actor.apply_equipment_visuals({0: visual})
	var player := actor.animation_player
	var bow := actor.combat_presentation.bow
	var sk := actor.get_skeleton()
	var left := sk.find_bone("hand_l")
	var right := sk.find_bone("hand_r")
	var head := sk.find_bone("Head")
	var rest := bow.bow.find_child("RestString", true, false) as Node3D
	var limbs := bow.get("_limbs") as MeshInstance3D
	expect(rest != null and not rest.visible, "only the live string is visible")
	expect(limbs != null and limbs.get_blend_shape_count() == 3, "three rigged limb shapes")
	var grip_x := -.0203 if visual == 164 else -.0315
	var step := 1.0 / 60.0
	for start: StringName in [&"idle", &"run", &"walk", &"combat_idle"]:
		var previous := Basis.IDENTITY
		for segment: Array in [[start, 24], [&"ranged_draw", 36], [&"ranged_hold", 62],
				[&"ranged_attack", 26], [start, 21]]:
			actor.play_action(segment[0])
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
				var nock := sk.global_transform * (sk.get_bone_global_pose(right) * Vector3(-.024, .078, .024))
				expect(grip.distance_to(bow.bow.global_transform * Vector3(grip_x, 0, 0)) < .001,
					"wood stays in the bow hand")
				var basis := bow.global_basis.orthonormalized()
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
					expect(absf(grip.distance_to(nock) - .68) < .002, "repeatable full draw")
					expect(nock.distance_to(face.origin) < .15, "draw anchors beside the jaw")
					expect(face.basis.z.normalized().dot(-actor.global_basis.z) > .995, "head looks along the shot")
				if segment[0] == &"ranged_attack" and i == 8:
					expect(not bow.arrow.visible, "no duplicate in-hand arrow after release")
					expect(grip.distance_to(nock) > .77 and bow.nock_position().distance_to(nock) > .55,
						"release follows through as the string recoils")
		for k: int in 3:
			expect(is_zero_approx(limbs.get_blend_shape_value(k)), "limb shape resets on return to carry")
