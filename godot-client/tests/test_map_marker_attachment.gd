extends SceneTree
## Creature beacons follow rendered motion through the packet/state/UI path.

var failures := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var main: Control = load("res://src/app/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.set_process(false)
	var state: Node = root.get_node("AppState")
	state.set("authenticated", true)
	state.set("current_map", "four_gates")
	main.set("loaded_server_map", "four_gates")
	var adapter := CoordinateAdapter.new()
	main.set("adapter", adapter)
	var world: Node3D = main.get("world_root")
	var slope := StaticBody3D.new()
	slope.collision_layer = WorldLoader.NAVIGATION_SURFACE_LAYER
	slope.collision_mask = 0
	slope.position.y = 2.0
	slope.rotation.z = deg_to_rad(10.0)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(30, 0.1, 30)
	collision.shape = shape
	slope.add_child(collision)
	world.add_child(slope)
	await physics_frame
	var nodes: Dictionary = main.get("actor_nodes")
	var actors: Dictionary = state.get("actors")
	var dto := {"actor_id": 60000, "x": 2, "y": 3, "rotation": 0,
		"command": 0, "map": "four_gates", "footprint": Vector2i(3, 2)}
	actors[60000] = dto
	# A real replicated actor exercises its movement interpolation and footprint
	# centre without loading a creature model or changing the animation system.
	var actor := ReplicatedActor3D.new()
	world.add_child(actor)
	actor.actor_id = 60000
	actor.set_footprint(Vector2i(3, 2))
	actor.apply_server_state(dto, adapter, true)
	actor._physics_process(0.016)
	actor.set_physics_process(false)
	nodes[60000] = actor

	state.call("_on_packet", 90, _marker(520, 2, 3, 60000))
	var markers: Dictionary = main.get("map_marker_nodes")
	var marker: MapMarker3D = markers[520]
	var sparks_id: int = marker.get_node("RisingSparks").get_instance_id()
	_expect(marker.target_actor_id == 60000 and marker.global_position.is_equal_approx(actor.global_position),
		"an explicit actor16 link centres the beacon on a large creature")
	_expect((state.get("map_markers") as Dictionary)[520].actor_id == 60000,
		"packet reduction preserves the target identity")

	actor.apply_server_state({"x": 5, "y": 3, "rotation": 90, "command": 22}, adapter)
	actor.set_physics_process(false)
	for frame: int in range(4):
		actor._physics_process(0.05)
		main.call("_update_attached_map_markers")
		_expect(marker.global_position.is_equal_approx(actor.global_position),
			"the beacon follows interpolated feet at movement frame %d" % frame)
		if frame == 0:
			_expect(not marker.global_position.is_equal_approx(actor.server_target),
				"the beacon does not jump ahead to the next server tile")
	actor.rotation.y = 1.7
	actor.scale = Vector3.ONE * 2.0
	main.call("_update_attached_map_markers")
	_expect(marker.rotation == Vector3.ZERO and marker.scale == Vector3.ONE,
		"creature facing and model scale do not rotate or stretch the beacon")
	var projected: Array = main.call("_current_map_markers")
	_expect(projected[0].position.is_equal_approx(actor.global_position),
		"the full map uses the same moving world position")
	var overlay: Control = main.get("map_marker_overlay")
	_expect((overlay.call("_marker_position", projected[0]) as Vector3).is_equal_approx(actor.global_position),
		"the full-map pin and hover label project the moving position")
	var glow: MeshInstance3D = marker.get_node("GroundGlow")
	var vertices: PackedVector3Array = glow.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for vertex: Vector3 in vertices:
		var point: Vector3 = glow.global_transform * vertex
		var ground: Variant = GroundDrape.surface_height(world.get_world_3d().direct_space_state, point.x, point.z)
		_expect(ground != null and absf(point.y - float(ground) - GroundDrape.CLEARANCE) < 0.002,
			"the moving glow stays on the slope around its whole circumference")
	var minimap: Array = main.call("_collect_minimap_marks")
	var pins: Array = minimap.filter(func(mark: Dictionary) -> bool: return mark.get("type") == &"marker")
	_expect(pins.size() == 1 and pins[0].position.is_equal_approx(actor.global_position),
		"the minimap follows the same creature")

	# The Isle story marker uses the server's own label, follows its actor and
	# appears as a single named quest even alongside an ordinary marker.
	state.call("_on_packet", 90, _marker(560, 2, 3, 60000))
	var story: MapMarker3D = markers[560]
	_expect(not story.has_node("Pin") and story.get_node("WorldLabel").text == "!  Protect the runner"
		and marker.has_node("Pin"), "one story glyph without an oversized second pin")
	for view: Array in [main._current_map_markers(), main._collect_minimap_marks()]:
		var destinations := view.filter(func(mark: Dictionary) -> bool: return mark.get("quest", false))
		_expect(destinations.size() == 1 and destinations[0].glyph == "!"
			and destinations[0].label == story.label and destinations[0].position.is_equal_approx(actor.global_position),
			"both maps show the attached quest's name and position")
	_expect(main.map_marker_list.get_parsed_text().contains("!  Protect the runner"), "the map key matches the glyph")
	var story_sparks := story.get_node("RisingSparks") as GPUParticles3D
	story.clear_nearby_label(actor.global_position + Vector3(4, 0, 4), 1.0)
	_expect(not story_sparks.visible and story.get_node("GroundGlow").visible,
		"a speaker within diagonal talking range has a foot ring and a clear face")
	story.clear_nearby_label(actor.global_position, 1.0)
	_expect(not story.get_node("WorldLabel").visible and story.visible,
		"the glow stays on reaching the character, without a duplicate label")
	story.clear_nearby_label(actor.global_position + Vector3.RIGHT * 5.5, 1.0)
	_expect(not story.get_node("WorldLabel").visible and not story_sparks.visible, "no flicker at the edge")
	story.clear_nearby_label(actor.global_position + Vector3.RIGHT * 7.0, 1.0)
	_expect(story.get_node("WorldLabel").visible and story_sparks.visible, "the name and sparks come back as you leave")
	state.call("_on_packet", 90, _marker(561, 7, 7))
	for view: Array in [main._current_map_markers(), main._collect_minimap_marks()]:
		var leads := view.filter(func(mark: Dictionary) -> bool: return mark.get("glyph") == MapMarker3D.RUMOUR_SYMBOL)
		_expect(leads.size() == 1 and leads[0].colour == MapMarker3D.RUMOUR_COLOUR
			and view.any(func(mark: Dictionary) -> bool: return mark.get("glyph") == "!"),
			"the turquoise star coexists with the tracked quest on each map")
	state.call("_on_packet", 91, PackedByteArray([49, 2]))
	state.call("_on_packet", 91, PackedByteArray([48, 2]))
	await create_timer(state.MAP_MARKER_REFRESH_GRACE + 0.1).timeout
	_expect(not markers.has(560) and markers.has(520), "clearing a story at a riddle leaves other beacons alone")

	for guide_id in [534, 535, 536, 537]:
		state.call("_on_packet", 90, _marker(guide_id, 7, 7))
		var place: MapMarker3D = markers[guide_id]
		place.clear_nearby_label(place.global_position, 1.0)
		_expect(place.get_node("RisingSparks").visible, "a marked place keeps its close-range beacon")
		_expect(not markers[guide_id].has_node("Pin"), "a training pin uses one fixed-size glyph")
		for view: Array in [main._current_map_markers(), main._collect_minimap_marks()]:
			_expect(view.any(func(mark: Dictionary) -> bool: return mark.get("glyph") == "!" \
				and mark.get("label") == "Protect the runner"), "training labels on both maps")
		state.call("_on_packet", 91, PackedByteArray([guide_id & 255, guide_id >> 8]))
		await create_timer(state.MAP_MARKER_REFRESH_GRACE + 0.1).timeout

	# Refreshes preserve particles and can retarget before the new actor spawns.
	state.call("_on_packet", 90, _marker(520, 8, 9, 60001))
	_expect(marker.server_tile == Vector2i(8, 9) and _same_horizontal(marker.global_position, adapter.tile_center(8, 9)),
		"a target arriving later uses its authoritative tile in the meantime")
	var second := Node3D.new()
	world.add_child(second)
	second.position = Vector3(10.25, 2.0, 12.75)
	nodes[60001] = second
	actors[60001] = {"map": "four_gates"}
	main.call("_update_attached_map_markers")
	_expect(marker.global_position == second.global_position and marker.get_node("RisingSparks").get_instance_id() == sparks_id,
		"late actor arrival reattaches the existing particle stream")
	actors[60001] = {"map": "mirrorhold"}
	second.position.x += 4.0
	main.call("_update_attached_map_markers")
	_expect(marker.global_position != second.global_position,
		"an actor on a neighbouring map cannot pull the beacon away")
	second.free()
	main.call("_update_attached_map_markers")
	_expect(is_instance_valid(marker), "a despawned target cannot break marker updates")
	nodes.erase(60001)
	actors.erase(60001)

	state.call("_on_packet", 90, _marker(520, 4, 5))
	main.call("_update_attached_map_markers")
	_expect(marker.target_actor_id == -1 and _same_horizontal(marker.global_position, adapter.tile_center(4, 5)),
		"a location marker clears the previous attachment and remains fixed")
	for suffix: PackedByteArray in [PackedByteArray([1]), PackedByteArray([1, 2, 3])]:
		_expect(EloriaProtocol.decode_map_marker(_marker(521, 1, 2) + suffix).type == "invalid",
			"truncated or oversized actor links are rejected")
	state.call("_on_packet", 91, PackedByteArray([8, 2]))
	await create_timer(0.3).timeout
	await process_frame
	_expect(markers.is_empty(), "server removal clears the attached effect")
	_check_rabbit(main, state, actor, world, actors, nodes, markers)
	state.set("authenticated", false)
	main.queue_free()
	await process_frame
	print("map marker attachment: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(failures)

func _check_rabbit(main: Control, state: Node, actor: ReplicatedActor3D, world: Node3D,
		actors: Dictionary, nodes: Dictionary, markers: Dictionary) -> void:
	var overlay: Control = main.minimap_marker_overlay
	actors[60000].merge({"kind": 5, "name": "Rabbit", "health": 8, "alive": true,
		"map": "./maps/four_gates.elm"}, true)
	actor.scale = Vector3.ONE
	actor.server_scale = .22
	actor.global_position = Vector3(2.25, 2.4, -2.1)
	var other := ReplicatedActor3D.new()
	world.add_child(other)
	other.actor_id = 60001
	other.set_physics_process(false)
	other.global_position = Vector3(2.3, 2.4, -2.3)
	actors[60001] = actors[60000].duplicate()
	actors[60001].actor_id = 60001
	nodes[60001] = other
	state.set("lantern_tutorial", {"active": true, "tutorial": "field_dispatch",
		"key": "t03_1", "target": [2, 3], "map": "four_gates", "target_actor": 60000})
	# A location packet on a different tile must not adopt the tutorial target.
	state.call("_on_packet", 90, _marker(537, 7, 8))
	_expect(markers[537].target_actor_id == -1, "unrelated location does not lock to the rabbit")
	state.call("_on_packet", 90, _marker(537, 2, 3))
	var marker: MapMarker3D = markers[537]
	for frame in 6:
		actor.global_position.x += .18
		main.call("_update_attached_map_markers")
		_expect(marker.target_actor_id == 60000 and marker.global_position.is_equal_approx(actor.global_position),
			"A Clear Shot follows the indicated rabbit between tiles")
		var projected: Array = main.call("_current_map_markers")
		_expect(projected.size() == 1 and projected[0].position == actor.global_position, "world and map share the live rabbit position")
	var label := marker.get_node("WorldLabel") as Label3D
	_expect(is_equal_approx(label.position.y, actor.head_height() + .88), "marker height follows a rabbit rather than a tall beacon")
	var sparks := marker.get_node("RisingSparks") as GPUParticles3D
	var keeper := Node3D.new()
	world.add_child(keeper)
	keeper.global_position = marker.global_position + Vector3.RIGHT * 12.0 * main.adapter.metres_per_tile
	var original_id: int = state.local_actor_id
	state.local_actor_id = 77
	nodes[77] = keeper
	main.call("_update_attached_map_markers")
	_expect(label.visible, "a distant patrol stays labelled until a companion reaches it")
	state.companions = {"active": [{"id": 60001}]}
	main.call("_update_attached_map_markers")
	_expect(not label.visible and marker.visible and sparks.visible,
		"the patrol caption clears a companion fighting away from its keeper")
	state.companions.clear()
	main.call("_update_attached_map_markers")
	_expect(label.visible, "the distant patrol caption returns after dismissal")
	state.local_actor_id = original_id
	nodes.erase(77)
	keeper.queue_free()
	marker.clear_nearby_label(actor.global_position, 1.0)
	_expect(sparks.visible, "the low spark effect stays visible on a moving quarry")
	_expect((sparks.draw_pass_1 as QuadMesh).size.x < .2, "rising sparks leave the rabbit visible")
	var marks: Array = main.call("_collect_minimap_marks")
	var prey := marks.filter(func(mark: Dictionary) -> bool: return mark.type == &"creature" and mark.position == actor.global_position)
	var normal := marks.filter(func(mark: Dictionary) -> bool: return mark.type == &"creature" and mark.position == other.global_position)
	_expect(prey.size() == 1 and overlay.call("mark_colour", prey[0]) == Color("fa5a5a"), "only the quest rabbit is red")
	_expect(normal.size() == 1 and overlay.call("mark_colour", normal[0]) == Color("fcec38"), "an identical nearby rabbit stays yellow")
	_expect(marks.any(func(mark: Dictionary) -> bool: return mark.get("quest", false) and mark.get("quarry", false) and mark.position == actor.global_position), "the minimap exclamation point tracks the same rabbit")
	state.lantern_tutorial.target_actor = 60001
	main.call("_update_attached_map_markers")
	_expect(marker.global_position == other.global_position, "same-tile dispatch changes retarget a positional marker")
	state.call("_on_packet", 90, _marker(537, 2, 3, 60000))
	_expect(marker.target_actor_id == 60000 and marker.global_position == actor.global_position, "explicit packet identity takes precedence")
	actors[60000].health = 0
	main.call("_update_attached_map_markers")
	_expect(not marker.visible and main._current_map_markers().is_empty(), "a dead rabbit has no beacon while waiting for the next pin")
	nodes.erase(60000)
	actors.erase(60000)
	main.call("_update_attached_map_markers")
	_expect(not marker.visible, "the last known position cannot masquerade as live prey")
	var trip := {"map":"four_gates", "marker":537, "pin_actor":60000, "key":"t03_1", "tile":Vector2i(2, 3)}
	_expect(main._quest_trip_status(trip).get("unavailable", false), "the guide cannot walk to the missing beacon")
	state.call("_on_packet", 90, _marker(537, 2, 3, 60000))
	_expect(not marker.visible, "refreshing an old position does not revive the quarry")
	state.call("_on_packet", 90, _marker(537, 6, 4, 60000))
	_expect(marker.visible and not marker.follows_quarry() and main._current_map_markers().size() == 1
		and not main._quest_trip_status(trip).get("unavailable", false)
		and _same_horizontal(marker.position, main.adapter.tile_center(6, 4)),
		"an updated server tile restores the walk to the same roaming animal beyond sight")
	state.call("_on_packet", 90, _marker(537, 2, 3, 60001))
	_expect(marker.visible and marker.global_position == other.global_position, "replacement quarry immediately receives the marker")
	state.set("lantern_tutorial", {})
	state.call("_on_packet", 90, _marker(537, 5, 3))
	var released: Array = main._collect_minimap_marks().filter(func(mark: Dictionary) -> bool: return mark.type == &"creature")
	_expect(released.size() == 1 and overlay.call("mark_colour", released[0]) == Color("fcec38"),
		"completing the step restores an ordinary yellow dot without moving the animal")

func _marker(id: int, x: int, y: int, actor_id := -1) -> PackedByteArray:
	var payload := PackedByteArray()
	payload.resize(6)
	payload.encode_u16(0, id)
	payload.encode_u16(2, x)
	payload.encode_u16(4, y)
	payload.append_array("four_gates".to_utf8_buffer() + PackedByteArray([0]))
	payload.append_array("Protect the runner".to_utf8_buffer() + PackedByteArray([0]))
	if actor_id >= 0:
		payload.resize(payload.size() + 2)
		payload.encode_u16(payload.size() - 2, actor_id)
	return payload

func _expect(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("FAIL: " + message)

func _same_horizontal(a: Vector3, b: Vector3) -> bool:
	return Vector2(a.x, a.z).is_equal_approx(Vector2(b.x, b.z))
