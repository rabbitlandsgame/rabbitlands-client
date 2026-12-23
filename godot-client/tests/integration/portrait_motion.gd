extends SceneTree
## Real animation, dialogue and camera transitions. Use a renderer with
## --fixed-fps 30 and an output directory after --. No network connection.
const Stage := preload("res://prototypes/rl_heads/rl_head_stage.gd")
const Designs := preload("res://src/ui/appearance_designs.gd")
const Kits := preload("res://src/ui/creation_archetypes.gd")
const Dialogue := preload("res://src/ui/campaign_dialogue.gd")
var folder := ""
var stage: Node3D
var camera: Camera3D
var problems := []
var checks := 0
var evidence := {}
var shot := 0


func _init() -> void:
	call_deferred("_run")


func _check(valid: bool, description: String) -> void:
	checks += 1
	if not valid and description not in problems:
		problems.append(description)
		push_error(description)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or DirAccess.make_dir_recursive_absolute(args[0]) != OK:
		push_error("Pass a local output directory")
		quit(1)
		return
	folder = args[0]
	root.size = Vector2i(800, 800)
	root.msaa_3d = Viewport.MSAA_4X
	stage = Node3D.new()
	root.add_child(stage)
	Stage.build(stage, "neutral")
	camera = Camera3D.new()
	camera.cull_mask = 1
	camera.current = true
	camera.near = .05
	camera.far = 70
	stage.add_child(camera)
	for id: String in ["Linn", "Halden", "Sorrel"]:
		await _exercise(id)
	RLHeadIdentityBake.flush()
	stage.queue_free()
	await process_frame
	await process_frame
	ReplicatedActor3D.clear_static_caches()
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	var report := FileAccess.open(folder.path_join("checks.json"), FileAccess.WRITE)
	report.store_string(JSON.stringify({"checks": checks, "problems": problems,
		"actors": evidence, "images": shot}, "\t"))
	report.close()
	print("PORTRAIT_MOTION ", checks, " checks, ", problems.size(), " failures")
	quit(0 if problems.is_empty() else 1)


func _save(id: String, viewport: Viewport) -> void:
	var pixels := viewport.get_texture().get_image()
	_check(pixels != null and pixels.get_used_rect().has_area()
		and pixels.save_png(folder.path_join(id + ".png")) == OK, id + " capture")
	shot += 1


