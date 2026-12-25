extends SceneTree
const Draft := preload("res://src/dev/giant_rat_mount_draft.gd")
var failures := 0
var checks := 0
var max_rider_error := 0.0
var max_cape_error := 0.0
var min_surface_y := INF
var min_sole_y := INF
var max_rein_error := 0.0
var max_face_error := 0.0
var max_distal_tail_z := -INF

func _init() -> void: call_deferred("run")

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		if failures <= 8: push_error(message)

func run() -> void:
	var models: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json")).models
	var equipment: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/equipment.json"))
	check(preload("res://src/mounts/mount_profiles.gd").supports("giant_rat"), "Giant Rat uses the normal mount catalogue")
	check(FileAccess.get_sha256(models.giant_rat.scene) == "b56cee206633951022b41492051da4f36b083d762918d03e18c186385b51d81d", "dedicated riding rat with checked bind, texture, silhouette and native clips")
	for body: String in ["luminous_male", "luminous_female"]:
		var actor := ReplicatedActor3D.new()
		root.add_child(actor)
		var errors := actor.configure({"actor_id":42,"x":0,"y":0,"rotation":0,"kind":1,"name":"", "equipment_visuals":{"2":5}},
			CoordinateAdapter.new({"walkingHeight":0.0}),models[body],JSON.parse_string(FileAccess.get_file_as_string(models[body].animationMap)),equipment)
		check(errors.is_empty(), "canonical equipped rider configures")
		actor.set_process(false);actor.set_physics_process(false)
		actor.apply_render_quality(ActorRenderQuality.Quality.HIGH, false)
		var authority := actor.global_transform
		var native := actor.get_node("NativeModel") as Node3D
		var original := native.transform
		errors = Draft.attach(actor, models)
		check(errors.is_empty(), "Giant Rat draft attaches: " + str(errors))
		if not errors.is_empty(): actor.free();continue
		var visual: Variant = actor._mount_visual
		visual.set_process(false)
		check(visual.tack.triangle_count == 638, "uses the complete imported saddle")
		check(visual.pony.animation_player.has_animation("Idle_A") and visual.pony.animation_player.has_animation("Walk") \
			and visual.pony.animation_player.has_animation("Trot") and visual.pony.animation_player.has_animation("Jog"), "all four mount loops import")
		var sk := visual.pony.get_skeleton() as Skeleton3D
		var mesh := visual.pony.get_node("NativeModel").find_children("*","MeshInstance3D",true,false)[0] as MeshInstance3D
		var arrays := mesh.mesh.surface_get_arrays(0)
		_check_muzzle(sk, visual.bridle_paths)
		var girths := _girths(visual.tack)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var influences := joints.size() / points.size()
		var bind_bones := PackedInt32Array()
		for bind: int in mesh.skin.get_bind_count():
			var bone := sk.find_bone(mesh.skin.get_bind_name(bind))
			bind_bones.append(bone if bone >= 0 else mesh.skin.get_bind_bone(bind))
		var face_ids := {}
		var tail_ids := {}
		var head_bind := bind_bones.find(sk.find_bone("head"))
		check(sk.get_bone_count() == 34 and bind_bones.size() == 34, "all joints import")
		check(influences == 8 and joints.size() == weights.size(), "native eight-influence skin")
		check(points.size() == 11257 and arrays[Mesh.ARRAY_INDEX].size() == 16866 * 3, "complete riding mesh")
		for index: int in points.size():
			var weight := 0.0
			for slot in influences:
				weight += weights[index * influences + slot]
			check(absf(weight - 1.0) < .0002, "joint weights survive import")
			# Witness regions in native bind space. These include the incisors,
			# both eyes and the end of the eleventh tail segment.
			var p := points[index]
			if p.z > 1.30 and p.y > 1.14:
				face_ids[index] = true
			if p.z < -2.80:
				tail_ids[index] = true
		check(face_ids.size() == 1681, "fixed facial witnesses survive import")
		check(tail_ids.size() == 55, "distal tail witnesses survive import")
		check(head_bind >= 0, "native head binding imports")
		for gait: String in ["idle","walk","cruise","burst","idle"]:
			Draft.pace(actor,gait)
			actor._presentation_speed = 0.0 if gait == "idle" else (10.0 if gait == "burst" else (1.5 if gait == "walk" else 7.5))
			actor.play_action(&"idle" if gait == "idle" else (&"walk" if gait == "walk" else &"run"),true)
			var expected: String = {"walk": "walk", "cruise": "trot", "burst": "gallop"}.get(gait, "idle")
			for frame: int in 90:
				visual._process(1.0/60.0)
				if frame == 1:
					check(visual.action == expected, "rider plays the correct loop for " + gait)
				check(actor.global_transform.is_equal_approx(authority), "rider fit preserves authoritative position")
				for error: float in visual.pose.last_errors.values(): max_rider_error=maxf(max_rider_error,error)
				for side: String in ["l","r"]:
					var line: PackedVector3Array = visual.reins.last_points[side]
					max_rein_error=maxf(max_rein_error,visual.reins.to_global(line[-1]).distance_to(visual.reins.grip_world(actor.get_skeleton(),side)))
				var cape: Dictionary = actor._cape_cloth.call("approved_motion_stats")
				var fit: Dictionary = cape.get("mounted", {})
				check(cape.get("mounted_ready", false) and not fit.is_empty(), "cape follows the mounted surface")
				max_cape_error = maxf(max_cape_error, float(fit.get("gap_m", INF)))
				check(float(fit.get("strain", INF)) < 1.8, "cape stays within its material limit")
				if frame % 10 == 0:
					var transforms: Array[Transform3D] = []
					for bind: int in bind_bones.size(): transforms.append(sk.global_transform*sk.get_bone_global_pose(bind_bones[bind])*mesh.skin.get_bind_pose(bind))
					var belly := PackedVector3Array()
					belly.resize(points.size())
					var seat: Transform3D = visual.tack.global_transform.affine_inverse()
					for index: int in points.size():
						var p := Vector3.ZERO
						for slot: int in influences:
							var at := index*influences+slot
							if weights[at]>0.0: p += (transforms[joints[at]]*points[index])*weights[at]
						belly[index] = seat * p
						var y := actor.to_local(p).y
						if face_ids.has(index): max_face_error=maxf(max_face_error,p.distance_to(transforms[head_bind]*points[index]))
						if tail_ids.has(index): max_distal_tail_z=maxf(max_distal_tail_z,(sk.global_transform.affine_inverse()*p).z)
						min_surface_y=minf(min_surface_y,y)
						if points[index].y<.045 and points[index].x>-.70 and points[index].z>-.75: min_sole_y=minf(min_sole_y,y)
					_check_girths(belly, arrays[Mesh.ARRAY_INDEX], girths, gait)
		Draft.detach(actor)
		check(native.transform.is_equal_approx(original), "dismount restores the on-foot rider")
		check(actor._mount_visual == null, "draft detaches cleanly")
		actor.free()
	check(max_rider_error<.06, "hands and legs reach their riding targets")
	check(max_cape_error <= .00601, "cape stays within its contact allowance")
	check(max_rein_error<.0001, "reins remain connected to the hands")
	check(min_sole_y>-.003, "actual skinned paw soles stay clear of the floor")
	check(min_surface_y>-.006, "whole surface including the tail stays clear of the floor")
	check(max_face_error<.0001, "fixed mouth, cheek and chin surfaces follow the skull throughout every gait")
	check(max_distal_tail_z< -2.5, "the actual distal tail trails behind the rump in every gait")
	var result := {"checks":checks,"failures":failures,"max_rider_contact_error_metres":max_rider_error,
		"max_cape_contact_error_metres":max_cape_error,"max_rein_error_metres":max_rein_error,
		"min_sole_height_metres":min_sole_y,"min_surface_height_metres":min_surface_y,
		"max_facial_rigid_attachment_error_metres":max_face_error,"max_distal_tail_native_z_metres":max_distal_tail_z}
	var output := OS.get_environment("ELORIA_ARTIFACT_DIR")
	if not output.is_empty():
		DirAccess.make_dir_recursive_absolute(output)
		FileAccess.open(output.path_join("engine-checks.json"),FileAccess.WRITE).store_string(JSON.stringify(result,"  "))
	print("GIANT_RAT_MOUNT_CHECKS ",JSON.stringify(result))
	NativeAnimationImporter.clear();GlbSceneCache.clear()
	quit(1 if failures else 0)

