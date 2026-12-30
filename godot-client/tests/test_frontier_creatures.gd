extends SceneTree
## Exercise every Frontier body through the gameplay scene and animation loaders.

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json"))
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/frontier.json"))
	var count := 0
	for entry: Dictionary in catalog.creatures:
		var key := str(entry.type)
		if registry.actorTypes.get(str(int(entry.actorType))) != key or not _check(registry.models[key]):
			push_error("Frontier playback failed for " + key)
			quit(1)
			return
		count += 1
		if count % 10 == 0:
			NativeAnimationImporter.clear()
			await process_frame
	print("Checked %d Frontier rigs and %d clips" % [count, count * 7])
	quit(0 if count == 200 else 1)

func _check(model: Dictionary) -> bool:
	var body := GlbSceneCache.instantiate(model.scene)
	if body == null:
		return false
	var holder := Node3D.new()
	root.add_child(holder)
	holder.add_child(body)
	var skeleton: Skeleton3D
	var rigs := body.find_children("*", "Skeleton3D", true, false)
	if rigs.size() != 1:
		return false
	skeleton = rigs[0]
	for bone in model.attachments.values():
		if skeleton.find_bone(bone) < 0:
			return false
	var resolver := AnimationResolver.new(JSON.parse_string(FileAccess.get_file_as_string(model.animationMap)))
	var result := NativeAnimationImporter.import_library(holder, model.animationLibrary,
		skeleton, {}, resolver.required_clips(), resolver.looping_clips)
	var player := result.player as AnimationPlayer
	if player == null or not result.errors.is_empty():
		return false
	for action: StringName in [&"idle", &"walk", &"run", &"combat_idle", &"attack_primary", &"pain", &"death", &"idle"]:
		var clip := resolver.clip_for_action(action)
		if not player.has_animation(clip):
			return false
		var anim := player.get_animation(clip)
		var loops := action in [&"idle", &"combat_idle", &"walk", &"run"]
		if anim.length <= 0 or (anim.loop_mode == Animation.LOOP_LINEAR) != loops:
			return false
		player.play(clip)
		player.advance(anim.length * 0.41)
		for i in skeleton.get_bone_count():
			if not skeleton.get_bone_global_pose(i).is_finite():
				return false
		player.advance(anim.length)
		if player.is_playing() != loops:
			return false
	holder.free()
	return true
