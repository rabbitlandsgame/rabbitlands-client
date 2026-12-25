extends "res://tests/test_mounted_actions.gd"
## Use the live attachment points, draw clock and release point on the rider.
const Bolts := preload("res://src/actors/human_bolt_pose.gd")
const STEP := 1.0 / 60.0
var max_slip := 0.0
var min_aim := 1.0

func run() -> void:
	var models: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json")).models
	var bodies := ["luminous_female", "votary_male"]
	if "--all" in OS.get_cmdline_user_args():
		bodies.clear()
		for key: String in models:
			if str(models[key].get("bodyTemplate", "")) in ["luminous_male", "luminous_female"]:
				bodies.append(key)
	for body: String in bodies:
		var actor := make_rider(body, models)
		actor.apply_equipment_visuals({0: 139})
		var id := "jadefeather_raptor" if body.ends_with("_male") else "lantern_stag"
		actor.set_mount_state({"mode": "mounted", "mount_id": id, "gait": "cruise"}, models)
		var ride = actor._mount_visual
		ride.set_process(false)
		for weapon: int in Bolts.STOCKS:
			_check_stock(actor, weapon)
		actor.apply_equipment_visuals({0: 115, 1: 111})
		actor._in_combat = true
		actor.play_action(&"combat_idle", true)
		for i in 18:
			ride._process(STEP)
		expect(not actor._holds_bolt_weapon(), body + " clears the stock on weapon swap")
		var shield := actor._equipment_nodes[1][0].get_child(0) as Node3D
		expect(shield.is_visible_in_tree(), body + " shield in guard")
		var socket: Transform3D = actor._weapon_carry._shield.socket
		actor._in_combat = false
		actor.set_mount_state({}, models)
		expect(shield.transform.is_equal_approx(socket), body + " restores the walking socket before the next frame")
		expect(actor._weapon_carry.active, body + " restores the carry modifier")
		actor.set_mount_state({"mode": "mounted", "mount_id": "giant_rat", "gait": "burst"}, models)
		actor._mount_visual.set_process(false)
		actor._segment_start = actor.server_target + Vector3.BACK
		actor._segment_duration = .1
		for visual: int in [164, 165, 170, 183, 188]:
			_check_bow(actor, visual)
		await _retire_fixtures([actor])
	print("MOUNTED_ARSENAL_CHECKS ", checks, " failures=", failures, " bodies=", bodies.size(),
		" max_wrist_error=", max_slip, " minimum_aim_dot=", min_aim)
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	await _drain()
	quit(1 if failures else 0)

func _check_stock(actor: ReplicatedActor3D, visual: int) -> void:
	var profile: Array = Bolts.STOCKS[visual]
	actor.apply_equipment_visuals({0: visual})
	var rig := actor.get_skeleton()
	var prop := actor._equipment_nodes[0][0].get_child(0) as Node3D
	var right := rig.find_bone("hand_r")
	var left := rig.find_bone("hand_l")
	var angle: Vector2 = profile[0] * (PI / 180.0)
	var radial := Vector3(cos(angle.x), 0, sin(angle.x))
	var axis := Vector3.UP * cos(angle.y) + radial * sin(angle.y)
	var up := radial * cos(angle.y) - Vector3.UP * sin(angle.y)
	var ride = actor._mount_visual
	expect(actor._holds_bolt_weapon(), "equipped stock %d" % visual)
	actor.play_action(&"ranged_draw", true)
	for phase: int in 2:
		if phase:
			expect(actor.current_action == &"ranged_hold", "draw holds after a quarter second")
			actor.play_action(&"ranged_attack", true)
		for frame in (15 if phase else 31):
			ride._process(STEP)
			if frame < 8:
				continue
			var wrist := rig.get_bone_global_pose(right)
			var model := wrist * prop.transform
			var forward := (model.basis * axis).normalized()
			var top := (model.basis * up).normalized()
			var line := Basis(top.cross(forward), top, forward)
			var size := model.basis.get_scale().y / Bolts.SCALE
			var stock := Transform3D(line.scaled(Vector3.ONE * size), model.origin)
			var tip := rig.global_transform * (stock * (profile[1] as Vector3))
			expect(prop.is_visible_in_tree() and (actor.combat_presentation.bow == null or
				not actor.combat_presentation.bow.visible), "visible mounted stock %d" % visual)
			expect(actor.ranged_release_origin().distance_to(tip) < .0002, "release from muzzle %d" % visual)
			var slip := maxf((stock * (profile[2][0] as Vector3)).distance_to(wrist.origin),
				(stock * (profile[3][0] as Vector3)).distance_to(rig.get_bone_global_pose(left).origin))
			max_slip = maxf(max_slip, slip)
			expect(slip < .0003, "%d both wrists on stock, frame %d, slip %.5f" % [visual, frame, slip])
			if phase == 0 and frame > 23:
				var aim := (rig.global_basis * forward).normalized().dot(-actor.global_basis.z.normalized())
				min_aim = minf(min_aim, aim)
				expect(aim > .998, "%d aim follows actor, dot %.5f" % [visual, aim])
	for i in 65:
		ride._process(STEP)
	expect(not prop.is_visible_in_tree(), "releases %d for reins" % visual)

func _check_bow(actor: ReplicatedActor3D, visual: int) -> void:
	actor.apply_equipment_visuals({0: visual, 8: 1})
	var rig := actor.get_skeleton()
	var ride = actor._mount_visual
	var presentation = actor.combat_presentation
	var right := rig.find_bone("hand_r")
	expect(actor._hand_prop_uses_ranged_animation(), "uses the bow rig %d" % visual)
	actor.play_action(&"ranged_draw", true)
	for frame: int in 34:
		ride._process(STEP)
		if frame < 10:
			continue
		expect(ride.action == "gallop" and not ride.upper.shows_weapons(), "draw keeps riding pose %d" % visual)
		var bow := presentation.bow as RangerBow3D
		expect(bow != null and bow.is_visible_in_tree(), "mounted bow visible %d" % visual)
		if not bow:
			continue
		expect(bow._path == RangerBow3D.CURRENT_BOWS[[164, 165, 170, 183, 188].find(visual)],
			"mounted draw keeps the equipped bow %d" % visual)
		var nock := bow.nock_position()
		expect(nock.distance_to(presentation.hand_position(right)) < .03,
			"draw hand stays on the string %d frame %d" % [visual, frame])
		expect(nock.distance_to(actor.ranged_release_origin()) < .0002, "arrow starts at nock %d" % visual)
	actor.play_action(&"ranged_attack", true)
	for i: int in 15:
		ride._process(STEP)
		expect(presentation.bow.visible and not ride.upper.shows_weapons(), "releases arrow %d" % visual)
	actor.play_action(&"idle")
	for i: int in 90:
		ride._process(STEP)
	expect(not presentation.bow.visible and ride.upper.grip_weight == 0.0, "takes up the reins %d" % visual)
