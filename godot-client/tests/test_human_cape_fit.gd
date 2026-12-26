extends "res://tests/test_cape_approved_motion.gd"
## Exercise the meshes actually drawn, in addition to the reference garment
## and motion checks in the parent fixture.

const SIZES := [1980, 987, 2527]
const TRIANGLES := [3776, 1568, 4856]
const RIM := 196
const STATIONS := 2331
const CLASPS := 444

func _run() -> void:
	RLHeadLibrary.retain_seconds = 0.0
	_lower_bow()
	_test_folds()
	_models = _json("res://data/actors/models.json").get("models", {})
	_equipment = _json("res://data/actors/equipment.json")
	for sex: String in ["male", "female"]:
		var rig := "luminous_" + sex
		var actor := _spawn(rig, 0)
		actor.animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		await _outfits(actor, rig)
		_check_jacket(actor, rig)
		_quiver_sling(actor, rig)
		await _variants(actor, rig)
		_held_strides(actor, rig)
		_reach_and_bend(actor, rig)
		_draw(actor, rig)
		await _swap_while_riding(actor, sex)
		actor.free()
		var preview := _spawn(rig, 0)
		preview.animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		_check_hem(preview, rig)
		_preview_hem(preview, rig)
		preview.free()
		await process_frame
	await _shutdown_fixture()
	ReplicatedActor3D.clear_static_caches()
	_check(HUMAN_FIT.Hem._patterns.is_empty(), "session releases the legwear contact cache")
	_check(HUMAN_FIT._meshes.is_empty() and HUMAN_FIT._layouts.is_empty(), "session releases the fitted meshes")
	var cloth := preload("res://src/actors/cape_cloth.gd")
	_check(cloth.MountedFit._templates.is_empty() and cloth.MountedBodySurface._templates.is_empty()
		and cloth.MountedAttachment._cache.is_empty(), "session releases mounted solver geometry")
	_check(ReplicatedActor3D.CapeEmblems._meshes.is_empty() and
		ReplicatedActor3D.CapeApprovedData._meshes.is_empty(), "session releases embroidery and rider meshes")
	print("Human cape fit ", _checks, " checks, ", _failures.size(), " failures")
	quit(int(not _failures.is_empty()))

func _cape(actor: ReplicatedActor3D) -> MeshInstance3D:
	var worn: Array = actor._equipment_nodes.get(2, [])
	_check(worn.size() == 1 and worn[0] is MeshInstance3D, "one skinned cape")
	return worn[0] as MeshInstance3D if not worn.is_empty() else null

## The Studded Jack used to cross the cape at the top of the run.
## Sample both panels after skinning in the spine frame. The running
## pose is the cape's base mesh, without any of the bow or idle shapes.
func _check_jacket(actor: ReplicatedActor3D, label: String) -> void:
	actor.apply_equipment_visuals({0: 114, 1: 106, 2: 142, 3: 134, 4: 220, 5: 209, 6: 249})
	var cape := _cape(actor)
	var jacket := actor._equipment_nodes[5][0] as MeshInstance3D
	var rig := actor.get_skeleton()
	var spine := rig.find_bone("spine_03")
	_check(spine >= 0 and "Studded" in jacket.name, label + " identifies the jacket and torso")
	for phase: float in [.21, .464, .573, .644]:
		_sample(actor, &"run", phase, 1.0, true)
		for shape: int in cape.get_blend_shape_count():
			_check(is_zero_approx(cape.get_blend_shape_value(shape)), label + " run uses the travel pose")
		var frame := (rig.get_bone_global_pose(spine) * cape.skin.get_bind_pose(12)).affine_inverse()
		var fabric := _shell_depth(rig, cape, frame)
		var armor := _shell_depth(rig, jacket, frame)
		for i: int in fabric.size():
			_check(is_finite(fabric[i]) and is_finite(armor[i]) and armor[i] - fabric[i] > HUMAN_FIT.THICKNESS,
				"%s run %.3f sample %d leaves room for the lining" % [label, phase, i])


const RUN_SITES := [Vector3(-.076, 1.382, -.5), Vector3(.043, 1.440, -.5), Vector3(.074, 1.375, -.5)]
const RIDER_SITES := [
	Vector3(.048, 1.454, -.5), Vector3(.056, 1.418, -.5), Vector3(-.066, 1.386, -.5),
	Vector3(.046, 1.444, -.5), Vector3(.058, 1.440, -.5), Vector3(.058, 1.434, -.5),
	Vector3(-.072, 1.434, -.5), Vector3(.068, 1.430, -.5),
]


