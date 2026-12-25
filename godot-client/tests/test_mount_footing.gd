extends SceneTree
## Check floor contact from the visible skinned paws. Sample the actual
## mounted pose, including coat changes, without moving the player's origin.
const Stage := preload("res://prototypes/rl_heads/rl_head_stage.gd")
const Coats := preload("res://src/mounts/mount_coats.gd")
const SAMPLES := 32
const RAPTOR := "jadefeather_raptor"
const TORTOISE := "crystalback_tortoise"
var checks := 0
var failures := 0
var worst := 0.0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures < 10:
			push_error(message)


func _paws(actor: ReplicatedActor3D) -> Array[Dictionary]:
	var rig := actor.get_skeleton()
	var data: Array[Dictionary] = []
	for part: MeshInstance3D in actor.get_node("NativeModel").find_children("*", "MeshInstance3D", true, false):
		if part.skin == null or part.mesh == null or not part.visible:
			continue
		var joints := PackedInt32Array()
		for i in part.skin.get_bind_count():
			var joint := rig.find_bone(part.skin.get_bind_name(i))
			joints.append(joint if joint >= 0 else part.skin.get_bind_bone(i))
		for surface in part.mesh.get_surface_count():
			var arrays := part.mesh.surface_get_arrays(surface)
			if arrays[Mesh.ARRAY_BONES] == null:
				continue
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var sole := PackedInt32Array()
			for i in points.size():
				if points[i].y <= .08:
					sole.append(i)
			if sole.is_empty():
				continue
			@warning_ignore("integer_division")
			var count: int = arrays[Mesh.ARRAY_BONES].size() / points.size()
			data.append({"ids": sole, "points": points, "skin": part.skin, "bones": joints,
				"indices": arrays[Mesh.ARRAY_BONES], "weights": arrays[Mesh.ARRAY_WEIGHTS], "count": count})
	return data


## A single low claw can hide a floating paw. For the tortoise, also
## check each contact separately and every claw's actual skin weights.
func _claws(paws: Array[Dictionary], legs: Array[Dictionary], label: String) -> Dictionary:
	var joints := {}
	var result := {}
	for leg: Dictionary in legs:
		joints[leg.name] = leg.chain[2]
	for item in paws:
		var points: PackedVector3Array = item.points
		for vertex: int in item.ids:
			var point := points[vertex]
			if point.y > .025 or absf(point.x) < .3:
				continue
			var name := ("fore_" if point.z > 0.0 else "hind_") + ("l" if point.x > 0.0 else "r")
			var rigid := false
			for slot: int in item.count:
				var j: int = vertex * item.count + slot
				var index: int = item.indices[j]
				if item.weights[j] >= .99999 and item.bones[index] == joints[name]:
					rigid = true
					if not result.has(name) or point.y < result[name].point.y:
						result[name] = {"joint": joints[name], "bind": item.skin.get_bind_pose(index), "point": point}
			_check(rigid, label + " " + name + " claw ownership")
	_check(result.size() == 4, label + " all four soles")
	return result


func _lowest(paws: Array[Dictionary], rig: Skeleton3D) -> float:
	var floor_y := INF
	for item in paws:
		var skin: Skin = item.skin
		var poses: Array[Transform3D] = []
		for i in skin.get_bind_count():
			poses.append(rig.global_transform * rig.get_bone_global_pose(item.bones[i]) * skin.get_bind_pose(i))
		var points: PackedVector3Array = item.points
		var weights: PackedFloat32Array = item.weights
		var indices: PackedInt32Array = item.indices
		var count: int = item.count
		for vertex: int in item.ids:
			var height := 0.0
			for slot in count:
				var j := vertex * count + slot
				if weights[j] > 0:
					height += (poses[indices[j]] * points[vertex]).y * weights[j]
			floor_y = minf(floor_y, height)
	return floor_y


