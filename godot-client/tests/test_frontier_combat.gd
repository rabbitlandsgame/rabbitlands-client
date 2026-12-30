extends SceneTree
## Exercise the gameplay loader, rank changes and the real FIRE sink without
## starting a session. Walk the weapon tracks using the playback clock.
const SHOT := preload("res://src/world/frontier_shot_3d.gd")
const RANK := preload("res://src/actors/frontier_rank.gd")
const TIERS := preload("res://src/state/item_instance_tiers.gd")
var registry: Dictionary
var clips: Dictionary
var stage := Node3D.new()
var adapter := CoordinateAdapter.new({"walkingHeight": 0.0, "metresPerTile": 1.0})
var failures := 0
var main: Node
var state: Node

func _init() -> void:
	_run.call_deferred()

func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error(what)

func _actor(key: String, id: int, rank := 0, scale := 1.0) -> ReplicatedActor3D:
	var dto := {"actor_type": id, "actor_id": id, "name": key, "kind": 5,
		"rotation": 0, "x": 5, "y": 5, "health": 100, "max_health": 100,
		"boss_rank": rank, "scale": scale, "footprint": Vector2i.ONE}
	var actor := ReplicatedActor3D.new()
	stage.add_child(actor)
	var errors := actor.configure(dto, adapter, registry.models[key], clips)
	check(errors.is_empty(), key + str(errors))
	actor.set_process(false)
	actor.set_physics_process(false)
	return actor

func _rank_check() -> void:
	var a := _actor("briar_archer", 889, 0, 1.3)
	var b := _actor("briar_archer", 889, 1, 1.3)
	var base := a._native_model.scale
	var at := b.global_position
	var mesh := b._native_model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var peer := a._native_model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var painted := mesh.mesh.surface_get_material(0) as StandardMaterial3D
	var dye := mesh.get_surface_override_material(0) as ShaderMaterial
	check(dye != null and dye.shader == RANK.DYE and not dye.get_shader_parameter("rare")
		and dye.get_shader_parameter("rank_color") == TIERS.color("magic"), "initial magic blue")
	check(b._native_model.scale.is_equal_approx(base * 1.14), "miniboss compounds server scale")
	check(is_equal_approx(b.head_height(), a.head_height() * 1.14), "miniboss head clearance")
	b.set_boss_rank(1, true)
	check(b._native_model.scale.is_equal_approx(base * 1.22), "same-rank replacement")
	check(dye != null and dye.get_shader_parameter("rare") and dye.get_shader_parameter("rank_color") == TIERS.color("rare")
		and dye.get_shader_parameter("base_texture") == painted.albedo_texture, "rare gold reuses paint")
	check(is_equal_approx(b.head_height(), a.head_height() * 1.22), "rare head clearance")
	check(peer.get_surface_override_material(0) == null and mesh.mesh.surface_get_material(0) == painted, "peer unchanged")
	check(b.global_position == at and b.footprint == a.footprint and b.server_scale == a.server_scale, "logical size unchanged")
	b.set_boss_rank(0)
	check(b._native_model.scale.is_equal_approx(base) and mesh.get_surface_override_material(0) == null, "demotion")
	b.set_boss_rank(2)
	check(b._native_model.scale.is_equal_approx(base) and mesh.get_surface_override_material(0) == null, "named leader untouched")
	b.set_boss_rank(1, true)
	b.play_action(&"death", true)
	b._corpse_temporary = true
	b._death_elapsed = b._death_duration() + b.CREATURE_DISSOLVE_DELAY_SECONDS + .25
	b._update_corpse_pose()
	check(b._corpse_dissolve != null, "temporary death uses dissolve")
	b.set_boss_rank(0)
	b._sync_death_presentation({"health": 100})
	check(mesh.get_surface_override_material(0) == null and b._native_model.scale.is_equal_approx(base), "fresh life restores original")
	a.free()
	b.free()
	# An actor leaving interest can be freed at full rank without demotion.
	# No external reference should be needed to keep the paint alive while
	# the renderer releases its mesh, or to release it afterwards.
	var departing := _actor("briar_archer", 889, 1)
	var body := departing._native_model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var paint := weakref(body.get_surface_override_material(0)) as WeakRef
	departing.free()
	check(paint.get_ref() == null, "departing promotion releases its paint")
	var old := _actor("briar_archer", 799)
	var before := old._native_model.scale
	old.set_boss_rank(1, true)
	check(old._native_model.scale == before and old.frontier_shot == null, "scale and shot data stay Frontier-only")
	old.free()