func _shell_depth(rig: Skeleton3D, mesh: MeshInstance3D, frame: Transform3D,
		holding := false) -> PackedFloat32Array:
	var sites := RIDER_SITES if holding else RUN_SITES
	var depth := PackedFloat32Array()
	depth.resize(sites.size())
	depth.fill(INF)
	var bind_bones := PackedInt32Array()
	var bind_poses: Array[Transform3D] = []
	for i: int in mesh.skin.get_bind_count():
		var bone := rig.find_bone(mesh.skin.get_bind_name(i))
		bind_bones.append(bone if bone >= 0 else mesh.skin.get_bind_bone(i))
		bind_poses.append(mesh.skin.get_bind_pose(i))
	for surface: int in mesh.mesh.get_surface_count():
		var a := mesh.mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		if holding and mesh.get_blend_shape_count() == 1 and mesh.mesh.get_blend_shape_name(0) == &"Holding_Reins":
			_check(is_equal_approx(mesh.get_blend_shape_value(0), 1.0), "check the fully seated shape")
			vertices = mesh.mesh.surface_get_blend_shape_arrays(surface)[0][Mesh.ARRAY_VERTEX]
		var count := vertices.size()
		var group := {"vertices": vertices, "bones": a[Mesh.ARRAY_BONES],
			"weights": a[Mesh.ARRAY_WEIGHTS], "slots": int(a[Mesh.ARRAY_WEIGHTS].size() / count),
			"bind_bones": bind_bones, "bind_poses": bind_poses, "all": range(count)}
		var points := frame * _posed(rig, {"groups": [group]}, "all")
		var indices: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		for t: int in range(0, indices.size(), 3):
			var p := points[indices[t]]
			var q := points[indices[t + 1]]
			var r := points[indices[t + 2]]
			if maxf(p.y, maxf(q.y, r.y)) < 1.375 or minf(p.y, minf(q.y, r.y)) > 1.454:
				continue
			for i: int in sites.size():
				var hit: Variant = Geometry3D.ray_intersects_triangle(sites[i], Vector3.BACK, p, q, r)
				if hit is Vector3:
					depth[i] = minf(depth[i], hit.z)
	return depth


func _quiver_sling(actor: ReplicatedActor3D, rig: String) -> void:
	for id: int in [0, 184, 195]:
		var items := {2: 5}
		if id:
			items[5] = id
		actor.apply_equipment_visuals(items)
		var free := _cape(actor).mesh
		var source := HUMAN_FIT.mounted_source(free)
		var mark := hash(free.surface_get_arrays(0))
		var band := HUMAN_FIT.for_outfit(rig, id, source, true)
		var held := items.duplicate()
		held[8] = 3
		actor.apply_equipment_visuals(held)
		var cloak := _cape(actor)
		_check(cloak.mesh == band, rig + " adding a quiver gathers the cape")
		held[8] = 1
		actor.apply_equipment_visuals(held)
		_check(is_instance_valid(cloak) and _cape(actor) == cloak and cloak.mesh == band,
			rig + " switching quivers keeps the gathered cape")
		var width := func(mesh: Mesh) -> float:
			var half := 0.0
			for p: Vector3 in mesh.surface_get_arrays(1)[Mesh.ARRAY_VERTEX]:
				if absf(p.y - 1.065) < .045:
					half = maxf(half, absf(p.x))
			return half
		_check(width.call(band) + .033 < width.call(free), rig + " narrower folds around sling")
		actor.apply_equipment_visuals(items)
		_check(_cape(actor).mesh == free and hash(free.surface_get_arrays(0)) == mark,
			rig + " removing a quiver restores unmodified cloth")
		actor.apply_equipment_visuals({})
		actor.apply_equipment_visuals(held)
		_check(_cape(actor).mesh == band, rig + " cape row before quiver in a new outfit")

