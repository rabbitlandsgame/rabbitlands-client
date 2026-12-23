extends SceneTree
## Local visual inspection using the production character, outfit and quality paths.
## See docs/character-fidelity.md for the review commands.
const Stage := preload("res://prototypes/rl_heads/rl_head_stage.gd")
const Bases := preload("res://src/ui/creation_base_library.gd")
const Calling := preload("res://src/ui/creation_archetypes.gd")
const Designs := preload("res://src/ui/appearance_designs.gd")
const PC := preload("res://src/actors/portrait_customization.gd")
const Looks := preload("res://src/actors/npc_character_looks.gd")
const Portraits := preload("res://src/actors/npc_portraits.gd")
const QUALITY := ["low", "medium", "high"]
const PILOTS := ["study_mira", "study_rowan", "human_01", "human_08", "human_14", "human_20", "human_27", "human_34"]
var stage: Node3D
var camera: Camera3D
var lights: Dictionary
var options := {}
var directory: String
var bases: Array[Dictionary]
var errors := 0
var records: Array[Dictionary] = []

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	for i in range(0, args.size() - 1, 2):
		options[args[i].trim_prefix("--")] = args[i + 1]
	_run.call_deferred()

func _run() -> void:
	directory = str(options.get("out", ProjectSettings.globalize_path("res://../.local/character-review")))
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		push_error("Cannot create review directory")
		quit(1)
		return
	var size := int(options.get("size", 640))
	root.size = Vector2i(size, size)
	root.msaa_3d = Viewport.MSAA_4X
	stage = Node3D.new()
	root.add_child(stage)
	lights = Stage.build(stage, "neutral")
	if options.get("light") == "soft":
		lights.key.shadow_enabled = false
		lights.key.rotation_degrees = Vector3(-20, 20, 0)
		lights.key.light_energy = .72
		lights.fill.light_energy = .39
		lights.rim.light_energy = .31
		lights.environment.environment.ambient_light_energy = .57
		lights.floor.hide()
	camera = Camera3D.new()
	camera.cull_mask = 1
	camera.near = 0.04
	stage.add_child(camera)
	camera.current = true
	bases = Bases.rows(Stage.data("models"), int(options.get("protocol", PC.LATEST)))
	var mode := str(options.get("mode", "portraits"))
	match mode:
		"portraits", "identity", "uniform", "wardrobe", "grooms", "expressions":
			await _portraits(mode)
		"crowd":
			await _crowd()
		"npc", "race":
			await _cast(mode)
		"kin":
			await _kin()
		_:
			push_error("Unknown review mode")
			errors += 1
	var file := FileAccess.open(directory.path_join("capture.json"), FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"renderer": RenderingServer.get_current_rendering_method(),
			"device": RenderingServer.get_video_adapter_name(), "records": records, "errors": errors}, "\t"))
		file.close()
	else:
		errors += 1
	RLHeadIdentityBake.flush()
	stage.queue_free()
	await process_frame
	await process_frame
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	RLHeadLibrary.clear()
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	await process_frame
	print("CHARACTER_REVIEW_DONE ", records.size(), " records, ", errors, " errors")
	quit(1 if errors else 0)

func _select() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if options.get("ids") == "all":
		return bases
	var names := str(options.get("ids", ",".join(PILOTS)))
	if names == "designs":
		names = ",".join(Designs.PORTRAITS.keys())
	for id: String in names.split(",", false):
		if id in Designs.PORTRAITS:
			result.append({"id": id.to_lower(), "sex": "female" if Designs.PORTRAITS[id].body == 0 else "male",
				"look": {"appearance": Designs.portrait(id, int(options.get("protocol", PC.LATEST)))}})
			continue
		var row := Bases.find(bases, id)
		if row.is_empty():
			push_error("Unknown base " + id)
			errors += 1
		else:
			result.append(row)
	return result