func _measure(actor: ReplicatedActor3D, models: Dictionary, id: String, coat: String) -> void:
	var origin := actor.global_transform
	var label := id + " " + coat
	for pace in 4:
		actor._presentation_speed = [0.0, 1.5, 7.5, 14.0][pace]
		var gait: String = ["cruise", "walk", "cruise", "burst"][pace]
		actor.set_mount_state({"mode":"mounted", "mount_id":id, "gait":gait, "coat_id":coat}, models)
		actor.play_action([&"idle", &"walk", &"run", &"run"][pace], true)
		var visual: Variant = actor._mount_visual
		visual.set_process(false)
		visual._process(0.0)
		_check(visual.coat.current == coat, label + " applied")
		var clip: String = visual.profile.clips[visual.action]
		var duration: float = visual.profile.get("cycleLengths", {}).get(
			visual.action, visual.pony.animation_player.get_animation(clip).length)
		var paws := _paws(visual.pony)
		_check(not paws.is_empty(), label + " has skinned feet")
		var claws := {}
		if id == TORTOISE:
			claws = _claws(paws, visual.locomotion.legs, label)
		var airborne := id == "golden_plains_horse" and pace == 3
		var peak := -INF
		var seated := PackedFloat32Array()
		var suspension := 0
		for sample in SAMPLES:
			visual.elapsed = duration * sample / SAMPLES
			visual._process(0.0)
			var rig: Skeleton3D = visual.pony.get_skeleton()
			var y := _lowest(paws, rig) - origin.origin.y
			for name: String in claws:
				if visual.locomotion.last_targets[name].support:
					var sole: Dictionary = claws[name]
					var joint := rig.global_transform * rig.get_bone_global_pose(sole.joint)
					var contact: Vector3 = joint * sole.bind * sole.point
					_check(absf(contact.y - origin.origin.y) < .0001, label + " " + name + " support")
			peak = maxf(peak, y)
			var recovering := false
			if id == RAPTOR:
				var saddle := rig.global_transform * rig.get_bone_global_pose(visual.saddle)
				seated.append(saddle.origin.y)
				if pace == 3:
					var exchange := fposmod(float(sample) / SAMPLES - .035 + .25, .50) - .25
					recovering = absf(exchange) < .082
					_check(y > -.001 and y < .020, label + " running stride")
					if y > .006:
						suspension += 1
				if sample == 0:
					# Re-present a paused frame. Optimised tracks must not
					# accumulate the extra weight shift on repeated seeks.
					visual._process(0.0)
					var repeated := rig.global_transform * rig.get_bone_global_pose(visual.saddle)
					_check(saddle.is_equal_approx(repeated), label + " stable seat on repeated seek")
					_check(absf(_lowest(paws, rig) - origin.origin.y - y) < .00001, label + " stable paws")
			if id == "giant_rat":
				# The paired trot and staggered bound lift all paws briefly.
				# Check their actual floor envelope as well as the time aloft.
				_check(y > -.001 and y < [.001, .001, .008, .016][pace], label + " rat paw clearance")
				if y > .001:
					suspension += 1
					recovering = true
			if not airborne and not recovering:
				var tolerance := .0001 if id == TORTOISE else .006
				_check(absf(y) < tolerance, "%s %s frame %d floor %f" % [label, gait, sample, y])
				worst = maxf(worst, absf(y))
			_check(actor.global_transform.is_equal_approx(origin), label + " player position")
		if id == RAPTOR:
			var travel := seated[0]
			var lowest := seated[0]
			for height in seated:
				travel = maxf(travel, height)
				lowest = minf(lowest, height)
			travel -= lowest
			_check(travel > [.003, .014, .017, .025][pace] and travel < [.008, .022, .026, .035][pace],
				label + " weight shift follows the stride")
			if pace == 3:
				_check(peak > .010 and suspension >= 2 and suspension <= 8, label + " brief recovery")
		if id == "giant_rat" and pace >= 2:
			_check(peak > (.004 if pace == 2 else .010), label + " rat stride has flight")
			_check(suspension >= 2 and suspension <= 10, label + " brief rat suspension")
		if airborne:
			_check(peak > .25, label + " retains gallop flight")


func _run() -> void:
	var models: Dictionary = Stage.data("models").models
	var actor := ReplicatedActor3D.new()
	root.add_child(actor)
	var issues := actor.configure({"actor_id":42, "x":0, "y":0, "rotation":0, "kind":1, "name":""},
		CoordinateAdapter.new({"walkingHeight":0.0}), models.luminous_male, Stage.data("animation"), Stage.data("equipment"))
	_check(issues.is_empty(), "Mounted rider")
	actor.set_process(false)
	actor.set_physics_process(false)
	for id in [TORTOISE, "golden_plains_horse", "giant_rat", RAPTOR]:
		for coat in Coats.IDS:
			_measure(actor, models, id, coat)
		_measure(actor, models, id, "original")
		actor.set_mount_state({}, models)
		await process_frame
	actor.queue_free()
	await process_frame
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	await process_frame
	print("MOUNT FOOTING ", checks, " checks, ", failures, " failures, largest planted error ", worst)
	quit(int(failures > 0))