func _outfits(actor: ReplicatedActor3D, rig: String) -> void:
	var shirt: Mesh = _cape(actor).mesh
	var reference := HUMAN_FIT.mounted_source(shirt)
	_check(HUMAN_FIT.for_outfit("orun_female", 0, reference) == reference, "unrelated rig retains its source")
	_check(HUMAN_FIT.for_outfit(rig, 500, reference) == reference, "unknown torso retains its source")
	_check(HUMAN_FIT.for_outfit(rig, 0, null) == null, "missing cape is optional")
	_check(HUMAN_FIT.for_rider(reference) == null, "legacy garment uses the original rider attachment")
	var seen := {}
	var seated := {}
	for id: int in [0] + range(184, 248):
		var label := "%s %d " % [rig, id]
		actor.apply_equipment_visuals({2: 5, 5: id} if id else {2: 5})
		var item := _cape(actor)
		if item == null:
			continue
		var mesh := item.mesh
		var source := HUMAN_FIT.mounted_source(mesh)
		_check(item.is_visible_in_tree() and mesh != source, label + "uses a fitted mesh")
		_check(item.skin.get_bind_count() == 17, label + "keeps the full garment skeleton")
		_check(mesh == HUMAN_FIT.for_outfit(rig, id, source), label + "selects and shares its fit")
		var rider := HUMAN_FIT.for_rider(mesh)
		_check(rider != null and rider != mesh and rider != source and rider.get_surface_count() == 3 and
			rider.get_blend_shape_count() == HUMAN_FIT.RIDING.size() and
			rider.get_blend_shape_name(0) == HUMAN_FIT.RIDING[0] and rider == HUMAN_FIT.for_rider(mesh),
			label + "selects and shares a separate seated fit")
		_check(HUMAN_FIT._meshes.size() <= HUMAN_FIT.CACHE_LIMIT, label + "bounded fit cache")
		_check(mesh.get_surface_count() == 3 and mesh.get_blend_shape_count() == HUMAN_FIT.CORRECTIONS.size() and
			mesh.get_blend_shape_name(0) == HUMAN_FIT.DRAW and mesh.get_blend_shape_name(1) == HUMAN_FIT.REACH and
			mesh.get_blend_shape_name(2) == HUMAN_FIT.IDLE and mesh.get_blend_shape_name(3) == HUMAN_FIT.STOCK,
			label + "three materials with distinct travel and action fits")
		if mesh == source or rider == null or mesh.get_blend_shape_count() != HUMAN_FIT.CORRECTIONS.size():
			continue
		for id_shape: int in HUMAN_FIT.CORRECTIONS.size():
			_check(mesh.get_blend_shape_name(id_shape) == HUMAN_FIT.CORRECTIONS[id_shape],
				label + " loads " + str(HUMAN_FIT.CORRECTIONS[id_shape]))
		var signature := hash(mesh.surface_get_arrays(1)[Mesh.ARRAY_VERTEX])
		seen[signature] = true
		seated[hash(rider.surface_get_arrays(1)[Mesh.ARRAY_VERTEX])] = true
		var key := "armor" if id else "shirt"
		var pattern: Array = HUMAN_FIT._layouts[key]
		var mounted: Array = HUMAN_FIT._layouts["rider-" + key]
		for surface: int in 3:
			var rows := mesh.surface_get_arrays(surface)
			var shapes := mesh.surface_get_blend_shape_arrays(surface)
			_check(mesh.surface_get_material(surface) == source.surface_get_material(surface) and
				rider.surface_get_material(surface) == source.surface_get_material(surface),
				label + "retains the material on foot and mounted")
			_geometry(rows, shapes, surface, pattern[2 + surface][0], label + str(surface))
			_geometry(rider.surface_get_arrays(surface), rider.surface_get_blend_shape_arrays(surface), surface,
				mounted[2 + surface][0], label + "seated " + str(surface))
		var held := HUMAN_FIT.for_outfit(rig, id, source, true)
		_check(held != mesh and HUMAN_FIT.for_rider(held) == rider,
			label + "only the free-standing cape gathers under a quiver")
		for surface: int in 3:
			_geometry(held.surface_get_arrays(surface), held.surface_get_blend_shape_arrays(surface),
				surface, pattern[2 + surface][0], label + "under sling " + str(surface))
		_check_lining(held, pattern, label + "under sling ")
		_check_lining(mesh, pattern, label)
		_check_lining(rider, mounted, label + "seated ")
		await process_frame
	_check(seen.size() >= 60 and seated.size() >= 60, rig + "keeps outfit-specific shoulders in both cuts")
	actor.apply_equipment_visuals({2: 5})
	_check(_cape(actor).mesh.surface_get_arrays(1) == shirt.surface_get_arrays(1),
		rig + " reloading the shirt after cache eviction restores the exact trim")