func _look(row: Dictionary, mode: String) -> Dictionary:
	var look: Dictionary = row.look.appearance.duplicate()
	if mode == "identity":
		# One front-facing, unobstructed likeness. Do not change its shape.
		look.merge({"hair": 100, "hair_module": 1, "facial_hair": 0, "stubble": 1,
			"face_paint": 0, "face_scar": 0, "earrings": 0}, true)
	elif mode == "uniform":
		# Everything except the bony and soft-tissue controls is identical.
		var donor := Bases.find(bases, "study_mira" if row.sex == "female" else "study_rowan")
		var shape := Designs.face(look, PC.LATEST)
		shape.erase("brow_style")
		shape.erase("brow_thickness")
		# Eye style changes the painted iris radius and lid shade as well.
		# Hold both fixed for the sculpt comparison.
		shape.erase("eye_style")
		look = donor.look.appearance.merged(shape, true)
	if options.has("set"):
		var override: Variant = JSON.parse_string(options["set"])
		if override is Dictionary:
			look.merge(override, true)
		else:
			errors += 1
	return look

func _portraits(mode: String) -> void:
	var views := str(options.get("views", "front,three_quarter,profile")).split(",", false)
	# In the bind pose a raised shield covers the profile. Use the same
	# closed-mouth idle frame for both wearers of a comparison uniform.
	var worn := mode in ["uniform", "wardrobe"]
	var pose := str(options.get("pose", "Idle" if worn else "Rest"))
	var instant := float(options.get("time", .24 if worn else 0.0))
	var selection := _select()
	if mode == "grooms":
		var subjects := selection
		selection = []
		for source: Dictionary in subjects:
			for id: int in RLHeadHairModules.ENTRIES:
				var module := RLHeadHairModules.resolve(id, source.sex)
				if module.is_empty():
					continue
				var pick := source.duplicate(true)
				pick.id = "%s_%02d" % [source.id, id]
				pick.look.appearance.hair_module = id
				pick.look.appearance.hair = AppearanceVariants.pack_hair(module.fallback_style,
					AppearanceVariants.hair_color_index(int(pick.look.appearance.hair)))
				selection.append(pick)
	for row: Dictionary in selection:
		var look := _look(row, mode)
		for tier: String in str(options.get("tiers", "high")).split(",", false):
			var outfit := {}
			if worn:
				outfit = Calling.loadout_at(int(options.get("calling", 0)))
				if options.get("helmet", "off") == "off":
					outfit.erase(3)
			if options.has("band"):
				outfit[3] = int(options.band)
			var actor := Stage.spawn(stage, row.sex, look, {}, QUALITY.find(tier))
			actor.apply_render_quality(QUALITY.find(tier), true)
			if options.has("trial"):
				var trial: PackedStringArray = str(options.trial).split(",")
				assert(trial.size() == 3)
				actor.try_portrait_details({"face_scar": int(trial[0]), "face_paint": int(trial[1]),
					"earrings": int(trial[2])})
				assert(actor.get("_appearance") == look)
			if not outfit.is_empty():
				actor.apply_equipment_visuals(outfit)
			Stage.pose(actor, pose, instant)
			actor.hold_portrait_pose(self)
			if actor.rl_head() != null:
				actor.rl_head().set_hair_motion_allowed(false)
			var high_rig := tier == "high" and ReplicatedActor3D.rl_heads_renderer_supported() \
				and not ReplicatedActor3D.rl_heads_classic()
			if high_rig != (actor.rl_head() != null):
				push_error("Unexpected head for %s at %s" % [row.id, tier])
				errors += 1
			if mode == "expressions" and actor.rl_head() != null:
				await _expressions(actor, row.id)
				actor.release_portrait_pose(self)
				actor.queue_free()
				await process_frame
				continue
			for view: String in views:
				Stage.frame(camera, actor, view)
				# Frame proportional scale relative to the Head bind, too.
				var origin := Stage.head_rest(actor).origin
				var height := origin.y / 1.55
				camera.global_position = origin + (camera.global_position - origin) * height
				# In a side-on bind pose the far thumb projects over the
				# neckline. Isolate only the head and shoulder depth.
				camera.far = 1.54 * height if view == "profile" and pose == "Rest" else 80.0
				if view == "card":
					var sk := actor.get_skeleton()
					var pivot := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("Head"))
					var target := pivot.origin + Vector3.UP * .048 * height
					var out := Stage.face_forward(actor).rotated(Vector3.UP, -.34)
					camera.fov = 19.0
					camera.global_position = target + (out + .06 * Vector3.UP) * 1.16 * height
					camera.look_at(target, Vector3.UP)
				await _capture("%s-%s-%s" % [row.id, tier, view],
					{"id": row.id, "sex": row.sex, "quality": tier, "view": view, "pose": pose, "time": instant,
					"appearance": look, "equipment": outfit, "fit": _worn_snapshot(actor),
					"camera": str(camera.global_transform)})
			actor.release_portrait_pose(self)
			actor.queue_free()
			await process_frame