func _exercise(id: String) -> void:
	var sex := "female" if Designs.PORTRAITS[id].body == 0 else "male"
	var chosen := Designs.portrait(id, 3)
	var saved := chosen.duplicate(true)
	var gear := Kits.loadout_at(0)
	gear.erase(3)
	var actor := Stage.spawn(stage, sex, chosen, gear, 2)
	actor.apply_render_quality(2, true)
	actor.try_portrait_details({"face_scar": 2, "face_paint": 1, "earrings": 4})
	var rig := actor.rl_head()
	if rig == null:
		_check(false, id + " high head present")
		actor.queue_free()
		return
	var shape := rig.appearance.controls.duplicate()
	var motion := rig.hair_motion()
	var braid := id in ["Linn", "Sorrel"]
	var socket := actor.get_skeleton().get_node_or_null("PortraitJewelry") as BoneAttachment3D
	_check(socket != null and socket.get_child_count() == 2 and socket.bone_name == &"Head", id + " pair on Head")
	_check(actor.wears_cape_cloth(), id + " cape bound")
	Stage.pose(actor, "Run", 0.0)
	actor.animation_player.play()
	camera.fov = 31
	var origin := Vector3(0, 1.14, 0)
	var bands := []
	var drift := 0.0
	var range_mm := 0.0
	var attachment_error := 0.0
	# Sample both sides of the 1 m hysteresis zone, including the band
	# where the second set of locks is visible and motion is still active.
	var distances := [3.6, 10.9, 11.6, 14.0, 27.0, 24.7, 23.0, 10.9, 8.7, 3.6]
	var expected_bands := [0, 0, 1, 1, 2, 2, 1, 1, 0, 0]
	for index in distances.size():
		var distance: float = distances[index]
		camera.position = origin + Vector3(.18, .16, -1).normalized() * distance
		camera.look_at(origin, Vector3.UP)
		var sweeps := 36 if index == 0 else 15
		for frame in sweeps:
			await RenderingServer.frame_post_draw
			var skeleton := actor.get_skeleton()
			if socket != null:
				var expected := skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("Head"))
				attachment_error = maxf(attachment_error, expected.origin.distance_to(socket.global_position))
			if motion != null and braid and not motion.has_springs():
				drift = maxf(drift, motion.tail_offset().length())
				var offset := motion.tail_offset()
				for level: Array in rig.mesh_nodes().hair:
					for mesh: MeshInstance3D in level:
						var amount: Variant = mesh.get_instance_shader_parameter(&"eye_look")
						if amount is Vector2:
							range_mm = maxf(range_mm, 1000.0 * (offset - amount).length())
				_check(drift < .0721 and offset.y <= .0061, id + " bounded tail")
		var band := rig.lod_band()
		bands.append(band)
		_check(band == expected_bands[index], id + " camera distance " + str(distance))
		_check(rig.appearance.controls == shape, id + " level preserves identity")
		for part: String in ["head", "hair", "beard"]:
			var groups: Array = rig.mesh_nodes()[part]
			for i in groups.size():
				for node: MeshInstance3D in groups[i]:
					_check(node.is_visible_in_tree() == (i == mini(groups.size() - 1, band)),
						id + " " + part + " level visibility " + str(i))
		if motion != null and braid:
			_check(motion.is_running() == (distance < 12.0), id + " motion budget " + str(distance))
			if distance > 12.0:
				_check(motion.tail_offset() == Vector2.ZERO, id + " distant tail settled")
		_save("%s-running-%02d" % [id, index], root)
	_check(attachment_error < .001, id + " earring follows head")
	if braid and not RLHeadLibrary.material_values():
		_check(motion != null and (motion.has_springs() or drift > .00025), id + " live hair response")
		_check(range_mm < .01, id + " hidden and visible levels share tail state")
	var record := {"bands": bands, "distances": distances, "hair": rig.appearance.hair,
		"tail_peak_mm": drift * 1000, "lod_tail_error_mm": range_mm,
		"attachment_error_mm": attachment_error * 1000, "has_springs": motion != null and motion.has_springs()}
	evidence[id] = record
	print("MOTION ", id, " ", record)
	Stage.pose(actor, "Idle", .3)
	Stage.frame(camera, actor, "three_quarter")
	for helmet: int in [111, 134, 0]:
		if helmet:
			gear[3] = helmet
		else:
			gear.erase(3)
		actor.apply_equipment_visuals(gear)
		for tick in 9:
			await RenderingServer.frame_post_draw
		socket = actor.get_skeleton().get_node_or_null("PortraitJewelry") as BoneAttachment3D
		_check(socket != null and socket.is_visible_in_tree() == (helmet != 134), id + " headwear " + str(helmet))
		_check(actor._appearance == saved, id + " headwear preserves appearance")
		_save("%s-headwear-%d" % [id, helmet], root)
	await _closeup(actor, id, shape, record)
	actor.try_portrait_details({})
	_check(actor._appearance == saved and actor.get_skeleton().get_node_or_null("PortraitJewelry") == null,
		id + " clear private overlay")
	actor.queue_free()
	await process_frame
	await process_frame


func _closeup(actor: ReplicatedActor3D, id: String, shape: Dictionary, record: Dictionary) -> void:
	camera.position = Vector3(0, 2, 32)
	camera.look_at(Vector3(0, 1, 0), Vector3.UP)
	for tick in 12:
		await RenderingServer.frame_post_draw
	var widget := Dialogue.new()
	root.add_child(widget)
	widget.fit_width(730)
	widget.set_line(id, "A boat? By the old mill!", actor)
	var rig := actor.rl_head()
	var expression := rig.expression()
	var peaks := {}
	for frame in 133:
		await RenderingServer.frame_post_draw
		_check(widget.portrait_visible() and rig.lod_band() == 0, id + " closeup at distance")
		_check(shape == rig.appearance.controls, id + " underlying identity still present")
		var weights := expression.weights()
		for key: String in ["ex_jaw_open", "ex_pucker", "ex_smile", "ex_wry", "ex_blink_l", "ex_blink_r", "ex_brow_up"]:
			peaks[key] = maxf(float(peaks.get(key, 0)), float(weights.get(key, 0)))
		if frame in [2, 18, 32, 46, 47, 48, 51, 70, 96, 125]:
			_save("%s-reading-%03d" % [id, frame], widget._viewport)
	for key: String in peaks:
		_check(peaks[key] > .07, id + " speech or listening " + key)
	record["expressions"] = peaks
	print("READING ", id, " ", peaks)
	actor.hold_portrait_pose(self)
	for tick in 4:
		await RenderingServer.frame_post_draw
	_check(expression.is_held_neutral(), id + " second portrait is neutral")
	actor.release_portrait_pose(self)
	widget.reduced_motion = true
	for tick in 7:
		await RenderingServer.frame_post_draw
	_check(expression.is_held_neutral(), id + " reduced motion is neutral")
	widget.reset()
	for tick in 15:
		await RenderingServer.frame_post_draw
	_check(not actor.portrait_pose_held() and rig.lod_band() == 2, id + " restore distant level")
	widget.queue_free()
	await process_frame