# Cast from the inside out through the three parts of the girth. Use
# the deformed belly in the saddle's frame, including the shoulder fold.
func _outside(vertices: PackedVector3Array, indices: PackedInt32Array, start: Vector3, ray: Vector3) -> float:
	var far := -.1
	for i in range(0, indices.size(), 3):
		var a := vertices[indices[i]]
		var b := vertices[indices[i + 1]]
		var c := vertices[indices[i + 2]]
		if minf(a.z, minf(b.z, c.z)) > start.z or maxf(a.z, maxf(b.z, c.z)) < start.z:
			continue
		var hit = Geometry3D.ray_intersects_triangle(start, ray, a, b, c)
		if hit != null:
			far = maxf(far, start.distance_to(hit))
	return far

func _girths(tack: Node3D) -> Array[Vector3]:
	var straps := tack.get_child(0) as MeshInstance3D
	var data := straps.mesh.surface_get_arrays(0)
	var probes: Array[Vector3] = []
	for z: float in [-.034, .04, .115]:
		for x: float in [-.72, -.48, -.22, .0, .22, .48, .72]:
			var start := Vector3(.004, .88, z)
			var ray := Vector3(x, -.74, .0).normalized()
			var radius := _outside(data[Mesh.ARRAY_VERTEX], data[Mesh.ARRAY_INDEX], start, ray)
			check(radius > .33 and radius < .54, "continuous girth at " + str(Vector2(x, z)))
			probes.append(start + ray * radius)
	return probes

func _check_girths(points: PackedVector3Array, triangles: PackedInt32Array, probes: Array[Vector3], gait: String) -> void:
	for outer in probes:
		var start := Vector3(.004, .88, outer.z)
		var radius := _outside(points, triangles, start, (outer - start).normalized())
		var clearance := outer.distance_to(start) - radius
		check(radius > .21 and clearance > .001 and clearance < .065,
			"%s girth over fur at %s, clearance %f" % [gait, outer, clearance])

func _check_muzzle(sk: Skeleton3D, paths: Array) -> void:
	var socket := sk.get_node_or_null("Muzzle") as BoneAttachment3D
	check(socket != null and socket.bone_idx == sk.find_bone("head"), "filaments follow the head")
	if socket != null:
		var hairs := socket.get_node_or_null("Whiskers") as MeshInstance3D
		check(hairs != null and (sk.get_bone_global_rest(socket.bone_idx) * hairs.transform).is_equal_approx(Transform3D.IDENTITY),
			"whisker roots use the painted muzzle coordinates")
	check(paths.size() == 3, "noseband and two cheek pieces")
	for i in range(1, paths.size()):
		var strip: PackedVector3Array = paths[i]
		var axis := Vector3.ZERO
		for j in range(1, strip.size() - 1):
			axis += (strip[j] - strip[0]).cross(strip[j+1] - strip[0])
		check(absf(axis.normalized().y) > .90, "leather sits flat against the cheek")