func _expressions(actor: ReplicatedActor3D, id: String) -> void:
	var rig := actor.rl_head()
	# The portrait sheet compares the facial poses exactly. Motion of
	# attached hair is exercised separately in portrait_motion.gd.
	var expression := rig.expression()
	var likeness := rig.appearance.controls.duplicate()
	Stage.frame(camera, actor, "front")
	for i in 6:
		await RenderingServer.frame_post_draw
	var poses := ["neutral", "smile", "wry", "grin", "frown", "surprise", "pucker", "blink"]
	for pose: String in poses:
		var weights: Dictionary = RLFaceExpression.PRESETS[pose]
		expression.present_reading({"weights": weights.duplicate(), "look": Vector2.ZERO})
		await _capture(id + "-" + pose, {"id": id, "pose": pose, "weights": expression.weights()})
		if rig.appearance.controls != likeness:
			errors += 1
		if pose == "wry":
			var active := false
			for node: MeshInstance3D in rig.expression_targets():
				var shape := RLHeadRig.shape_index(node, "ex_wry")
				if shape >= 0 and node.is_visible_in_tree() and node.get_blend_shape_value(shape) > .7:
					active = true
			if not active:
				push_error(id + " has no live asymmetric smile")
				errors += 1
	expression.clear_reading()
	if rig.appearance.controls != likeness:
		push_error(id + " identity changed after expression cycle")
		errors += 1
	await _capture(id + "-restored", {"id": id, "pose": "restored"})

static func _worn_snapshot(actor: ReplicatedActor3D) -> Dictionary:
	var result := {}
	for item: Node in actor.find_children("EquipmentSkin_*", "MeshInstance3D", true, false):
		var mesh := (item as MeshInstance3D).mesh
		# Human body refinement is applied to the entire wardrobe *after*
		# the fit. Follow the actual input of the final mesh, when present.
		if item.has_meta(CharacterProportions.BODY_RESULT_META) \
				and item.get_meta(CharacterProportions.BODY_RESULT_META) == mesh:
			mesh = item.get_meta(CharacterProportions.BODY_SOURCE_META) as Mesh
		if mesh != null and mesh.has_meta(&"worn_fit"):
			result[str(item.name)] = mesh.get_meta(&"worn_fit")
	return result


func _capture(id: String, record: Dictionary) -> void:
	for i in 3:
		await RenderingServer.frame_post_draw
	var view := root.get_texture().get_image()
	if view == null or view.save_png(directory.path_join(id + ".png")) != OK:
		errors += 1
		return
	record["file"] = id + ".png"
	records.append(record)
	print("review ", id)

