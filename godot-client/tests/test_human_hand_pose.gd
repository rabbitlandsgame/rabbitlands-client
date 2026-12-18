extends SceneTree
## Fixed physical fingertip/palm landmarks on the imported Human meshes.
## Compare the actual four-weight surface, including vertices partly owned by
## the hand, rather than claiming closure from animated bone-tip positions.
const HAND := preload("res://src/actors/human_hand_pose.gd")
const POLISH := preload("res://src/actors/human_locomotion_polish.gd")
var checks := 0
var failures := 0
var metrics: Array = []

func _init() -> void: run.call_deferred()

func expect(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func snapshot(animation: Animation) -> Array:
	var values: Array = [animation.length, animation.loop_mode, animation.step]
	for marker: StringName in animation.get_marker_names():
		values.append([marker, animation.get_marker_time(marker), animation.get_marker_color(marker)])
	for track: int in animation.get_track_count():
		var row: Array = [animation.track_get_path(track), animation.track_get_type(track),
			animation.track_get_interpolation_type(track), animation.track_get_interpolation_loop_wrap(track), animation.track_is_enabled(track)]
		for key: int in animation.track_get_key_count(track):
			row.append([animation.track_get_key_time(track,key), animation.track_get_key_value(track,key), animation.track_get_key_transition(track,key)])
		values.append(row)
	return values

func copy_clip(source: Animation) -> Animation:
	var result := Animation.new()
	result.length = source.length; result.loop_mode = source.loop_mode; result.step = source.step
	for track: int in source.get_track_count(): source.copy_track(track,result)
	for marker: StringName in source.get_marker_names():
		result.add_marker(marker,source.get_marker_time(marker)); result.set_marker_color(marker,source.get_marker_color(marker))
	return result

func asset_snapshot(mesh: MeshInstance3D, rig: Skeleton3D) -> Array:
	var values: Array = []
	for surface: int in mesh.mesh.get_surface_count():
		values.append(var_to_bytes(mesh.mesh.surface_get_arrays(surface)))
	for bind: int in mesh.skin.get_bind_count():
		values.append([mesh.skin.get_bind_name(bind),mesh.skin.get_bind_bone(bind),mesh.skin.get_bind_pose(bind)])
	for bone: int in rig.get_bone_count():
		values.append([rig.get_bone_name(bone),rig.get_bone_parent(bone),rig.get_bone_rest(bone)])
	return values

## Use the nail charts and distal joint bindings to identify each tip.
## These survive wardrobe cuts, vertex compaction and mesh reordering.
func cap_samples(mesh: MeshInstance3D, rig: Skeleton3D, sex: String) -> Dictionary:
	var a := mesh.mesh.surface_get_arrays(0)
	var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
	var rest: PackedFloat32Array = a[Mesh.ARRAY_CUSTOM0]
	var joints: PackedInt32Array = a[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
	var count := joints.size() / uv.size()
	var center := 0.7197 if sex == "male" else 0.5469
	var caps := {}
	for i: int in uv.size():
		if absf(rest[i * 3]) < 0.67 or (uv[i].y - center) * 25.0 + 0.5 > 0.045:
			continue
		var first := count * i
		var best := first
		for j: int in range(first + 1, first + count):
			if weights[j] > weights[best]:
				best = j
		var name := str(mesh.skin.get_bind_name(joints[best]))
		if name.is_empty():
			name = str(rig.get_bone_name(mesh.skin.get_bind_bone(joints[best])))
		if not caps.has(name):
			caps[name] = []
		caps[name].append(i)
	var samples := {}
	for side: String in ["l", "r"]:
		samples[side] = []
		for digit: String in HAND.FRAMES.DIGITS:
			var bone := digit + "_03_" + side
			var vertices: Array = caps.get(bone, [])
			expect(vertices.size() == 13, "%s has one complete rounded tip in %s (%d vertices)" % [sex, bone, vertices.size()])
			samples[side].append(entries(mesh, rig, vertices))
	return samples

func entries(mesh: MeshInstance3D, rig: Skeleton3D, vertices: Array) -> Array:
	var arrays := mesh.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var influences: int = joints.size()/points.size()
	var result: Array = []
	for vertex: int in vertices:
		var row: Array = []
		for slot: int in influences:
			var index := vertex*influences+slot
			if weights[index] <= 0: continue
			var bind := joints[index]
			var bone := rig.find_bone(mesh.skin.get_bind_name(bind)) if mesh.skin.get_bind_name(bind) != &"" else mesh.skin.get_bind_bone(bind)
			row.append([bone,mesh.skin.get_bind_pose(bind)*points[vertex],weights[index]])
		result.append(row)
	return result

func centroid(samples: Array, rig: Skeleton3D, hand: int, rest := false) -> Vector3:
	var result := Vector3.ZERO
	for vertex: Array in samples:
		for entry: Array in vertex:
			var transform := rig.get_bone_global_rest(entry[0]) if rest else rig.get_bone_global_pose(entry[0])
			result += (transform*(entry[1] as Vector3))*float(entry[2])
	result /= float(samples.size())
	var transform := rig.get_bone_global_rest(hand) if rest else rig.get_bone_global_pose(hand)
	return transform.affine_inverse()*result

func protected_keys(seed: Animation, result: Animation, sex: String) -> void:
	var pose := HAND.pose_for(sex)
	expect(result.length == seed.length and result.loop_mode == seed.loop_mode and result.step == seed.step, "duration, loop and playback cadence remain exact")
	expect(result.get_track_count() == seed.get_track_count(), "running hand pose adds no tracks")
	expect(result.get_marker_names() == seed.get_marker_names(), "action marker names remain exact")
	for marker: StringName in seed.get_marker_names():
		expect(result.get_marker_time(marker) == seed.get_marker_time(marker), "action event time remains exact")
	for track: int in seed.get_track_count():
		var name := str(seed.track_get_path(track).get_concatenated_subnames()).get_slice(":",0)
		var permitted := seed.track_get_type(track) == Animation.TYPE_ROTATION_3D and pose.has(name)
		expect(result.track_get_path(track) == seed.track_get_path(track) and result.track_get_type(track) == seed.track_get_type(track), "track identity remains exact")
		expect(result.track_get_key_count(track) == seed.track_get_key_count(track), "original key count remains exact")
		expect(result.track_get_interpolation_type(track) == seed.track_get_interpolation_type(track) and result.track_get_interpolation_loop_wrap(track) == seed.track_get_interpolation_loop_wrap(track), "interpolation remains exact")
		for key: int in seed.track_get_key_count(track):
			expect(result.track_get_key_time(track,key) == seed.track_get_key_time(track,key) and result.track_get_key_transition(track,key) == seed.track_get_key_transition(track,key), "original key and transition times remain exact")
			if not permitted:
				expect(result.track_get_key_value(track,key) == seed.track_get_key_value(track,key), "all wrist, accepted arm, root, lower-body, position and scale keys remain exact")
			else:
				var q: Quaternion = result.track_get_key_value(track,key)
				expect(is_finite(q.x) and is_finite(q.y) and is_finite(q.z) and is_finite(q.w) and absf(q.length()-1.0)<0.00001, "finite normalized finger quaternion")
				expect(absf(q.dot(pose[name])) > 0.999999, "complete finger curl and thumb opposition")
		if permitted:
			var first := result.rotation_track_interpolate(track,0.0)
			var last := result.rotation_track_interpolate(track,result.length)
			var relative := (first.inverse()*last).normalized()
			expect(Vector3(relative.x,relative.y,relative.z).length()<0.0001, "finger pose remains continuous at the run loop")

func check_shading(mesh: MeshInstance3D, sex: String) -> void:
	var a := mesh.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var seen := {}
	var continuous := true
	for i: int in points.size():
		if absf(points[i].x) < .67:
			continue
		var point := points[i]
		if seen.has(point):
			continuous = continuous and normals[i].dot(seen[point]) > .999
		continuous = continuous and absf(normals[i].length() - 1.0) < .002
		seen[point] = normals[i]
	expect(seen.size() >= 2500 and continuous, sex + " has two complete hands with smooth shading")
	var material := mesh.get_active_material(0) as ShaderMaterial
	expect(material != null and material.get_shader_parameter("female_hands") == (sex == "female"),
		sex + " uses its own nail beds")

func check_riding_grip(actor: ReplicatedActor3D, models: Dictionary, sex: String, samples: Dictionary) -> void:
	var rig := actor.get_skeleton()
	actor.set_mount_state({"mode": "mounted", "mount_id": "moor_pony", "gait": "walk", "step_us": 200000}, models)
	var visual := actor._mount_visual
	expect(is_instance_valid(visual), sex + " mounts for rein contact test")
	if not is_instance_valid(visual):
		return
	var pose: RefCounted = visual.get("pose")
	var seated: Dictionary = pose.call("_rein_grip")
	var standing: Array = pose.get("_standing")
	expect(seated.size() == 30 and standing.size() == rig.get_bone_count(), "both gloveless hands have a reversible rein hold")
	if standing.size() != rig.get_bone_count():
		actor.set_mount_state({}, models)
		return
	for frame: int in 20:
		visual.call("_process", 1.0 / 60.0)
		for name: String in seated:
			var index := rig.find_bone(name)
			var original: Transform3D = standing[index]
			expect(rig.get_bone_pose_position(index).is_equal_approx(original.origin)
				and rig.get_bone_pose_scale(index).is_equal_approx(original.basis.get_scale()),
				"seated grip keeps the bone length and scale of " + name)
			expect(absf(rig.get_bone_pose_rotation(index).dot(seated[name])) > .99999, "rein grip follows " + name)
		for side: String in ["l", "r"]:
			var hand := rig.find_bone("hand_" + side)
			var tips: Array[Vector3] = []
			for patch: Array in samples[side]:
				tips.append(centroid(patch, rig, hand))
			var gap := tips[0].distance_to(tips[4])
			expect(gap > .013 and gap < .029, sex + side + " thumb closes on the strap without crossing the index finger")
			for finger: int in 3:
				expect(tips[finger].z > tips[finger + 1].z + .006, sex + side + " fingertips stay in order on the reins")
	pose.call("restore")
	for name: String in seated:
		var index := rig.find_bone(name)
		expect(rig.get_bone_pose(index).is_equal_approx(standing[index]), "release restores " + name)
	actor.set_mount_state({}, models)

func check_pocket(samples: Array, rig: Skeleton3D, side: String, sex: String, phase: float) -> void:
	var hand := rig.find_bone("hand_" + side)
	var tips: Array[Vector3] = []
	for group: Array in samples:
		var cap := centroid(group, rig, hand)
		if side == "r":
			cap.x = -cap.x
		tips.append(cap)
	var worst := 0.0
	for i: int in 4:
		# The running hand leaves a little air in the pocket. Each pad
		# folds back above its own knuckle, clear of the next fingertip.
		var pad := Vector3(0.041, 0.069, [0.037, 0.014, -0.008, -0.030][i])
		worst = maxf(worst, tips[i].distance_to(pad))
		if i > 0:
			expect(tips[i - 1].z - tips[i].z > 0.017, sex + side + " running fingers stay ordered")
	var gap := tips[4].distance_to(tips[0])
	expect(worst < 0.008, "%s%s fingertips close to within 8 mm of the palm pocket (%f)" % [sex, side, worst])
	expect(tips[4].distance_to(Vector3(0.082, 0.078, 0.012)) < 0.008 and gap > 0.040,
		sex + side + " thumb crosses the outside of the fingers without pinching")
	metrics.append({"sex":sex, "side":side, "phase":phase, "worst_tip_error_m":worst, "thumb_clearance_m":gap})

## Every triangle beyond the cuff must survive a change of clothes. The
## shorter leather sleeves make even one missing ring visible at the wrist.
func hand_triangles(mesh: MeshInstance3D) -> int:
	var arrays := mesh.mesh.surface_get_arrays(0)
	var rest: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM0]
	var faces: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var count := 0
	for i: int in range(0, faces.size(), 3):
		for j: int in 3:
			if absf(rest[faces[i + j] * 3]) > .63:
				count += 1
				break
	return count

func check_sleeves(actor: ReplicatedActor3D, mesh: MeshInstance3D, sex: String) -> void:
	var count := hand_triangles(mesh)
	expect(count > 5000, sex + " uses the fitted fingers and wrists")
	for torso: int in [215, 195, 245, 239, 0]:
		actor.apply_equipment_visuals({5: torso} if torso else {})
		expect(hand_triangles(mesh) == count, "%s keeps both wrists intact with %d" % [sex, torso])

func run() -> void:
	var models: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json")).models
	var equipment: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/equipment.json"))
	var animations: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/animations/luminous.json"))
	expect(HAND.pose_for("orun").is_empty(), "unknown anatomy receives no Human pose")
	var isolated := HAND.pose_for("male"); isolated.clear()
	expect(HAND.pose_for("male").size() == 30, "callers cannot mutate the shared authored profile")
	HAND.apply_to_clip(null,"male")
	for sex: String in ["male","female"]:
		var actor := ReplicatedActor3D.new(); actor.apply_render_quality(1,true); root.add_child(actor)
		var errors := actor.configure({"actor_id":9902,"actor_type":1 if sex=="male" else 0,"x":0,"y":0,"rotation":0,"kind":1,"name":"","appearance":{},"equipment_visuals":{}},
			CoordinateAdapter.new({"walkingHeight":0.0}),models["luminous_"+sex],animations,equipment)
		expect(errors.is_empty(), sex+" actual native actor loads")
		actor.set_process(false); actor.set_physics_process(false)
		var rig := actor.get_skeleton(); var player := actor.animation_player
		var source: AnimationLibrary = player.get_meta(POLISH.SOURCE_META)
		var untouched := {}
		for name: StringName in [&"Run_Female",&"Walk",&"Combat_Slash_A",&"Combat_Cast_Aggressive"]:
			if source.has_animation(name): untouched[name]=snapshot(source.get_animation(name))
		# Rebuild the accepted seed explicitly so this test remains independent
		# of whether the actor's integration hook has already baked new hands.
		var seed := POLISH._travel(source.get_animation(&"Run_Female"),true,POLISH._walking_hands(source.get_animation(&"Walk")))
		if sex == "male":
			POLISH._male_placement(seed,rig,true)
			POLISH._male_running_hands(seed,source.get_animation(&"Fighting_Idle"),rig)
		var candidate := copy_clip(seed)
		var unknown := copy_clip(seed); var unknown_before := snapshot(unknown)
		HAND.apply_to_clip(unknown,"orun")
		expect(snapshot(unknown) == unknown_before, "unknown profile preserves every channel")
		var mesh := actor.get_node("NativeModel").find_child("body",true,false) as MeshInstance3D
		check_sleeves(actor, mesh, sex)
		check_shading(mesh, sex)
		var before_asset := asset_snapshot(mesh,rig)
		HAND.apply_to_clip(candidate,sex)
		protected_keys(seed,candidate,sex)
		var samples := cap_samples(mesh, rig, sex)
		check_riding_grip(actor, models, sex, samples)
		player.remove_animation_library(&"")
		var library := AnimationLibrary.new(); library.add_animation(&"Seed",seed); library.add_animation(&"Hands",candidate); player.add_animation_library(&"",library)
		for phase: float in [0.0,0.25,0.5,0.75,1.0]:
			var protected := {}
			for variant: StringName in [&"Seed",&"Hands"]:
				player.play(variant); player.pause(); player.seek(seed.length*phase,true); rig.force_update_all_bone_transforms()
				protected[variant]=[]
				for name: String in ["upperarm_l","upperarm_r","lowerarm_l","lowerarm_r","hand_l","hand_r","pelvis","foot_l","foot_r"]:
					protected[variant].append(rig.get_bone_global_pose(rig.find_bone(name)))
			expect(protected[&"Seed"] == protected[&"Hands"], "upper arms, elbows, wrists, pelvis and feet stay unchanged")
			for side: String in ["l", "r"]:
				check_pocket(samples[side], rig, side, sex, phase)
		expect(asset_snapshot(mesh,rig) == before_asset, "all mesh arrays, skin weights/binds and skeleton rest hierarchy remain exact")
		for name: StringName in untouched: expect(snapshot(source.get_animation(name)) == untouched[name], "shared source run, walk, attack and cast clips remain immutable")
		actor.free(); await process_frame
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	var destination := OS.get_environment("RL_HUMAN_HAND_METRICS")
	if not destination.is_empty(): FileAccess.open(destination,FileAccess.WRITE).store_string(JSON.stringify({"checks":checks,"failures":failures,"metrics":metrics},"  "))
	print("Human hand pose: %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)
