extends SceneTree

func _init() -> void:
	call_deferred("run")

func run() -> void:
	root.size = Vector2i(1500, 1000)
	var view: Variant = (load("res://src/dev/giant_rat_mount_showcase.tscn") as PackedScene).instantiate()
	root.add_child(view)
	view.manual = true
	var detail := "--detail" in OS.get_cmdline_user_args()
	var audit := "--audit" in OS.get_cmdline_user_args() or detail
	if audit:
		var cameras := [Vector3(0,2.1,-6),Vector3(6,2.1,0),Vector3(0,2.1,6),
			Vector3(0,6,.501),Vector3(6,2.1,0),Vector3(6,2.1,0)]
		var labels := ["SOURCE / FRONT","SOURCE / SIDE","SOURCE / REAR","SOURCE / TOP","SOURCE / TROT","SOURCE / GALLOP"]
		if detail:
			cameras = [Vector3(0,1.15,-5),Vector3(4,1.1,-4),Vector3(4,1.1,-4),
				Vector3(0,7,1.01),Vector3(0,2.5,7),Vector3(6,2.5,1)]
			labels = ["MOUTH / REST","MOUTH / WALK","MOUTH / FAST","TAIL / REST TOP","TAIL / TROT REAR","TAIL / FAST SIDE"]
		for index: int in view.actors.size():
			var actor: ReplicatedActor3D = view.actors[index]
			actor.get_node("NativeModel").hide()
			actor._mount_visual.tack.hide()
			actor._mount_visual.reins.hide()
			var stage := actor.get_parent()
			var camera := stage.find_children("*","Camera3D",false,false)[0] as Camera3D
			camera.position = cameras[index]
			camera.size = 5.3 if index == 3 else (4.9 if index in [1, 4, 5] else 3.4)
			camera.look_at(Vector3(0,1.0,.50))
			if detail:
				camera.size = 1.32 if index < 3 else (5.8 if index == 3 else 5.0)
				if index < 3:
					var skull := actor._mount_visual.pony.get_skeleton() as Skeleton3D
					camera.look_at(skull.global_transform * skull.get_bone_global_pose(skull.find_bone("head")) * Vector3(0,-.05,.30))
				else: camera.look_at(Vector3(0,.86,.52 if index == 3 else (.05 if index == 5 else .75)))
			(stage.get_parent().get_parent().get_parent().get_child(0) as Label).text = labels[index]
	for actor: ReplicatedActor3D in view.actors:
		actor._mount_visual.set_process(false)
	for frame: int in 4:
		await process_frame
	var travel := "--travel" in OS.get_cmdline_user_args()
	var artifacts := ProjectSettings.globalize_path("res://test-artifacts/giant-rat-mount" + ("-source" if audit else ("-travel" if travel else "")))
	if not OS.get_environment("ELORIA_ARTIFACT_DIR").is_empty(): artifacts = OS.get_environment("ELORIA_ARTIFACT_DIR")
	DirAccess.make_dir_recursive_absolute(artifacts.path_join("frames"))
	var video := "--video" in OS.get_cmdline_user_args()
	var frames := 135 if video else 45
	var max_contact := 0.0
	var max_cape_gap := 0.0
	var max_strain := 0.0
	var cape_samples := 0
	var gaits := {}
	var cloth_peak := {}
	for frame: int in frames:
		view.advance_sequence(1.0 / 30.0)
		for actor: ReplicatedActor3D in view.actors:
			if not audit:
				actor._mount_visual._process(1.0 / 30.0)
				for error: float in actor._mount_visual.pose.last_errors.values():
					max_contact = maxf(max_contact,error)
				gaits[actor._mount_visual.action] = true
				if actor._cape_cloth != null and actor._cape_cloth_worn:
					var cape: Dictionary = actor._cape_cloth.call("approved_motion_stats")
					if cape.get("mounted_ready", false):
						var fit: Dictionary = cape.get("mounted", {})
						max_strain = maxf(max_strain, float(fit.get("strain", INF)))
						var gap := float(fit.get("gap_m", INF))
						if gap > max_cape_gap:
							max_cape_gap = gap
							cloth_peak = {"frame": frame, "actor": actor.actor_id, "action": actor._mount_visual.action}
						cape_samples += 1
		if audit:
			for index: int in view.actors.size():
				var pony: ReplicatedActor3D = view.actors[index]._mount_visual.pony
				var clip := (["Idle_A","Walk","Jog","Idle_A","Trot","Jog"][index] if detail else ("Trot" if index == 4 else ("Jog" if index == 5 else "Idle_A"))) as String
				pony.animation_player.play(clip)
				pony.animation_player.seek(fposmod(frame / 30.0,pony.animation_player.get_animation(clip).length),true)
				pony.animation_player.pause()
		await process_frame
		await RenderingServer.frame_post_draw
		if video:
			root.get_texture().get_image().save_png(artifacts.path_join("frames/%04d.png" % frame))
	root.get_texture().get_image().save_png(artifacts.path_join("giant-rat-mount.png"))
	print("GIANT_RAT_MOUNT_CAPTURE ", artifacts, " frames=", frames)
	var report := {"frames":frames,"fps":30,"max_contact_error_metres":max_contact,
		"max_cape_gap_metres":max_cape_gap, "max_strain":max_strain, "cape_peak":cloth_peak,
		"mounted_cape_samples":cape_samples, "gaits":gaits.keys()}
	FileAccess.open(artifacts.path_join("render-checks.json"),FileAccess.WRITE).store_string(JSON.stringify(report,"  "))
	var failed := max_contact >= .06 or max_cape_gap > .00601 or max_strain >= 1.8
	if not audit:
		failed = failed or cape_samples != frames * view.actors.size() or gaits.size() != 4
	# Keep the live rigs and their viewports until the last animation and
	# cloth updates finish. Retire the actors before their viewports.
	view.process_mode = Node.PROCESS_MODE_DISABLED
	await _drain()
	for actor: ReplicatedActor3D in view.actors:
		actor.queue_free()
	view.actors.clear()
	view.travel_views.clear()
	await _drain()
	view.queue_free()
	await _drain()
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	await _drain()
	quit(1 if failed else 0)

func _drain() -> void:
	await physics_frame
	await process_frame
	await process_frame
