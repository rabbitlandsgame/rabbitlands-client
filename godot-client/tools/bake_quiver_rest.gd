extends "res://tests/test_cape_approved_motion.gd"
## Calibrate the resting strap on the live Human rigs. Pass an output path
## after -- and inspect that file before replacing quiver_rest.json.
## Use the same field for every quiver on a given jacket. The fit of the
## cape depends on whether there is a sling, independent of its design.
const YOKE := preload("res://src/actors/quiver_yoke.gd")
const STRAP := preload("res://src/actors/quiver_strap_fit.gd")
const WIDTH := 251
const HEIGHT := 531
const SEAT := .005
const RADIUS := .16


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("Supply the output JSON path")
		quit(2)
		return
	_models = _json("res://data/actors/models.json").get("models", {})
	_equipment = _json("res://data/actors/equipment.json")
	RLHeadLibrary.retain_seconds = 0.0
	var limits := {}
	var pieces: Array = range(184, 248)
	if "--sample" in args:
		pieces = [193, 209]
	for sex: String in ["male", "female"]:
		var actor := _spawn("luminous_" + sex, 209)
		actor.animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		for torso: int in pieces:
			var key := "%s-%d" % [sex, torso]
			var fits := []
			var field := PackedFloat32Array()
			for ammo: int in range(1, 9):
				actor.apply_equipment_visuals({0:164, 2:142, 4:220, 5:torso, 6:249, 8:ammo})
				if ammo == 1:
					field = _shoulder(actor, key)
				var band := actor._equipment_nodes[8][0] as MeshInstance3D
				fits.append(_limit(actor, band, field))
				await process_frame
			limits[key] = fits
			print(key, "  ", fits)
		actor.free()
		await process_frame
	await _shutdown_fixture()
	ReplicatedActor3D.clear_static_caches()
	_check(limits.size() == 2 * pieces.size(), "both Human bodies measured")
	if _failures.is_empty():
		var file := FileAccess.open(args[0], FileAccess.WRITE)
		if file == null:
			push_error("Cannot write " + args[0])
			quit(2)
			return
		file.store_string(JSON.stringify(limits) + "\n")
		file.close()
	print("Resting straps ", limits.size() * 8, " fits, ", _checks, " checks, ", _failures.size(), " failures")
	quit(int(not _failures.is_empty()))


func _frame(actor: ReplicatedActor3D) -> Transform3D:
	var cape := actor._equipment_nodes[2][0] as MeshInstance3D
	var rig := actor.get_skeleton()
	return (rig.get_bone_global_pose(rig.find_bone("spine_03")) * cape.skin.get_bind_pose(12)).affine_inverse()


func _skin(actor: ReplicatedActor3D, node: MeshInstance3D, arrays: Array, points: PackedVector3Array) -> PackedVector3Array:
	var rig := actor.get_skeleton()
	var frame := _frame(actor)
	var palette: Array[Transform3D] = []
	for i: int in node.skin.get_bind_count():
		var bone := rig.find_bone(node.skin.get_bind_name(i))
		if bone < 0:
			bone = node.skin.get_bind_bone(i)
		palette.append(frame * rig.get_bone_global_pose(bone) * node.skin.get_bind_pose(i))
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var stride := bones.size() / points.size()
	var world := PackedVector3Array()
	world.resize(points.size())
	for i: int in points.size():
		var p := Vector3.ZERO
		for b: int in stride:
			var at := i * stride + b
			if weights[at] > 0.0:
				p += (palette[bones[at]] * points[i]) * weights[at]
		world[i] = p
	return world


## Unroll the shoulder into a 1 mm grid. A radial measurement continues to
## work as the band runs over the top of the arm and down the upper back.
func _unroll(p: Vector3) -> Vector3:
	var arm := Vector2(p.z + .041, p.y - 1.272)
	return Vector3(p.x * 1000.0 + 250.0, (arm.angle() - 1.0) * RADIUS * 1000.0, arm.length())


