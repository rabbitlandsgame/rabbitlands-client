extends SceneTree
const Presentation = preload("res://src/world/technique_presentation.gd")
const Icons = preload("res://src/ui/technique_icons.gd")

func _init() -> void:
	create_timer(90).timeout.connect(func(): push_error("Technique render timed out"); quit(98))
	call_deferred("run")

func run() -> void:
	root.size = Vector2i(1100, 680)
	var review = load("res://src/dev/technique_showcase.tscn").instantiate()
	root.add_child(review)
	for frame in range(6): await process_frame
	var output := OS.get_environment("ELORIA_ARTIFACT_DIR")
	if output.is_empty(): output = ProjectSettings.globalize_path("res://test-artifacts/techniques")
	DirAccess.make_dir_recursive_absolute(output)
	for key: String in Icons.ORDER:
		review.select_technique(key)
		var preview = review.preview
		preview.set_process(false)
		preview.stage.process_mode = Node.PROCESS_MODE_DISABLED
		# Play through the windup. Seeking straight to the end of a swing
		# skips all the posed trail samples and the whole missile flight.
		var phase := "counter" if key == "riposte" else "shot" if key in Presentation.RANGED else "strike"
		var contact: float = Presentation.contact_delay(key, phase, preview.source.position.distance_to(preview.target.position))
		var at := 0.3 + contact + 0.035
		if key in Presentation.RANGED: at = 0.85 + contact * 0.55
		elif key == "charge": at += 0.36
		elif key == "riposte": at += 0.9
		elif key in Presentation.SUPPORT: at = 0.7
		const STEP := 1.0 / 60.0
		for tick in ceili(at / STEP):
			preview._process(STEP)
			for actor: ReplicatedActor3D in [preview.source, preview.target]:
				actor.animation_player.advance(STEP)
				actor.get_skeleton().force_update_all_bone_transforms()
				actor.combat_presentation.update_pose()
			for effect in preview.effects.get_children():
				if not effect.is_queued_for_deletion(): effect._process(STEP)
		if preview.effects.get_child_count() == 0:
			push_error("Missing technique cue for " + key)
			quit(1)
			return
		for frame in range(4): await process_frame
		await RenderingServer.frame_post_draw
		if root.get_texture().get_image().save_png(output.path_join(key + ".png")) != OK:
			push_error("Failed to save " + key)
			quit(1)
			return
	review.free()
	await process_frame
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	print("technique renders: PASS (", Icons.ORDER.size(), ")")
	quit()
