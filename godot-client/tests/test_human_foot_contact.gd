extends SceneTree
## Exercise the mixer, then inspect the result after Skeleton3D modifiers.
## The contact test skins the actual starter boots using their imported binds.

var checks := 0
var failures := 0
var actor: ReplicatedActor3D
var rig: Skeleton3D
var player: AnimationPlayer
var contact: SkeletonModifier3D
var pose: Array[Transform3D] = []
var boots: MeshInstance3D
var vertices: PackedVector3Array
var joints: PackedInt32Array
var weights: PackedFloat32Array
var bones := PackedInt32Array()
var samples := PackedInt32Array()


func _init() -> void:
	_run.call_deferred()


func _expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures < 12:
			push_error(message)


func _run() -> void:
	var models: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json")).models
	var gear: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/equipment.json"))
	var animations: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/animations/luminous.json"))
	for sex: String in ["female", "male"]:
		actor = ReplicatedActor3D.new()
		actor.apply_render_quality(ActorRenderQuality.Quality.MEDIUM, true)
		root.add_child(actor)
		var errors := actor.configure({"actor_id": 900, "kind": 1, "x": 0, "y": 0, "rotation": 0,
			"appearance": {}, "equipment_visuals": {}}, CoordinateAdapter.new({"walkingHeight": 0.0}),
			models["luminous_" + sex], animations, gear)
		_expect(errors.is_empty(), sex + " configures")
		actor.set_process(false)
		actor.set_physics_process(false)
		rig = actor.get_skeleton()
		rig.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
		rig.skeleton_updated.connect(_capture)
		player = actor.animation_player
		player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		contact = rig.get_node("HumanFootContact") as SkeletonModifier3D
		_expect(not contact.active and contact.get_index() < actor._cape_cloth.get_index(),
			"Off at rest and evaluated before cloth")
		_measure_sole()
		for action: StringName in [&"walk", &"run"]:
			await _stride(sex, action)
		await _interrupt()
		actor.free()
		await process_frame
	ReplicatedActor3D.clear_static_caches()
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	print("Human foot contact: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))


func _measure_sole() -> void:
	boots = actor.get_node("NativeModel").find_child("wardrobe_boots", true, false) as MeshInstance3D
	var arrays := boots.mesh.surface_get_arrays(0)
	vertices = arrays[Mesh.ARRAY_VERTEX]
	joints = arrays[Mesh.ARRAY_BONES]
	weights = arrays[Mesh.ARRAY_WEIGHTS]
	bones.clear()
	for index: int in boots.skin.get_bind_count():
		var name := boots.skin.get_bind_name(index)
		bones.append(rig.find_bone(name) if name != &"" else boots.skin.get_bind_bone(index))
	samples.clear()
	for i: int in vertices.size():
		if vertices[i].y < .040:
			samples.append(i)
	_expect(samples.size() > 30, "Both boot soles have samples")


func _ground() -> float:
	var transforms: Array[Transform3D] = []
	for i: int in bones.size():
		transforms.append(pose[bones[i]] * boots.skin.get_bind_pose(i))
	var stride := joints.size() / vertices.size()
	var low := INF
	for i: int in samples:
		var height := 0.0
		for k: int in stride:
			var j := i * stride + k
			if weights[j] > 0.0:
				height += (transforms[joints[j]] * vertices[i]).y * weights[j]
		low = minf(low, height)
	return low


func _capture() -> void:
	pose.clear()
	for i: int in rig.get_bone_count():
		pose.append(rig.get_bone_global_pose(i))


func _tick(delta: float) -> void:
	player.advance(delta)
	actor._advance_facing_offset(delta)
	var pelvis := rig.find_bone("pelvis")
	var before := rig.get_bone_global_pose(pelvis)
	pose.clear()
	rig.advance(delta)
	await process_frame
	_expect(not pose.is_empty() and pose[pelvis].is_equal_approx(before), "Pelvis follows the source")
	for joint: String in ["calf_l", "calf_r", "foot_l", "foot_r"]:
		var index := rig.find_bone(joint)
		var parent := rig.get_bone_parent(index)
		var length := pose[parent].origin.distance_to(pose[index].origin)
		_expect(absf(length - rig.get_bone_pose_position(index).length()) < .00001, joint + " retains its length")


func _stride(sex: String, action: StringName) -> void:
	var dt := 1.0 / 60.0
	actor._presentation_speed = 0.0
	actor.play_action(&"idle", true)
	player.advance(.25)
	actor._presentation_speed = 5.0 if action == &"run" else 1.4
	actor.play_action(action)
	_expect(contact.active, "Contact engages for " + action)
	var lowest := INF
	var grounded := 0
	for tick: int in 120:
		if tick == 96:
			actor._presentation_speed = 0.0
			actor.play_action(&"idle")
			_expect(contact.active, "Keep support through the last landing")
		await _tick(dt)
		var height := _ground()
		lowest = minf(lowest, height)
		if height < .018:
			grounded += 1
	var label := "%s %s, lowest sole %.1f mm, %d frames near floor" % [sex, action, lowest * 1000, grounded]
	print(label)
	_expect(lowest > -.010 and grounded >= 40, label)
	_expect(not contact.active, "Stopped actor releases both legs")
	for foot: String in ["foot_l", "foot_r"]:
		var index := rig.find_bone(foot)
		_expect(pose[index].is_equal_approx(rig.get_bone_global_pose(index)), "Exact idle " + foot)


func _interrupt() -> void:
	actor.apply_equipment_visuals({0: 114, 1: 106, 2: 5})
	var dt := 1.0 / 120.0
	for action: StringName in [&"attack_primary", &"attack_secondary", &"pain"]:
		for phase: float in [.13, .52, .79]:
			actor._presentation_speed = 5.0
			actor.play_action(&"run", true)
			player.seek(player.current_animation_length * phase, true)
			await _tick(dt)
			actor.play_action(action, true)
			await _tick(dt)
			await _tick(dt)
			var prior := pose.duplicate()
			actor.play_action(&"run")
			await _tick(dt)
			for bone: String in ["foot_l", "foot_r", "hand_l", "hand_r"]:
				var index := rig.find_bone(bone)
				var previous: Transform3D = prior[index]
				_expect(previous.origin.distance_to(pose[index].origin) < .065,
					"Interrupting %s at %.2f keeps %s continuous" % [action, phase, bone])
			_expect(player.assigned_animation == actor.resolver.clip_for_action(&"run")
				and player.current_animation_position > 0.0, "Step clock starts immediately")
	_expect(player.get_animation_library(&"step_from").get_animation_list().size() == 1,
		"Each new interruption replaces the last pose")
	actor.play_action(&"idle", true)
	_expect(not contact.active, "Preview restart clears the landing")