func _stamp(grid: PackedFloat32Array, a: Vector3, b: Vector3, c: Vector3) -> void:
	var first := maxi(0, ceili(minf(a.x, minf(b.x, c.x))))
	var last := mini(WIDTH - 1, floori(maxf(a.x, maxf(b.x, c.x))))
	if first > last:
		return
	var lo := minf(a.y, minf(b.y, c.y))
	var hi := maxf(a.y, maxf(b.y, c.y))
	if hi - lo > 90.0:
		return
	var u := b - a
	var v := c - a
	var det := u.x * v.y - u.y * v.x
	if absf(det) < .00001:
		return
	for iy: int in range(maxi(0, ceili(lo)), mini(HEIGHT, floori(hi) + 1)):
		var y := iy - a.y
		for ix: int in range(first, last + 1):
			var x := ix - a.x
			var s := (x * v.y - y * v.x) / det
			var t := (y * u.x - x * u.y) / det
			if minf(s, t) < -.000001 or s + t > 1.000001:
				continue
			var key := iy * WIDTH + ix
			grid[key] = maxf(grid[key], a.z + s * u.z + t * v.z)

func _shoulder(actor: ReplicatedActor3D, outfit: String) -> PackedFloat32Array:
	var player := actor.animation_player
	actor.play_action(&"idle", true)
	actor._cape_cloth.active = false
	actor._cape_cloth.call("set_cape_action", &"idle", 0.0)
	for i: int in 19:
		player.seek(1.2916665, true)
		player.advance(STEP)
		player.seek(1.2916665, true)
		player.pause()
		actor._advance_facing_offset(STEP)
		actor._weapon_carry.call("_process_modification_with_delta", STEP)
		actor._cape_cloth.call("_process_modification_with_delta", STEP)
	actor.get_skeleton().force_update_all_bone_transforms()
	var grid := PackedFloat32Array()
	grid.resize(WIDTH * HEIGHT)
	for slot: int in [5, 2]:
		for entry: Node in actor._equipment_nodes[slot]:
			var node := entry as MeshInstance3D
			if node == null or node.mesh == null or node.skin == null or not node.visible:
				continue
			if slot == 2:
				_check(node.mesh.get_meta(HUMAN_FIT.OUTFIT, "") == outfit, "matching cape cut " + outfit)
				_check(is_equal_approx(node.get_blend_shape_value(2), 1.0), "relaxed cape")
			for i: int in node.mesh.get_surface_count():
				var arrays := node.mesh.surface_get_arrays(i)
				var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				if slot == 2:
					points = node.mesh.surface_get_blend_shape_arrays(i)[2][Mesh.ARRAY_VERTEX]
				var posed := _skin(actor, node, arrays, points)
				for j: int in posed.size():
					posed[j] = _unroll(posed[j]) if points[j].y > 1.05 else Vector3.INF
				var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
				for j: int in range(0, indices.size(), 3):
					var a := posed[indices[j]]
					var b := posed[indices[j + 1]]
					var c := posed[indices[j + 2]]
					if a.is_finite() and b.is_finite() and c.is_finite():
						_stamp(grid, a, b, c)
	_check(grid.count(0.0) < grid.size() - 5000, "sampled shoulder " + outfit)
	return grid


func _gap(grid: PackedFloat32Array, point: Vector3) -> float:
	var p := _unroll(point)
	var x := roundi(p.x)
	var y := roundi(p.y)
	if x < 0 or x >= WIDTH or y < 0 or y >= HEIGHT:
		return INF
	var cloth := grid[y * WIDTH + x]
	return p.z - cloth if cloth > 0.0 else INF


func _stop(grid: PackedFloat32Array, start: Vector3, end: Vector3, limit: int) -> int:
	if start.distance_squared_to(end) < 1e-13:
		return limit
	var gap := _gap(grid, start)
	# Preserve the back fastener. A partly buried anchor must not prevent
	# a drop at the shoulder. Stop if a formerly clear section would sink.
	if gap <= 0.0:
		return limit
	var reserve := minf(SEAT, gap * .45)
	for i: int in range(5, limit + 1, 5):
		if _gap(grid, start.lerp(end, i * .01)) < reserve:
			return i - 5
	return limit


