extends SceneTree
## Exercise the same NPC presentation, equipment refresh and motion as a spawn.
## Set RL_TRADE_PREVIEWS to an output folder for posed, moving and lower-tier views.
const Trade := preload("res://src/actors/npc_trade_props.gd")
var errors := 0
var checks := 0
var stage: Node3D
var camera: Camera3D
var out: String

func _init() -> void:
	run.call_deferred()

func expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		push_error(message)
		errors += 1

func read(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/" + path + ".json"))

func run() -> void:
	out = OS.get_environment("RL_TRADE_PREVIEWS")
	if not out.is_empty():
		DirAccess.make_dir_recursive_absolute(out)
		root.size = Vector2i(600, 760)
	var registry := read("models")
	var main = (load("res://src/app/main.gd") as Script).new()
	main.models = registry.models
	main.actor_type_models = registry.actorTypes
	main.npc_looks = registry.npcLooks
	main.npc_characters = read("npc_characters")
	main.npc_human_faces = read("npc_human_faces")
	main.equipment_config = read("equipment")
	stage = Node3D.new()
	root.add_child(stage)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(.19, .24, .29)
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color(.92, .96, 1.0)
	world.environment.ambient_light_energy = .72
	stage.add_child(world)
	for setup: Array in [[-35, -25, 0.86], [-20, 158, 0.54]]:
		var light := DirectionalLight3D.new()
		light.rotation_degrees = Vector3(setup[0], setup[1], 0)
		light.light_energy = setup[2]
		stage.add_child(light)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.current = true
	stage.add_child(camera)
	var seen := {}
	var count := 0
	for key: String in Trade.PEOPLE.npcs:
		var row: Dictionary = Trade.PEOPLE.npcs[key]
		var dto := {"actor_id": 13500 + count, "kind": 2, "name": key.capitalize(),
			"actor_type": row.actorType, "x": 0, "y": 0, "rotation": 0}
		var before := dto.duplicate(true)
		var fake := dto.duplicate()
		fake.kind = 1
		expect(Trade.items(fake).is_empty(), key + " keeps players clear")
		fake.kind = 2
		fake.actor_type = 0
		expect(Trade.items(fake).is_empty(), key + " requires the named NPC type")
		var shown: Dictionary = main._presentation_dto(dto)
		var saved: Dictionary = shown.duplicate(true)
		var model: Dictionary = main.models[main._model_for_actor(dto)]
		var actor := ReplicatedActor3D.new()
		actor.apply_render_quality(ActorRenderQuality.Quality.HIGH, true)
		stage.add_child(actor)
		var problems := actor.configure(shown, CoordinateAdapter.new({"walkingHeight": 0.0}),
			model, main._animation_for_model(model), main.equipment_config)
		expect(problems.is_empty(), "%s configured %s" % [key, problems])
		actor.global_position = Vector3.ZERO
		actor.rotation.y = PI
		actor._advance_facing_offset(1.0)
		actor.set_nameplate_visible(false)
		actor.set_process(false)
		actor.set_physics_process(false)
		actor.hold_portrait_pose(self)
		var rig := actor.get_skeleton()
		expect(rig != null, key + " native rig")
		expect(actor.equipment_diagnostics().get("fallback", 0) == 0, key + " native kit")
		for id: String in row.items:
			var prop := rig.get_node_or_null("NpcAccessory_" + id) as Node3D
			expect(prop != null and prop.is_visible_in_tree(), key + " visible " + id)
			if prop == null:
				continue
			seen[id] = true
			if id == Trade.APRON:
				var garment := prop as MeshInstance3D
				expect(garment != null and garment.skin != null and garment.skin.get_bind_count() > 0 \
					and garment.get_node(garment.skeleton) == rig, key + " native apron skin")
			else:
				var socket := prop as BoneAttachment3D
				expect(socket != null and socket.bone_idx >= 0 and socket.get_child(0).mesh != null,
					key + " rigid bind " + id)
		var slug := key.replace(" ", "-")
		print("TRADE ",key," ",row.items," rig=",actor.rig_name()," errors=", errors)
		await capture(actor, slug + "-front", 0, "Idle_Subtle", false)
		await capture(actor, slug + "-side", PI * 0.44, "Walk", false)
		await capture(actor, slug + "-back", PI * 0.90, "Idle_Subtle", false)
		if "E04" in row.items or "E13" in row.items or "E12" in row.items:
			await capture(actor, slug + "-face", 0, "Idle_Subtle", true)
		expect(dto == before and shown == saved, key + " preserves replicated and presentation data")
		actor.release_portrait_pose(self)
		for tier: int in [ActorRenderQuality.Quality.MEDIUM, ActorRenderQuality.Quality.LOW]:
			actor.apply_render_quality(tier, true)
			for id: String in row.items:
				expect(rig.has_node("NpcAccessory_" + id), key + " stable quality bind " + id)
		await capture(actor, slug + "-low", -PI * 0.12, "Idle_Subtle", false)
		actor.free()
		await process_frame
		count += 1
	expect(seen.size() == 18, "all wearables. The scales and basket decorate the market")
	for property: Dictionary in main.get_property_list():
		if int(property.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var value: Variant = main.get(str(property.name))
			if value is Node and is_instance_valid(value) and value != main and value.get_parent() == null:
				value.free()
	main.free()
	stage.free()
	print("TRADES ", count, " workers, ", seen.size(), " models, ", checks, " checks, ", errors, " failures")
	quit(1 if errors else 0)

func capture(actor: ReplicatedActor3D, slug: String, angle: float, clip: String, face: bool) -> void:
	actor.rotation.y = PI + angle
	actor.animation_player.play(clip)
	actor.animation_player.advance(.35)
	actor.animation_player.pause()
	await process_frame
	if out.is_empty():
		return
	var centre := Vector3(0, .99 * actor.server_scale, 0)
	if face:
		var rig := actor.get_skeleton()
		centre = rig.to_global(rig.get_bone_global_pose(rig.find_bone("Head")).origin)
		centre += Vector3(0, .04 * actor.server_scale, 0)
	camera.size = (.72 if face else 2.14) * actor.server_scale
	camera.position = centre + Vector3(0, .15, 4)
	camera.look_at(centre)
	for frame in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	expect(root.get_texture().get_image().save_png(out.path_join(slug + ".png")) == OK, slug + " render")