func _test_fire(key: String, id: int, kind: String) -> void:
	var a := _actor(key, id)
	var b := _actor("thorncourt_exile", 801)
	b.position.z -= 5
	main.set("actor_nodes", {id: a, 801: b})
	var msg := {"source_actor_id": id, "target_actor_id": 801}
	var count := stage.get_child_count()
	var fire := a.frontier_shot
	if fire == null:
		check(false, key + " missing shooter")
		a.free()
		b.free()
		return
	var expected: StringName = &"ranged_attack" if kind in ["arrow", "bolt"] else &"cast"
	var clip := a.animation_player.get_animation(a.resolver.clip_for_action(expected))
	var original := a.animation_player.get_animation(&"Sword_Attack")
	check(clip != original and clip.length > original.length, key + " retime stays local")
	check(clip.loop_mode == Animation.LOOP_NONE and clip.length > fire.release, key + " recovery")
	# The server sends AIM, FIRE and the normal attack command for one strike.
	# Route the pair through the real protocol decoder and the Main signals.
	var dto := {"actor_type": id, "actor_id": id, "name": key, "kind": 5,
		"rotation": 0, "x": 5, "y": 5, "health": 100, "max_health": 100}
	state.set("actors", {id: dto})
	var shot := PackedByteArray()
	shot.resize(4)
	shot.encode_u16(0, id)
	shot.encode_u16(2, 801)
	state.call("_on_packet", EloriaProtocol.ServerMessage.MISSILE_AIM_A_AT_B, shot)
	check(state.get("actors")[id].aiming_at == 801, key + " decoded aim")
	state.call("_on_packet", EloriaProtocol.ServerMessage.MISSILE_FIRE_A_TO_B, shot)
	check(state.get("actors")[id].aiming_at == -1 and fire.opponent == b, key + " fired at opponent")
	a.animation_player.advance(fire.release * .5)
	var command := shot.slice(0, 3)
	command[2] = 46 # CMD_ATTACK_UP_1
	state.call("_on_packet", EloriaProtocol.ServerMessage.ADD_ACTOR_COMMAND, command)
	state.call("flush_actor_commands")
	a.apply_server_state(state.get("actors")[id], adapter)
	check(fire.sequence == 1, key + " one strike across both messages")
	state.set("actors", {})
	# A retreat can be published in the very same AI tick as a shot.
	a._travel_yaw_active = true
	a._travel_yaw = PI
	a.play_action(&"walk")
	check(is_zero_approx(a._rendered_target_yaw()), key + " backpedal keeps the target in sight")
	a.play_action(&"pain")
	check(a.current_action == expected and is_equal_approx(a.presentation_action_time(), fire.release * .5), key + " command preserves aim")
	check(stage.get_child_count() == count + 1, key + " one visual")
	var fx := stage.get_child(-1) as SHOT
	if fx == null:
		check(false, key + " missing shot")
		a.free()
		b.free()
		return
	var focus := fire.origin()
	fx._process(.02)
	check(focus.is_finite() and fx.global_position.is_equal_approx(focus), key + " drawn at animated socket")
	check(fx._travel == 0 and (fx._shaft != null if expected == &"ranged_attack" else fx._mesh != null), key + " charge")
	a.animation_player.advance(fire.release * .5 + .001)
	fx._process(.02)
	check(fire.origin().distance_to(focus) > .02, key + " socket moves")
	check(fx._start.is_equal_approx(fire.origin()), key + " release at socket")
	check(fx._end.is_equal_approx(b.global_position + Vector3.UP * b.head_height() * .56), key + " target")
	if expected == &"ranged_attack":
		var flight := fx.get_child(-1) as MissileFlight3D
		check(flight != null and flight.origin.is_equal_approx(fire.origin()), key + " shaft release")
		check(flight != null and is_equal_approx(flight._bolt_length, .41 if kind == "bolt" else 0.0), key + " projectile length")
	else:
		check(fx._travel > .0 and SHOT.COLORS.has(fire.kind), key + " spell school")
		fx._process(fx._travel + .02)
		check(fx.global_position.is_equal_approx(fx._end), key + " spell arrives")
	a.animation_player.advance(1.0)
	check(a.current_action in [&"idle", &"combat_idle"], key + " one shot completes")
	fx.free()
	main.set("_effects_enabled", false)
	main.call("_on_missile_fired", msg)
	check(a.current_action == expected and stage.get_child_count() == count, key + " effects off retains pose")
	main.set("_effects_enabled", true)
	main.call("_on_missile_fired", msg)
	fx = stage.get_child(-1) as SHOT
	a.play_action(&"death")
	fx._process(.02)
	check(fx.is_queued_for_deletion(), key + " death cancels wind-up")
	fx.free()
	a.free()
	b.free()
	main.set("actor_nodes", {})

func _run() -> void:
	root.add_child(stage)
	registry = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json"))
	clips = JSON.parse_string(FileAccess.get_file_as_string("res://data/animations/frontier.json"))
	main = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	# This fixture never enters the tree, so Main's UI setup cannot parent the
	# console composer. Give it the same lifetime as the detached scene.
	var composer := main.get("console_composer") as Node
	if composer != null and composer.get_parent() == null:
		main.add_child(composer)
	main.set("world_root", stage)
	state = root.get_node("AppState")
	state.connect("actor_animation_requested", main._on_actor_animation_requested)
	state.connect("missile_fired", main._on_missile_fired)
	# No local player or campaign scene in this fixture.
	main.get("crowd").effects = false
	main.set("_effects_enabled", true)
	_rank_check()
	var counts := {"arrow": 0, "bolt": 0, "spell": 0}
	for id in range(800, 1000):
		var key: String = registry.actorTypes[str(id)]
		var config: Dictionary = registry.models[key]
		if not config.has("frontierShot"):
			continue
		var kind: String = config.frontierShot.kind
		counts[kind if kind in ["arrow", "bolt"] else "spell"] += 1
		_test_fire(key, id, kind)
		await process_frame
	check(counts.arrow == 2 and counts.bolt == 2 and counts.spell == 37, "all ranged roles")
	main.free()
	stage.free()
	NativeAnimationImporter.clear()
	await process_frame
	print("Frontier ranks and shots ", counts, " failures=", failures)
	quit(1 if failures else 0)