func _geometry(rows: Array, shapes: Array, surface: int, stations: PackedInt32Array, label: String) -> void:
	var vertices: PackedVector3Array = rows[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = rows[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = rows[Mesh.ARRAY_WEIGHTS]
	var uv: PackedVector2Array = rows[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = rows[Mesh.ARRAY_INDEX]
	_check(vertices.size() == SIZES[surface] and
		uv.size() == vertices.size() and indices.size() == TRIANGLES[surface] * 3,
		label + " complete mesh and trim coordinates")
	var count := vertices.size()
	_check(bones.size() == count * 8 and weights.size() == bones.size(), label + " eight influences")
	var valid := true
	var clasps := Vector2i.ZERO
	for i: int in count:
		var p := vertices[i]
		var total := 0.0
		var cloth := 0.0
		for slot: int in 8:
			var k := i * 8 + slot
			var w := weights[k]
			valid = valid and bones[k] >= 0 and bones[k] < 17 and w >= 0 and w <= 1
			total += w
			if bones[k] < 12:
				cloth += w
		valid = valid and absf(total - 1.0) < .001 and uv[i].is_finite()
		if surface == 1 and stations[i] >= STATIONS:
			valid = valid and cloth < .0001 and p.y > 1.36 and p.z > -.01
			for correction: Array in shapes:
				var pin: Vector3 = correction[Mesh.ARRAY_VERTEX][i]
				valid = valid and pin.y > 1.36 and pin.z > -.01 and pin.x * p.x > 0.0
			clasps[int(p.x > 0)] += 1
		if p.y < .70:
			valid = valid and cloth > .99
			for correction: Array in shapes:
				valid = valid and p == correction[Mesh.ARRAY_VERTEX][i]
	_check(valid, label + " normalized anchors, free hem and stable corrections")
	if surface == 1:
		_check(clasps == Vector2i(CLASPS / 2, CLASPS / 2), label + " one clasp on each shoulder")
	for shape: Array in [rows] + shapes:
		var v: PackedVector3Array = shape[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = shape[Mesh.ARRAY_NORMAL]
		var t: PackedFloat32Array = shape[Mesh.ARRAY_TANGENT]
		var good := v.size() == count and n.size() == count and t.size() == count * 4
		for i: int in count:
			var tangent := Vector3(t[4*i], t[4*i + 1], t[4*i + 2])
			good = good and v[i].is_finite() and absf(n[i].length_squared() - 1.0) < .001 and \
				absf(tangent.dot(n[i])) < .001 and absf(tangent.length_squared() - 1.0) < .001
		_check(good, label + " finite positions and orthonormal tangent frame")
		var area := INF
		for i: int in range(0, indices.size(), 3):
			var a := v[indices[i]]
			area = minf(area, (v[indices[i+1]] - a).cross(v[indices[i+2]] - a).length_squared())
		_check(area > 1.0e-16, label + " no collapsed faces")

func _check_lining(mesh: Mesh, layout: Array, label: String) -> void:
	for pose: int in range(-1, mesh.get_blend_shape_count()):
		var outside := {}
		var continuous := true
		var inner := 0
		var rim := 0
		for surface: int in 3:
			var rows: Array = mesh.surface_get_blend_shape_arrays(surface)[pose] if pose >= 0 \
				else mesh.surface_get_arrays(surface)
			var v: PackedVector3Array = rows[Mesh.ARRAY_VERTEX]
			var n: PackedVector3Array = rows[Mesh.ARRAY_NORMAL]
			# The archive groups common skin weights before outfit-specific
			# weights. A station can appear at different offsets on each side.
			var ids: PackedInt32Array = layout[2 + surface][0]
			for i: int in ids.size():
				var station := ids[i]
				if station >= STATIONS:
					continue # clasp
				if surface < 2:
					continuous = continuous and outside.get(station, v[i]) == v[i]
					outside[station] = v[i]
				elif station >= 0:
					rim += 1
					continuous = continuous and outside.get(station) == v[i]
				else:
					inner += 1
					var outer: Vector3 = outside.get(-1 - station, Vector3.ZERO)
					var offset := v[i] - n[i] * HUMAN_FIT.THICKNESS
					continuous = continuous and offset.distance_to(outer) < .000002
		_check(continuous and outside.size() == STATIONS and inner == STATIONS and rim == RIM,
			label + "sealed trim and lining, pose " + str(pose))

func _variants(actor: ReplicatedActor3D, label: String) -> void:
	var count := 0
	var emblems := 0
	for key: String in _equipment.models:
		if not key.begins_with("2:"):
			continue
		var model: Dictionary = _equipment.models[key]
		var id := int(key.get_slice(":", 1))
		actor.apply_equipment_visuals({2: id})
		if model.get("kind", "") == "pack":
			_check(not actor._cape_cloth.active, label + " pack disables the cape solver")
			continue
		var item := _cape(actor)
		if item == null:
			continue
		count += 1
		var mesh := item.mesh
		_check(item.get_blend_shape_count() == HUMAN_FIT.CORRECTIONS.size() and mesh.has_meta(HUMAN_FIT.REFERENCE),
			label + " " + key + " retains the fitted cape")
		if model.has("emblem"):
			emblems += 1
			var reference := HUMAN_FIT.mounted_source(mesh)
			var riding := HUMAN_FIT.for_rider(mesh)
			_check(mesh == HUMAN_FIT.for_outfit(label, 0, reference) and riding != null and
				ReplicatedActor3D.CapeEmblems._projected_mesh(riding) == riding,
				key + " uses the same geometry for embroidered and plain capes")
			_check(riding != null, key + " retains the outfit through the emblem projection")
			for shape: Mesh in [mesh, reference, riding]:
				if shape == null:
					continue
				for surface: int in 3:
					var arrays := shape.surface_get_arrays(surface)
					_check(arrays[Mesh.ARRAY_TEX_UV2] is PackedVector2Array and
						arrays[Mesh.ARRAY_TEX_UV2].size() == arrays[Mesh.ARRAY_VERTEX].size(),
						label + " " + key + " projects embroidery onto each mesh")
			var base := item.get_active_material(0) as StandardMaterial3D
			_check(base != null and base.detail_albedo != null and
				base.detail_albedo.resource_path == str(model.emblem), key + " has the requested emblem")
		await process_frame
	_check(count >= 40 and emblems >= 11, label + " tests all colors and emblems")

func _swap_while_riding(actor: ReplicatedActor3D, sex: String) -> void:
	var emblems := ReplicatedActor3D.CapeEmblems.enabled
	actor.apply_equipment_visuals({2: 5})
	actor.play_action(&"idle", true)
	actor.set_mount_state({"mode": "mounted", "mount_id": "moor_pony", "gait": "idle",
		"step_us": 600000}, _models)
	var visual := actor._mount_visual as Node3D
	_check(visual != null, sex + " mounts with the starter shirt")
	if visual == null:
		return
	visual.call("set_animation_tier", AnimationGate.Tier.FULL, AnimationGate.Tier.HALF, false, false)
	visual.set_process(false)
	var foot: Mesh
	for pair: Vector2i in [Vector2i(0, 5), Vector2i(184, 5), Vector2i(195, 5),
			Vector2i(195, 140), Vector2i(184, 140), Vector2i(0, 140), Vector2i(0, 151),
			Vector2i(0, 0), Vector2i(0, 5), Vector2i(209, 147), Vector2i(210, 147),
			Vector2i(211, 147), Vector2i(232, 147), Vector2i(235, 147), Vector2i(195, 141)]:
		var gear := {}
		if pair.x:
			gear[5] = pair.x
		if pair.y:
			gear[2] = pair.y
		actor.apply_equipment_visuals(gear)
		var label := "%s seated chest %d, back %d" % [sex, pair.x, pair.y]
		for tick: int in 3:
			visual.call("_process", STEP)
		var sources: Array = actor._cape_cloth.get("_mounted_sources")
		var driver := actor._cape_cloth.get("_mounted_fit") as RefCounted
		if pair.y in [0, 151]:
			_check(sources.is_empty() and driver == null, label + " releases the seated garment")
			continue
		var node := _cape(actor)
		_check(sources.size() == 1 and driver != null, label + " has one live cloth driver")
		if node == null or driver == null or sources.size() != 1:
			continue
		var source: Dictionary = sources[0]
		foot = source.mesh
		var expected := "%s-%d" % [sex, pair.x]
		_check(foot.get_meta(HUMAN_FIT.OUTFIT, "") == expected, label + " retains the correct standing fit")
		_check(source.node.get_ref() == node and node.mesh == source.fitted_mesh and
			node.mesh == ReplicatedActor3D.CapeEmblems.fitted_rider(foot), label + " uses the matching rider mesh")
		_check(bool(source.direct) == (pair.x != 0), label + " fits the current chest")
		_check((driver.get("_positions") as PackedVector3Array).size() ==
			(5494 if pair.x else 11523), label + " solves the right garment")
		_check(is_equal_approx(node.get_blend_shape_value(0), 1.0), label + " holds both reins")
		if pair.y == 147:
			# Studs on the starter jacket and plates at the right shoulder
			# could break through the blood drop while the rider held the reins.
			var rig := actor.get_skeleton()
			var spine := rig.find_bone("spine_03")
			var frame := (rig.get_bone_global_pose(spine) * node.skin.get_bind_pose(12)).affine_inverse()
			var jacket := actor._equipment_nodes[5][0] as MeshInstance3D
			var fabric := _shell_depth(rig, node, frame, true)
			var armor := _shell_depth(rig, jacket, frame, true)
			for i: int in fabric.size():
				_check(is_finite(fabric[i]) and is_finite(armor[i]) and armor[i] - fabric[i] > HUMAN_FIT.THICKNESS,
					"%s shoulder sample %d leaves room for the lining" % [label, i])
		if pair.y == 5 and pair.x in [0, 195]:
			_mounted_draw(visual, node, label)
		if pair.y in [140, 141]:
			var material := node.get_active_material(0) as StandardMaterial3D
			for state: bool in [false, true]:
				ReplicatedActor3D.CapeEmblems.set_enabled(state)
				_check(material != null and material.detail_enabled == state and node.mesh == source.fitted_mesh,
					label + " toggles embroidery without replacing the mesh")
		await process_frame
	actor.set_mount_state({}, _models)
	var on_foot := _cape(actor)
	_check(on_foot != null and on_foot.mesh == foot and not on_foot.has_meta("cape_mounted_attachment")
		and on_foot.get_blend_shape_count() == HUMAN_FIT.CORRECTIONS.size(), sex + " dismount restores the last outfit and bow clearance")
	if on_foot != null:
		_check(is_zero_approx(HUMAN_FIT.bow_amount(on_foot)) and
			is_zero_approx(HUMAN_FIT.stock_amount(on_foot)), sex + " releases the reins on dismount")
	ReplicatedActor3D.CapeEmblems.set_enabled(emblems)

func _mounted_draw(visual: Node3D, node: MeshInstance3D, label: String) -> void:
	visual.call("play_action", &"ranged_hold", true)
	var last := 1.0
	var partial := false
	for tick: int in 10:
		visual.call("_process", STEP)
		var value := node.get_blend_shape_value(0)
		_check(value >= 0.0 and value <= last, label + " lifts the tabs before the elbow")
		partial = partial or (value > 0.0 and value < 1.0)
		last = value
	_check(partial and is_zero_approx(last), label + " eases into a mounted draw")
	visual.call("play_action", &"cast_channel", true)
	visual.call("_process", STEP)
	_check(is_zero_approx(node.get_blend_shape_value(0)), label + " keeps clearance between gestures")
	visual.call("play_action", &"idle", true)
	partial = false
	for tick: int in 15:
		visual.call("_process", STEP)
		var value := node.get_blend_shape_value(0)
		_check(value <= 1.0 and value >= last, label + " settles on return")
		partial = partial or (value > 0.0 and value < 1.0)
		last = value
	_check(partial and is_equal_approx(last, 1.0), label + " settles when both hands return")

## The heel of a tall boot used to pull all three strips back by more than
## a foot in one frame. Sample the running turn on both sides at 120 Hz.
func _check_hem(actor: ReplicatedActor3D, rig: String) -> void:
	var cloth := actor._cape_cloth
	var player := actor.animation_player
	var skeleton := actor.get_skeleton()
	const DT := 1.0 / 120.0
	for top: int in [0, 184]:
		for shins: bool in [false, true]:
			var gear := {2: 5}
			if top:
				gear[5] = top
			if shins:
				gear.merge({4: 239, 6: 114})
			var label := "%s top %d leg armor %s " % [rig, top, shins]
			actor.apply_equipment_visuals(gear)
			var hem := cloth.get("_hem") as HUMAN_FIT.Hem
			_check(hem != null and hem.armor == (top != 0), label + "uses the correct pattern")
			if hem == null:
				continue
			_check((hem.guards != null) == shins and (hem.shoes != null) == shins,
				label + "samples only worn gear")
			if shins:
				_check(hem.guards.ends.size() > 3 and hem.shoes.ends.size() > 3,
					label + "retains weighted samples at the rear of both pieces")
			actor.set_cape_cloth_allowed(false)
			var held: PackedVector3Array = _stats(actor).controls
			cloth.call("hold_approved_idle")
			_check(held == _stats(actor).controls, label + "the sleeping pose does not accumulate pressure")
			actor.set_cape_cloth_allowed(true)
			var points := _samples(skeleton)
			actor._presentation_speed = 0.0
			actor.play_action(&"idle", true)
			cloth.active = false
			for i: int in 25:
				player.advance(DT)
				cloth.call("_process_modification_with_delta", DT)
			actor._presentation_speed = 5.0
			cloth.active = true
			actor.play_action(&"run")
			cloth.active = false
			var previous := _posed(skeleton, points, "free")
			var worst := 0.0
			var start := actor.global_position
			for i: int in 190:
				player.advance(DT)
				actor.global_position += actor.global_basis * Vector3(0, 0, -5.0 * DT)
				cloth.call("_process_modification_with_delta", DT)
				var current := _posed(skeleton, points, "free")
				worst = maxf(worst, _points_error(previous, current))
				previous = current
			_check(worst > .005 and worst < .080, label + "moves smoothly, largest step " + str(worst))
			actor.global_position = start
			actor._presentation_speed = 0.0
			cloth.call("reset")
	actor.apply_equipment_visuals({2: 5})
	actor.play_action(&"idle", true)
	cloth.active = true


func _preview_hem(actor: ReplicatedActor3D, rig: String) -> void:
	var cloth := actor._cape_cloth
	var player := actor.animation_player
	var start := actor.process_mode
	actor.set_outfit_preview_paused(false)
	for armored: bool in [false, true]:
		var shirt := {2: 5}
		var boots := {2: 5, 4: 239, 6: 114}
		actor.apply_equipment_visuals(boots if armored else shirt)
		cloth.active = true
		actor.play_action(&"combat_idle", true)
		for tick: int in 60:
			player.advance(STEP)
			cloth.call("_process_modification_with_delta", STEP)
		actor.process_mode = Node.PROCESS_MODE_DISABLED
		actor.set_outfit_preview_paused(true)
		var time := player.current_animation_position
		_check(_fallback(_stats(actor)), rig + " uses the live solver for an unarmed guard")
		var first: PackedVector3Array = _stats(actor).controls.duplicate()
		var second := PackedVector3Array()
		for i: int in 3:
			actor.apply_equipment_visuals(shirt if armored else boots)
			actor.set_outfit_preview_paused(true)
			var change: PackedVector3Array = _stats(actor).controls
			if i == 0:
				second = change.duplicate()
				var travel := 0.0
				for j: int in 12:
					var delta := change[j] - first[j]
					_check(absf(delta.x) < .000002 and absf(delta.y) < .000002
						and (j % 4 != 0 or absf(delta.z) < .000002),
						rig + " gear changes only the depth of the free fabric")
					travel = maxf(travel, delta.z if armored else -delta.z)
				_check(travel > .005, rig + " the cloth follows the leg armor in both directions")
			actor.set_outfit_preview_paused(true)
			_check(second == _stats(actor).controls, rig + " held clearance is repeatable")
			actor.apply_equipment_visuals(boots if armored else shirt)
			actor.set_outfit_preview_paused(true)
			_check(first == _stats(actor).controls and time == player.current_animation_position,
				rig + " restoring the outfit restores its exact held pose")
		actor.step_outfit_preview(STEP)
		# Flush the queued step in this manual fixture like a frame in the viewport.
		cloth.call("_process_modification_with_delta", STEP)
		var advanced: PackedVector3Array = _stats(actor).controls.duplicate()
		_check(advanced != first and player.current_animation_position != time, rig + " a single step advances the fold")
		actor.set_outfit_preview_paused(true)
		_check(_stats(actor).controls == advanced, rig + " the preview holds the advanced fold")
		actor.process_mode = start
		actor.set_outfit_preview_paused(false)
	actor.apply_equipment_visuals({2: 5})
	actor.play_action(&"idle", true)


func _held_strides(actor: ReplicatedActor3D, rig: String) -> void:
	for torso: int in [0, 184]:
		var profile := "armour" if torso else "wardrobe"
		for item: int in [114, 164]:
			var gear := {0: item, 2: 5}
			if torso:
				gear[5] = torso
			actor.apply_equipment_visuals(gear)
			var stats := _sample(actor, &"run", .27, 1.0, true)
			var label := "%s %s %d " % [rig, profile, item]
			var expected := "Human_Run_Hold_L" if item == 164 else "Human_Run_Hold_R"
			_check(stats.clip == expected, label + "keeps the hand-specific grip")
			_check(not stats.fallback and stats.motion_profile == profile,
				label + "uses the same outfit's approved stride")

func _reach_and_bend(actor: ReplicatedActor3D, rig: String) -> void:
	var cloth := actor._cape_cloth
	var skeleton := actor.get_skeleton()
	var player := actor.animation_player
	var phases := {&"cast_aggressive": .5625, &"harvest": .75, &"emote_tumble": .75,
		&"emote_flag": .6875, &"stand": .375}
	for item: int in [0, 195]:
		actor.apply_equipment_visuals({2: 5, 5: item} if item else {2: 5})
		var cape := _cape(actor)
		if cape == null or cape.get_blend_shape_count() != HUMAN_FIT.CORRECTIONS.size():
			return
		for action: StringName in phases:
			actor.play_action(action, true)
			_sample(actor, action, phases[action] * player.current_animation_length)
			var label := "%s %d %s" % [rig, item, action]
			_check(actor.current_action == action and is_equal_approx(cape.get_blend_shape_value(1), 1.0),
				label + " raises the moving shoulder")
			# Inspect the final skin matrices. A large rise of the waist control
			# used to pull the fabric through the back in these exact poses.
			var motion := cloth.get("_approved_player") as RefCounted
			var spine: Transform3D = motion.call("skin_frame", skeleton)
			for link: int in [1, 5, 9]:
				var bone := skeleton.find_bone(cape.skin.get_bind_name(link))
				if bone < 0:
					bone = cape.skin.get_bind_bone(link)
				var frame := skeleton.get_bone_global_pose(bone) * cape.skin.get_bind_pose(link)
				var offset := spine.affine_inverse() * frame.origin
				_check(absf(offset.x) < .11 and offset.y < .07 and offset.z < .13,
					label + " yoke stays on back, offset " + str(offset))
		actor.play_action(&"idle", true)
		_check(is_zero_approx(cape.get_blend_shape_value(1)) and is_equal_approx(cape.get_blend_shape_value(2), 1.0),
			rig + " idle relaxes the cloth")
		actor.play_action(&"run", true)
		_check(is_zero_approx(cape.get_blend_shape_value(2)), rig + " running uses the wider shoulder fit")
		cloth.active = true
		actor.play_action(&"idle")
		for tick: int in 32:
			player.advance(STEP)
			cloth.call("_process_modification_with_delta", STEP)
			var seated := cape.get_blend_shape_value(2)
			if tick == 1:
				_check(is_zero_approx(seated), rig + " the shoulders finish lowering before the cape settles")
			if tick == 31:
				_check(is_equal_approx(seated, 1.0), rig + " cape settles after movement")

	# Repeat in the normal blend path, then put the actor to sleep during it.
	actor.set_cape_cloth_allowed(true)
	cloth.active = true
	actor.play_action(&"attack_primary")
	cloth.call("_process_modification_with_delta", STEP)
	var amount := _cape(actor).get_blend_shape_value(1)
	_check(amount > 0.0 and amount < 1.0, rig + " first arm sweep eases in")
	actor.set_cape_cloth_allowed(false)
	_check(is_equal_approx(_cape(actor).get_blend_shape_value(1), 1.0), rig + " sleeping modifier finishes the blend")
	actor.apply_equipment_visuals({2: 140, 5: 184})
	_check(is_equal_approx(_cape(actor).get_blend_shape_value(1), 1.0), rig + " swapping a torso mid-strike retains the fit")
	actor.play_action(&"run")
	_check(is_zero_approx(_cape(actor).get_blend_shape_value(1)), rig + " distant actor can relax")
	actor.set_cape_cloth_allowed(true)
	actor.play_action(&"idle", true)

## A runner's knee can rise while the waist catches on the belt. The
## fold should curve around the legs and leave the hem free to trail.
func _test_folds() -> void:
	var rest := PackedVector3Array()
	rest.resize(12)
	var still := rest.duplicate()
	HUMAN_FIT.fit_drape(still, .031, 0.0, false)
	_check(still == rest, "a relaxed recorded pose keeps the original drape")
	for simulated: bool in [true, false]:
		var pose := rest.duplicate()
		for chain: int in 3:
			var side := float(chain - 1)
			pose[chain * 4 + 1] = Vector3(.14 * side, -.167, -.142)
			pose[chain * 4 + 2] = Vector3(.21 * side, .221, -.105)
			pose[chain * 4 + 3] = Vector3(.35 * side, .04, -.55)
		HUMAN_FIT.fit_drape(pose, -.031, 0.0, simulated)
		for chain: int in 3:
			var waist := pose[chain * 4 + 1]
			var knee := pose[chain * 4 + 2]
			var hem := pose[chain * 4 + 3]
			_check(pose[chain * 4] == Vector3.ZERO, "trailing cloth leaves the clasp fixed")
			_check(waist.z < -.012 and absf(waist.x) < .046, "the waist follows the belt")
			_check(knee.y - waist.y < .16 and knee.z < waist.z - .08, "the running fold opens")
			_check(hem.z < knee.z - .10 and hem.y > .12 and absf(hem.x) < .18,
				"the lower edge lifts clear of the heels without snapping sideways")
	var compressed := rest.duplicate()
	compressed[5] = Vector3(.034, -.014, .082)
	HUMAN_FIT.fit_drape(compressed, -.029, 0.0, false)
	_check(compressed[5].z < -.01, "the nearer hip protects the belt on a turn")

func _lower_bow() -> void:
	# Measured at the first tick of lowering a bow on the Noble plate.
	for side: int in [0, 2]:
		var fall := Vector3(-.066 if side == 0 else .066, -.0084, .02594)
		var folded := HUMAN_FIT.forward_limit(fall, side, .92)
		_check(folded < -.04, "dropped shoulder keeps the corner outside the plate")
		_check(is_zero_approx(HUMAN_FIT.forward_limit(fall, side)), "relaxed shoulder releases the yoke")
		_check(is_equal_approx(HUMAN_FIT.forward_limit(fall, side, .46), folded * .5),
			"slack follows the pose weight")
		fall.x = -fall.x
		_check(is_zero_approx(HUMAN_FIT.forward_limit(fall, side, 1.0)), "inward swing stays free")
		fall.z = -.12
		fall.x = -fall.x
		_check(is_zero_approx(HUMAN_FIT.forward_limit(fall, side, 1.0)), "backward swing stays free")

func _draw_transition(actor: ReplicatedActor3D, label: String) -> void:
	var cloth := actor._cape_cloth
	var cape := _cape(actor)
	if cape == null or cape.get_blend_shape_count() != HUMAN_FIT.CORRECTIONS.size():
		return
	cloth.active = true
	for action: StringName in [&"emote_greet", &"ranged_hold", &"attack_primary", &"idle"]:
		actor.play_action(action)
		for i: int in 24:
			actor.animation_player.advance(STEP)
			actor._weapon_carry.call("_process_modification_with_delta", STEP)
			cloth.call("_process_modification_with_delta", STEP)
			var draw := HUMAN_FIT.bow_amount(cape)
			var reach := cape.get_blend_shape_value(1)
			var seated := cape.get_blend_shape_value(2)
			_check(draw >= 0.0 and reach >= 0.0 and seated >= 0.0 and draw + reach + seated <= 1.00001
				and is_zero_approx(HUMAN_FIT.stock_amount(cape)),
				label + " bow, arm, and rest poses stay normalized")
		var expected := 1.0 if action in [&"emote_greet", &"attack_primary"] else 0.0
		_check(is_equal_approx(cape.get_blend_shape_value(1), expected), label + " reach settles for " + str(action))
		_check(is_equal_approx(HUMAN_FIT.bow_amount(cape), 1.0 if action == &"ranged_hold" else 0.0),
			label + " draw settles for " + str(action))

	# Releasing a paused draw must give its room back, even when the
	# current action already finished blending while aiming.
	cloth.active = false
	for current: StringName in [&"idle", &"attack_primary"]:
		cloth.call("set_cape_draw", 1.0)
		cloth.call("set_cape_action", current, 0.0)
		var channel := 2 if current == &"idle" else 1
		_check(is_zero_approx(cape.get_blend_shape_value(channel)), label + " draw takes priority")
		cloth.call("set_cape_draw", .32)
		_check(is_equal_approx(cape.get_blend_shape_value(channel), .68), label + " releasing returns room")
		cloth.call("set_cape_draw", 0.0, .75)
		_check(is_zero_approx(HUMAN_FIT.bow_amount(cape)) and
			is_equal_approx(cape.get_blend_shape_value(channel), .25), label + " stock replaces the draw")
		cloth.call("set_cape_draw", 0.0)
		_check(is_equal_approx(cape.get_blend_shape_value(channel), 1.0), label + " recovers after draw")
	cloth.active = true

func _draw(actor: ReplicatedActor3D, label: String) -> void:
	for bow: int in [164, 165, 170, 183, 188]:
		var gear := {0: bow, 2: 5}
		actor.apply_equipment_visuals(gear)
		_draw_transition(actor, label + str(bow))
		for state: StringName in [&"idle", &"ranged_draw", &"ranged_hold", &"ranged_attack", &"idle"]:
			actor.play_action(state, true)
			for i: int in 30:
				if state == &"ranged_hold" and i % 5 == 0:
					gear[2] = 140 if i < 20 else 5
					if i < 15:
						gear[5] = 184 if i < 10 else 195
					else:
						gear.erase(5)
					actor.apply_equipment_visuals(gear)
					_check(is_equal_approx(HUMAN_FIT.bow_amount(_cape(actor)), 1.0),
						label + " swapping a cape or torso at full draw keeps shoulder clearance")
				actor.animation_player.advance(STEP)
				actor._advance_facing_offset(STEP)
				actor._weapon_carry.call("_process_modification_with_delta", STEP)
				var aim := float(actor._weapon_carry.call("bow_aim_weight"))
				_check(is_equal_approx(HUMAN_FIT.bow_amount(_cape(actor)), aim),
					label + " shoulder clearance follows the bow through " + state)
		_check(is_zero_approx(HUMAN_FIT.bow_amount(_cape(actor))), label + " shoulder settles after release")
		actor.play_action(&"ranged_hold", true)
		actor._weapon_carry.call("_process_modification_with_delta", 1.0)
		actor.apply_equipment_visuals({2: 5})
		_check(is_zero_approx(HUMAN_FIT.bow_amount(_cape(actor))), label + " removing a drawn bow resets the cape")
