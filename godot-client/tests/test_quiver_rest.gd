extends "res://tests/test_cape_approved_motion.gd"
## Follow the on-foot cape without changing the case, arrow shafts, fasteners
## or the two authored quiver states. Use the live equipment and cloth paths.
const YOKE := preload("res://src/actors/quiver_yoke.gd")


func _run() -> void:
	_models = _json("res://data/actors/models.json").get("models", {})
	_equipment = _json("res://data/actors/equipment.json")
	RLHeadLibrary.retain_seconds = 0.0
	var limits := _json(YOKE.LIMITS)
	_check(limits.size() == 128, "two Human bodies and all 64 jackets")
	for key: String in limits:
		var row: Array = limits[key]
		_check(row.size() == 8, key + " all quivers")
		for value: float in row:
			_check(value >= 0 and value <= 100, key + " valid weight")
	_check(YOKE.rest_weight("future-999", 8) == 0.0 and YOKE.rest_weight("male-193", 9) == 0.0,
		"an unknown garment or quiver keeps its raised fit")
	for sex: String in ["male", "female"]:
		var actor := _spawn("luminous_" + sex, 193)
		for visual: int in range(1, 9):
			_exercise(actor, sex, visual)
			await process_frame
		_check_riding_fit(actor, sex)
		actor.free()
		await process_frame
	await _shutdown_fixture()
	ReplicatedActor3D.clear_static_caches()
	print("Quiver rest ", _checks, " checks, ", _failures.size(), " failures")
	quit(int(not _failures.is_empty()))


func _exercise(actor: ReplicatedActor3D, sex: String, visual: int) -> void:
	var label := "%s-%d " % [sex, visual]
	var cloth := actor._cape_cloth
	actor.set_cape_cloth_allowed(true)
	actor.apply_render_quality(ActorRenderQuality.Quality.HIGH, false)
	var gear := {0:164, 2:142, 5:193, 8:visual}
	actor.apply_equipment_visuals(gear)
	var node := actor._equipment_nodes[8][0] as MeshInstance3D
	var cape := actor._equipment_nodes[2][0] as MeshInstance3D
	var limit := YOKE.rest_weight(sex + "-193", visual)
	var idx := node.find_blend_shape_by_name(YOKE.RELAX)
	var source: Mesh = node.get_meta("quiver_authored_mesh")
	_check(idx == 2 and limit > 0 and source.get_blend_shape_count() == 2, label + "only the fitted copy has a bend")
	if idx != 2:
		return
	var bare: PackedVector3Array = source.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var plate: PackedVector3Array = source.surface_get_blend_shape_arrays(0)[1][Mesh.ARRAY_VERTEX]
	var points: PackedVector3Array = node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var shapes := node.mesh.surface_get_blend_shape_arrays(0)
	var rest: PackedVector3Array = shapes[idx][Mesh.ARRAY_VERTEX]
	var unchanged := true
	var drop := 0.0
	for i: int in bare.size():
		if plate[i].y - bare[i].y <= .00002 or bare[i].y <= 1.28:
			unchanged = unchanged and points[i] == rest[i]
		drop = maxf(drop, (points[i].y - rest[i].y) * limit)
	_check(unchanged and drop > .001, label + "only the upper band moves")
	actor.play_action(&"idle", true)
	cloth.active = true
	cloth.call("set_cape_action", &"idle", 0.0)
	_check(is_equal_approx(node.get_blend_shape_value(idx), limit), label + "at rest")
	for draw: float in [.25, .5, 1.0, .25, 0.0]:
		cloth.call("set_cape_draw", draw)
		_check(is_equal_approx(node.get_blend_shape_value(idx), limit * (1.0 - draw)), label + "draw and release")
	cloth.call("set_cape_action", &"walk", .12)
	var last := limit
	var intermediate := 0
	for i: int in 7:
		cloth.call("_process_modification_with_delta", STEP)
		var value := node.get_blend_shape_value(idx)
		if value > .001 and value < limit - .001:
			intermediate += 1
		_check(value <= last + .00001 and is_equal_approx(value, limit * cape.get_blend_shape_value(2)),
			label + "moves with the shoulder")
		last = value
	_check(is_zero_approx(last) and intermediate >= 2, label + "gradual release")
	actor.set_cape_cloth_allowed(false)
	actor.apply_render_quality(ActorRenderQuality.Quality.LOW, false)
	_check(not cloth.active, label + "sleeping remote")
	cloth.call("set_cape_action", &"idle", .2)
	_check(is_equal_approx(node.get_blend_shape_value(idx), limit), label + "sleeping idle")
	cloth.call("set_cape_action", &"run", .2)
	_check(is_zero_approx(node.get_blend_shape_value(idx)), label + "sleeping run")
	actor.apply_equipment_visuals({0:164, 5:193, 8:visual})
	_check(node.find_blend_shape_by_name(YOKE.RELAX) < 0, label + "no cape")
	actor.apply_equipment_visuals({0:164, 2:142, 8:visual})
	_check(node.find_blend_shape_by_name(YOKE.RELAX) < 0, label + "shirt")
	actor.apply_equipment_visuals(gear)
	cloth.call("set_cape_action", &"idle", 0.0)
	_check(is_equal_approx(node.get_blend_shape_value(idx), limit), label + "restored after swaps")
	actor.apply_equipment_visuals({2:142, 5:193})
	_check(cloth.get("_quiver") == null, label + "released on removal")

## A shared fitted mesh can be in both riding and walking use in one frame.
## Only the rider's instance changes shape, even on a hot gear swap.
func _check_riding_fit(actor: ReplicatedActor3D, sex: String) -> void:
	const SHAPE := preload("res://src/actors/riding_quiver.gd").SHAPE
	var walker := _spawn("luminous_" + sex, 193)
	var gear := {0: 164, 2: 142, 5: 193, 8: 1}
	for visual: int in range(1, 9):
		gear[8] = visual
		walker.apply_equipment_visuals(gear.duplicate())
		actor.apply_equipment_visuals(gear.duplicate())
		var sling := actor._equipment_nodes[8][0] as MeshInstance3D
		var second := walker._equipment_nodes[8][0] as MeshInstance3D
		var label := "%s-%d " % [sex, visual]
		var index := sling.find_blend_shape_by_name(SHAPE)
		_check(index >= 0, label + "mounted sling available")
		if index < 0:
			continue
		if visual in [1, 5]:
			var mount := "moor_pony" if visual == 1 else "rabbit"
			actor.set_mount_state({"mode": "mounted", "mount_id": mount, "gait": "cruise"}, _models)
			actor._mount_visual.set_process(false)
		actor._mount_visual._process(STEP)
		_check(is_equal_approx(sling.get_blend_shape_value(index), 1.0), label + "canted while riding")
		_check(is_zero_approx(second.get_blend_shape_value(index)), label + "walking sling unaffected")
		_check((sling.get_meta("quiver_authored_mesh") as Mesh).get_blend_shape_count() == 2,
			label + "no change to the imported quiver")
		if visual == 8:
			actor.set_mount_state({}, _models)
			_check(is_zero_approx(sling.get_blend_shape_value(index)), label + "restored at dismount")
			actor.apply_equipment_visuals({0: 164, 5: 193, 8: visual})
			_check(sling.find_blend_shape_by_name(SHAPE) < 0, label + "no riding fit without a cape")
	walker.free()
