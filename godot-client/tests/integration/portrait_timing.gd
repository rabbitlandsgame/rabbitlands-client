extends SceneTree
## Compare the time to put an equipped actor and then their first conversation
## portrait on screen. Keep the image readback, user interface creation and
## file output outside the measured first and repeated openings.
const Stage := preload("res://prototypes/rl_heads/rl_head_stage.gd")
const Dialogue := preload("res://src/ui/campaign_dialogue.gd")
const Bases := preload("res://src/ui/creation_base_library.gd")
const Calling := preload("res://src/ui/creation_archetypes.gd")
const LINE := "We made it across. Meet me on the east steps when the tide goes out."


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("Pass the output folder after --")
		quit(1)
		return
	var out := args[0]
	if DirAccess.make_dir_recursive_absolute(out) != OK:
		push_error("Cannot create benchmark folder")
		quit(1)
		return
	root.size = Vector2i(960, 640)
	root.msaa_3d = Viewport.MSAA_4X
	var stage := Node3D.new()
	root.add_child(stage)
	Stage.build(stage, "neutral")
	var camera := Camera3D.new()
	stage.add_child(camera)
	camera.cull_mask = 1
	camera.near = 0.04
	camera.current = true
	var widget := Dialogue.new()
	root.add_child(widget)
	widget.fit_width(860)
	widget.position = Vector2(28, 400)
	var row := Bases.find(Bases.rows(Stage.data("models"), 3), "study_mira")
	var visuals := Calling.loadout_at(0)
	visuals.erase(3)
	for frame in 8:
		await RenderingServer.frame_post_draw
	var start := Time.get_ticks_usec()
	var actor := Stage.spawn(stage, "female", row.look.appearance, visuals, 2)
	actor.apply_render_quality(2, true)
	Stage.pose(actor, "Idle", 0.3)
	Stage.frame(camera, actor, "bust")
	var setup := Time.get_ticks_usec()
	await RenderingServer.frame_post_draw
	var drawn := Time.get_ticks_usec()
	var opening := []
	var visible_count := 0
	var valid_frames := 0
	for i in 21:
		if i != 0:
			widget.reset()
			for frame in 3:
				await RenderingServer.frame_post_draw
		var request := Time.get_ticks_usec()
		widget.set_line("Mira", LINE, actor)
		var populated := Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		var done := Time.get_ticks_usec()
		opening.append({"index": i, "cpu_ms": (populated - request) / 1000.0,
			"draw_ms": (done - request) / 1000.0})
		if widget.portrait_visible():
			visible_count += 1
		if i in [0, 20]:
			var shot := widget._viewport.get_texture().get_image()
			if shot != null and not shot.get_used_rect().has_area():
				push_error("Empty portrait at opening %d" % i)
			elif shot != null and shot.save_png(out.path_join("opening_%02d.png" % i)) == OK:
				valid_frames += 1
	# Let regular 30 Hz portrait updates and world animation run together.
	actor.animation_player.play()
	for frame in 45:
		await RenderingServer.frame_post_draw
	var intervals: Array[float] = []
	var previous := Time.get_ticks_usec()
	for frame in 360:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		intervals.append((now - previous) / 1000.0)
		previous = now
	var history := intervals.duplicate()
	intervals.sort()
	var report := {"model": row.id, "look": row.look, "visuals": visuals,
		"device": RenderingServer.get_video_adapter_name(), "renderer": RenderingServer.get_current_rendering_method(),
		"version": Engine.get_version_info().string, "setup_ms": (setup - start) / 1000.0,
		"equipped_frame_ms": (drawn - start) / 1000.0, "portraits": opening,
		"visible": visible_count, "valid_frames": valid_frames, "frames": intervals.size(),
		"p50_ms": (intervals[179] + intervals[180]) * 0.5, "p95_ms": intervals[341],
		"intervals_ms": history, "vsync": DisplayServer.window_get_vsync_mode(), "max_fps": Engine.max_fps,
		"draws": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"primitives": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)}
	var file := FileAccess.open(out.path_join("timing.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "\t"))
	file.close()
	print("PORTRAIT_TIMING ", report.equipped_frame_ms, " ms equipped, ", opening[0].draw_ms,
		" ms first dialogue, ", opening[20].draw_ms, " ms last dialogue, ", visible_count, " visible")
	widget.reset()
	widget.queue_free()
	RLHeadIdentityBake.flush()
	stage.queue_free()
	await process_frame
	await process_frame
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	RLHeadLibrary.clear()
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	await process_frame
	quit(0 if valid_frames == 2 and visible_count == opening.size() else 1)