## Evaluate both bends together. The two local slope guards alone cannot
## guarantee that a very thin edge stays on its original side. Recreate
## the fitted plate and case with neither bend, using the same pressure.
func _reference(actor: ReplicatedActor3D, node: MeshInstance3D) -> PackedVector3Array:
	var rig := actor.get_skeleton()
	var key := "%s|%s|%s" % [str(actor._model_config.get("scene", "")),
		actor._worn_torso_scene(), actor._worn_skinned_scene(2)]
	var field: Dictionary = STRAP._envelopes[key]
	var armor := node.find_blend_shape_by_name(&"Armor_Clearance")
	var weight := node.get_blend_shape_value(armor)
	var copy := STRAP.fit(node.get_meta(STRAP.SOURCE_META), field, armor, weight, true, node.skin)
	var root_pose := CharacterProportions._to_root(rig, actor._native_model)
	var model_pose := CharacterProportions._to_root(node, actor._native_model)
	var binding := CharacterProportions.body_binding(node.skin, rig, root_pose.affine_inverse() * model_pose)
	var frame := CharacterProportions.body_frame(rig, actor._model_config.gender)
	var control := CharacterProportions.fit_body_mesh(copy, binding, frame)
	return STRAP._posed(control, 0, armor, weight, true)


func _strain(indices: PackedInt32Array, base: PackedVector3Array, active: PackedVector3Array,
		end: PackedVector3Array, limit: int) -> int:
	for index: int in range(0, indices.size(), 3):
		var i := indices[index]
		var j := indices[index + 1]
		var k := indices[index + 2]
		if active[i] == end[i] and active[j] == end[j] and active[k] == end[k]:
			continue
		var ref := (base[j] - base[i]).cross(base[k] - base[i])
		var edges := Vector3(base[i].distance_squared_to(base[j]),
			base[j].distance_squared_to(base[k]), base[k].distance_squared_to(base[i]))
		for step: int in range(5, limit + 1, 5):
			var rate := step * .01
			var a := active[i].lerp(end[i], rate)
			var b := active[j].lerp(end[j], rate)
			var c := active[k].lerp(end[k], rate)
			if ref.length_squared() > 1.e-14 and (b - a).cross(c - a).dot(ref) < .25 * ref.length_squared():
				limit = step - 5
				break
			var current := Vector3(a.distance_squared_to(b), b.distance_squared_to(c), c.distance_squared_to(a))
			for axis: int in 3:
				if edges[axis] > .0008 * .0008 and (current[axis] > 2.47 * edges[axis] or current[axis] < .18 * edges[axis]):
					limit = step - 5
					break
			if limit < step:
				break
	return limit


func _limit(actor: ReplicatedActor3D, node: MeshInstance3D, grid: PackedFloat32Array) -> int:
	var source: Mesh = node.get_meta("quiver_authored_mesh")
	var rest := node.find_blend_shape_by_name(YOKE.RELAX)
	_check(rest >= 0 and node.mesh.get_surface_count() == 1, "fitted quiver with rest shape")
	if rest < 0:
		return 0
	var arrays := node.mesh.surface_get_arrays(0)
	var shapes := node.mesh.surface_get_blend_shape_arrays(0)
	var bare: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var active := bare.duplicate()
	var relaxed := bare.duplicate()
	for i: int in shapes.size():
		var p: PackedVector3Array = shapes[i][Mesh.ARRAY_VERTEX]
		for j: int in p.size():
			if i != rest:
				active[j] += (p[j] - bare[j]) * node.get_blend_shape_value(i)
			else:
				relaxed[j] = active[j] + (p[j] - bare[j])
	var a := _skin(actor, node, arrays, active)
	var b := _skin(actor, node, arrays, relaxed)
	var tri: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var limit := _strain(tri, _reference(actor, node), active, relaxed, 100)
	var raw: PackedVector3Array = source.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var plate: PackedVector3Array = source.surface_get_blend_shape_arrays(0)[node.find_blend_shape_by_name(&"Armor_Clearance")][Mesh.ARRAY_VERTEX]
	var mobile := PackedByteArray()
	mobile.resize(a.size())
	_check(a.size() == raw.size(), "band topology")
	for j: int in a.size():
		if raw[j].x < -.025 and raw[j].y > 1.27 and raw[j].z > -.178 and raw[j].z < .052 and plate[j].y - raw[j].y > .003:
			mobile[j] = 1
			limit = _stop(grid, a[j], b[j], limit)
	for j: int in range(0, tri.size(), 3):
		for k: int in 3:
			var u := tri[j + k]
			var v := tri[j + (k + 1) % 3]
			if mobile[u] and mobile[v]:
				limit = _stop(grid, (a[u] + a[v]) * .5, (b[u] + b[v]) * .5, limit)
	return limit