func _registry() -> Dictionary:
	return {"npc_characters": JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/npc_characters.json")),
		"portraits": JSON.parse_string(FileAccess.get_file_as_string(Portraits.PATH)).npcs,
		"npc_human_faces": JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/npc_human_faces.json"))}

func _present(main: Dictionary, packet: Dictionary) -> Dictionary:
	var portrait := Portraits.find(packet)
	var person := Looks.find(portrait.reference, main.npc_characters)
	var family := Looks.face(portrait.reference, main.npc_human_faces)
	var shown := Portraits.present(packet, portrait, person, family)
	shown.equipment_visuals = {}
	for part: String in person.get("equipmentVisuals", {}):
		shown.equipment_visuals[int(part)] = int(person.equipmentVisuals[part])
	Portraits.dress(shown.equipment_visuals, portrait, {}, Stage.data("equipment"))
	return shown

func _spawn_npc(shown: Dictionary, slug: String, tier: int) -> ReplicatedActor3D:
	var config: Dictionary = Stage.data("models").models[slug]
	var actor := ReplicatedActor3D.new()
	var local: bool = options.get("role", "preview") != "world"
	actor.apply_render_quality(tier, local)
	stage.add_child(actor)
	var faults := actor.configure(shown, CoordinateAdapter.new({"walkingHeight": 0.0}),
		config, Stage.data("animation"), Stage.data("equipment"))
	if not faults.is_empty():
		push_error(slug + " " + str(faults))
		errors += 1
	actor.apply_render_quality(tier, local)
	actor.global_position = Vector3.ZERO
	actor.server_target = Vector3.ZERO
	actor.rotation.y = PI
	actor.set_process(false)
	actor.set_physics_process(false)
	for marker: Node in actor.find_children("MapDot*", "MeshInstance3D", true, false):
		(marker as MeshInstance3D).hide()
	return actor

func _cast(mode: String) -> void:
	var main := _registry()
	var selected := str(options.get("ids", "mara vell,nella fenwick,liora,brannic,aven")).to_lower().split(",", false)
	for index in selected.size():
		selected[index] = selected[index].strip_edges()
		if mode == "npc" and selected[index] != "all" and not main.portraits.has(selected[index]):
			push_error("Unknown NPC " + selected[index])
			errors += 1
	var views := str(options.get("views", "front,three_quarter,bust")).split(",", false)
	var seen := {}
	var i := 0
	for key: String in main.portraits:
		var person: Dictionary = main.portraits[key]
		var model: String = person.model
		if (mode == "npc" and "all" not in selected and key not in selected) or (mode == "race" and seen.has(model)):
			continue
		i += 1
		seen[model] = true
		var id := model if mode == "race" else key.replace(" ", "_")
		var packet := {"actor_id": 2014 + i, "name": key, "actor_type": int(person.actorType),
			"kind": 2, "x": 0, "y": 0, "rotation": 0}
		var shown := _present(main, packet)
		if options.has("calling") and model.begins_with("luminous_"):
			shown.equipment_visuals = Calling.loadout_at(int(options.calling))
			if options.get("helmet", "off") == "off":
				shown.equipment_visuals.erase(3)
		for tier: String in str(options.get("tiers", "high")).split(",", false):
			var actor := _spawn_npc(shown, model, QUALITY.find(tier))
			Stage.pose(actor, options.get("pose", "Rest"), float(options.get("time", 0)))
			actor.hold_portrait_pose(self)
			for view: String in views:
				Stage.frame(camera, actor, view)
				await _capture("%s-%s-%s" % [id, tier, view],
					{"id": id, "packet": packet, "quality": tier, "view": view, "model": model,
					"pose": options.get("pose", "Rest"), "time": float(options.get("time", 0)),
					"appearance": shown.appearance, "npc_shape": shown.get("npc_shape", {}),
					"dyes": shown.npc_dyes, "equipment": shown.equipment_visuals})
			actor.release_portrait_pose(self)
			actor.queue_free()
			await process_frame
	if i == 0:
		errors += 1

func _kin() -> void:
	# Keep the dyes, rig and clothes of each non-Human model constant.
	var main := _registry()
	var done := {}
	for key: String in main.npc_characters.npcs:
		var person: Dictionary = main.npc_characters.npcs[key]
		var model: String = person.model
		if done.has(model):
			continue
		done[model] = true
		var last := {}
		for i in 2:
			var dto := {"kind": 2, "actor_id": 643 + i, "actor_type": int(person.actorType),
				"npc_id": 1810 + i, "x": 0, "y": 0, "rotation": 0, "name": ""}
			var shown := Looks.present(dto, {}, {}, model)
			shown.erase("npc_dyes")  # Isolate the two faces under the same wardrobe.
			var shape: Dictionary = shown.get("npc_shape", shown.get("appearance", {}))
			if shape.is_empty() or shape == last:
				errors += 1
			last = shape
			var reloaded := dto.merged({"actor_id": 19000 - i}, true)
			if shape != Looks.ambient(reloaded, model):
				errors += 1
			var actor := _spawn_npc(shown, model, 2)
			Stage.pose(actor, "Rest", 0)
			actor.hold_portrait_pose(self)
			for view: String in str(options.get("views", "front,three_quarter")).split(",", false):
				Stage.frame(camera, actor, view)
				if model.begins_with("votary_") or model.begins_with("glasswarden_") or model.begins_with("stoneborn_"):
					camera.fov *= 1.28
					camera.position.y += .022
				await _capture("%s-%d-%s" % [model, i, view],
					{"id": model, "packet": dto, "view": view, "model": model, "controls": shape})
			actor.release_portrait_pose(self)
			actor.queue_free()
			await process_frame
	if done.is_empty():
		errors += 1

func _crowd() -> void:
	var n := clampi(int(options.get("count", 12)), 1, 80)
	var tier := QUALITY.find(str(options.get("tiers", "high")))
	var actors: Array[ReplicatedActor3D] = []
	var start := Time.get_ticks_usec()
	var columns := ceili(sqrt(n * 1.5))
	var rows := ceili(n / float(columns))
	camera.position = Vector3(0, 1.4 + rows * 0.45, columns * 0.92)
	camera.fov = 33
	camera.look_at(Vector3(0, 0.98, -rows * 0.22))
	for i in n:
		var row := bases[(i * 13 + 6) % bases.size()]
		var actor := Stage.spawn(stage, row.sex, row.look.appearance, {}, tier, 12000 + i)
		actor.position = Vector3((i % columns - (columns - 1) * 0.5) * 0.76 + 0.3 * (i / columns % 2),
			0.0, -(i / columns) * 1.06)
		actor.rotation.y += sin(i * 3.83) * 0.52
		Stage.pose(actor, "Idle", i * 0.12)
		if actor.animation_player != null:
			actor.animation_player.play()
		actors.append(actor)
	var spawn_ms := (Time.get_ticks_usec() - start) / 1000.0
	for i in 160:
		await RenderingServer.frame_post_draw
	var times: Array[float] = []
	start = Time.get_ticks_usec()
	for i in maxi(1, int(options.get("frames", 240))):
		await RenderingServer.frame_post_draw
		var end := Time.get_ticks_usec()
		times.append((end - start) / 1000.0)
		start = end
	var intervals := times.duplicate()
	times.sort()
	var middle := (times[(times.size() - 1) / 2] + times[times.size() / 2]) * 0.5
	var report := {"quality": QUALITY[tier], "count": n, "spawn_ms": spawn_ms, "frames": times.size(),
		"p50_ms": middle, "p95_ms": times[ceili(times.size() * 0.95) - 1],
		"vsync": DisplayServer.window_get_vsync_mode(), "max_fps": Engine.max_fps,
		"mean_ms": times.reduce(func(a: float, b: float) -> float: return a+b, 0.0) / times.size(),
		"draws": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"primitives": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		"vram": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)}
	print("CROWD ", JSON.stringify(report))
	report.intervals_ms = intervals
	await _capture("crowd", report)
